"""Monthly Dedication Test participation and administration endpoints."""
from __future__ import annotations

import math
from datetime import date, datetime, timezone

from bson import ObjectId
from fastapi import APIRouter, Depends, HTTPException, Query
from pymongo.errors import DuplicateKeyError

from auth import get_current_user, require_role
from dedication_service import (
    STATUS_ACTIVE,
    STATUS_COMPLETED,
    STATUS_DISQUALIFIED,
    add_one_calendar_month,
    current_day_record,
    ensure_month_poll,
    evaluate_all_active_participations,
    evaluate_user_participations,
    is_registration_open,
    ist_now,
    month_key_for,
    parse_month_key,
    public_document,
    utc_now,
)
from models import DedicationPollCreate, DedicationPollUpdate


router = APIRouter(tags=["dedication"])


def _student_only(user: dict) -> None:
    if user.get("role") != "student":
        raise HTTPException(status_code=403, detail="This feature is available to students only")


def _banner_payload(poll: dict, participation: dict | None, today_record: dict | None) -> dict:
    local_now = ist_now()
    registration_open = (
        bool(poll and poll.get("is_active"))
        and is_registration_open()
    )
    if participation:
        status = participation.get("status")
        if status == STATUS_ACTIVE:
            expiry = datetime.fromisoformat(participation["expires_at"])
            if expiry.tzinfo is None:
                expiry = expiry.replace(tzinfo=timezone.utc)
            remaining_days = max(0, math.ceil((expiry - utc_now()).total_seconds() / 86400))
            today_status = (today_record or {}).get("status", "no_test")
            if today_status == "completed":
                message = "Today's Test Completed"
                button_label = "Today's Test Completed"
                button_enabled = False
            elif today_status == "no_test":
                message = "No Dedication Test is scheduled today. Your streak is safe."
                button_label = "No Test Today"
                button_enabled = False
            else:
                message = "Today's Test Pending"
                button_label = "Take Today's Test"
                button_enabled = bool((today_record or {}).get("test_ids"))
            return {
                "state": "active",
                "title": "Dedication Test",
                "message": message,
                "button_label": button_label,
                "button_enabled": button_enabled,
                "dedication_percentage": participation.get("dedication_percentage", 0),
                "streak_days": participation.get("consecutive_participation_days", 0),
                "remaining_days": remaining_days,
                "today_status": today_status,
                "today_test_ids": (today_record or {}).get("test_ids", []),
            }
        if status == STATUS_DISQUALIFIED:
            reason_code = participation.get("disqualification_code")
            message = (
                "Disqualified – Minimum Participation Not Met"
                if reason_code == "minimum_participation_not_met"
                else "Disqualified – Participation Broken"
            )
            return {
                "state": "disqualified",
                "title": "Dedication Test",
                "message": message,
                "button_label": "Join Next Month",
                "button_enabled": False,
                "dedication_percentage": participation.get("dedication_percentage", 0),
                "streak_days": participation.get("consecutive_participation_days", 0),
                "remaining_days": 0,
                "today_status": "disqualified",
            }
        if status == STATUS_COMPLETED:
            return {
                "state": "completed",
                "title": "Dedication Test Completed",
                "message": "You successfully completed your one-month participation cycle.",
                "button_label": "Dedication Test Completed",
                "button_enabled": False,
                "dedication_percentage": participation.get("dedication_percentage", 0),
                "streak_days": participation.get("consecutive_participation_days", 0),
                "remaining_days": 0,
                "today_status": "completed",
            }

    if registration_open:
        return {
            "state": "registration_open",
            "title": "Monthly Dedication Test",
            "message": "Join this month's consistency challenge.",
            "button_label": "Join Now",
            "button_enabled": True,
            "dedication_percentage": 0,
            "streak_days": 0,
            "remaining_days": 0,
            "today_status": "not_joined",
        }
    return {
        "state": "registration_closed",
        "title": "Monthly Dedication Test",
        "message": "Registration is open only from the 1st to the 10th of every month.",
        "button_label": "Registration Closed",
        "button_enabled": False,
        "dedication_percentage": 0,
        "streak_days": 0,
        "remaining_days": 0,
        "today_status": "not_joined",
    }


@router.get("/api/dedication/status")
async def dedication_status(user=Depends(get_current_user)):
    from server import db

    _student_only(user)
    poll = await ensure_month_poll(db)
    participation = await evaluate_user_participations(db, user)
    if not participation:
        participation = await db.dedication_participations.find_one(
            {"user_id": str(user["_id"]), "poll_id": str(poll["_id"])},
            sort=[("joined_at", -1)],
        )
    today = await current_day_record(db, participation)
    return {
        "server_date": ist_now().date().isoformat(),
        "poll": public_document(poll),
        "registration_open": bool(poll.get("is_active")) and is_registration_open(),
        "registration_message": "Registration is open only from the 1st to the 10th of every month.",
        "participation": public_document(participation),
        "today": public_document(today),
        "banner": _banner_payload(poll, participation, today),
    }


