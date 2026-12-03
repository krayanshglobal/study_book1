import os
import unittest
from unittest.mock import patch

from email_service import (
    EmailConfigurationError,
    build_password_reset_url,
    send_password_reset_email,
)


class _FakeSmtp:
    instances = []

    def __init__(self, host, port, timeout):
        self.host = host
        self.port = port
        self.timeout = timeout
        self.logged_in = None
        self.message = None
        self.started_tls = False
        self.__class__.instances.append(self)

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, traceback):
        return False

    def ehlo(self):
        return None

    def starttls(self, context):
        self.started_tls = True

    def login(self, username, password):
        self.logged_in = (username, password)

    def send_message(self, message):
        self.message = message


class EmailServiceTests(unittest.TestCase):
    def setUp(self):
        _FakeSmtp.instances.clear()

    def test_builds_reset_url_from_frontend(self):
        with patch.dict(
            os.environ,
            {"FRONTEND_URL": "https://example.com/", "PASSWORD_RESET_URL": ""},
            clear=False,
        ):
            self.assertEqual(
                build_password_reset_url("abc+123"),
                "https://example.com/reset-password?token=abc%2B123",
            )

    def test_missing_credentials_fails_before_claiming_email_was_sent(self):
        with patch.dict(
            os.environ,
            {"SMTP_USERNAME": "", "SMTP_PASSWORD": "", "EMAIL_FROM": ""},
            clear=False,
        ):
            with self.assertRaises(EmailConfigurationError):
                send_password_reset_email("student@example.com", "token")

    def test_sends_token_with_starttls(self):
        env = {
            "SMTP_HOST": "smtp.gmail.com",
            "SMTP_PORT": "587",
            "SMTP_USERNAME": "sender@example.com",
            "SMTP_PASSWORD": "app-password",
            "EMAIL_FROM": "sender@example.com",
            "SMTP_STARTTLS": "true",
            "SMTP_USE_SSL": "false",
            "FRONTEND_URL": "https://example.com",
            "PASSWORD_RESET_URL": "",
        }
        with patch.dict(os.environ, env, clear=False), patch(
            "email_service.smtplib.SMTP", _FakeSmtp
        ):
            send_password_reset_email("student@example.com", "reset-token")

        smtp = _FakeSmtp.instances[0]
        self.assertTrue(smtp.started_tls)
        self.assertEqual(smtp.logged_in, ("sender@example.com", "app-password"))
        self.assertEqual(smtp.message["To"], "student@example.com")
        self.assertIn(
            "reset-token",
            smtp.message.get_body(preferencelist=("plain",)).get_content(),
        )


if __name__ == "__main__":
    unittest.main()
