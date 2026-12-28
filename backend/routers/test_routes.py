"""Test scheduling, attempts, submissions, results."""
from datetime import datetime, timezone, timedelta
from fastapi import APIRouter, HTTPException, Depends, Query
from bson import ObjectId
from typing import Optional
from models import TestCreate, TestUpdate, SubmitTestInput, now_iso
from auth import get_current_user, has_active_premium, require_premium, require_role
from dedication_service import (
    DEDICATION_TYPES,
    evaluate_user_participations,
    is_dedication_test,
    ist_now,
)
import logging

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api/tests", tags=["tests"])


def _ser(x):
    if not x:
        return x
    x = dict(x)
    x["_id"] = str(x["_id"])
    if x.get("test_type") in DEDICATION_TYPES:
        x["legacy_league_test"] = True
        x["test_type"] = "practice"
    return x


def _safe_oid(val: str, field: str = "ID") -> ObjectId:
    try:
        return ObjectId(val)
    except Exception:
        raise HTTPException(status_code=400, detail=f"Invalid {field} format")


def _test_id_variants(val) -> list:
    """Match attempts written with either the current string ID or legacy ObjectId."""
    raw = str(val)
    variants = [raw]
    if ObjectId.is_valid(raw):
        variants.append(ObjectId(raw))
    return variants


def _user_id_variants(val) -> list:
    """Match attempts written with either the current string ID or legacy ObjectId."""
    raw = str(val)
    variants = [raw]
    if ObjectId.is_valid(raw):
        variants.append(ObjectId(raw))
    return variants


def _parse_scheduled(test: dict) -> tuple:
    """Return (start_dt, end_dt) timezone-aware IST datetimes for a test."""
    if is_dedication_test(test):
        dedication_date = test.get("dedication_date")
        if dedication_date:
            start_dt = datetime.fromisoformat(f"{dedication_date}T00:00:00+05:30")
            end_dt = datetime.fromisoformat(f"{dedication_date}T23:59:59+05:30")
            return start_dt, end_dt
        # Backward compatibility for old anytime practice records that have no date.
        return (
            datetime.min.replace(tzinfo=timezone.utc),
            datetime.max.replace(tzinfo=timezone.utc),
        )

    date_str = test.get("start_date") or test.get("scheduled_date")
    start_dt = datetime.fromisoformat(f"{date_str}T{test.get('start_time', '20:00')}:00+05:30")
    if test.get("end_time"):
        end_date = test.get("end_date") or date_str
        end_dt = datetime.fromisoformat(f"{end_date}T{test['end_time']}:00+05:30")
    else:
        end_dt = start_dt + timedelta(minutes=int(test.get("duration_minutes") or 60))
    return start_dt, end_dt


def _normalise_and_validate_schedule(doc: dict, *, allow_past: bool = False) -> dict:
    if int(doc.get("duration_minutes") or 0) <= 0:
        raise HTTPException(status_code=422, detail="Duration must be greater than zero")

    if doc.get("test_type") in DEDICATION_TYPES:
        # Migrate old league-only tests into ordinary, full-day practice tests.
        dedication_date = doc.get("dedication_date")
        if dedication_date:
            try:
                parsed_date = datetime.strptime(dedication_date, "%Y-%m-%d").date()
            except ValueError as exc:
                raise HTTPException(status_code=422, detail="Invalid practice test date") from exc
            if not allow_past and parsed_date < ist_now().date():
                raise HTTPException(
                    status_code=422,
                    detail="Practice test date cannot be in the past",
                )
            doc["scheduled_date"] = dedication_date
            doc["start_date"] = dedication_date
            doc["start_time"] = doc.get("start_time") or "00:00"
            doc["end_date"] = dedication_date
            doc["end_time"] = doc.get("end_time") or "23:59"
        doc["test_type"] = "practice"

    start_date = doc.get("start_date") or doc.get("scheduled_date")
    if not start_date:
        raise HTTPException(status_code=422, detail="Start date is required")
    doc["start_date"] = start_date
    doc["scheduled_date"] = start_date  # legacy compatibility
    try:
        start_dt = datetime.fromisoformat(
            f"{start_date}T{doc.get('start_time') or '20:00'}:00+05:30"
        )
    except ValueError as exc:
        raise HTTPException(status_code=422, detail="Invalid start date or time") from exc
    if not allow_past and start_dt < datetime.now(timezone.utc):
        raise HTTPException(status_code=422, detail="Start date and time cannot be in the past")

    if doc.get("end_time"):
        doc["end_date"] = doc.get("end_date") or start_date
        try:
            end_dt = datetime.fromisoformat(
                f"{doc['end_date']}T{doc['end_time']}:00+05:30"
            )
        except ValueError as exc:
            raise HTTPException(status_code=422, detail="Invalid end date or time") from exc
    else:
        # An explicit end window is optional. By default the test closes after
        # its configured duration, including when that crosses midnight.
        end_dt = start_dt + timedelta(minutes=int(doc["duration_minutes"]))
        doc["end_date"] = end_dt.date().isoformat()
        doc["end_time"] = end_dt.strftime("%H:%M")
    if end_dt <= start_dt:
        raise HTTPException(status_code=422, detail="End date and time must be after start date and time")
    return doc


