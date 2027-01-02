"""Server-owned lifecycle for the Consistency League.

The league never creates or gates a special test. It observes ordinary question
and test activity in Asia/Kolkata and eliminates a participant when that daily
activity streak breaks.
"""
from __future__ import annotations

from calendar import monthrange
from datetime import date, datetime, time, timedelta, timezone
from typing import Optional
from zoneinfo import ZoneInfo

from bson import ObjectId

IST = ZoneInfo("Asia/Kolkata")
DEDICATION_TYPES = ("dedication", "mock")  # legacy test values only
STATUS_ACTIVE = "active"
STATUS_DISQUALIFIED = "disqualified"
STATUS_COMPLETED = "completed"  # contest closed by an administrator
REASON_PARTICIPATION_BROKEN = "participation_broken"
REASON_SCORE_BELOW_50 = "score_below_50"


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
    parsed = datetime.strptime(value, "%Y-%m")
    return parsed.year, parsed.month


def add_one_calendar_month(value: datetime) -> datetime:
    """Legacy helper. Contests themselves no longer expire monthly."""
    year, month = (value.year + 1, 1) if value.month == 12 else (value.year, value.month + 1)
    return value.replace(year=year, month=month, day=min(value.day, monthrange(year, month)[1]))


def _parse_local(day_value: str, clock_value: str, field: str) -> datetime:
    try:
        return datetime.combine(
            date.fromisoformat(str(day_value)), time.fromisoformat(str(clock_value)), tzinfo=IST
        )
    except (TypeError, ValueError) as exc:
        raise ValueError(f"Invalid {field} date or time") from exc


def registration_window(poll: Optional[dict], now: Optional[datetime] = None) -> tuple[datetime, datetime]:
    poll = poll or {}
    today = ist_now(now).date().isoformat()
    start_day = poll.get("registration_start_date") or today
    end_day = poll.get("registration_end_date") or start_day
    return (
        _parse_local(start_day, poll.get("registration_start_time") or "00:00", "registration"),
        _parse_local(end_day, poll.get("registration_end_time") or "23:59", "registration"),
    )


def contest_start(poll: dict, now: Optional[datetime] = None) -> datetime:
    # Contests created by the previous league flow have no explicit contest
    # start. They are already-running contests, so use their registration start
    # for streak evaluation instead of turning the registration *end* into a
    # made-up future contest date.
    fallback = (
        poll.get("registration_start_date")
        or (f"{poll.get('month_key')}-01" if poll.get("month_key") and len(str(poll.get("month_key"))) == 7 else None)
        or ist_now(now).date().isoformat()
    )
    return _parse_local(
        poll.get("contest_start_date") or fallback,
        poll.get("contest_start_time") or "00:00",
        "contest start",
    )


def contest_phase(poll: Optional[dict], now: Optional[datetime] = None) -> str:
    if not poll or not poll.get("is_active", True):
        return "inactive"
    if poll.get("lifecycle_state") == "completed" or poll.get("completed_at"):
        return "completed"
    # An explicit start date is required for a record to be a future contest.
    # Legacy records without it are the existing ongoing contest, not a newly
    # scheduled contest and must never produce a COMING SOON banner.
    if not poll.get("contest_start_date"):
        return "running"
    return "upcoming" if ist_now(now) < contest_start(poll, now) else "running"


def is_registration_open(now: Optional[datetime] = None, poll: Optional[dict] = None) -> bool:
    if not poll or contest_phase(poll, now) != "upcoming":
        return False
    start_at, end_at = registration_window(poll, now)
    local_now = ist_now(now)
    return start_at <= local_now <= end_at and local_now < contest_start(poll, now)


def is_dedication_test(test: dict) -> bool:
    return test.get("test_type", "practice") in DEDICATION_TYPES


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
    for key in ("user_id", "poll_id", "winner_user_id"):
        if isinstance(result.get(key), ObjectId):
            result[key] = str(result[key])
    return result


async def ensure_month_poll(db, for_date: Optional[date] = None) -> Optional[dict]:
    """Compatibility lookup only; contests must be created by an admin."""
    current = for_date or ist_now().date()
    return await db.dedication_polls.find_one({"month_key": month_key_for(current)})


async def find_active_participation(db, user_id, now: Optional[datetime] = None) -> Optional[dict]:
    return await db.dedication_participations.find_one(
        {"user_id": str(user_id), "status": STATUS_ACTIVE}, sort=[("joined_at", -1)]
    )


def _day_bounds(day: date) -> tuple[str, str]:
    start = datetime.combine(day, time.min, tzinfo=IST).astimezone(timezone.utc)
    return start.isoformat(), (start + timedelta(days=1)).isoformat()


async def _ordinary_activity(db, user_id: str, day: date) -> dict:
    start_utc, end_utc = _day_bounds(day)
    question_count = await db.question_attempts.count_documents(
        {
            "user_id": {"$in": _id_variants(user_id)},
            "solved_at": {"$gte": start_utc, "$lt": end_utc},
        }
    )
    test_attempts = [attempt async for attempt in db.test_attempts.find({
        "user_id": {"$in": _id_variants(user_id)},
        "submitted_at": {"$gte": start_utc, "$lt": end_utc},
    })]
    failing_tests = [
        attempt for attempt in test_attempts
        if attempt.get("percent") is not None
        and float(attempt.get("percent")) < 50
    ]
    return {
        "question_count": int(question_count),
        "test_count": len(test_attempts),
        # Contest attendance is earned only by submitting a normal test.
        # Solving a standalone practice question must not mark the day attended.
        "activity_count": len(test_attempts),
        "failing_test_count": len(failing_tests),
        "best_test_percent": (
            max(float(attempt.get("percent") or 0) for attempt in test_attempts)
            if test_attempts else None
        ),
    }


