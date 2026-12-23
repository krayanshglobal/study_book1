"""Monthly Consistency League participation and administration endpoints.

The legacy ``/api/dedication`` paths remain available for already-installed
mobile builds. New clients use the clearer ``/api/consistency-league`` alias.
"""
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
    evaluate_all_active_participations,
    evaluate_participation,
    evaluate_user_participations,
    is_registration_open,
    ist_now,
    month_key_for,
    parse_month_key,
    public_document,
    registration_window,
    utc_now,
)
from models import (
    ConsistencyParticipantCreate,
    ConsistencyParticipantUpdate,
    DedicationPollCreate,
    DedicationPollUpdate,
)


router = APIRouter(tags=["dedication"])


def _student_only(user: dict) -> None:
    if user.get("role") != "student":
        raise HTTPException(status_code=403, detail="This feature is available to students only")


def _challenge_month_label(poll: dict | None) -> str:
    """Return the challenge month using the backend's Asia/Kolkata month."""
    month_key = str((poll or {}).get("month_key") or "")
    try:
        return datetime.strptime(month_key, "%Y-%m").strftime("%B %Y")
    except ValueError:
        return month_key or ist_now().strftime("%B %Y")


def _registration_message(poll: dict) -> str:
    try:
        start_at, end_at = registration_window(poll)
    except ValueError:
        return "Registration dates are being updated by the admin."
    return (
        "Registration window: "
        f"{start_at.strftime('%d %b %Y, %I:%M %p')} to "
        f"{end_at.strftime('%d %b %Y, %I:%M %p')} IST."
    )


def _validate_registration_window(values: dict, existing: dict | None = None) -> dict:
    merged = {**(existing or {}), **values}
    try:
        start_at, end_at = registration_window(merged)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    if end_at <= start_at:
        raise HTTPException(
            status_code=422,
            detail="Registration end date and time must be after the start date and time",
        )
    return values