def _enforce_test_access(user: dict, test: dict) -> None:
    """Apply the same premium rule to every ordinary test type."""
    if user.get("role") in ("admin", "superadmin"):
        return
    if test.get("premium_only") and not has_active_premium(user):
        raise HTTPException(status_code=402, detail="An active premium subscription is required")


@router.get("")
async def list_tests(
    class_level: Optional[str] = None,
    test_type: Optional[str] = None,
    premium: Optional[str] = None,
    start_from: Optional[str] = None,
    start_to: Optional[str] = None,
    limit: int = Query(50, le=200),
    skip: int = Query(0, ge=0),
    user=Depends(get_current_user),
):
    from server import db
    q: dict = {}
    if user["role"] == "student":
        # Keep submitted tests in the student's history even if an admin later
        # unpublishes them. Otherwise the persisted result still exists but the
        # mobile app has no test card from which to open it.
        submitted_test_ids = []
        async for attempt in db.test_attempts.find(
            {
                "user_id": {"$in": _user_id_variants(user["_id"])},
                "submitted_at": {"$ne": None},
            },
            {"test_id": 1},
        ):
            raw_test_id = attempt.get("test_id")
            if ObjectId.is_valid(str(raw_test_id or "")):
                submitted_test_ids.append(ObjectId(str(raw_test_id)))

        q["$or"] = [{"is_published": True}]
        if submitted_test_ids:
            q["$or"].append({"_id": {"$in": submitted_test_ids}})
        if user.get("class_level"):
            q["class_level"] = user["class_level"]
        # mock/dedication are retired league-only records. The league now
        # observes ordinary activity and must not create a second test card.
        q["test_type"] = {"$nin": list(DEDICATION_TYPES)}
    else:
        if class_level:
            q["class_level"] = class_level
    free_student = user.get("role") == "student" and not has_active_premium(user)
    if free_student:
        q["premium_only"] = {"$ne": True}
    if test_type in ("practice", "mock", "dedication"):
        q["test_type"] = {"$in": ["practice", *DEDICATION_TYPES]}
    elif test_type == "final" and not free_student:
        q["test_type"] = "final"
    if premium == "premium":
        q["premium_only"] = True
    elif premium == "free":
        q["premium_only"] = {"$ne": True}
    if start_from or start_to:
        q["start_date"] = {}
        if start_from:
            q["start_date"]["$gte"] = start_from
        if start_to:
            q["start_date"]["$lte"] = start_to

    cursor = db.tests.find(q).sort("scheduled_date", -1).skip(skip).limit(limit)
    items = [_ser(t) async for t in cursor]
    total = await db.tests.count_documents(q)

    # Attach attempt info + lock status for student
    if user["role"] == "student":
        for t in items:
            attempt = await db.test_attempts.find_one({
                "user_id": {"$in": _user_id_variants(user["_id"])},
                "test_id": {"$in": _test_id_variants(t["_id"])},
                "submitted_at": {"$ne": None},
            })
            t["my_score"] = attempt.get("score") if attempt else None
            t["my_attempt_id"] = str(attempt["_id"]) if attempt else None
            t["locked"] = False
            if t.get("unlock_score_required") is not None and t.get("prerequisite_test_id"):
                prereq_attempt = await db.test_attempts.find_one({
                    "user_id": user["_id"], "test_id": t["prerequisite_test_id"], "submitted_at": {"$ne": None}
                })
                if not prereq_attempt or (prereq_attempt.get("percent", 0) < t["unlock_score_required"]):
                    t["locked"] = True
            if t.get("premium_only") and not has_active_premium(user):
                t["locked"] = True
                t["premium_locked"] = True
    return {"items": items, "total": total}


