import os
import unittest
from unittest.mock import Mock, patch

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
            {
                "EMAIL_PROVIDER": "smtp",
                "SMTP_USERNAME": "",
                "SMTP_PASSWORD": "",
                "EMAIL_FROM": "",
            },
            clear=False,
        ):
            with self.assertRaises(EmailConfigurationError):
                send_password_reset_email("student@example.com", "token")

    def test_sends_token_with_starttls(self):
        env = {
            "EMAIL_PROVIDER": "smtp",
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

    def test_sends_token_with_brevo_https_api(self):
        response = Mock(status_code=201)
        env = {
            "EMAIL_PROVIDER": "brevo",
            "BREVO_API_KEY": "brevo-key",
            "EMAIL_FROM": "sender@example.com",
            "EMAIL_FROM_NAME": "C Maths",
            "FRONTEND_URL": "https://example.com",
        }
        with patch.dict(os.environ, env, clear=False), patch(
            "email_service.requests.post", return_value=response
        ) as post:
            send_password_reset_email("student@example.com", "reset-token")

        request = post.call_args
        self.assertEqual(request.args[0], "https://api.brevo.com/v3/smtp/email")
        self.assertEqual(request.kwargs["headers"]["api-key"], "brevo-key")
        self.assertEqual(
            request.kwargs["json"]["sender"],
            {"name": "C Maths", "email": "sender@example.com"},
        )
        self.assertIn("reset-token", request.kwargs["json"]["textContent"])
        self.assertEqual(request.kwargs["timeout"], 20)


if __name__ == "__main__":
    unittest.main()
