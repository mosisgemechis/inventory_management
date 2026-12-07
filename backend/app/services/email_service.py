"""Transactional email delivery.

Uses SMTP when SMTP_HOST is configured (SMTP_PORT / SMTP_USER / SMTP_PASSWORD /
SMTP_FROM), otherwise falls back to Resend (RESEND_API_KEY) and finally to the
development console log. Credentials are read from the environment and never
logged or returned in API responses.
"""

import logging
import smtplib
from email.message import EmailMessage
from typing import Optional

from ..config.settings import settings

logger = logging.getLogger(__name__)
_last_test_mode_block = False

try:  # pragma: no cover - import guard for deployments without the SDK
    import resend
except Exception:  # pragma: no cover
    resend = None


def smtp_is_configured() -> bool:
    return bool((settings.SMTP_HOST or "").strip())


def is_configured() -> bool:
    if smtp_is_configured():
        return True
    return bool((settings.RESEND_API_KEY or "").strip()) and resend is not None


def last_delivery_blocked_by_test_mode() -> bool:
    return _last_test_mode_block


def _send_via_smtp(to: str, subject: str, html: str) -> bool:
    message = EmailMessage()
    message["From"] = (settings.SMTP_FROM or settings.SMTP_USER or "").strip()
    message["To"] = to
    message["Subject"] = subject
    message.set_content("Open this email in an HTML-capable client to read it.")
    message.add_alternative(html, subtype="html")

    port = int(settings.SMTP_PORT or 587)
    if port == 465:
        server = smtplib.SMTP_SSL(settings.SMTP_HOST.strip(), port, timeout=8)
    else:
        server = smtplib.SMTP(settings.SMTP_HOST.strip(), port, timeout=8)
    try:
        server.ehlo()
        if port != 465 and (settings.SMTP_USER or "").strip():
            try:
                server.starttls()
                server.ehlo()
            except smtplib.SMTPException:
                # Some relays accept plain SMTP on an internal network.
                pass
        if (settings.SMTP_USER or "").strip():
            server.login(settings.SMTP_USER.strip(), settings.SMTP_PASSWORD or "")
        server.send_message(message)
        logger.info("Email sent to %s via SMTP", to)
        return True
    finally:
        try:
            server.quit()
        except Exception:  # pragma: no cover - best-effort close
            pass


def send_email(to: str, subject: str, html: str) -> bool:
    """Sends one email. Returns False (never raises) when delivery fails."""
    global _last_test_mode_block
    _last_test_mode_block = False
    if smtp_is_configured():
        try:
            return _send_via_smtp(to, subject, html)
        except Exception as exc:  # network, auth, validation
            logger.warning("SMTP delivery to %s failed: %s", to, exc)
            return False

    if not is_configured():
        logger.warning("Email not sent: SMTP_HOST and RESEND_API_KEY are not configured.")
        return False

    resend.api_key = settings.RESEND_API_KEY.strip()
    try:
        # The Resend SDK posts without a timeout, so a slow connection could
        # stall a signup request for a minute. Call the API directly with a
        # hard deadline instead.
        import httpx

        response = httpx.post(
            "https://api.resend.com/emails",
            headers={
                "Authorization": f"Bearer {resend.api_key}",
                "Content-Type": "application/json",
            },
            json={
                "from": settings.EMAIL_FROM,
                "to": [to],
                "subject": subject,
                "html": html,
            },
            timeout=10.0,
        )
        if response.status_code >= 400:
            raise RuntimeError(
                f"Resend HTTP {response.status_code}: {response.text[:200]}"
            )
        logger.info("Email sent to %s", to)
        return True
    except Exception as exc:  # network, auth, validation, rate limits
        text = str(exc).lower()
        if "own email address" in text or "verify a domain" in text:
            _last_test_mode_block = True
        logger.warning("Email delivery to %s failed: %s", to, exc)
        return False


def _layout(title: str, body: str, code: Optional[str] = None) -> str:
    code_block = (
        f'<div style="margin:24px 0;padding:16px;background:#F4F6FB;'
        f'border-radius:12px;text-align:center;font-size:28px;'
        f'letter-spacing:6px;font-weight:700;color:#1E2A44;">{code}</div>'
        if code
        else ""
    )
    return f"""\
<div style="font-family:Segoe UI,Helvetica,Arial,sans-serif;background:#F7F8FC;padding:32px;">
  <div style="max-width:520px;margin:0 auto;background:#FFFFFF;border-radius:16px;padding:32px;">
    <h2 style="margin:0 0 16px;color:#1E2A44;font-size:20px;">{title}</h2>
    {code_block}
    {body}
    <p style="margin-top:28px;font-size:12px;color:#7A869A;">
      GM Inventory Everywhere &middot; This message was sent because of activity on your account.
      If this wasn't you, you can ignore this email.
    </p>
  </div>
</div>"""


def send_verification_code(to: str, code: str) -> bool:
    return send_email(
        to,
        "Your GM Inventory Everywhere recovery email code",
        _layout(
            "Verify your recovery email",
            "<p style='color:#3D4A5C;font-size:14px;line-height:1.6;'>"
            "Enter this code in GM Inventory Everywhere to confirm this address as your "
            "recovery email. It expires in 15 minutes and can be used once.</p>",
            code,
        ),
    )


def send_email_verification_otp(to: str, code: str) -> bool:
    """Sends the signup email-verification code.

    With no SMTP/Resend configuration the code is written to the console so a
    developer can finish signup locally; it is never returned by the API in
    production.
    """
    if not is_configured():
        logger.warning(
            "SMTP not configured. Email verification code for %s is %s (development only).",
            to,
            code,
        )
        print(f"[EMAIL OTP DEV] {to} -> {code}")
        return False
    return send_email(
        to,
        "Your GM Inventory Everywhere verification code",
        _layout(
            "Verify your email address",
            "<p style='color:#3D4A5C;font-size:14px;line-height:1.6;'>"
            "Enter this 6-digit code in GM Inventory Everywhere to finish creating "
            "your account. It expires in 10 minutes and can be used once.</p>",
            code,
        ),
    )


def send_recovery_token(to: str, token: str) -> bool:
    return send_email(
        to,
        "Reset your GM Inventory Everywhere password",
        _layout(
            "Password recovery",
            "<p style='color:#3D4A5C;font-size:14px;line-height:1.6;'>"
            "Enter this code in GM Inventory Everywhere to set a new password. It expires "
            "in 15 minutes and works once. Your Google sign-in and your shop "
            "data are not affected.</p>",
            token,
        ),
    )