@router.get("/upcoming")
async def upcoming(user=Depends(get_current_user)):
    from server import db
    today = ist_now().date().isoformat()
    q: dict = {
        "is_published": True,
        "$and": [{
            "$or": [
                {"test_type": "mock"},
                {"test_type": "dedication", "dedication_date": {"$gte": today}},
                {"test_type": {"$exists": False}},
                {"scheduled_date": {"$gte": today}},
            ]
        }],
    }
    if user.get("class_level"):
        q["class_level"] = user["class_level"]

    if user.get("role") == "student":
        q["$and"].append({"test_type": {"$nin": list(DEDICATION_TYPES)}})
        submitted_test_ids = []
        async for attempt in db.test_attempts.find(
            {
                "user_id": {"$in": _user_id_variants(user["_id"])},
                "submitted_at": {"$ne": None},
            },
            {"test_id": 1},
        ):
            test_id = attempt.get("test_id")
            if isinstance(test_id, ObjectId):
                submitted_test_ids.append(test_id)
            elif ObjectId.is_valid(str(test_id or "")):
                submitted_test_ids.append(ObjectId(str(test_id)))
        if submitted_test_ids:
            q["$and"].append({
                "$or": [
                    {"test_type": {"$nin": list(DEDICATION_TYPES)}},
                    {"_id": {"$nin": submitted_test_ids}},
                ]
            })

    # Include every relevant newly published test in the notification feed.
    cursor = db.tests.find(q).sort("scheduled_date", 1).limit(100)
    return {"items": [_ser(t) async for t in cursor]}


@router.get("/notifications")
async def test_notifications(
    limit: int = Query(100, ge=1, le=200),
    skip: int = Query(0, ge=0),
    user=Depends(get_current_user),
):
    """Published-test notifications for every registered student in the test class.

    This feed is deliberately independent of premium access and the scheduled
    date so a publication remains a stable notification rather than disappearing
    as soon as the test window passes.
    """
    from server import db

    if user.get("role") != "student" or not user.get("class_level"):
        return {"items": [], "total": 0}

    query = {
        "is_published": True,
        "class_level": user["class_level"],
        "test_type": {"$nin": list(DEDICATION_TYPES)},
    }
    projection = {
        "title": 1,
        "class_level": 1,
        "scheduled_date": 1,
        "start_date": 1,
        "start_time": 1,
        "dedication_date": 1,
        "test_type": 1,
        "premium_only": 1,
        "published_at": 1,
        "created_at": 1,
    }
    cursor = (
        db.tests.find(query, projection)
        .sort([("published_at", -1), ("created_at", -1)])
        .skip(skip)
        .limit(limit)
    )
    items = []
    async for test in cursor:
        item = _ser(test)
        item["notification_id"] = f"test_{item['_id']}"
        item["notification_type"] = "testReminder"
        item["notification_at"] = item.get("published_at") or item.get("created_at")
        items.append(item)
    total = await db.tests.count_documents(query)
    return {"items": items, "total": total}