async def snapshot_day(db, participation: dict, user: dict, day: date) -> dict:
    key = {"participation_id": str(participation["_id"]), "date": day.isoformat()}
    activity = await _ordinary_activity(db, str(user["_id"]), day)
    attended = activity["activity_count"] > 0
    passed = attended and activity["failing_test_count"] == 0
    now_value = utc_now().isoformat()
    record = {
        **key,
        "user_id": str(user["_id"]),
        "poll_id": str(participation.get("poll_id") or ""),
        "class_level": str(user.get("class_level") or ""),
        **activity,
        "attended": attended,
        "completed": passed,
        "status": (
            "below_50" if activity["failing_test_count"] > 0
            else "completed" if attended
            else "missed"
        ),
        "updated_at": now_value,
    }
    existing = await db.dedication_daily_records.find_one(key)
    if not existing:
        record["created_at"] = now_value
    await db.dedication_daily_records.update_one(key, {"$set": record}, upsert=True)
    return {**(existing or {}), **record}


async def _records(db, participation_id: str) -> list[dict]:
    cursor = db.dedication_daily_records.find(
        {"participation_id": participation_id}
    ).sort("date", 1)
    return [record async for record in cursor]


async def _participation_poll(db, participation: dict) -> Optional[dict]:
    poll_id = str(participation.get("poll_id") or "")
    if not ObjectId.is_valid(poll_id):
        return None
    return await db.dedication_polls.find_one({"_id": ObjectId(poll_id)})


async def evaluate_participation(db, participation: dict, user: dict, now: Optional[datetime] = None) -> dict:
    if participation.get("status") != STATUS_ACTIVE:
        return participation
    # An administrator may explicitly restore or complete a participant from
    # the admin panel. Do not immediately undo that decision based on the old
    # failed-day history during the next refresh.
    if participation.get("admin_status_override"):
        return participation
    server_now = now or utc_now()
    poll = await _participation_poll(db, participation)
    if poll and contest_phase(poll, server_now) != "running":
        return participation
    start_day = (
        contest_start(poll, server_now).date()
        if poll
        else date.fromisoformat(participation.get("contest_start_date") or participation["join_date"])
    )
    today = ist_now(server_now).date()
    cursor_day = start_day
    failed_day = None
    failure_code = None
    while cursor_day <= today:
        record = await snapshot_day(db, participation, user, cursor_day)
        if record.get("failing_test_count", 0) > 0:
            failed_day = cursor_day
            failure_code = REASON_SCORE_BELOW_50
            break
        if cursor_day < today and not record["completed"]:
            failed_day = cursor_day
            failure_code = REASON_PARTICIPATION_BROKEN
            break
        cursor_day += timedelta(days=1)
    if failed_day:
        below_50 = failure_code == REASON_SCORE_BELOW_50
        await db.dedication_participations.update_one(
            {"_id": participation["_id"], "status": STATUS_ACTIVE},
            {
                "$set": {
                    "status": STATUS_DISQUALIFIED,
                    "disqualified_at": server_now.astimezone(timezone.utc).isoformat(),
                    "disqualification_reason": (
                        "Test score was below 50%"
                        if below_50 else "Daily activity streak broken"
                    ),
                    "disqualification_code": failure_code,
                    "failed_date": failed_day.isoformat(),
                    "updated_at": server_now.astimezone(timezone.utc).isoformat(),
                },
                "$addToSet": {"missed_dates": failed_day.isoformat()},
            },
        )
    participation = await db.dedication_participations.find_one({"_id": participation["_id"]})
    records = await _records(db, str(participation["_id"]))
    completed_days = sum(1 for record in records if record.get("completed"))
    missed_dates = [record["date"] for record in records if not record.get("completed")]
    await db.dedication_participations.update_one(
        {"_id": participation["_id"]},
        {"$set": {
            "consecutive_participation_days": completed_days if participation.get("status") == STATUS_ACTIVE else 0,
            "completed_participation_days": completed_days,
            "missed_dates": missed_dates,
            "updated_at": server_now.astimezone(timezone.utc).isoformat(),
        }},
    )
    return await db.dedication_participations.find_one({"_id": participation["_id"]})


async def finalize_contest_if_ready(db, poll: Optional[dict], now: Optional[datetime] = None) -> Optional[dict]:
    """Never auto-close: streak recording continues until an admin closes it."""
    return poll


async def evaluate_user_participations(db, user: dict, now: Optional[datetime] = None) -> Optional[dict]:
    active = await db.dedication_participations.find_one(
        {"user_id": str(user["_id"]), "status": STATUS_ACTIVE}, sort=[("joined_at", -1)]
    )
    if not active:
        return None
    result = await evaluate_participation(db, active, user, now=now)
    return await db.dedication_participations.find_one({"_id": result["_id"]})


async def evaluate_all_active_participations(db, now: Optional[datetime] = None) -> int:
    processed = 0
    async for participation in db.dedication_participations.find({"status": STATUS_ACTIVE}):
        raw_id = str(participation.get("user_id") or "")
        user = await db.users.find_one(
            {"_id": ObjectId(raw_id)} if ObjectId.is_valid(raw_id) else {"_id": raw_id}
        )
        if not user:
            continue
        await evaluate_participation(db, participation, user, now=now)
        processed += 1
    return processed


async def require_active_participation_for_test(db, user: dict, test: dict) -> None:
    """Compatibility no-op: normal tests are never gated by league status."""
    return None


async def current_day_record(db, participation: Optional[dict]) -> Optional[dict]:
    if not participation:
        return None
    return await db.dedication_daily_records.find_one({
        "participation_id": str(participation["_id"]), "date": ist_now().date().isoformat()
    })


def public_document(document: Optional[dict]) -> Optional[dict]:
    return _serialize(document)
