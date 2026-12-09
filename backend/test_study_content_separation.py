"""Regression tests for keeping Explore content types and classes separate."""

from unittest import IsolatedAsyncioTestCase
from unittest.mock import patch

from routers.study_features_routes import list_flashcards, list_notes


class _FlashcardCursor:
    def __init__(self, items):
        self._items = items

    def sort(self, *_args):
        return self

    async def to_list(self, length):
        return self._items[:length]

    def __aiter__(self):
        self._index = 0
        return self

    async def __anext__(self):
        if self._index >= len(self._items):
            raise StopAsyncIteration
        item = self._items[self._index]
        self._index += 1
        return item


class _Flashcards:
    def __init__(self):
        self.queries = []
        self.items = [
            {
                "_id": "class-9-card",
                "class_level": "9",
                "subject": "maths",
                "topic": "Algebra",
                "front": "Class 9 question",
                "back": "Class 9 answer",
            }
        ]

    def find(self, query):
        self.queries.append(dict(query))
        class_level = query.get("class_level")
        if class_level is None:
            matches = list(self.items)
        else:
            matches = [
                item for item in self.items
                if item.get("class_level") == class_level
            ]
        return _FlashcardCursor(matches)


class _Db:
    def __init__(self):
        self.flashcards = _Flashcards()
        self.study_notes = _ClassContentCollection([
            {
                "_id": "class-9-note",
                "class_level": "9",
                "title": "Class 9 note",
                "content": "Class 9 content",
            }
        ])


class _ClassContentCollection:
    def __init__(self, items):
        self.queries = []
        self.items = items

    def find(self, query):
        self.queries.append(dict(query))
        class_level = query.get("class_level")
        matches = [
            item for item in self.items
            if class_level is None or item.get("class_level") == class_level
        ]
        return _FlashcardCursor(matches)


class TestFlashcardClassIsolation(IsolatedAsyncioTestCase):
    async def test_empty_class_does_not_fall_back_to_other_classes(self):
        db = _Db()
        user = {
            "role": "student",
            "class_level": "10",
            "subscription_active": True,
        }

        with patch("server.db", db):
            result = await list_flashcards(class_level="9", user=user)

        self.assertEqual(result["items"], [])
        self.assertEqual(db.flashcards.queries, [{"class_level": "10"}])

    async def test_notes_also_force_the_logged_in_student_class(self):
        db = _Db()
        user = {
            "role": "student",
            "class_level": "10",
            "subscription_active": True,
        }

        with patch("server.db", db):
            result = await list_notes(class_level="9", user=user)

        self.assertEqual(result["items"], [])
        self.assertEqual(db.study_notes.queries, [{"class_level": "10"}])