@router.get("/my-results")
async def my_results(
    limit: int = Query(20, le=100),
    skip: int = Query(0, ge=0),
    user=Depends(get_current_user),
):
    """All submitted test attempts for the current user, with test titles."""
    from server import db
    q = {
        "user_id": {"$in": _user_id_variants(user["_id"])},
        "submitted_at": {"$ne": None},
    }
    cursor = db.test_attempts.find(q).sort("submitted_at", -1).skip(skip).limit(limit)
    total = await db.test_attempts.count_documents(q)
    items = []
    async for att in cursor:
        att = _ser(att)
        raw_test_id = att.get("test_id")
        att["test_id"] = str(raw_test_id) if raw_test_id is not None else ""
        if ObjectId.is_valid(att["test_id"]):
            t = await db.tests.find_one({"_id": ObjectId(att["test_id"])})
            att["test_title"] = t["title"] if t else "Unknown Test"
            att["test_class"] = t.get("class_level") if t else None
            att["test"] = _ser(t) if t else None
        else:
            att["test_title"] = "Unknown Test"
            att["test_class"] = None
            att["test"] = None
        if isinstance(att.get("user_id"), ObjectId):
            att["user_id"] = str(att["user_id"])
        items.append(att)
    return {"items": items, "total": total}


@router.get("/{tid}")
async def get_test(tid: str, user=Depends(get_current_user)):
    from server import db
    oid = _safe_oid(tid, "test ID")
    t = await db.tests.find_one({"_id": oid})
    if not t:
        raise HTTPException(status_code=404, detail="Not found")
    if user["role"] == "student" and not t.get("is_published"):
        raise HTTPException(status_code=404, detail="Not found")
    if user["role"] == "student" and t.get("class_level") != user.get("class_level"):
        raise HTTPException(status_code=403, detail="Access denied to this test's class level")
    _enforce_test_access(user, t)
    if user["role"] == "student" and t.get("premium_only") and not has_active_premium(user):
        raise HTTPException(status_code=402, detail="Premium subscription required")
    return _ser(t)


@router.post("/{tid}/start")
async def start_test(tid: str, user=Depends(get_current_user)):
    """Start / resume a test attempt. Returns questions (without correct answers) and remaining time."""
    from server import db
    oid = _safe_oid(tid, "test ID")
    t = await db.tests.find_one({"_id": oid})
    if not t:
        raise HTTPException(status_code=404, detail="Test not found")
    if not t.get("is_published"):
        raise HTTPException(status_code=403, detail="Test not published")
    if user["role"] == "student" and t.get("class_level") != user.get("class_level"):
        raise HTTPException(status_code=403, detail="Access denied to this test's class level")
    _enforce_test_access(user, t)

    # Premium + lock checks
    if t.get("premium_only") and not has_active_premium(user):
        raise HTTPException(status_code=402, detail="Premium subscription required")
    if t.get("unlock_score_required") is not None and t.get("prerequisite_test_id"):
        prereq = await db.test_attempts.find_one({
            "user_id": user["_id"],
            "test_id": t["prerequisite_test_id"],
            "submitted_at": {"$ne": None},
        })
        if not prereq or (prereq.get("percent", 0) < t["unlock_score_required"]):
            raise HTTPException(status_code=403, detail="Prerequisite not met")

    # Time window check
    start_dt, end_dt = _parse_scheduled(t)
    now = datetime.now(timezone.utc)
    if now < start_dt:
        raise HTTPException(status_code=403, detail=f"Test starts at {t['start_time']} IST on {t['scheduled_date']}")
    if now > end_dt:
        raise HTTPException(status_code=403, detail="Test window has ended")

    # Resolve every configured question before creating an attempt. A deleted
    # or stale question reference must never create an unusable blank attempt.
    raw_qids = t.get("question_ids") or []
    qids = [ObjectId(str(qid)) for qid in raw_qids if ObjectId.is_valid(str(qid))]
    question_by_id = {}
    if qids:
        async for question in db.questions.find({"_id": {"$in": qids}}):
            question_by_id[str(question["_id"])] = question
    if not raw_qids or len(qids) != len(raw_qids) or len(question_by_id) != len(qids):
        raise HTTPException(
            status_code=409,
            detail="This test has no valid questions. Please ask the admin to edit the test and add its questions again.",
        )

    # Load or create attempt only after the test is known to be playable.
    attempt = await db.test_attempts.find_one({
        "user_id": {"$in": _user_id_variants(user["_id"])},
        "test_id": {"$in": _test_id_variants(tid)},
    })
    if attempt and attempt.get("submitted_at"):
        raise HTTPException(status_code=400, detail="Already submitted")
    if not attempt:
        dur_end = now + timedelta(minutes=t.get("duration_minutes", 60))
        deadline = min(dur_end, end_dt)
        attempt_doc = {
            "user_id": user["_id"],
            "test_id": tid,
            "started_at": now_iso(),
            "deadline_at": deadline.isoformat(),
            "submitted_at": None,
            "answers": [],
            "score": 0.0,
            "percent": 0.0,
        }
        result = await db.test_attempts.insert_one(attempt_doc)
        attempt = await db.test_attempts.find_one({"_id": result.inserted_id})

    # Preserve the question order selected by the admin and strip answers.
    questions = []
    for raw_qid in raw_qids:
        q = _ser(question_by_id[str(raw_qid)])
        q.pop("correct_index", None)
        q.pop("correct_answer_text", None)
        q.pop("explanation", None)
        questions.append(q)

    return {
        "attempt_id": str(attempt["_id"]),
        "test": _ser(t),
        "questions": questions,
        "deadline_at": attempt["deadline_at"],
        "started_at": attempt["started_at"],
    }


