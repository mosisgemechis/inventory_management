"""Pending email-verification one-time codes.

Plaintext codes are never stored: only a salted SHA-256 hash is persisted, with
an expiry, an attempt counter and the last time a code was sent (resend
cooldown).
"""
from datetime import datetime, timezone
import uuid

from sqlalchemy import Column, DateTime, Integer, String, Index

from app.database.session import Base


def _now():
    return datetime.now(timezone.utc)


def _uuid():
    return str(uuid.uuid4())


class EmailVerification(Base):
    __tablename__ = "email_verifications"

    id = Column(String(64), primary_key=True, default=_uuid)
    email = Column(String(255), nullable=False, index=True)
    code_hash = Column(String(128), nullable=False)
    attempts = Column(Integer, default=0, nullable=False)
    created_at = Column(DateTime, default=_now, nullable=False)
    last_sent_at = Column(DateTime, default=_now, nullable=False)
    expires_at = Column(DateTime, nullable=False)

    __table_args__ = (Index("idx_email_verification_email", "email"),)
