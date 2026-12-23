"""Backend-owned lifecycle for the monthly Consistency League challenge.

All calendar decisions use the server clock in Asia/Kolkata.  Clients never
send attendance dates, eligibility flags, streaks, or percentages.
"""
from __future__ import annotations

import calendar
import math
from datetime import date, datetime, time, timedelta, timezone
from typing import Optional
from zoneinfo import ZoneInfo

from bson import ObjectId
from pymongo.errors import DuplicateKeyError


IST = ZoneInfo("Asia/Kolkata")
DEDICATION_TYPES = ("dedication", "mock")  # ``mock`` is a legacy DB alias.

STATUS_ACTIVE = "active"
STATUS_DISQUALIFIED = "disqualified"
STATUS_COMPLETED = "completed"

REASON_PARTICIPATION_BROKEN = "participation_broken"
REASON_MINIMUM_NOT_MET = "minimum_participation_not_met"


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def ist_now(value: Optional[datetime] = None) -> datetime:
    value = value or utc_now()
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)
    return value.astimezone(IST)


def month_key_for(value: date) -> str:
    return f"{value.year:04d}-{value.month:02d}"


def parse_month_key(value: str) -> tuple[int, int]:
    try:
        parsed = datetime.strptime(value, "%Y-%m")
    except (TypeError, ValueError) as exc:
        raise ValueError("month_key must use YYYY-MM format") from exc
    return parsed.year, parsed.month


def add_one_calendar_month(value: datetime) -> datetime:
    """Add one calendar month while clamping month-end dates safely."""
    year = value.year + (1 if value.month == 12 else 0)
    month = 1 if value.month == 12 else value.month + 1
    day = min(value.day, calendar.monthrange(year, month)[1])
    return value.replace(year=year, month=month, day=day)


def registration_window(poll: Optional[dict], now: Optional[datetime] = None) -> tuple[datetime, datetime]:
    """Return the admin-controlled registration window in Asia/Kolkata.

    Older records may not contain clock fields, so they keep the historical
    full-day defaults. A missing poll falls back to the current month's old
    1st-to-10th behavior for backwards compatibility.
    """
    local_now = ist_now(now)
    poll = poll or {}
    try:
        start_day = date.fromisoformat(
            str(poll.get("registration_start_date") or date(local_now.year, local_now.month, 1).isoformat())
        )
        end_day = date.fromisoformat(
            str(poll.get("registration_end_date") or date(local_now.year, local_now.month, 10).isoformat())
        )
        start_clock = time.fromisoformat(str(poll.get("registration_start_time") or "00:00"))
        end_clock = time.fromisoformat(str(poll.get("registration_end_time") or "23:59"))
    except (TypeError, ValueError) as exc:
        raise ValueError("Invalid registration date or time on challenge") from exc
    return (
        datetime.combine(start_day, start_clock, tzinfo=IST),
        datetime.combine(end_day, end_clock, tzinfo=IST),
    )


def is_registration_open(now: Optional[datetime] = None, poll: Optional[dict] = None) -> bool:
    local_now = ist_now(now)
    start_at, end_at = registration_window(poll, now)
    return start_at <= local_now <= end_at


def is_dedication_test(test: dict) -> bool:
    return test.get("test_type", "mock") in DEDICATION_TYPES


def _id_variants(value) -> list:
    raw = str(value)
    variants = [raw]
    if ObjectId.is_valid(raw):
        variants.append(ObjectId(raw))
    return variants


def _serialize(document: Optional[dict]) -> Optional[dict]:
    if document is None:
        return None
    result = dict(document)
    if "_id" in result:
        result["_id"] = str(result["_id"])
    for key in ("user_id", "poll_id"):
        if isinstance(result.get(key), ObjectId):
            result[key] = str(result[key])
    return result