@router.post("/{tid}/submit")
async def submit_test(tid: str, body: SubmitTestInput, user=Depends(get_current_user)):
    from server import db
    oid = _safe_oid(tid, "test ID")
    t = await db.tests.find_one({"_id": oid})
    if not t:
        raise HTTPException(status_code=404, detail="Test not found")
    if user["role"] == "student" and t.get("class_level") != user.get("class_level"):
        raise HTTPException(status_code=403, detail="Access denied to this test's class level")
    _enforce_test_access(user, t)
    if user["role"] == "student" and t.get("premium_only") and not has_active_premium(user):
        raise HTTPException(status_code=402, detail="Premium subscription required")
    attempt = await db.test_attempts.find_one({
        "user_id": {"$in": _user_id_variants(user["_id"])},
        "test_id": {"$in": _test_id_variants(tid)},
    })
    if not attempt:
        raise HTTPException(status_code=404, detail="Attempt not found. Start the test first.")
    if attempt.get("submitted_at"):
        raise HTTPException(status_code=400, detail="Already submitted")

    qids = [ObjectId(q) for q in t.get("question_ids", [])]
    questions: dict = {}
    async for q in db.questions.find({"_id": {"$in": qids}}):
        questions[str(q["_id"])] = q

    score = 0.0
    total = 0.0
    correct_count = 0
    incorrect_count = 0
    unanswered = 0
    detailed = []

    for ans in body.answers:
        q = questions.get(ans.question_id)
        if not q:
            continue
        pos = float(q.get("positive_marks", 1.0))
        neg = float(q.get("negative_marks", 0.25)) if t.get("negative_marking", True) else 0.0
        total += pos
        is_correct = False
        answered = False
        if q.get("q_type") == "mcq":
            if ans.selected_index is not None:
                answered = True
                is_correct = int(ans.selected_index) == int(q.get("correct_index", -2))
        else:
            if ans.typed_answer is not None and str(ans.typed_answer).strip():
                answered = True
                is_correct = str(ans.typed_answer).strip().lower() == str(q.get("correct_answer_text", "")).strip().lower()

        if not answered:
            unanswered += 1
        elif is_correct:
            score += pos
            correct_count += 1
        else:
            score -= neg
            incorrect_count += 1

        detailed.append({
            "question_id": ans.question_id,
            "selected_index": ans.selected_index,
            "typed_answer": ans.typed_answer,
            "is_correct": is_correct,
            "answered": answered,
        })

    # Account for questions not included in the submission
    submitted_qids = {a.question_id for a in body.answers}
    for qid, q in questions.items():
        if qid not in submitted_qids:
            total += float(q.get("positive_marks", 1.0))
            unanswered += 1

    percent = round((score / total) * 100, 2) if total > 0 else 0.0

    await db.test_attempts.update_one(
        {"_id": attempt["_id"]},
        {"$set": {
            "submitted_at": now_iso(),
            "answers": detailed,
            "score": round(score, 2),
            "total_marks": round(total, 2),
            "percent": percent,
            "correct_count": correct_count,
            "incorrect_count": incorrect_count,
            "unanswered": unanswered,
        }},
    )

    if user.get("role") == "student":
        await evaluate_user_participations(db, user)

    return {
        "score": round(score, 2),
        "total_marks": round(total, 2),
        "percent": percent,
        "correct": correct_count,
        "incorrect": incorrect_count,
        "unanswered": unanswered,
        "attempt_id": str(attempt["_id"]),
    }


