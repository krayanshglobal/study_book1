"""Focused regression tests for the canonical Daily Practice payload."""

from copy import deepcopy
from datetime import datetime, timedelta, timezone
from unittest import IsolatedAsyncioTestCase
from unittest.mock import AsyncMock, patch

from bson import ObjectId

from routers.analytics_routes import daily_practice


class _Cursor:
    def __init__(self, documents):
        self.documents = [deepcopy(item) for item in documents]
        self.position = 0

    def sort(self, field, direction):
        self.documents.sort(
            key=lambda item: str(item.get(field) or ""),
            reverse=direction == -1,
        )
        return self

    def limit(self, count):
        self.documents = self.documents[:count]
        return self

    def __aiter__(self):
        self.position = 0
        return self

    async def __anext__(self):
        if self.position >= len(self.documents):
            raise StopAsyncIteration
        document = deepcopy(self.documents[self.position])
        self.position += 1
        return document

    async def to_list(self, length):
        return deepcopy(self.documents[:length])


class _Collection:
    def __init__(self, documents=None):
        self.documents = [deepcopy(item) for item in (documents or [])]

    @classmethod
    def _matches(cls, document, query):
        for key, expected in query.items():
            if key == "$or":
                if not any(cls._matches(document, branch) for branch in expected):
                    return False
                continue
            if key == "$and":
                if not all(cls._matches(document, branch) for branch in expected):
                    return False
                continue

            actual = document.get(key)
            if isinstance(expected, dict):
                if "$in" in expected and actual not in expected["$in"]:
                    return False
                if "$gte" in expected and (actual is None or actual < expected["$gte"]):
                    return False
                if "$ne" in expected and actual == expected["$ne"]:
                    return False
                continue
            if actual != expected:
                return False
        return True

    @staticmethod
    def _project(document, projection):
        if not projection:
            return deepcopy(document)
        fields = {key for key, included in projection.items() if included}
        return {
            key: deepcopy(value)
            for key, value in document.items()
            if key == "_id" or key in fields
        }

    def find(self, query, projection=None):
        return _Cursor([
            self._project(item, projection)
            for item in self.documents
            if self._matches(item, query)
        ])

    async def find_one(self, query, projection=None):
        for item in self.documents:
            if self._matches(item, query):
                return self._project(item, projection)
        return None

    async def count_documents(self, query):
        return sum(self._matches(item, query) for item in self.documents)


class _Database:
    def __init__(self, questions=None, attempts=None):
        self.questions = _Collection(questions)
        self.question_attempts = _Collection(attempts)


def _question(number, created_at):
    return {
        "_id": ObjectId(f"{number:024x}"),
        "subject": "maths",
        "class_level": "10",
        "topic": f"Chapter {number}",
        "question_text": f"Question {number}",
        "q_type": "mcq",
        "options": [
            {"label": "A", "text": "Wrong"},
            {"label": "B", "text": "Right"},
        ],
        "correct_index": 1,
        "correct_answer_text": "Right",
        "explanation": f"Explanation {number}",
        "positive_marks": 2.0,
        "negative_marks": 0.5,
        "difficulty": "hard",
        "image_url": f"https://example.test/{number}.png",
        "created_by": ObjectId("000000000000000000000099"),
        "created_at": created_at,
        "category": "daily_24h",
    }


class TestCanonicalDailyPractice(IsolatedAsyncioTestCase):
    async def test_payload_uses_stable_top_ten_and_today_only_attempts(self):
        import server

        now = datetime.now(timezone.utc)
        today = now.date().isoformat()
        yesterday = (now.date() - timedelta(days=1)).isoformat()
        created_at = now.isoformat()
        questions = [_question(number, created_at) for number in range(1, 13)]
        newest_id = str(questions[-1]["_id"])
        second_newest_id = str(questions[-2]["_id"])
        attempts = [
            {
                "_id": ObjectId(),
                "user_id": "student-1",
                "question_id": newest_id,
                "date": today,
                "is_correct": True,
                "points_earned": 2.0,
                "selected_index": 1,
                "typed_answer": None,
                "solved_at": f"{today}T06:00:00+00:00",
            },
            {
                "_id": ObjectId(),
                "user_id": "student-1",
                "question_id": second_newest_id,
                "date": yesterday,
                "is_correct": False,
                "points_earned": -0.5,
                "selected_index": 0,
                "typed_answer": None,
                "solved_at": f"{yesterday}T06:00:00+00:00",
            },
        ]
        db = _Database(questions=questions, attempts=attempts)
        user = {"_id": "student-1", "class_level": "10"}

        with patch.object(server, "db", db), patch(
            "question_lifecycle.expire_daily_questions",
            new=AsyncMock(return_value=0),
        ):
            first = await daily_practice(user=user)
            second = await daily_practice(user=user)

        expected_ids = [str(questions[index]["_id"]) for index in range(11, 1, -1)]
        self.assertEqual([item["_id"] for item in first["questions"]], expected_ids)
        self.assertEqual(
            [item["_id"] for item in second["questions"]], expected_ids
        )
        self.assertEqual(first["total"], 10)
        self.assertEqual(first["answered"], 1)
        self.assertEqual(first["left"], 9)
        self.assertFalse(first["completed"])
        self.assertEqual(first["attempted_ids"], [newest_id])
        self.assertEqual(first["attempted_map"], {newest_id: True})

        required_mobile_fields = {
            "_id", "subject", "class_level", "topic", "question_text",
            "q_type", "options", "positive_marks", "negative_marks",
            "difficulty", "image_url", "created_by", "created_at", "attempt",
        }
        self.assertTrue(required_mobile_fields.issubset(first["questions"][0]))

        attempted_question = first["questions"][0]
        self.assertEqual(attempted_question["attempt"]["correct_index"], 1)
        self.assertEqual(
            attempted_question["attempt"]["correct_answer_text"], "Right"
        )
        self.assertEqual(
            attempted_question["attempt"]["explanation"], "Explanation 12"
        )

        unanswered_question = first["questions"][1]
        self.assertIsNone(unanswered_question["attempt"])
        self.assertNotIn("correct_index", unanswered_question)
        self.assertNotIn("correct_answer_text", unanswered_question)
        self.assertNotIn("explanation", unanswered_question)

    async def test_missing_class_still_returns_complete_zero_summary(self):
        import server

        db = _Database()
        with patch.object(server, "db", db), patch(
            "question_lifecycle.expire_daily_questions",
            new=AsyncMock(return_value=0),
        ):
            result = await daily_practice(user={"_id": "student-1"})

        self.assertEqual(result["questions"], [])
        self.assertEqual(result["attempted_ids"], [])
        self.assertEqual(result["attended_questions"], [])
        self.assertEqual(result["total"], 0)
        self.assertEqual(result["answered"], 0)
        self.assertEqual(result["left"], 0)
        self.assertFalse(result["completed"])


if __name__ == "__main__":
    import unittest

    unittest.main()