async def ensure_month_poll(db, for_date: Optional[date] = None) -> dict:
    """Return the month's poll, creating the default admin-manageable poll."""
    current = for_date or ist_now().date()
    month_key = month_key_for(current)
    year, month = current.year, current.month
    start = date(year, month, 1)
    end = date(year, month, 10)
    now_value = utc_now().isoformat()
    document = {
        "month_key": month_key,
        "title": "Monthly Consistency League",
        "description": "Attempt at least 50% of every available day's questions for one month.",
        "class_levels": ["8", "9", "10"],
        "registration_start_date": start.isoformat(),
        "registration_start_time": "00:00",
        "registration_end_date": end.isoformat(),
        "registration_end_time": "23:59",
        "is_active": True,
        "created_at": now_value,
        "updated_at": now_value,
    }
    try:
        await db.dedication_polls.update_one(
            {"month_key": month_key}, {"$setOnInsert": document}, upsert=True
        )
    except DuplicateKeyError:
        # Another API worker created the same monthly poll first.
        pass
    # Rename only the former generated defaults. Admin-authored titles remain
    # untouched so existing custom monthly challenge names are preserved.
    await db.dedication_polls.update_one(
        {
            "month_key": month_key,
            "title": {"$in": ["Monthly Dedication Challenge", "Monthly Dedication Test"]},
        },
        {
            "$set": {
                "title": "Monthly Consistency League",
                "updated_at": now_value,
            }
        },
    )
    return await db.dedication_polls.find_one({"month_key": month_key})


async def find_active_participation(db, user_id, now: Optional[datetime] = None) -> Optional[dict]:
    now_value = (now or utc_now()).astimezone(timezone.utc).isoformat()
    return await db.dedication_participations.find_one(
        {
            "user_id": str(user_id),
            "status": STATUS_ACTIVE,
            "expires_at": {"$gt": now_value},
        },
        sort=[("joined_at", -1)],
    )


async def _tests_for_day(db, class_level: str, day: date) -> list[dict]:
    cursor = db.tests.find(
        {
            "test_type": {"$in": list(DEDICATION_TYPES)},
            "dedication_date": day.isoformat(),
            "class_level": str(class_level),
            "is_published": True,
        },
        {"question_ids": 1},
    )
    return [test async for test in cursor]


def _answered_question_count(attempts: list[dict]) -> int:
    answered = set()
    for attempt in attempts:
        test_id = str(attempt.get("test_id") or "")
        for answer in attempt.get("answers") or []:
            selected = answer.get("selected_index")
            typed = str(answer.get("typed_answer") or "").strip()
            if answer.get("answered") is True or selected is not None or typed:
                question_id = str(answer.get("question_id") or "")
                if question_id:
                    answered.add((test_id, question_id))
    return len(answered)