@router.get("/{tid}/result")
async def my_result(tid: str, user=Depends(get_current_user)):
    from server import db
    attempt = await db.test_attempts.find_one({
        "user_id": {"$in": _user_id_variants(user["_id"])},
        "test_id": {"$in": _test_id_variants(tid)},
        "submitted_at": {"$ne": None},
    })
    if not attempt:
        raise HTTPException(status_code=404, detail="No result found")
    oid = _safe_oid(tid, "test ID")
    t = await db.tests.find_one({"_id": oid})
    if t and user["role"] == "student" and t.get("class_level") != user.get("class_level"):
        raise HTTPException(status_code=403, detail="Access denied to this test's class level")
    if t:
        _enforce_test_access(user, t)
    if t and user["role"] == "student" and t.get("premium_only") and not has_active_premium(user):
        raise HTTPException(status_code=402, detail="Premium subscription required")
    qids = [ObjectId(q) for q in t.get("question_ids", [])] if t else []
    questions = []
    async for q in db.questions.find({"_id": {"$in": qids}}):
        questions.append(_ser(q))

    return {
        "attempt": _ser(attempt),
        "test": _ser(t) if t else None,
        "questions": questions,
    }


@router.post("")
async def create_test(body: TestCreate, admin=Depends(require_role("admin", "superadmin"))):
    from server import db
    doc = _normalise_and_validate_schedule(body.model_dump())
    raw_question_ids = doc.get("question_ids") or []
    q_oids = [ObjectId(qid) for qid in raw_question_ids if ObjectId.is_valid(qid)]
    if len(q_oids) != len(set(raw_question_ids)):
        raise HTTPException(status_code=422, detail="One or more question IDs are invalid or duplicated")
    if q_oids and await db.questions.count_documents({"_id": {"$in": q_oids}, "class_level": doc["class_level"]}) != len(q_oids):
        raise HTTPException(status_code=422, detail="Selected questions must exist and belong to the test class")
    doc["created_by"] = admin["_id"]
    doc["created_at"] = now_iso()
    if doc.get("is_published"):
        doc["published_at"] = doc["created_at"]
    result = await db.tests.insert_one(doc)
    doc["_id"] = str(result.inserted_id)

    # Questions used by a test remain backed by their master and return to the bank.
    if doc.get("question_ids"):
        if q_oids:
            await db.questions.update_many(
                {"_id": {"$in": q_oids}},
                {"$set": {"category": "question_bank", "is_published": True, "published_at": now_iso()}, "$unset": {"daily_expires_at": ""}}
            )
    return doc


