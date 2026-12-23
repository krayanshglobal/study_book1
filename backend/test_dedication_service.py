"""Regression tests for the backend-owned Dedication Test lifecycle."""

from copy import deepcopy
from datetime import datetime, timezone
from unittest import IsolatedAsyncioTestCase

from bson import ObjectId

from dedication_service import (
    STATUS_ACTIVE,
    STATUS_DISQUALIFIED,
    add_one_calendar_month,
    evaluate_participation,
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
    matched_count = 1
    modified_count = 1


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
                if "$gt" in expected and (actual is None or actual <= expected["$gt"]):
                    return False
                continue
            if actual != expected:
                return False
        return True

    def find(self, query, projection=None):
        documents = [item for item in self.documents if self._matches(item, query)]
        if projection:
            fields = {key for key, included in projection.items() if included}
            documents = [
                {key: value for key, value in item.items() if key == "_id" or key in fields}
                for item in documents
            ]
        return _Cursor(documents)

    async def find_one(self, query, sort=None):
        matches = [item for item in self.documents if self._matches(item, query)]
        if sort:
            matches = _Cursor(matches).sort(sort).documents
        return deepcopy(matches[0]) if matches else None

    async def update_one(self, query, update, upsert=False):
        for item in self.documents:
            if self._matches(item, query):
                item.update(deepcopy(update.get("$set", {})))
                for key, value in update.get("$addToSet", {}).items():
                    item.setdefault(key, [])
                    if value not in item[key]:
                        item[key].append(value)
                return _Result()
        if upsert:
            document = deepcopy(query)
            document.update(deepcopy(update.get("$set", {})))
            document["_id"] = ObjectId()
            self.documents.append(document)
        return _Result()


class _Database:
    def __init__(self, *, tests=None, attempts=None, records=None, participations=None):
        self.tests = _Collection(tests)
        self.test_attempts = _Collection(attempts)
        self.dedication_daily_records = _Collection(records)
        self.dedication_participations = _Collection(participations)


def _participation():
    return {
        "_id": ObjectId(),
        "user_id": "student-1",
        "poll_id": str(ObjectId()),
        "status": STATUS_ACTIVE,
        "join_date": "2026-01-05",
        "joined_at": "2026-01-05T04:30:00+00:00",
        "expires_at": "2026-02-05T04:30:00+00:00",
    }


class TestDedicationLifecycle(IsolatedAsyncioTestCase):
    def test_registration_window_and_calendar_month(self):
        self.assertTrue(is_registration_open(datetime(2026, 1, 10, 10, tzinfo=timezone.utc)))
        self.assertFalse(is_registration_open(datetime(2026, 1, 11, 10, tzinfo=timezone.utc)))
        custom_poll = {
            "registration_start_date": "2026-01-05",
            "registration_start_time": "09:00",
            "registration_end_date": "2026-01-12",
            "registration_end_time": "18:00",
        }
        self.assertFalse(
            is_registration_open(datetime(2026, 1, 5, 3, 29, tzinfo=timezone.utc), custom_poll)
        )
        self.assertTrue(
            is_registration_open(datetime(2026, 1, 5, 3, 30, tzinfo=timezone.utc), custom_poll)
        )
        self.assertTrue(
            is_registration_open(datetime(2026, 1, 12, 12, 30, tzinfo=timezone.utc), custom_poll)
        )
        self.assertFalse(
            is_registration_open(datetime(2026, 1, 12, 12, 31, tzinfo=timezone.utc), custom_poll)
        )
        joined = datetime(2026, 1, 31, 9, tzinfo=timezone.utc)
        self.assertEqual(add_one_calendar_month(joined).date().isoformat(), "2026-02-28")

    async def test_no_test_day_does_not_break_participation(self):
        participation = _participation()
        db = _Database(participations=[participation])
        result = await evaluate_participation(
            db,
            participation,
            {"_id": "student-1", "class_level": "10"},
            now=datetime(2026, 1, 6, 6, tzinfo=timezone.utc),
        )
        self.assertEqual(result["status"], STATUS_ACTIVE)
        self.assertEqual(db.dedication_daily_records.documents[0]["status"], "no_test")

    async def test_missed_required_day_disqualifies_student(self):
        participation = _participation()
        test_id = ObjectId()
        db = _Database(
            participations=[participation],
            tests=[{
                "_id": test_id,
                "test_type": "dedication",
                "dedication_date": "2026-01-05",
                "class_level": "10",
                "is_published": True,
                "question_ids": [str(ObjectId()) for _ in range(4)],
            }],
        )
        result = await evaluate_participation(
            db,
            participation,
            {"_id": "student-1", "class_level": "10"},
            now=datetime(2026, 1, 6, 6, tzinfo=timezone.utc),
        )
        self.assertEqual(result["status"], STATUS_DISQUALIFIED)
        self.assertEqual(result["disqualification_code"], "participation_broken")

    async def test_exactly_half_attempted_keeps_student_eligible(self):
        participation = _participation()
        test_id = ObjectId()
        question_ids = [ObjectId() for _ in range(4)]
        db = _Database(
            participations=[participation],
            tests=[{
                "_id": test_id,
                "test_type": "dedication",
                "dedication_date": "2026-01-05",
                "class_level": "10",
                "is_published": True,
                "question_ids": [str(value) for value in question_ids],
            }],
            attempts=[{
                "_id": ObjectId(),
                "user_id": "student-1",
                "test_id": test_id,
                "answers": [
                    {"question_id": str(question_ids[0]), "answered": True},
                    {"question_id": str(question_ids[1]), "answered": True},
                ],
            }],
        )
        result = await evaluate_participation(
            db,
            participation,
            {"_id": "student-1", "class_level": "10"},
            now=datetime(2026, 1, 6, 6, tzinfo=timezone.utc),
        )
        self.assertEqual(result["status"], STATUS_ACTIVE)
        self.assertEqual(result["dedication_percentage"], 50.0)
        self.assertEqual(result["consecutive_participation_days"], 1)

    async def test_attempting_below_half_disqualifies_student(self):
        participation = _participation()
        test_id = ObjectId()
        question_ids = [ObjectId() for _ in range(4)]
        db = _Database(
            participations=[participation],
            tests=[{
                "_id": test_id,
                "test_type": "dedication",
                "dedication_date": "2026-01-05",
                "class_level": "10",
                "is_published": True,
                "question_ids": [str(value) for value in question_ids],
            }],
            attempts=[{
                "_id": ObjectId(),
                "user_id": "student-1",
                "test_id": test_id,
                "answers": [
                    {"question_id": str(question_ids[0]), "answered": True},
                ],
            }],
        )
        result = await evaluate_participation(
            db,
            participation,
            {"_id": "student-1", "class_level": "10"},
            now=datetime(2026, 1, 6, 6, tzinfo=timezone.utc),
        )
        self.assertEqual(result["status"], STATUS_DISQUALIFIED)
        self.assertEqual(
            result["disqualification_code"], "minimum_participation_not_met"
        )
        self.assertEqual(result["dedication_percentage"], 25.0)
