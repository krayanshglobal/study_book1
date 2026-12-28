"""Regression tests for the last-participant-standing contest lifecycle."""
from copy import deepcopy
from datetime import datetime, timezone
from unittest import IsolatedAsyncioTestCase

from bson import ObjectId

from dedication_service import (
    STATUS_ACTIVE,
    STATUS_DISQUALIFIED,
    contest_phase,
    contest_start,
    evaluate_all_active_participations,
    evaluate_participation,
    finalize_contest_if_ready,
    is_registration_open,
)


class _Cursor:
    def __init__(self, documents):
        self.documents = [deepcopy(item) for item in documents]
        self.position = 0

    def sort(self, field, direction=None):
        fields = field if isinstance(field, list) else [(field, direction)]
        for key, order in reversed(fields):
            self.documents.sort(key=lambda item: item.get(key) or "", reverse=order == -1)
        return self

    def __aiter__(self):
        self.position = 0
        return self

    async def __anext__(self):
        if self.position >= len(self.documents):
            raise StopAsyncIteration
        item = deepcopy(self.documents[self.position])
        self.position += 1
        return item


class _Result:
    matched_count = modified_count = 1


class _Collection:
    def __init__(self, documents=None):
        self.documents = [deepcopy(item) for item in (documents or [])]

    @classmethod
    def _matches(cls, document, query):
        for key, expected in query.items():
            actual = document.get(key)
            if isinstance(expected, dict):
                if "$in" in expected and actual not in expected["$in"]:
                    return False
                if "$gte" in expected and (actual is None or actual < expected["$gte"]):
                    return False
                if "$lt" in expected and (actual is None or actual >= expected["$lt"]):
                    return False
                continue
            if actual != expected:
                return False
        return True

    def find(self, query, projection=None):
        return _Cursor([item for item in self.documents if self._matches(item, query)])

    async def find_one(self, query, sort=None):
        matches = [item for item in self.documents if self._matches(item, query)]
        if sort:
            matches = _Cursor(matches).sort(sort).documents
        return deepcopy(matches[0]) if matches else None

    async def count_documents(self, query):
        return sum(1 for item in self.documents if self._matches(item, query))

    async def update_one(self, query, update, upsert=False):
        for item in self.documents:
            if self._matches(item, query):
                item.update(deepcopy(update.get("$set", {})))
                for key, value in update.get("$addToSet", {}).items():
                    if value not in item.setdefault(key, []):
                        item[key].append(value)
                return _Result()
        if upsert:
            item = deepcopy(query)
            item.update(deepcopy(update.get("$set", {})))
            item["_id"] = ObjectId()
            self.documents.append(item)
        return _Result()


class _Database:
    def __init__(self, *, polls=None, participations=None, users=None, questions=None, tests=None, records=None):
        self.dedication_polls = _Collection(polls)
        self.dedication_participations = _Collection(participations)
        self.dedication_daily_records = _Collection(records)
        self.users = _Collection(users)
        self.question_attempts = _Collection(questions)
        self.test_attempts = _Collection(tests)


def _poll(start="2026-01-05"):
    return {
        "_id": ObjectId(), "title": "Contest", "is_active": True,
        "contest_start_date": start, "contest_start_time": "00:00",
        "registration_start_date": "2026-01-01", "registration_start_time": "00:00",
        "registration_end_date": "2026-01-04", "registration_end_time": "23:59",
    }


def _participant(poll, user="student-1"):
    return {
        "_id": ObjectId(), "user_id": user, "poll_id": str(poll["_id"]),
        "status": STATUS_ACTIVE, "join_date": "2026-01-03",
        "joined_at": "2026-01-03T04:30:00+00:00", "missed_dates": [],
    }


