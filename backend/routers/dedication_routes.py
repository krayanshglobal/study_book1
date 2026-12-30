"""Consistency League contest and administration endpoints."""
from __future__ import annotations

from datetime import date, datetime, timedelta, timezone
from uuid import uuid4

from bson import ObjectId
from fastapi import APIRouter, Depends, HTTPException, Query
from pymongo.errors import DuplicateKeyError

from auth import get_current_user, require_role
from dedication_service import (
    STATUS_ACTIVE,
    STATUS_COMPLETED,
    STATUS_DISQUALIFIED,
    contest_phase,
    contest_start,
    evaluate_all_active_participations,
    is_registration_open,
    ist_now,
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

router = APIRouter(tags=["consistency-league"])


def _student_only(user: dict) -> None:
    if user.get("role") != "student":
        raise HTTPException(status_code=403, detail="This feature is available to students only")


def _validate_window(values: dict, existing: dict | None = None) -> None:
    merged = {**(existing or {}), **values}
    try:
        registration_start, registration_end = registration_window(merged)
        starts_at = contest_start(merged)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    if registration_end <= registration_start:
        raise HTTPException(status_code=422, detail="Registration must end after it starts")
    if registration_end >= starts_at:
        raise HTTPException(status_code=422, detail="Registration must close before the contest starts")


def _registration_message(poll: dict) -> str:
    start_at, end_at = registration_window(poll)
    return (
        f"Registration: {start_at.strftime('%d %b %Y, %I:%M %p')} to "
        f"{end_at.strftime('%d %b %Y, %I:%M %p')} IST."
    )


def _contest_label(poll: dict | None) -> str:
    if not poll:
        return "Consistency League"
    return str(poll.get("title") or "Consistency League")


def _maintaining_percentage(total: int, active: int) -> float:
    if total <= 0:
        return 0.0
    return round((active / total) * 100, 1)


async def _round_stats(db, poll: dict | None) -> list[dict]:
    """Return retention percentages for each published test day in a contest."""
    if not poll:
        return []
    poll_id = str(poll.get("_id") or "")
    participants = [item async for item in db.dedication_participations.find({"poll_id": poll_id})]
    total = len(participants)
    if total == 0:
        return []
    start_date = contest_start(poll).date().isoformat()
    schedule_filter = {"$gte": start_date}
    if poll.get("contest_end_date"):
        schedule_filter["$lte"] = str(poll["contest_end_date"])
    tests = db.tests.find({
        "is_published": True,
        "scheduled_date": schedule_filter,
    }).sort("scheduled_date", 1)
    out = []
    async for test in tests:
        day = str(test.get("scheduled_date") or test.get("dedication_date") or "")
        if not day:
            continue
        failed_before = sum(1 for item in participants if item.get("failed_date") and str(item["failed_date"]) < day)
        failed_after = sum(1 for item in participants if item.get("failed_date") and str(item["failed_date"]) <= day)
        before = _maintaining_percentage(total, total - failed_before)
        after = _maintaining_percentage(total, total - failed_after)
        out.append({
            "test_id": str(test.get("_id")),
            "date": day,
            "title": str(test.get("title") or "Daily Test"),
            "before_percentage": before,
            "after_percentage": after,
        })
    return out


async def _all_polls(db) -> list[dict]:
    return [item async for item in db.dedication_polls.find({})]


async def _current_and_next(db, now=None) -> tuple[dict | None, dict | None]:
    polls = await _all_polls(db)
    running = [item for item in polls if contest_phase(item, now) == "running"]
    upcoming = [item for item in polls if contest_phase(item, now) == "upcoming"]
    running.sort(key=lambda item: contest_start(item, now))
    upcoming.sort(key=lambda item: contest_start(item, now))
    return (running[0] if running else None, upcoming[0] if upcoming else None)


def _upcoming_payload(
    poll: dict | None, participation: dict | None = None
) -> dict | None:
    if not poll:
        return None
    starts_at = contest_start(poll)
    joined = participation is not None
    return {
        "_id": str(poll["_id"]),
        "title": _contest_label(poll),
        "label": "COMING SOON",
        "message": (
            f"You joined the next contest. It starts "
            f"{starts_at.strftime('%d %b %Y, %I:%M %p')} IST."
            if joined
            else f"Next contest starts {starts_at.strftime('%d %b %Y, %I:%M %p')} IST."
        ),
        "starts_at": starts_at.isoformat(),
        "joined": joined,
        "registration_open": not joined and is_registration_open(poll=poll),
        "registration_message": _registration_message(poll),
    }


def _banner(
    poll: dict | None,
    participation: dict | None,
    upcoming: dict | None,
    contest_stats: dict | None = None,
    upcoming_participation: dict | None = None,
) -> dict | None:
    upcoming_payload = _upcoming_payload(upcoming, upcoming_participation)
    maintaining_percentage = float((contest_stats or {}).get("maintaining_percentage") or 0)
    if poll and participation:
        status = participation.get("status")
        if status == STATUS_ACTIVE:
            streak = int(participation.get("consecutive_participation_days") or 0)
            return {
                "state": "active",
                "status_label": "In Current Contest",
                "status_color": "green",
                "title": _contest_label(poll),
                "message": f"Your {streak}-day streak is active. Keep doing your normal daily activity.",
                "streak_days": streak,
                "maintaining_percentage": maintaining_percentage,
                "button_label": "View Contest",
                "button_enabled": True,
                "upcoming": upcoming_payload,
            }
        if status == STATUS_DISQUALIFIED:
            return {
                "state": "eliminated",
                "status_label": "Not in Current Contest",
                "status_color": "red",
                "title": _contest_label(poll),
                "message": "Your streak was broken. Keep using normal tests and wait for the next contest.",
                "streak_days": 0,
                "maintaining_percentage": maintaining_percentage,
                "button_label": "View Contest",
                "button_enabled": True,
                "upcoming": upcoming_payload,
            }
        if status == STATUS_COMPLETED:
            return {
                "state": "completed",
                "status_label": "Contest Completed",
                "status_color": "green",
                "title": _contest_label(poll),
                "message": "This contest has finished. Check here for the next contest.",
                "streak_days": int(participation.get("consecutive_participation_days") or 0),
                "maintaining_percentage": maintaining_percentage,
                "button_label": "View Contest",
                "button_enabled": True,
                "upcoming": upcoming_payload,
            }
    if poll:
        return {
            "state": "not_joined",
            "status_label": "Not in Current Contest",
            "status_color": "red",
            "title": _contest_label(poll),
            "message": "This contest has started. You must wait for the next contest to join.",
            "streak_days": 0,
            "maintaining_percentage": maintaining_percentage,
            "button_label": "View Contest",
            "button_enabled": True,
            "upcoming": upcoming_payload,
        }
    if upcoming:
        if upcoming_participation:
            return {
                "state": "joined_upcoming",
                "status_label": "Joined Next Contest",
                "status_color": "red",
                "title": _contest_label(upcoming),
                "message": upcoming_payload["message"],
                "streak_days": 0,
                "button_label": "Coming Soon",
                "button_enabled": False,
                "upcoming": upcoming_payload,
            }
        can_join = is_registration_open(poll=upcoming)
        return {
            "state": "registration_open" if can_join else "coming_soon",
            "status_label": "Not in Current Contest",
            "status_color": "red",
            "title": _contest_label(upcoming),
            "message": (_registration_message(upcoming) if can_join else _upcoming_payload(upcoming)["message"]),
            "streak_days": 0,
            "button_label": "Join Next Contest" if can_join else "Coming Soon",
            "button_enabled": can_join,
            "upcoming": upcoming_payload,
        }
    # Do not manufacture a contest status. The client renders a banner only
    # after an administrator has created a current or upcoming contest.
    return None


@router.get("/api/dedication/status", include_in_schema=False)
@router.get("/api/consistency-league/status")
async def consistency_status(user=Depends(get_current_user)):
    from server import db
    _student_only(user)
    await evaluate_all_active_participations(db)
    current, upcoming = await _current_and_next(db)
    participation = None
    upcoming_participation = None
    display_participation = None
    display_poll = current
    contest_stats = None
    if current:
        poll_id = str(current["_id"])
        total = await db.dedication_participations.count_documents({"poll_id": poll_id})
        active = await db.dedication_participations.count_documents({
            "poll_id": poll_id, "status": STATUS_ACTIVE
        })
        contest_stats = {
            "total": total,
            "active": active,
            "maintaining_percentage": _maintaining_percentage(total, active),
            "round_stats": await _round_stats(db, current),
        }
        participation = await db.dedication_participations.find_one({
            "user_id": str(user["_id"]), "poll_id": str(current["_id"])
        })
        display_participation = participation
    if upcoming:
        upcoming_participation = await db.dedication_participations.find_one({
            "user_id": str(user["_id"]), "poll_id": str(upcoming["_id"])
        })
    if not current and upcoming_participation:
        participation = upcoming_participation
    return {
        "server_date": ist_now().date().isoformat(),
        "poll": public_document(display_poll),
        "current_contest": public_document(current),
        "next_contest": public_document(upcoming),
        "registration_open": bool(upcoming and is_registration_open(poll=upcoming)),
        "registration_message": _registration_message(upcoming) if upcoming else "No next contest scheduled.",
        "participation": public_document(participation),
        "next_participation": public_document(upcoming_participation),
        "contest_stats": contest_stats,
        "banner": _banner(
            display_poll,
            display_participation,
            upcoming,
            contest_stats,
            upcoming_participation,
        ),
    }


@router.post("/api/dedication/join", status_code=201, include_in_schema=False)
@router.post("/api/consistency-league/join", status_code=201)
async def join_next_contest(user=Depends(get_current_user)):
    from server import db
    _student_only(user)
    _, poll = await _current_and_next(db)
    if not poll:
        raise HTTPException(status_code=404, detail="No next contest is scheduled")
    if not is_registration_open(poll=poll):
        raise HTTPException(status_code=403, detail="Registration is not open for the next contest")
    if str(user.get("class_level") or "") not in (poll.get("class_levels") or []):
        raise HTTPException(status_code=403, detail="This contest is not available for your class")
    existing = await db.dedication_participations.find_one({
        "user_id": str(user["_id"]), "poll_id": str(poll["_id"])
    })
    if existing:
        raise HTTPException(status_code=409, detail="You have already joined this contest")
    now_value = utc_now().isoformat()
    document = {
        "user_id": str(user["_id"]), "poll_id": str(poll["_id"]),
        "contest_key": poll.get("contest_key") or poll.get("month_key"),
        "class_level": str(user.get("class_level") or ""), "status": STATUS_ACTIVE,
        "join_date": ist_now().date().isoformat(), "joined_at": now_value,
        "consecutive_participation_days": 0, "completed_participation_days": 0,
        "missed_dates": [], "created_at": now_value, "updated_at": now_value,
    }
    try:
        result = await db.dedication_participations.insert_one(document)
    except DuplicateKeyError as exc:
        raise HTTPException(status_code=409, detail="You have already joined this contest") from exc
    document["_id"] = result.inserted_id
    return {
        "participation": public_document(document),
        "banner": _banner(None, None, poll, None, document),
    }


@router.get("/api/dedication/history", include_in_schema=False)
@router.get("/api/consistency-league/history")
async def consistency_history(limit: int = Query(24, ge=1, le=60), user=Depends(get_current_user)):
    from server import db
    _student_only(user)
    cursor = db.dedication_participations.find({"user_id": str(user["_id"])}).sort("joined_at", -1).limit(limit)
    items = []
    async for item in cursor:
        serialized = public_document(item)
        poll_id = str(item.get("poll_id") or "")
        if ObjectId.is_valid(poll_id):
            poll = await db.dedication_polls.find_one({"_id": ObjectId(poll_id)})
            serialized["contest_title"] = _contest_label(poll)
        daily_records = [public_document(record) async for record in db.dedication_daily_records.find(
            {"participation_id": str(item["_id"])}
        ).sort("date", 1)]
        for record in daily_records:
            day = str(record.get("date") or "")
            start_utc = datetime.combine(date.fromisoformat(day), datetime.min.time(), tzinfo=timezone(timedelta(hours=5, minutes=30))).astimezone(timezone.utc).isoformat() if day else ""
            end_utc = datetime.combine(date.fromisoformat(day), datetime.max.time(), tzinfo=timezone(timedelta(hours=5, minutes=30))).astimezone(timezone.utc).isoformat() if day else ""
            attempt = await db.test_attempts.find_one({
                "user_id": {"$in": [str(user["_id"]), user["_id"]]},
                "submitted_at": {"$gte": start_utc, "$lte": end_utc},
            }, sort=[("submitted_at", -1)]) if day else None
            if attempt:
                record["test_id"] = str(attempt.get("test_id") or "")
                record["score"] = attempt.get("score")
                record["total_questions"] = int((attempt.get("correct_count") or 0) + (attempt.get("incorrect_count") or 0) + (attempt.get("unanswered") or 0))
                record["correct_count"] = attempt.get("correct_count")
                record["percent"] = attempt.get("percent")
        serialized["daily_history"] = daily_records
        items.append(public_document(serialized))
    return {"items": items}


@router.get("/api/admin/dedication/polls", include_in_schema=False)
@router.get("/api/admin/consistency-league/challenges")
async def admin_list_contests(_=Depends(require_role("admin", "superadmin"))):
    from server import db
    await evaluate_all_active_participations(db)
    items = []
    for item in sorted(await _all_polls(db), key=lambda value: contest_start(value), reverse=True):
        serialized = public_document(item)
        poll_id = str(item["_id"])
        serialized["phase"] = contest_phase(item)
        serialized["starts_at"] = contest_start(item).isoformat()
        total = await db.dedication_participations.count_documents({"poll_id": poll_id})
        active = await db.dedication_participations.count_documents({"poll_id": poll_id, "status": STATUS_ACTIVE})
        serialized["participant_counts"] = {
            "total": total,
            "active": active,
            "maintaining_percentage": _maintaining_percentage(total, active),
            "winner": await db.dedication_participations.count_documents({"poll_id": poll_id, "status": STATUS_COMPLETED}),
            "streak_broken": await db.dedication_participations.count_documents({"poll_id": poll_id, "status": STATUS_DISQUALIFIED}),
        }
        items.append(serialized)
    return {"items": items}


@router.post("/api/admin/dedication/polls", status_code=201, include_in_schema=False)
@router.post("/api/admin/consistency-league/challenges", status_code=201)
async def admin_create_contest(body: DedicationPollCreate, admin=Depends(require_role("admin", "superadmin"))):
    from server import db
    document = body.model_dump()
    if not body.contest_start_date:
        raise HTTPException(status_code=422, detail="Contest start date is required")
    _validate_window(document)
    if contest_start(document) <= ist_now():
        raise HTTPException(status_code=422, detail="Contest start must be in the future")
    now_value = utc_now().isoformat()
    contest_key = f"{body.contest_start_date}-{body.contest_start_time.replace(':', '')}-{uuid4().hex[:8]}"
    document.update({
        "contest_key": contest_key, "month_key": contest_key,
        "lifecycle_state": "upcoming", "created_by": str(admin["_id"]),
        "created_at": now_value, "updated_at": now_value,
    })
    try:
        result = await db.dedication_polls.insert_one(document)
    except DuplicateKeyError as exc:
        raise HTTPException(status_code=409, detail="A contest already exists with these details") from exc
    document["_id"] = result.inserted_id
    return public_document(document)


@router.put("/api/admin/dedication/polls/{poll_id}", include_in_schema=False)
@router.put("/api/admin/consistency-league/challenges/{poll_id}")
async def admin_update_contest(poll_id: str, body: DedicationPollUpdate, _=Depends(require_role("admin", "superadmin"))):
    from server import db
    if not ObjectId.is_valid(poll_id):
        raise HTTPException(status_code=400, detail="Invalid contest ID")
    existing = await db.dedication_polls.find_one({"_id": ObjectId(poll_id)})
    if not existing:
        raise HTTPException(status_code=404, detail="Contest not found")
    updates = {key: value for key, value in body.model_dump().items() if value is not None}
    if contest_phase(existing) == "upcoming":
        _validate_window(updates, existing)
    elif any(key in updates for key in ("contest_start_date", "contest_start_time", "registration_start_date", "registration_end_date")):
        raise HTTPException(status_code=409, detail="Dates cannot be changed after the contest starts")
    updates["updated_at"] = utc_now().isoformat()
    await db.dedication_polls.update_one({"_id": existing["_id"]}, {"$set": updates})
    return public_document(await db.dedication_polls.find_one({"_id": existing["_id"]}))


@router.post("/api/admin/consistency-league/challenges/{poll_id}/close")
async def admin_close_contest(
    poll_id: str,
    admin=Depends(require_role("admin", "superadmin")),
):
    """Close a running contest only when an administrator requests it."""
    from server import db
    if not ObjectId.is_valid(poll_id):
        raise HTTPException(status_code=400, detail="Invalid contest ID")
    poll = await db.dedication_polls.find_one({"_id": ObjectId(poll_id)})
    if not poll:
        raise HTTPException(status_code=404, detail="Contest not found")
    if contest_phase(poll) != "running":
        raise HTTPException(status_code=409, detail="Only a running contest can be closed")
    await evaluate_all_active_participations(db)
    completed_at = utc_now().isoformat()
    await db.dedication_participations.update_many(
        {"poll_id": poll_id, "status": STATUS_ACTIVE},
        {"$set": {
            "status": STATUS_COMPLETED,
            "completed_at": completed_at,
            "updated_at": completed_at,
        }},
    )
    await db.dedication_polls.update_one(
        {"_id": poll["_id"]},
        {
            "$set": {
                "lifecycle_state": "completed",
                "completed_at": completed_at,
                "completion_reason": "closed_by_admin",
                "closed_by": str(admin["_id"]),
                "updated_at": completed_at,
            },
            "$unset": {"winner_user_id": ""},
        },
    )
    return public_document(await db.dedication_polls.find_one({"_id": poll["_id"]}))


@router.post("/api/admin/consistency-league/challenges/{poll_id}/reopen")
async def admin_reopen_contest(
    poll_id: str,
    _=Depends(require_role("admin", "superadmin")),
):
    """Restore a completed contest, including records auto-completed by old code."""
    from server import db
    if not ObjectId.is_valid(poll_id):
        raise HTTPException(status_code=400, detail="Invalid contest ID")
    poll = await db.dedication_polls.find_one({"_id": ObjectId(poll_id)})
    if not poll:
        raise HTTPException(status_code=404, detail="Contest not found")
    if contest_phase(poll) != "completed":
        raise HTTPException(status_code=409, detail="Only a completed contest can be reopened")
    reopened_at = utc_now().isoformat()
    await db.dedication_participations.update_many(
        {"poll_id": poll_id, "status": STATUS_COMPLETED},
        {
            "$set": {"status": STATUS_ACTIVE, "updated_at": reopened_at},
            "$unset": {"won_at": "", "completed_at": ""},
        },
    )
    await db.dedication_polls.update_one(
        {"_id": poll["_id"]},
        {
            "$set": {
                "lifecycle_state": "running",
                "is_active": True,
                "updated_at": reopened_at,
            },
            "$unset": {
                "completed_at": "",
                "completion_reason": "",
                "closed_by": "",
                "winner_user_id": "",
            },
        },
    )
    return public_document(await db.dedication_polls.find_one({"_id": poll["_id"]}))


@router.delete("/api/admin/consistency-league/challenges/{poll_id}")
async def admin_delete_contest(poll_id: str, _=Depends(require_role("admin", "superadmin"))):
    from server import db
    if not ObjectId.is_valid(poll_id):
        raise HTTPException(status_code=400, detail="Invalid contest ID")
    poll = await db.dedication_polls.find_one({"_id": ObjectId(poll_id)})
    if not poll:
        raise HTTPException(status_code=404, detail="Contest not found")
    if contest_phase(poll) == "running":
        raise HTTPException(status_code=409, detail="A running contest cannot be deleted")
    ids = [str(item["_id"]) async for item in db.dedication_participations.find({"poll_id": poll_id})]
    if ids:
        await db.dedication_daily_records.delete_many({"participation_id": {"$in": ids}})
    await db.dedication_participations.delete_many({"poll_id": poll_id})
    await db.dedication_polls.delete_one({"_id": poll["_id"]})
    return {"ok": True}


@router.get("/api/admin/consistency-league/challenges/{poll_id}/participants")
async def admin_list_participants(poll_id: str, status: str | None = Query(None), search: str | None = Query(None), limit: int = Query(200, ge=1, le=500), _=Depends(require_role("admin", "superadmin"))):
    from server import db
    if not ObjectId.is_valid(poll_id):
        raise HTTPException(status_code=400, detail="Invalid contest ID")
    await evaluate_all_active_participations(db)
    query = {"poll_id": poll_id}
    if status in {STATUS_ACTIVE, STATUS_DISQUALIFIED, STATUS_COMPLETED}:
        query["status"] = status
    items = []
    needle = (search or "").strip().lower()
    async for participant in db.dedication_participations.find(query).sort("joined_at", -1).limit(limit):
        raw_id = str(participant.get("user_id") or "")
        student = await db.users.find_one({"_id": ObjectId(raw_id)} if ObjectId.is_valid(raw_id) else {"_id": raw_id}, {"password_hash": 0, "refresh_tokens": 0})
        haystack = " ".join(str((student or {}).get(key) or "") for key in ("name", "email", "student_id", "phone")).lower()
        if needle and needle not in haystack:
            continue
        serialized = public_document(participant)
        serialized["status_label"] = {STATUS_ACTIVE: "In Contest", STATUS_DISQUALIFIED: "Streak Broken", STATUS_COMPLETED: "Completed"}.get(participant.get("status"), participant.get("status"))
        serialized["student"] = public_document(student) if student else None
        serialized["daily_history"] = [public_document(record) async for record in db.dedication_daily_records.find({"participation_id": str(participant["_id"])}).sort("date", -1)]
        items.append(serialized)
    return {"items": items, "total": len(items)}


@router.post("/api/admin/consistency-league/challenges/{poll_id}/participants", status_code=201)
async def admin_add_participant(poll_id: str, body: ConsistencyParticipantCreate, _=Depends(require_role("admin", "superadmin"))):
    from server import db
    if not ObjectId.is_valid(poll_id) or not ObjectId.is_valid(body.user_id):
        raise HTTPException(status_code=400, detail="Invalid ID")
    poll = await db.dedication_polls.find_one({"_id": ObjectId(poll_id)})
    if not poll:
        raise HTTPException(status_code=404, detail="Contest not found")
    if contest_phase(poll) != "upcoming":
        raise HTTPException(status_code=409, detail="Participants cannot be added after the contest starts")
    student = await db.users.find_one({"_id": ObjectId(body.user_id), "role": "student"})
    if not student:
        raise HTTPException(status_code=404, detail="Student not found")
    if str(student.get("class_level") or "") not in (poll.get("class_levels") or []):
        raise HTTPException(status_code=403, detail="This contest is not available for the student's class")
    now_value = utc_now().isoformat()
    document = {
        "user_id": body.user_id, "poll_id": poll_id, "contest_key": poll.get("contest_key"),
        "class_level": str(student.get("class_level") or ""), "status": STATUS_ACTIVE,
        "join_date": ist_now().date().isoformat(), "joined_at": now_value,
        "consecutive_participation_days": 0, "completed_participation_days": 0,
        "missed_dates": [], "created_at": now_value, "updated_at": now_value, "added_by_admin": True,
    }
    try:
        result = await db.dedication_participations.insert_one(document)
    except DuplicateKeyError as exc:
        raise HTTPException(status_code=409, detail="Student already joined this contest") from exc
    document["_id"] = result.inserted_id
    document["student"] = public_document(student)
    return public_document(document)


@router.put("/api/admin/consistency-league/participants/{participant_id}")
async def admin_update_participant(participant_id: str, body: ConsistencyParticipantUpdate, _=Depends(require_role("admin", "superadmin"))):
    from server import db
    if not ObjectId.is_valid(participant_id):
        raise HTTPException(status_code=400, detail="Invalid participant ID")
    participant = await db.dedication_participations.find_one({"_id": ObjectId(participant_id)})
    if not participant:
        raise HTTPException(status_code=404, detail="Participant not found")
    updates = {key: value for key, value in body.model_dump().items() if value is not None and key != "join_date"}
    if body.status == STATUS_DISQUALIFIED:
        updates.update({"consecutive_participation_days": 0, "disqualified_at": utc_now().isoformat()})
        updates.setdefault("disqualification_reason", "Streak broken by administrator")
    updates["updated_at"] = utc_now().isoformat()
    await db.dedication_participations.update_one({"_id": participant["_id"]}, {"$set": updates})
    return public_document(await db.dedication_participations.find_one({"_id": participant["_id"]}))


@router.delete("/api/admin/consistency-league/participants/{participant_id}")
async def admin_remove_participant(participant_id: str, _=Depends(require_role("admin", "superadmin"))):
    from server import db
    if not ObjectId.is_valid(participant_id):
        raise HTTPException(status_code=400, detail="Invalid participant ID")
    participant = await db.dedication_participations.find_one({"_id": ObjectId(participant_id)})
    if not participant:
        raise HTTPException(status_code=404, detail="Participant not found")
    poll = await db.dedication_polls.find_one({"_id": ObjectId(str(participant["poll_id"]))})
    if poll and contest_phase(poll) != "upcoming":
        raise HTTPException(status_code=409, detail="Participants cannot be removed after the contest starts")
    await db.dedication_daily_records.delete_many({"participation_id": participant_id})
    await db.dedication_participations.delete_one({"_id": participant["_id"]})
    return {"ok": True}


@router.post("/api/admin/dedication/evaluate", include_in_schema=False)
@router.post("/api/admin/consistency-league/evaluate")
async def admin_evaluate(_=Depends(require_role("admin", "superadmin"))):
    from server import db
    return {"ok": True, "processed": await evaluate_all_active_participations(db)}
