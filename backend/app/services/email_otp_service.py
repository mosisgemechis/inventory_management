"""Six-digit email verification codes: issue, resend cooldown and verification.

Codes are 6 numeric digits, hashed at rest, valid for EMAIL_OTP_TTL_MINUTES,
locked after EMAIL_OTP_MAX_ATTEMPTS wrong guesses and renewable once every
EMAIL_OTP_RESEND_COOLDOWN_SECONDS.
"""
import hashlib
import secrets
from datetime import datetime, timedelta, timezone
from typing import Optional, Tuple

from sqlalchemy import func
from sqlalchemy.orm import Session

from app.config.settings import settings
from app.models.email_verification import EmailVerification
from app.models.identity import BackendUser


class OtpError(Exception):
    """Base class for verification-code failures."""


class OtpCooldownError(OtpError):
    def __init__(self, retry_after: int):
        self.retry_after = max(1, int(retry_after))
        super().__init__(
            f"Please wait {self.retry_after} seconds before requesting another code."
        )


class OtpExpiredError(OtpError):
    def __init__(self):
        super().__init__("That code has expired. Request a new one.")


class OtpLockedError(OtpError):
    def __init__(self):
        super().__init__(
            "Too many incorrect attempts. Request a new code to try again."
        )


class OtpInvalidError(OtpError):
    def __init__(self, attempts_remaining: int):
        self.attempts_remaining = max(0, attempts_remaining)
        super().__init__("That code is incorrect. Please check the digits and try again.")


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _as_utc(value: Optional[datetime]) -> Optional[datetime]:
    if value is None:
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value


def _normalize(email: str) -> str:
    return (email or "").strip().lower()


def hash_code(email: str, code: str) -> str:
    payload = f"{settings.JWT_SECRET}\x00{_normalize(email)}\x00{(code or '').strip()}"
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def _latest(db: Session, email: str) -> Optional[EmailVerification]:
    return (
        db.query(EmailVerification)
        .filter(EmailVerification.email == _normalize(email))
        .order_by(EmailVerification.created_at.desc())
        .first()
    )


def _clear(db: Session, email: str) -> None:
    db.query(EmailVerification).filter(
        EmailVerification.email == _normalize(email)
    ).delete(synchronize_session=False)


def issue_otp(db: Session, email: str) -> Tuple[EmailVerification, str]:
    """Creates (or replaces) a code for [email] and returns (record, code)."""
    clean = _normalize(email)
    if not clean:
        raise ValueError("Email address is required.")

    now = _now()
    existing = _latest(db, clean)
    if existing is not None:
        last_sent = _as_utc(existing.last_sent_at) or now
        elapsed = (now - last_sent).total_seconds()
        cooldown = int(settings.EMAIL_OTP_RESEND_COOLDOWN_SECONDS) - int(elapsed)
        if cooldown > 0:
            raise OtpCooldownError(cooldown)

    code = f"{secrets.randbelow(1_000_000):06d}"
    record = existing or EmailVerification(email=clean)
    record.code_hash = hash_code(clean, code)
    record.attempts = 0
    record.created_at = now
    record.last_sent_at = now
    record.expires_at = now + timedelta(minutes=int(settings.EMAIL_OTP_TTL_MINUTES))
    if existing is None:
        db.add(record)
    db.commit()
    db.refresh(record)
    return record, code


def resend_available_in(db: Session, email: str) -> int:
    """Seconds until another code may be requested (0 when allowed)."""
    record = _latest(db, email)
    if record is None:
        return 0
    last_sent = _as_utc(record.last_sent_at) or _now()
    remaining = int(settings.EMAIL_OTP_RESEND_COOLDOWN_SECONDS) - int(
        (_now() - last_sent).total_seconds()
    )
    return max(0, remaining)


def verify_otp(db: Session, email: str, code: str) -> None:
    """Validates [code] for [email], marking matching users verified on success.

    Raises OtpExpiredError, OtpLockedError or OtpInvalidError on failure.
    """
    clean = _normalize(email)
    record = _latest(db, clean)
    if record is None:
        raise OtpExpiredError()

    expires_at = _as_utc(record.expires_at)
    if expires_at is None or expires_at < _now():
        _clear(db, clean)
        db.commit()
        raise OtpExpiredError()

    max_attempts = int(settings.EMAIL_OTP_MAX_ATTEMPTS)
    if record.attempts >= max_attempts:
        raise OtpLockedError()

    if not secrets.compare_digest(record.code_hash, hash_code(clean, (code or "").strip())):
        record.attempts += 1
        remaining = max_attempts - record.attempts
        db.commit()
        if remaining <= 0:
            raise OtpLockedError()
        raise OtpInvalidError(remaining)

    db.query(BackendUser).filter(
        func.lower(BackendUser.email) == clean
    ).update({"is_email_verified": True}, synchronize_session=False)
    db.delete(record)
    db.commit()