async def snapshot_day(db, participation: dict, user: dict, day: date) -> dict:
    """Create/update an immutable-high-water daily availability snapshot."""
    participation_id = str(participation["_id"])
    user_id = str(user["_id"])
    key = {
        "participation_id": participation_id,
        "date": day.isoformat(),
    }
    existing = await db.dedication_daily_records.find_one(key) or {}
    tests = await _tests_for_day(db, str(user.get("class_level") or ""), day)
    live_test_ids = [str(test["_id"]) for test in tests]
    previous_test_ids = [str(value) for value in existing.get("test_ids") or []]
    test_ids = list(dict.fromkeys(previous_test_ids + live_test_ids))

    live_total = sum(len(test.get("question_ids") or []) for test in tests)
    # Once a day has been exposed to a participant, later admin edits cannot
    # lower the denominator and manipulate eligibility.
    total_available = max(int(existing.get("total_available_questions") or 0), live_total)

    attempts: list[dict] = []
    if test_ids:
        variants = []
        for test_id in test_ids:
            variants.extend(_id_variants(test_id))
        cursor = db.test_attempts.find(
            {
                "user_id": {"$in": _id_variants(user_id)},
                "test_id": {"$in": variants},
            }
        )
        attempts = [attempt async for attempt in cursor]

    attempted = min(total_available, _answered_question_count(attempts))
    completed_test_ids = [
        str(attempt.get("test_id"))
        for attempt in attempts
        if attempt.get("submitted") is True
    ]
    pending_test_ids = [
        test_id for test_id in test_ids if test_id not in completed_test_ids
    ]
    required = math.ceil(total_available * 0.5) if total_available else 0
    attended = bool(attempts)
    completed = total_available == 0 or attempted >= required
    if total_available == 0:
        day_status = "no_test"
    elif completed:
        day_status = "completed"
    elif attended:
        day_status = "below_minimum"
    else:
        day_status = "missed"

    now_value = utc_now().isoformat()
    record = {
        **key,
        "user_id": user_id,
        "poll_id": str(participation.get("poll_id") or ""),
        "class_level": str(user.get("class_level") or ""),
        "test_ids": test_ids,
        "completed_test_ids": completed_test_ids,
        "pending_test_ids": pending_test_ids,
        "test_available": total_available > 0,
        "total_available_questions": total_available,
        "minimum_required_questions": required,
        "attempted_questions": attempted,
        "attended": attended,
        "completed": completed,
        "status": day_status,
        "updated_at": now_value,
    }
    if not existing:
        record["created_at"] = now_value
    await db.dedication_daily_records.update_one(key, {"$set": record}, upsert=True)
    return {**existing, **record}


async def _records_for_participation(db, participation_id: str) -> list[dict]:
    cursor = db.dedication_daily_records.find(
        {"participation_id": participation_id}
    ).sort("date", 1)
    return [record async for record in cursor]


async def evaluate_participation(
    db,
    participation: dict,
    user: dict,
    now: Optional[datetime] = None,
) -> dict:
    """Evaluate all elapsed required days and persist authoritative status."""
    if participation.get("status") != STATUS_ACTIVE:
        return participation

    server_now = now or utc_now()
    local_now = ist_now(server_now)
    today = local_now.date()
    joined_date = date.fromisoformat(participation["join_date"])
    expiry = datetime.fromisoformat(participation["expires_at"])
    if expiry.tzinfo is None:
        expiry = expiry.replace(tzinfo=timezone.utc)
    expiry_local = expiry.astimezone(IST)

    # A cycle is [joined_at, expires_at). Only fully elapsed dates can cause
    # disqualification. Today's in-progress test is shown as pending instead.
    last_elapsed = min(today - timedelta(days=1), expiry_local.date() - timedelta(days=1))
    cursor_day = joined_date
    failure: Optional[tuple[str, str, str]] = None
    while cursor_day <= last_elapsed:
        record = await snapshot_day(db, participation, user, cursor_day)
        if record["total_available_questions"] > 0 and not record["completed"]:
            if record["attempted_questions"] == 0:
                failure = (
                    REASON_PARTICIPATION_BROKEN,
                    "Participation Broken",
                    cursor_day.isoformat(),
                )
            else:
                failure = (
                    REASON_MINIMUM_NOT_MET,
                    "Minimum Participation Not Met",
                    cursor_day.isoformat(),
                )
            break
        cursor_day += timedelta(days=1)

    if failure:
        reason_code, reason, failed_date = failure
        update = {
            "$set": {
                "status": STATUS_DISQUALIFIED,
                "disqualified_at": server_now.astimezone(timezone.utc).isoformat(),
                "disqualification_reason": reason,
                "disqualification_code": reason_code,
                "failed_date": failed_date,
                "updated_at": server_now.astimezone(timezone.utc).isoformat(),
            }
        }
        if reason_code == REASON_PARTICIPATION_BROKEN:
            update["$addToSet"] = {"missed_dates": failed_date}
        await db.dedication_participations.update_one(
            {"_id": participation["_id"], "status": STATUS_ACTIVE}, update
        )
    elif server_now >= expiry:
        await db.dedication_participations.update_one(
            {"_id": participation["_id"], "status": STATUS_ACTIVE},
            {
                "$set": {
                    "status": STATUS_COMPLETED,
                    "completed_at": server_now.astimezone(timezone.utc).isoformat(),
                    "updated_at": server_now.astimezone(timezone.utc).isoformat(),
                }
            },
        )

    participation = await db.dedication_participations.find_one({"_id": participation["_id"]})
    participation_id = str(participation["_id"])

    # Snapshot today for live banner progress. A no-test day is explicitly
    # recorded and never breaks the streak.
    if participation.get("status") == STATUS_ACTIVE and joined_date <= today < expiry_local.date():
        await snapshot_day(db, participation, user, today)

    records = await _records_for_participation(db, participation_id)
    total_available = sum(int(record.get("total_available_questions") or 0) for record in records)
    total_attempted = sum(int(record.get("attempted_questions") or 0) for record in records)
    dedication_percentage = round((total_attempted / total_available) * 100, 2) if total_available else 0.0
    completed_days = sum(
        1 for record in records
        if record.get("test_available") and record.get("completed")
    )
    missed_dates = [
        record["date"] for record in records
        if record.get("test_available") and record.get("attempted_questions", 0) == 0
        and record["date"] < today.isoformat()
    ]
    summary = {
        "dedication_percentage": dedication_percentage,
        "total_attempted_questions": total_attempted,
        "total_available_questions": total_available,
        # A disqualified cycle has no current streak. Keep the number of
        # successful days separately for history and admin reporting.
        "consecutive_participation_days": (
            0 if participation.get("status") == STATUS_DISQUALIFIED else completed_days
        ),
        "completed_participation_days": completed_days,
        "missed_dates": missed_dates,
        "updated_at": server_now.astimezone(timezone.utc).isoformat(),
    }
    await db.dedication_participations.update_one(
        {"_id": participation["_id"]}, {"$set": summary}
    )
    return await db.dedication_participations.find_one({"_id": participation["_id"]})