class TestConsistencyContestLifecycle(IsolatedAsyncioTestCase):
    def test_legacy_contest_without_explicit_start_is_running(self):
        poll = {
            "_id": ObjectId(),
            "title": "Existing Contest",
            "is_active": True,
            "month_key": "2026-12",
            "registration_start_date": "2026-12-23",
            "registration_start_time": "00:00",
            "registration_end_date": "2026-12-31",
            "registration_end_time": "23:59",
        }

        now = datetime(2026, 12, 26, 12, tzinfo=timezone.utc)

        self.assertEqual(contest_phase(poll, now), "running")
        self.assertEqual(contest_start(poll, now).date().isoformat(), "2026-12-23")

    def test_registration_closes_when_contest_starts(self):
        poll = _poll()
        self.assertTrue(is_registration_open(datetime(2026, 1, 4, 10, tzinfo=timezone.utc), poll))
        self.assertFalse(is_registration_open(datetime(2026, 1, 5, 0, tzinfo=timezone.utc), poll))
        self.assertEqual(contest_phase(poll, datetime(2026, 1, 5, 0, tzinfo=timezone.utc)), "running")

    async def test_question_activity_without_test_does_not_count_as_attendance(self):
        poll = _poll()
        participant = _participant(poll)
        db = _Database(
            polls=[poll], participations=[participant],
            questions=[{"user_id": "student-1", "solved_at": "2026-01-05T08:00:00+00:00"}],
        )
        result = await evaluate_participation(
            db, participant, {"_id": "student-1", "class_level": "10"},
            now=datetime(2026, 1, 6, 6, tzinfo=timezone.utc),
        )
        self.assertEqual(result["status"], STATUS_DISQUALIFIED)
        self.assertEqual(result["consecutive_participation_days"], 0)

    async def test_normal_test_submission_keeps_streak(self):
        poll = _poll()
        participant = _participant(poll)
        db = _Database(
            polls=[poll], participations=[participant],
            tests=[{
                "user_id": "student-1",
                "submitted_at": "2026-01-05T12:00:00+00:00",
                "percent": 75.0,
            }],
        )
        result = await evaluate_participation(
            db, participant, {"_id": "student-1", "class_level": "10"},
            now=datetime(2026, 1, 6, 6, tzinfo=timezone.utc),
        )
        self.assertEqual(result["status"], STATUS_ACTIVE)

    async def test_score_below_50_eliminates_immediately(self):
        poll = _poll()
        participant = _participant(poll)
        db = _Database(
            polls=[poll], participations=[participant],
            tests=[{
                "user_id": "student-1",
                "submitted_at": "2026-01-05T12:00:00+00:00",
                "percent": 49.0,
            }],
        )
        result = await evaluate_participation(
            db, participant, {"_id": "student-1", "class_level": "10"},
            now=datetime(2026, 1, 5, 13, tzinfo=timezone.utc),
        )
        self.assertEqual(result["status"], STATUS_DISQUALIFIED)
        self.assertEqual(result["disqualification_code"], "score_below_50")
        self.assertEqual(result["failed_date"], "2026-01-05")

    async def test_missed_day_eliminates_until_next_contest(self):
        poll = _poll()
        participant = _participant(poll)
        db = _Database(polls=[poll], participations=[participant])
        result = await evaluate_participation(
            db, participant, {"_id": "student-1", "class_level": "10"},
            now=datetime(2026, 1, 6, 6, tzinfo=timezone.utc),
        )
        self.assertEqual(result["status"], STATUS_DISQUALIFIED)
        self.assertEqual(result["failed_date"], "2026-01-05")

    async def test_single_active_participant_continues_until_admin_closes(self):
        poll = _poll()
        winner = _participant(poll, "winner")
        eliminated = {**_participant(poll, "out"), "status": STATUS_DISQUALIFIED}
        db = _Database(polls=[poll], participations=[winner, eliminated])
        unchanged = await finalize_contest_if_ready(
            db, poll, now=datetime(2026, 1, 6, 6, tzinfo=timezone.utc)
        )
        saved = await db.dedication_participations.find_one({"_id": winner["_id"]})
        self.assertEqual(saved["status"], STATUS_ACTIVE)
        self.assertNotIn("completed_at", unchanged)
        self.assertNotIn("lifecycle_state", unchanged)

    async def test_zero_active_participants_does_not_close_contest(self):
        poll = _poll()
        eliminated = {
            **_participant(poll, "out"),
            "status": STATUS_DISQUALIFIED,
        }
        db = _Database(polls=[poll], participations=[eliminated])

        unchanged = await finalize_contest_if_ready(
            db, poll, now=datetime(2026, 1, 6, 6, tzinfo=timezone.utc)
        )

        self.assertEqual(contest_phase(unchanged, datetime(2026, 1, 6, 6, tzinfo=timezone.utc)), "running")
        self.assertNotIn("completed_at", unchanged)
        self.assertNotIn("lifecycle_state", unchanged)