def _banner_payload(poll: dict | None, participation: dict | None, today_record: dict | None) -> dict:
    if not poll:
        challenge_month_label = _challenge_month_label(None)
        return {
            "state": "registration_closed",
            "status_label": "No Active Challenge",
            "title": "Consistency League",
            "challenge_month_label": challenge_month_label,
            "challenge_display_name": f"{challenge_month_label} Challenge",
            "message": "No active Consistency League challenge is available for this month.",
            "button_label": "View Challenge",
            "button_enabled": True,
            "today_action_label": "No Challenge Available",
            "today_action_enabled": False,
            "dedication_percentage": 0,
            "streak_days": 0,
            "remaining_days": 0,
            "today_status": "not_joined",
        }
    challenge_month_label = _challenge_month_label(poll)
    registration_open = (
        bool(poll and poll.get("is_active"))
        and is_registration_open(poll=poll)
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
                message = "No Consistency League test is scheduled today. Your streak is safe."
                button_label = "No Test Today"
                button_enabled = False
            else:
                message = "Today's Test Pending"
                button_label = "Take Today's Test"
                button_enabled = bool((today_record or {}).get("test_ids"))
            return {
                "state": "active",
                "status_label": "Participating",
                "title": poll.get("title") or "Consistency League",
                "challenge_month_label": challenge_month_label,
                "challenge_display_name": f"{challenge_month_label} Challenge",
                "message": message,
                "button_label": "View Challenge",
                "button_enabled": True,
                "today_action_label": button_label,
                "today_action_enabled": button_enabled,
                "dedication_percentage": participation.get("dedication_percentage", 0),
                "streak_days": participation.get("consecutive_participation_days", 0),
                "remaining_days": remaining_days,
                "today_status": today_status,
                "today_test_ids": (
                    (today_record or {}).get("pending_test_ids")
                    or (today_record or {}).get("test_ids", [])
                ),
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
                "status_label": "Streak Broken",
                "title": poll.get("title") or "Consistency League",
                "challenge_month_label": challenge_month_label,
                "challenge_display_name": f"{challenge_month_label} Challenge",
                "message": message,
                "button_label": "View Challenge",
                "button_enabled": True,
                "today_action_label": "Join Next Month",
                "today_action_enabled": False,
                "dedication_percentage": participation.get("dedication_percentage", 0),
                "streak_days": 0,
                "remaining_days": 0,
                "today_status": "disqualified",
            }
        if status == STATUS_COMPLETED:
            return {
                "state": "completed",
                "status_label": "Completed",
                "title": poll.get("title") or "Consistency League",
                "challenge_month_label": challenge_month_label,
                "challenge_display_name": f"{challenge_month_label} Challenge",
                "message": "You successfully completed your one-month participation cycle.",
                "button_label": "View Challenge",
                "button_enabled": True,
                "today_action_label": "Challenge Completed",
                "today_action_enabled": False,
                "dedication_percentage": participation.get("dedication_percentage", 0),
                "streak_days": participation.get("consecutive_participation_days", 0),
                "remaining_days": 0,
                "today_status": "completed",
            }

    if registration_open:
        return {
            "state": "registration_open",
            "status_label": "Not Joined",
            "title": poll.get("title") or "Consistency League",
            "challenge_month_label": challenge_month_label,
            "challenge_display_name": f"{challenge_month_label} Challenge",
            "message": _registration_message(poll),
            "button_label": "View Challenge",
            "button_enabled": True,
            "today_action_label": "Join Now",
            "today_action_enabled": True,
            "dedication_percentage": 0,
            "streak_days": 0,
            "remaining_days": 0,
            "today_status": "not_joined",
        }
    return {
        "state": "registration_closed",
        "status_label": "Registration Closed",
        "title": poll.get("title") or "Consistency League",
        "challenge_month_label": challenge_month_label,
        "challenge_display_name": f"{challenge_month_label} Challenge",
        "message": _registration_message(poll),
        "button_label": "View Challenge",
        "button_enabled": True,
        "today_action_label": "Registration Closed",
        "today_action_enabled": False,
        "dedication_percentage": 0,
        "streak_days": 0,
        "remaining_days": 0,
        "today_status": "not_joined",
    }


@router.get("/api/dedication/status", include_in_schema=False)
@router.get("/api/consistency-league/status")
async def dedication_status(user=Depends(get_current_user)):
    from server import db

    _student_only(user)
    poll = await db.dedication_polls.find_one(
        {"month_key": month_key_for(ist_now().date())}
    )
    participation = await evaluate_user_participations(db, user)
    if not participation and poll:
        participation = await db.dedication_participations.find_one(
            {"user_id": str(user["_id"]), "poll_id": str(poll["_id"])},
            sort=[("joined_at", -1)],
        )
    display_poll = poll
    if participation and ObjectId.is_valid(str(participation.get("poll_id") or "")):
        participation_poll = await db.dedication_polls.find_one(
            {"_id": ObjectId(str(participation["poll_id"]))}
        )
        if participation_poll:
            display_poll = participation_poll
    today = await current_day_record(db, participation)
    return {
        "server_date": ist_now().date().isoformat(),
        "poll": public_document(display_poll),
        "registration_poll": public_document(poll),
        "registration_open": bool(poll and poll.get("is_active")) and is_registration_open(poll=poll),
        "registration_message": (
            _registration_message(poll)
            if poll
            else "No active Consistency League challenge is available for this month."
        ),
        "participation": public_document(participation),
        "today": public_document(today),
        "banner": _banner_payload(display_poll, participation, today),
    }


@router.post("/api/dedication/join", status_code=201, include_in_schema=False)
@router.post("/api/consistency-league/join", status_code=201)
async def join_dedication_poll(user=Depends(get_current_user)):
    from server import db

    _student_only(user)
    server_now = utc_now()
    local_now = ist_now(server_now)
    poll = await db.dedication_polls.find_one(
        {"month_key": month_key_for(local_now.date())}
    )
    if not poll:
        raise HTTPException(
            status_code=404,
            detail="No Consistency League challenge is available for this month.",
        )
    if not poll.get("is_active") or not is_registration_open(server_now, poll):
        raise HTTPException(
            status_code=403,
            detail=_registration_message(poll),
        )
    if str(user.get("class_level") or "") not in (poll.get("class_levels") or []):
        raise HTTPException(status_code=403, detail="This poll is not available for your class")

    await evaluate_user_participations(db, user, now=server_now)
    active = await db.dedication_participations.find_one(
        {"user_id": str(user["_id"]), "status": STATUS_ACTIVE}
    )
    if active:
        raise HTTPException(status_code=409, detail="Already Participating")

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


@router.get("/api/dedication/history", include_in_schema=False)
@router.get("/api/consistency-league/history")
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


@router.get("/api/admin/dedication/polls", include_in_schema=False)
@router.get("/api/admin/consistency-league/challenges")
async def admin_list_polls(_=Depends(require_role("admin", "superadmin"))):
    from server import db

    cursor = db.dedication_polls.find({}).sort("month_key", -1).limit(36)
    items = []
    async for item in cursor:
        serialized = public_document(item)
        serialized["challenge_month_label"] = _challenge_month_label(item)
        poll_id = str(item["_id"])
        serialized["participant_counts"] = {
            "total": await db.dedication_participations.count_documents({"poll_id": poll_id}),
            "active": await db.dedication_participations.count_documents(
                {"poll_id": poll_id, "status": STATUS_ACTIVE}
            ),
            "completed": await db.dedication_participations.count_documents(
                {"poll_id": poll_id, "status": STATUS_COMPLETED}
            ),
            "streak_broken": await db.dedication_participations.count_documents(
                {"poll_id": poll_id, "status": STATUS_DISQUALIFIED}
            ),
        }
        items.append(serialized)
    return {"items": items}


@router.post("/api/admin/dedication/polls", status_code=201, include_in_schema=False)
@router.post("/api/admin/consistency-league/challenges", status_code=201)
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
    document["registration_start_date"] = (
        body.registration_start_date or date(year, month, 1).isoformat()
    )
    document["registration_end_date"] = (
        body.registration_end_date or date(year, month, 10).isoformat()
    )
    _validate_registration_window(document)
    document.update(
        {
            "month_key": month_key,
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


@router.put("/api/admin/dedication/polls/{poll_id}", include_in_schema=False)
@router.put("/api/admin/consistency-league/challenges/{poll_id}")
async def admin_update_poll(
    poll_id: str,
    body: DedicationPollUpdate,
    _=Depends(require_role("admin", "superadmin")),
):
    from server import db

    if not ObjectId.is_valid(poll_id):
        raise HTTPException(status_code=400, detail="Invalid poll ID")
    existing = await db.dedication_polls.find_one({"_id": ObjectId(poll_id)})
    if not existing:
        raise HTTPException(status_code=404, detail="Poll not found")
    updates = {key: value for key, value in body.model_dump().items() if value is not None}
    _validate_registration_window(updates, existing)
    updates["updated_at"] = utc_now().isoformat()
    result = await db.dedication_polls.update_one(
        {"_id": ObjectId(poll_id)}, {"$set": updates}
    )
    return public_document(await db.dedication_polls.find_one({"_id": ObjectId(poll_id)}))


@router.delete("/api/admin/consistency-league/challenges/{poll_id}")
async def admin_delete_challenge(
    poll_id: str,
    _=Depends(require_role("admin", "superadmin")),
):
    """Delete a challenge and its participation records, but never test content."""
    from server import db

    if not ObjectId.is_valid(poll_id):
        raise HTTPException(status_code=400, detail="Invalid challenge ID")
    poll = await db.dedication_polls.find_one({"_id": ObjectId(poll_id)})
    if not poll:
        raise HTTPException(status_code=404, detail="Challenge not found")
    participant_ids = [
        str(item["_id"])
        async for item in db.dedication_participations.find(
            {"poll_id": poll_id}, {"_id": 1}
        )
    ]
    daily_deleted = 0
    if participant_ids:
        result = await db.dedication_daily_records.delete_many(
            {"participation_id": {"$in": participant_ids}}
        )
        daily_deleted = result.deleted_count
    participants = await db.dedication_participations.delete_many({"poll_id": poll_id})
    await db.dedication_polls.delete_one({"_id": ObjectId(poll_id)})
    return {
        "ok": True,
        "deleted_participants": participants.deleted_count,
        "deleted_daily_records": daily_deleted,
    }


@router.get("/api/admin/consistency-league/challenges/{poll_id}/participants")
async def admin_list_challenge_participants(
    poll_id: str,
    status: str | None = Query(None),
    search: str | None = Query(None),
    limit: int = Query(200, ge=1, le=500),
    _=Depends(require_role("admin", "superadmin")),
):
    from server import db

    if not ObjectId.is_valid(poll_id):
        raise HTTPException(status_code=400, detail="Invalid challenge ID")
    if not await db.dedication_polls.find_one({"_id": ObjectId(poll_id)}):
        raise HTTPException(status_code=404, detail="Challenge not found")
    await evaluate_all_active_participations(db)
    query: dict = {"poll_id": poll_id}
    if status in {STATUS_ACTIVE, STATUS_DISQUALIFIED, STATUS_COMPLETED}:
        query["status"] = status
    cursor = db.dedication_participations.find(query).sort("joined_at", -1).limit(limit)
    items = []
    normalized_search = (search or "").strip().lower()
    async for participant in cursor:
        raw_user_id = str(participant.get("user_id") or "")
        user_query = (
            {"_id": ObjectId(raw_user_id)}
            if ObjectId.is_valid(raw_user_id)
            else {"_id": raw_user_id}
        )
        student = await db.users.find_one(
            user_query,
            {"password_hash": 0, "refresh_tokens": 0},
        )
        haystack = " ".join(
            str((student or {}).get(key) or "")
            for key in ("name", "email", "student_id", "phone")
        ).lower()
        if normalized_search and normalized_search not in haystack:
            continue
        serialized = public_document(participant)
        serialized["status_label"] = {
            STATUS_ACTIVE: "Participating",
            STATUS_DISQUALIFIED: "Streak Broken",
            STATUS_COMPLETED: "Completed",
        }.get(participant.get("status"), participant.get("status"))
        serialized["student"] = public_document(student) if student else None
        daily_cursor = db.dedication_daily_records.find(
            {"participation_id": str(participant["_id"])}
        ).sort("date", -1)
        serialized["daily_history"] = [
            public_document(record) async for record in daily_cursor
        ]
        items.append(serialized)
    return {"items": items, "total": len(items)}


def _parse_join_date(value: str | None) -> date:
    try:
        return date.fromisoformat(value) if value else ist_now().date()
    except ValueError as exc:
        raise HTTPException(status_code=422, detail="join_date must use YYYY-MM-DD format") from exc


@router.post(
    "/api/admin/consistency-league/challenges/{poll_id}/participants",
    status_code=201,
)
async def admin_add_challenge_participant(
    poll_id: str,
    body: ConsistencyParticipantCreate,
    _=Depends(require_role("admin", "superadmin")),
):
    from server import db

    if not ObjectId.is_valid(poll_id):
        raise HTTPException(status_code=400, detail="Invalid challenge ID")
    poll = await db.dedication_polls.find_one({"_id": ObjectId(poll_id)})
    if not poll:
        raise HTTPException(status_code=404, detail="Challenge not found")
    if not ObjectId.is_valid(body.user_id):
        raise HTTPException(status_code=400, detail="Invalid student ID")
    student = await db.users.find_one({"_id": ObjectId(body.user_id), "role": "student"})
    if not student:
        raise HTTPException(status_code=404, detail="Student not found")
    if str(student.get("class_level") or "") not in (poll.get("class_levels") or []):
        raise HTTPException(status_code=403, detail="This challenge is not available for the student's class")
    await evaluate_user_participations(db, student)
    active = await db.dedication_participations.find_one(
        {"user_id": body.user_id, "status": STATUS_ACTIVE}
    )
    if active:
        raise HTTPException(status_code=409, detail="Student is already participating in an active challenge")
    if await db.dedication_participations.find_one(
        {"user_id": body.user_id, "poll_id": poll_id}
    ):
        raise HTTPException(status_code=409, detail="Student already has a record for this challenge")

    join_day = _parse_join_date(body.join_date)
    local_now = ist_now()
    joined_local = datetime.combine(join_day, local_now.timetz())
    expires_local = add_one_calendar_month(joined_local)
    now_value = utc_now().isoformat()
    document = {
        "user_id": body.user_id,
        "poll_id": poll_id,
        "month_key": poll["month_key"],
        "class_level": str(student.get("class_level") or ""),
        "status": STATUS_ACTIVE,
        "join_date": join_day.isoformat(),
        "joined_at": joined_local.astimezone(timezone.utc).isoformat(),
        "expires_at": expires_local.astimezone(timezone.utc).isoformat(),
        "dedication_percentage": 0.0,
        "total_attempted_questions": 0,
        "total_available_questions": 0,
        "consecutive_participation_days": 0,
        "completed_participation_days": 0,
        "missed_dates": [],
        "created_at": now_value,
        "updated_at": now_value,
        "added_by_admin": True,
    }
    try:
        result = await db.dedication_participations.insert_one(document)
    except DuplicateKeyError as exc:
        raise HTTPException(status_code=409, detail="Student is already participating") from exc
    document["_id"] = result.inserted_id
    document = await evaluate_participation(db, document, student) or document
    serialized = public_document(document)
    serialized["student"] = public_document(student)
    return serialized


@router.put("/api/admin/consistency-league/participants/{participant_id}")
async def admin_update_challenge_participant(
    participant_id: str,
    body: ConsistencyParticipantUpdate,
    _=Depends(require_role("admin", "superadmin")),
):
    from server import db

    if not ObjectId.is_valid(participant_id):
        raise HTTPException(status_code=400, detail="Invalid participant ID")
    participant = await db.dedication_participations.find_one(
        {"_id": ObjectId(participant_id)}
    )
    if not participant:
        raise HTTPException(status_code=404, detail="Participant not found")
    updates = {
        key: value for key, value in body.model_dump().items()
        if value is not None and key != "join_date"
    }
    if body.join_date:
        join_day = _parse_join_date(body.join_date)
        joined_local = datetime.combine(join_day, ist_now().timetz())
        updates.update({
            "join_date": join_day.isoformat(),
            "joined_at": joined_local.astimezone(timezone.utc).isoformat(),
            "expires_at": add_one_calendar_month(joined_local).astimezone(timezone.utc).isoformat(),
        })
    if body.status == STATUS_DISQUALIFIED:
        updates["consecutive_participation_days"] = 0
        updates.setdefault("disqualification_reason", "Streak Broken by administrator")
        updates["disqualified_at"] = utc_now().isoformat()
    updates["updated_at"] = utc_now().isoformat()
    try:
        await db.dedication_participations.update_one(
            {"_id": participant["_id"]}, {"$set": updates}
        )
    except DuplicateKeyError as exc:
        raise HTTPException(status_code=409, detail="Student already has another active challenge") from exc
    return public_document(
        await db.dedication_participations.find_one({"_id": participant["_id"]})
    )


@router.delete("/api/admin/consistency-league/participants/{participant_id}")
async def admin_remove_challenge_participant(
    participant_id: str,
    _=Depends(require_role("admin", "superadmin")),
):
    from server import db

    if not ObjectId.is_valid(participant_id):
        raise HTTPException(status_code=400, detail="Invalid participant ID")
    participant = await db.dedication_participations.find_one(
        {"_id": ObjectId(participant_id)}
    )
    if not participant:
        raise HTTPException(status_code=404, detail="Participant not found")
    await db.dedication_daily_records.delete_many({"participation_id": participant_id})
    await db.dedication_participations.delete_one({"_id": participant["_id"]})
    return {"ok": True}


@router.post("/api/admin/dedication/evaluate", include_in_schema=False)
@router.post("/api/admin/consistency-league/evaluate")
async def admin_evaluate_dedication(_=Depends(require_role("admin", "superadmin"))):
    from server import db

    processed = await evaluate_all_active_participations(db)
    return {"ok": True, "processed": processed}