@router.put("/{tid}")
async def update_test(tid: str, body: TestUpdate, admin=Depends(require_role("admin", "superadmin"))):
    from server import db
    oid = _safe_oid(tid, "test ID")
    existing = await db.tests.find_one({"_id": oid})
    if not existing:
        raise HTTPException(status_code=404, detail="Test not found")
    upd = {k: v for k, v in body.model_dump().items() if v is not None}
    if "question_ids" in upd:
        raw_question_ids = upd["question_ids"] or []
        q_oids = [ObjectId(qid) for qid in raw_question_ids if ObjectId.is_valid(qid)]
        if len(q_oids) != len(set(raw_question_ids)):
            raise HTTPException(status_code=422, detail="One or more question IDs are invalid or duplicated")
        target_class = upd.get("class_level") or existing.get("class_level")
        if q_oids and await db.questions.count_documents({"_id": {"$in": q_oids}, "class_level": target_class}) != len(q_oids):
            raise HTTPException(status_code=422, detail="Selected questions must exist and belong to the test class")
    merged = {**existing, **upd}
    merged = _normalise_and_validate_schedule(merged, allow_past=True)
    first_published_at = None
    if (
        merged.get("is_published")
        and not existing.get("is_published")
        and not existing.get("published_at")
    ):
        first_published_at = now_iso()
    schedule_fields = {k: merged.get(k) for k in (
        "scheduled_date", "start_date", "start_time", "end_date", "end_time",
        "duration_minutes", "test_type", "dedication_date"
    )}
    upd.update(schedule_fields)
    if first_published_at:
        upd["published_at"] = first_published_at
    upd["updated_at"] = now_iso()
    await db.tests.update_one({"_id": oid}, {"$set": upd})
    t = await db.tests.find_one({"_id": oid})

    # Auto-publish questions included in updated test
    if t.get("question_ids"):
        q_oids = [ObjectId(qid) for qid in t["question_ids"] if ObjectId.is_valid(qid)]
        if q_oids:
            await db.questions.update_many(
                {"_id": {"$in": q_oids}},
                {"$set": {"category": "question_bank", "is_published": True, "published_at": now_iso()}, "$unset": {"daily_expires_at": ""}}
            )
    return _ser(t)


@router.delete("/{tid}")
async def delete_test(tid: str, admin=Depends(require_role("admin", "superadmin"))):
    from server import db
    oid = _safe_oid(tid, "test ID")
    result = await db.tests.delete_one({"_id": oid})
    if result.deleted_count == 0:
        raise HTTPException(status_code=404, detail="Test not found")
    return {"ok": True}


@router.get("/{tid}/leaderboard")
async def test_leaderboard(tid: str, user=Depends(require_premium)):
    from server import db

    test = await db.tests.find_one({"_id": _safe_oid(tid, "test ID")})
    if not test:
        raise HTTPException(status_code=404, detail="Test not found")

    test_class_level = str(test.get("class_level") or "").strip()
    if user["role"] == "student" and test_class_level != str(user.get("class_level") or "").strip():
        raise HTTPException(status_code=403, detail="Access denied to this class leaderboard")

    cursor = db.test_attempts.find({
        "test_id": {"$in": _test_id_variants(tid)},
        "submitted_at": {"$ne": None},
    }).sort("score", -1).limit(100)
    out = []
    rank = 1
    async for a in cursor:
        u = None
        try:
            u = await db.users.find_one({"_id": ObjectId(a["user_id"])})
        except Exception:
            pass
        if not u or u.get("role") != "student" or str(u.get("class_level") or "").strip() != test_class_level:
            continue
        out.append({
            "attempt_id": str(a["_id"]),
            "rank": rank,
            "user_id": str(a["user_id"]),
            "name": u["name"],
            "class_level": u.get("class_level"),
            "score": a.get("score", 0),
            "percent": a.get("percent", 0),
            "submitted_at": a.get("submitted_at"),
        })
        rank += 1
    return {"items": out}


@router.get("/{tid}/attempts")
async def all_attempts(tid: str, admin=Depends(require_role("admin", "superadmin"))):
    from server import db
    cursor = db.test_attempts.find({"test_id": {"$in": _test_id_variants(tid)}}).sort("submitted_at", -1)
    items = []
    async for a in cursor:
        u = None
        try:
            u = await db.users.find_one({"_id": ObjectId(a["user_id"])})
        except Exception:
            pass
        it = _ser(a)
        it["user_name"] = u["name"] if u else None
        it["user_email"] = u["email"] if u else None
        items.append(it)
    return {"items": items}
