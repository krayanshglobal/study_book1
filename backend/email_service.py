"""Transactional email helpers for account recovery."""

import html
import os
import smtplib
import ssl
from email.message import EmailMessage
from urllib.parse import quote

import requests


class EmailConfigurationError(RuntimeError):
    """Raised when outbound email has not been configured."""


class EmailDeliveryError(RuntimeError):
    """Raised when the configured mail server rejects a message."""


def _env_flag(name: str, default: bool) -> bool:
    value = os.environ.get(name)
    if value is None:
        return default
    return value.strip().lower() in {"1", "true", "yes", "on"}


def build_password_reset_url(token: str) -> str:
    """Build the optional web reset URL included alongside the copyable token."""
    configured_url = os.environ.get("PASSWORD_RESET_URL", "").strip()
    if configured_url:
        base_url = configured_url
    else:
        frontend_url = os.environ.get("FRONTEND_URL", "").strip().rstrip("/")
        base_url = f"{frontend_url}/reset-password" if frontend_url else ""

    if not base_url:
        return ""

    separator = "&" if "?" in base_url else "?"
    return f"{base_url}{separator}token={quote(token, safe='')}"


def _build_password_reset_content(token: str) -> tuple[str, str]:
    """Return plain-text and HTML versions of the reset message."""
    reset_url = build_password_reset_url(token)

    text_lines = [
        "We received a request to reset your C Maths password.",
        "",
        "Copy this reset token into the C Maths mobile app:",
        token,
    ]
    if reset_url:
        text_lines.extend(["", "You can also use this reset link:", reset_url])
    text_lines.extend(
        [
            "",
            "This token expires in 1 hour and can be used only once.",
            "If you did not request this reset, you can ignore this email.",
        ]
    )

    escaped_token = html.escape(token)
    link_html = ""
    if reset_url:
        escaped_url = html.escape(reset_url, quote=True)
        link_html = (
            f'<p><a href="{escaped_url}" style="display:inline-block;padding:12px 18px;'
            'background:#075ee6;color:#fff;text-decoration:none;border-radius:8px">'
            "Reset password</a></p>"
        )
    html_content = f"""
    <html><body style="font-family:Arial,sans-serif;color:#0f1b4c">
      <h2>Reset your C Maths password</h2>
      <p>We received a request to reset your password.</p>
      <p>Copy this reset token into the C Maths mobile app:</p>
      <p style="font-family:monospace;font-size:16px;padding:12px;background:#f2f6ff;word-break:break-all">{escaped_token}</p>
      {link_html}
      <p>This token expires in 1 hour and can be used only once.</p>
      <p>If you did not request this reset, you can ignore this email.</p>
    </body></html>
    """
    return "\n".join(text_lines), html_content


def _send_via_brevo(recipient: str, token: str) -> None:
    """Send through Brevo's HTTPS API, which works on Render's free plan."""
    api_key = os.environ.get("BREVO_API_KEY", "").strip()
    sender = os.environ.get("EMAIL_FROM", "").strip()
    sender_name = os.environ.get("EMAIL_FROM_NAME", "C Maths").strip() or "C Maths"
    if not api_key or not sender:
        raise EmailConfigurationError(
            "BREVO_API_KEY and EMAIL_FROM must be configured for Brevo"
        )

    text_content, html_content = _build_password_reset_content(token)
    try:
        response = requests.post(
            "https://api.brevo.com/v3/smtp/email",
            headers={
                "accept": "application/json",
                "api-key": api_key,
                "content-type": "application/json",
            },
            json={
                "sender": {"name": sender_name, "email": sender},
                "to": [{"email": recipient}],
                "subject": "Reset your C Maths password",
                "textContent": text_content,
                "htmlContent": html_content,
                "tags": ["password-reset"],
            },
            timeout=20,
        )
    except requests.RequestException as exc:
        raise EmailDeliveryError("Could not reach the Brevo email API") from exc

    if not 200 <= response.status_code < 300:
        try:
            detail = response.json().get("message", "Unknown Brevo API error")
        except (ValueError, AttributeError):
            detail = "Unknown Brevo API error"
        raise EmailDeliveryError(
            f"Brevo rejected the email (HTTP {response.status_code}): {detail}"
        )


def _send_via_smtp(recipient: str, token: str) -> None:
    """Send using SMTP (requires a paid Render instance)."""
    host = os.environ.get("SMTP_HOST", "smtp.gmail.com").strip()
    username = os.environ.get("SMTP_USERNAME", "").strip()
    password = os.environ.get("SMTP_PASSWORD", "").strip()
    sender = os.environ.get("EMAIL_FROM", username).strip()

    if not host or not username or not password or not sender:
        raise EmailConfigurationError(
            "SMTP_HOST, SMTP_USERNAME, SMTP_PASSWORD, and EMAIL_FROM must be configured"
        )

    try:
        port = int(os.environ.get("SMTP_PORT", "587"))
    except ValueError as exc:
        raise EmailConfigurationError("SMTP_PORT must be a number") from exc

    use_ssl = _env_flag("SMTP_USE_SSL", port == 465)
    use_starttls = _env_flag("SMTP_STARTTLS", not use_ssl)
    text_content, html_content = _build_password_reset_content(token)

    message = EmailMessage()
    message["Subject"] = "Reset your C Maths password"
    message["From"] = sender
    message["To"] = recipient

    message.set_content(text_content)
    message.add_alternative(html_content, subtype="html")

    context = ssl.create_default_context()
    try:
        if use_ssl:
            with smtplib.SMTP_SSL(host, port, timeout=20, context=context) as server:
                server.login(username, password)
                server.send_message(message)
        else:
            with smtplib.SMTP(host, port, timeout=20) as server:
                server.ehlo()
                if use_starttls:
                    server.starttls(context=context)
                    server.ehlo()
                server.login(username, password)
                server.send_message(message)
    except (OSError, smtplib.SMTPException, TimeoutError) as exc:
        raise EmailDeliveryError("The password reset email could not be sent") from exc


def send_password_reset_email(recipient: str, token: str) -> None:
    """Send a password-reset email through the configured provider."""
    configured_provider = os.environ.get("EMAIL_PROVIDER", "").strip().lower()
    provider = configured_provider or (
        "brevo" if os.environ.get("BREVO_API_KEY", "").strip() else "smtp"
    )
    if provider == "brevo":
        _send_via_brevo(recipient, token)
        return
    if provider == "smtp":
        _send_via_smtp(recipient, token)
        return
    raise EmailConfigurationError("EMAIL_PROVIDER must be either 'brevo' or 'smtp'")
