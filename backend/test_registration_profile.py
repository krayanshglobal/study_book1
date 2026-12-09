"""Regression tests for mandatory registration class and profile editing."""

from types import SimpleNamespace
import unittest

from bson import ObjectId
from fastapi import HTTPException
from pydantic import ValidationError

import server
from models import RegisterInput
from routers.auth_routes import request_class_change, update_profile


class TestRegistrationClass(unittest.TestCase):
    def test_registration_requires_class(self):
        with self.assertRaises(ValidationError):
            RegisterInput(
                name="Student",
                email="student@example.com",
                phone="9876543210",
                password="Secret123",
            )

    def test_registration_accepts_supported_class(self):
        registration = RegisterInput(
            name="Student",
            email="student@example.com",
            phone="9876543210",
            password="Secret123",
            class_level="10",
        )
        self.assertEqual(registration.class_level, "10")


class _FakeUsers:
    def __init__(self, user):
        self.user = user

    async def find_one(self, query):
        if "email" in query:
            return None
        return dict(self.user)

    async def update_one(self, _query, update):
        self.user.update(update["$set"])


class _FakeClassChangeRequests:
    def __init__(self):
        self.inserted = None

    async def delete_many(self, _query):
        return None

    async def insert_one(self, document):
        self.inserted = dict(document)
        return SimpleNamespace(inserted_id=ObjectId())


class TestProfileEditing(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.original_db = server.db
        self.oid = ObjectId()
        self.users = _FakeUsers({
            "_id": self.oid,
            "name": "Original Student",
            "email": "old@example.com",
            "phone": "9876543210",
            "password_hash": "password-hash",
            "role": "student",
            "class_level": None,
        })
        self.class_change_requests = _FakeClassChangeRequests()
        server.db = SimpleNamespace(
            users=self.users,
            class_change_requests=self.class_change_requests,
        )

    async def asyncTearDown(self):
        server.db = self.original_db

    async def test_profile_details_and_first_class_are_saved(self):
        result = await update_profile(
            {
                "name": "Updated Student",
                "email": "updated@example.com",
                "phone": "9123456780",
                "class_level": "10",
            },
            {"_id": str(self.oid), "phone": "9876543210"},
        )

        self.assertEqual(result["name"], "Updated Student")
        self.assertEqual(result["email"], "updated@example.com")
        self.assertEqual(result["phone"], "9123456780")
        self.assertEqual(result["class_level"], "10")

    async def test_existing_class_cannot_be_changed_without_approval(self):
        self.users.user["class_level"] = "10"

        with self.assertRaises(HTTPException) as raised:
            await update_profile(
                {"class_level": "9"},
                {"_id": str(self.oid), "phone": "9876543210"},
            )

        self.assertEqual(raised.exception.status_code, 400)
        self.assertIn("admin approval", raised.exception.detail)

    async def test_class_change_request_is_recorded_for_admin_approval(self):
        self.users.user["class_level"] = "10"

        result = await request_class_change(
            {"requested_class": "9"},
            {
                "_id": str(self.oid),
                "name": "Original Student",
                "email": "old@example.com",
            },
        )

        self.assertEqual(result["current_class"], "10")
        self.assertEqual(result["requested_class"], "9")
        self.assertEqual(result["status"], "pending")


if __name__ == "__main__":
    unittest.main()