@router.post("/api/dedication/join", status_code=201)
async def join_dedication_poll(user=Depends(get_current_user)):
    from server import db

    _student_only(user)
    server_now = utc_now()
    local_now = ist_now(server_now)
    poll = await ensure_month_poll(db, local_now.date())
    if not poll.get("is_active") or not is_registration_open(server_now):
        raise HTTPException(
            status_code=403,
            detail="Registration is open only from the 1st to the 10th of every month.",
        )
    if str(user.get("class_level") or "") not in (poll.get("class_levels") or []):
        raise HTTPException(status_code=403, detail="This poll is not available for your class")

    await evaluate_user_participations(db, user, now=server_now)
    active = await db.dedication_participations.find_one(
        {"user_id": str(user["_id"]), "status": STATUS_ACTIVE}
    )
    if active:
        raise HTTPException(status_code=409, detail="You already have an active Dedication poll")

    existing = await db.dedication_participations.find_one(
        {"user_id": str(user["_id"]), "poll_id": str(poll["_id"])}
    )
    if existing:
        if existing.get("status") == STATUS_DISQUALIFIED:
            detail = "You were disqualified from this poll. You can join again next month."
        elif existing.get("status") == STATUS_COMPLETED:
            detail = "You already completed this poll. You can join again next month."
        else:
            detail = "You have already joined this poll."
        raise HTTPException(status_code=409, detail=detail)

    joined_local = local_now
    expires_local = add_one_calendar_month(joined_local)
    now_iso = server_now.astimezone(timezone.utc).isoformat()
    document = {
        "user_id": str(user["_id"]),
        "poll_id": str(poll["_id"]),
        "month_key": poll["month_key"],
        "class_level": str(user.get("class_level") or ""),
        "status": STATUS_ACTIVE,
        "join_date": joined_local.date().isoformat(),
        "joined_at": now_iso,
        "expires_at": expires_local.astimezone(timezone.utc).isoformat(),
        "dedication_percentage": 0.0,
        "total_attempted_questions": 0,
        "total_available_questions": 0,
        "consecutive_participation_days": 0,
        "missed_dates": [],
        "created_at": now_iso,
        "updated_at": now_iso,
    }
    try:
        result = await db.dedication_participations.insert_one(document)
    except DuplicateKeyError as exc:
        raise HTTPException(status_code=409, detail="You have already joined this poll") from exc
    document["_id"] = result.inserted_id
    document = await evaluate_user_participations(db, user, now=server_now) or document
    today = await current_day_record(db, document)
    return {
        "participation": public_document(document),
        "banner": _banner_payload(poll, document, today),
    }


@router.get("/api/dedication/history")
async def dedication_history(
    limit: int = Query(24, ge=1, le=60),
    user=Depends(get_current_user),
):
    from server import db

    _student_only(user)
    await evaluate_user_participations(db, user)
    cursor = db.dedication_participations.find(
        {"user_id": str(user["_id"])}
    ).sort("joined_at", -1).limit(limit)
    items = []
    async for item in cursor:
        daily_cursor = db.dedication_daily_records.find(
            {"participation_id": str(item["_id"])}
        ).sort("date", 1)
        serialized = public_document(item)
        serialized["daily_history"] = [
            public_document(record) async for record in daily_cursor
        ]
        items.append(serialized)
    return {"items": items}


@router.get("/api/admin/dedication/polls")
async def admin_list_polls(_=Depends(require_role("admin", "superadmin"))):
    from server import db

    await ensure_month_poll(db)
    cursor = db.dedication_polls.find({}).sort("month_key", -1).limit(36)
    items = [public_document(item) async for item in cursor]
    return {"items": items}


@router.post("/api/admin/dedication/polls", status_code=201)
async def admin_create_poll(
    body: DedicationPollCreate,
    admin=Depends(require_role("admin", "superadmin")),
):
    from server import db

    local_today = ist_now().date()
    month_key = body.month_key or month_key_for(local_today)
    try:
        year, month = parse_month_key(month_key)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    now_value = utc_now().isoformat()
    document = body.model_dump()
    document.update(
        {
            "month_key": month_key,
            "registration_start_date": date(year, month, 1).isoformat(),
            "registration_end_date": date(year, month, 10).isoformat(),
            "created_by": str(admin["_id"]),
            "created_at": now_value,
            "updated_at": now_value,
        }
    )
    try:
        result = await db.dedication_polls.insert_one(document)
    except DuplicateKeyError as exc:
        raise HTTPException(status_code=409, detail="A poll already exists for this month") from exc
    document["_id"] = result.inserted_id
    return public_document(document)


@router.put("/api/admin/dedication/polls/{poll_id}")
async def admin_update_poll(
    poll_id: str,
    body: DedicationPollUpdate,
    _=Depends(require_role("admin", "superadmin")),
):
    from server import db

    if not ObjectId.is_valid(poll_id):
        raise HTTPException(status_code=400, detail="Invalid poll ID")
    updates = {key: value for key, value in body.model_dump().items() if value is not None}
    updates["updated_at"] = utc_now().isoformat()
    result = await db.dedication_polls.update_one(
        {"_id": ObjectId(poll_id)}, {"$set": updates}
    )
    if result.matched_count == 0:
        raise HTTPException(status_code=404, detail="Poll not found")
    return public_document(await db.dedication_polls.find_one({"_id": ObjectId(poll_id)}))


@router.post("/api/admin/dedication/evaluate")
async def admin_evaluate_dedication(_=Depends(require_role("admin", "superadmin"))):
    from server import db

    processed = await evaluate_all_active_participations(db)
    return {"ok": True, "processed": processed}