async def evaluate_user_participations(db, user: dict, now: Optional[datetime] = None) -> Optional[dict]:
    active = await db.dedication_participations.find_one(
        {"user_id": str(user["_id"]), "status": STATUS_ACTIVE},
        sort=[("joined_at", -1)],
    )
    if not active:
        return None
    return await evaluate_participation(db, active, user, now=now)


async def evaluate_all_active_participations(db, now: Optional[datetime] = None) -> int:
    processed = 0
    cursor = db.dedication_participations.find({"status": STATUS_ACTIVE})
    async for participation in cursor:
        raw_user_id = participation.get("user_id")
        user_query = {"_id": ObjectId(raw_user_id)} if ObjectId.is_valid(str(raw_user_id)) else {"_id": raw_user_id}
        user = await db.users.find_one(user_query)
        if not user:
            continue
        await evaluate_participation(db, participation, user, now=now)
        processed += 1
    return processed


async def require_active_participation_for_test(db, user: dict, test: dict) -> Optional[dict]:
    """Validate a dated Consistency League test against server-side participation."""
    if not is_dedication_test(test) or not test.get("dedication_date"):
        return None  # Backward compatibility for legacy anytime mock tests.
    today = ist_now().date().isoformat()
    if test["dedication_date"] != today:
        raise PermissionError("This Consistency League test is available only on its scheduled day")
    participation = await evaluate_user_participations(db, user)
    if not participation or participation.get("status") != STATUS_ACTIVE:
        raise PermissionError("Join the active Consistency League before attempting today's test")
    return participation


async def current_day_record(db, participation: Optional[dict]) -> Optional[dict]:
    if not participation:
        return None
    return await db.dedication_daily_records.find_one(
        {
            "participation_id": str(participation["_id"]),
            "date": ist_now().date().isoformat(),
        }
    )


def public_document(document: Optional[dict]) -> Optional[dict]:
    return _serialize(document)
