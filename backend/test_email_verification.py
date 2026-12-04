"""Tests for email-domain (MX) checks and the 6-digit signup OTP flow."""
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

import dns.exception
import dns.resolver
import pytest
from fastapi import HTTPException
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

sys.path.insert(0, str(Path(__file__).resolve().parent))

from app.config.settings import settings  # noqa: E402
from app.database.session import Base  # noqa: E402
from app.models import email_verification  # noqa: F401,E402
from app.models import identity  # noqa: F401,E402
from app.models.email_verification import EmailVerification  # noqa: E402
from app.models.identity import BackendUser, Business  # noqa: E402
from app.routes import auth as auth_routes  # noqa: E402
from app.schemas.auth import (  # noqa: E402
    BusinessRegisterRequest,
    LoginRequest,
    SendVerificationOtpRequest,
    VerifyEmailOtpRequest,
)
from app.services import (  # noqa: E402
    auth_service,
    dns_service,
    email_otp_service,
    email_service,
)

UTC = timezone.utc


@pytest.fixture()
def db():
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine)
    session = sessionmaker(bind=engine)()
    try:
        yield session
    finally:
        session.close()


@pytest.fixture(autouse=True)
def _clean_dns_cache():
    dns_service.clear_cache()
    yield
    dns_service.clear_cache()


def _raise(exc):
    def _raiser(*_args, **_kwargs):
        raise exc

    return _raiser


class _NoAnswerResolver:
    def resolve(self, *_args, **_kwargs):
        raise dns.resolver.NoAnswer()


# ─── DNS / MX checks ─────────────────────────────────────────────────────────


def test_valid_domain_with_mx_records_passes(monkeypatch):
    monkeypatch.setattr(dns_service, "_lookup_mx", lambda domain: ["mx1.example.com."])
    monkeypatch.setattr(dns_service, "_lookup_addresses", lambda domain: [])
    dns_service.validate_email_domain("owner@example.com")  # no raise


def test_domain_without_mx_but_with_a_record_passes(monkeypatch):
    monkeypatch.setattr(dns_service, "_lookup_mx", _raise(dns.resolver.NoAnswer()))
    monkeypatch.setattr(
        dns_service, "_lookup_addresses", lambda domain: ["192.0.2.10"]
    )
    dns_service.validate_email_domain("owner@small-shop.example")  # no raise


def test_null_mx_is_rejected(monkeypatch):
    monkeypatch.setattr(dns_service, "_lookup_mx", lambda domain: ["."])
    monkeypatch.setattr(dns_service, "_lookup_addresses", lambda domain: [])
    monkeypatch.setattr(dns_service, "_resolver", lambda timeout: _NoAnswerResolver())

    with pytest.raises(dns_service.EmailDomainError) as err:
        dns_service.validate_email_domain("owner@no-mail.example")
    assert "cannot receive emails" in str(err.value)


def test_domain_without_mail_servers_is_rejected(monkeypatch):
    monkeypatch.setattr(dns_service, "_lookup_mx", _raise(dns.resolver.NoAnswer()))
    monkeypatch.setattr(dns_service, "_lookup_addresses", lambda domain: [])
    monkeypatch.setattr(dns_service, "_resolver", lambda timeout: _NoAnswerResolver())

    with pytest.raises(dns_service.EmailDomainError) as err:
        dns_service.validate_email_domain("owner@parked-domain.example")
    assert "cannot receive emails" in str(err.value)


def test_non_existent_domain_is_rejected_with_typo_suggestion(monkeypatch):
    monkeypatch.setattr(dns_service, "_lookup_mx", _raise(dns.resolver.NXDOMAIN()))
    monkeypatch.setattr(
        dns_service, "_lookup_addresses", _raise(dns.resolver.NXDOMAIN())
    )

    with pytest.raises(dns_service.EmailDomainError) as err:
        dns_service.validate_email_domain("owner@gmial.com")
    message = str(err.value)
    assert "does not exist" in message
    assert "gmail.com" in message


def test_dns_timeout_is_reported_without_stalling(monkeypatch):
    monkeypatch.setattr(dns_service, "_lookup_mx", _raise(dns.exception.Timeout()))

    with pytest.raises(dns_service.EmailDomainError) as err:
        dns_service.validate_email_domain("owner@slow-domain.example")
    assert "could not verify" in str(err.value)


def test_lookup_results_are_cached(monkeypatch):
    calls = {"count": 0}

    def fake_mx(domain):
        calls["count"] += 1
        return ["mx.example.com."]

    monkeypatch.setattr(dns_service, "_lookup_mx", fake_mx)

    dns_service.validate_email_domain("first@cached.example")
    dns_service.validate_email_domain("second@cached.example")
    assert calls["count"] == 1


def test_register_rejects_undeliverable_domain(db, monkeypatch):
    monkeypatch.setattr(dns_service, "_lookup_mx", _raise(dns.resolver.NXDOMAIN()))
    monkeypatch.setattr(
        dns_service, "_lookup_addresses", _raise(dns.resolver.NXDOMAIN())
    )
    payload = BusinessRegisterRequest(
        business_name="Fake Domain Shop",
        email="owner@not-a-real-domain-xyz.test",
        password="Password123!",
        device_uuid="device-fake-domain",
        username="fake_domain_owner",
    )

    with pytest.raises(HTTPException) as err:
        auth_routes.register_business(payload, db)
    assert err.value.status_code == 422
    assert "Email domain" in err.value.detail
    assert db.query(Business).count() == 0
    assert db.query(BackendUser).count() == 0


def test_login_is_never_dns_checked(db, monkeypatch):
    def _explode(_email):
        raise AssertionError("login must not perform DNS lookups")

    monkeypatch.setattr(dns_service, "validate_email_domain", _explode)
    payload = LoginRequest(
        email="ghost@does-not-exist.example", password="x", device_uuid="d"
    )
    with pytest.raises(HTTPException) as err:
        auth_routes.login(payload, db)
    assert err.value.status_code == 401


# ─── OTP issue / cooldown ────────────────────────────────────────────────────


def test_otp_is_six_digits_and_stored_hashed(db):
    record, code = email_otp_service.issue_otp(db, "Owner@Example.com")

    assert len(code) == 6 and code.isdigit()
    assert record.email == "owner@example.com"
    assert record.code_hash != code
    assert len(record.code_hash) == 64
    stored = db.query(EmailVerification).filter_by(email="owner@example.com").one()
    assert stored.code_hash == email_otp_service.hash_code("owner@example.com", code)


def test_resend_is_blocked_during_cooldown_then_allowed(db):
    record, _code = email_otp_service.issue_otp(db, "owner@example.com")

    with pytest.raises(email_otp_service.OtpCooldownError) as err:
        email_otp_service.issue_otp(db, "owner@example.com")
    assert 0 < err.value.retry_after <= 60

    record.last_sent_at = datetime.now(UTC) - timedelta(
        seconds=int(settings.EMAIL_OTP_RESEND_COOLDOWN_SECONDS) + 1
    )
    db.commit()

    _new_record, new_code = email_otp_service.issue_otp(db, "owner@example.com")
    assert len(new_code) == 6
    assert db.query(EmailVerification).count() == 1


# ─── OTP verification ────────────────────────────────────────────────────────


def _make_user(db, email="owner@example.com") -> BackendUser:
    biz = Business(id="biz-1", name="Shop", email=email, password_hash="x")
    db.add(biz)
    user = BackendUser(
        id="user-1",
        business_id=biz.id,
        name="Owner",
        username="owner",
        email=email,
        password_hash="x",
        role="admin",
        is_email_verified=False,
    )
    db.add(user)
    db.commit()
    return user


def test_successful_verification_marks_user_and_clears_code(db):
    user = _make_user(db)
    _record, code = email_otp_service.issue_otp(db, user.email)

    email_otp_service.verify_otp(db, user.email, code)

    db.refresh(user)
    assert user.is_email_verified is True
    assert db.query(EmailVerification).count() == 0


def test_expired_code_is_rejected(db):
    _record, code = email_otp_service.issue_otp(db, "owner@example.com")
    record = db.query(EmailVerification).one()
    record.expires_at = datetime.now(UTC) - timedelta(seconds=1)
    db.commit()

    with pytest.raises(email_otp_service.OtpExpiredError):
        email_otp_service.verify_otp(db, "owner@example.com", code)
    assert db.query(EmailVerification).count() == 0


def test_five_wrong_attempts_lock_the_code(db):
    _make_user(db)
    _record, code = email_otp_service.issue_otp(db, "owner@example.com")
    wrong = "000000" if code != "000000" else "111111"

    for attempt in range(1, int(settings.EMAIL_OTP_MAX_ATTEMPTS)):
        with pytest.raises(email_otp_service.OtpInvalidError):
            email_otp_service.verify_otp(db, "owner@example.com", wrong)
        assert db.query(EmailVerification).one().attempts == attempt

    with pytest.raises(email_otp_service.OtpLockedError):
        email_otp_service.verify_otp(db, "owner@example.com", wrong)

    # Even the correct code no longer works after lockout.
    with pytest.raises(email_otp_service.OtpLockedError):
        email_otp_service.verify_otp(db, "owner@example.com", code)


def test_resend_after_lockout_resets_attempts(db):
    _record, _code = email_otp_service.issue_otp(db, "owner@example.com")
    record = db.query(EmailVerification).one()
    record.attempts = int(settings.EMAIL_OTP_MAX_ATTEMPTS)
    record.last_sent_at = datetime.now(UTC) - timedelta(
        seconds=int(settings.EMAIL_OTP_RESEND_COOLDOWN_SECONDS) + 1
    )
    db.commit()

    _new_record, new_code = email_otp_service.issue_otp(db, "owner@example.com")
    email_otp_service.verify_otp(db, "owner@example.com", new_code)  # no raise


# ─── Endpoint flow ───────────────────────────────────────────────────────────


def _stub_delivery(monkeypatch, delivered: bool = False):
    monkeypatch.setattr(
        email_service, "send_email_verification_otp", lambda _to, _code: delivered
    )
    monkeypatch.setattr(dns_service, "validate_email_domain", lambda _email: None)


def test_send_and_verify_endpoints_issue_usable_token(db, monkeypatch):
    _stub_delivery(monkeypatch)

    sent = auth_routes.send_verification_otp(
        SendVerificationOtpRequest(email="Owner@Example.com"), db
    )
    assert sent["sent"] is True
    assert sent["email"] == "owner@example.com"
    # Development fallback (no SMTP) exposes the code for local testing.
    code = sent["debug_code"]
    assert code.isdigit() and len(code) == 6

    result = auth_routes.verify_email_otp(
        VerifyEmailOtpRequest(email="owner@example.com", code=code), db
    )
    assert result.verified is True
    assert (
        auth_service.decode_email_verification_token(result.verification_token)
        == "owner@example.com"
    )
    assert auth_service.email_verification_token_matches(
        result.verification_token, "OWNER@example.com"
    )
    assert not auth_service.email_verification_token_matches(
        result.verification_token, "other@example.com"
    )


def test_wrong_code_returns_400_via_endpoint(db, monkeypatch):
    _stub_delivery(monkeypatch)

    sent = auth_routes.send_verification_otp(
        SendVerificationOtpRequest(email="owner@example.com"), db
    )
    wrong = "000000" if sent["debug_code"] != "000000" else "111111"

    with pytest.raises(HTTPException) as err:
        auth_routes.verify_email_otp(
            VerifyEmailOtpRequest(email="owner@example.com", code=wrong), db
        )
    assert err.value.status_code == 400
    assert "incorrect" in err.value.detail.lower()


def test_registration_with_verification_token_creates_verified_account(
    db, monkeypatch
):
    monkeypatch.setattr(dns_service, "validate_email_domain", lambda _email: None)
    token = auth_service.create_email_verification_token("owner@example.com")
    payload = BusinessRegisterRequest(
        business_name="Verified Shop",
        email="owner@example.com",
        password="Password123!",
        device_uuid="device-verified",
        username="verified_owner",
        email_verification_token=token,
    )

    response = auth_routes.register_business(payload, db)

    assert response.email_verified is True
    assert response.verification_required is False
    user = db.query(BackendUser).one()
    assert user.is_email_verified is True


def test_registration_without_token_creates_unverified_account_and_sends_code(
    db, monkeypatch
):
    sent_codes = []

    def fake_send(_to, code):
        sent_codes.append(code)
        return False

    monkeypatch.setattr(dns_service, "validate_email_domain", lambda _email: None)
    monkeypatch.setattr(email_service, "send_email_verification_otp", fake_send)
    payload = BusinessRegisterRequest(
        business_name="Unverified Shop",
        email="owner@example.com",
        password="Password123!",
        device_uuid="device-unverified",
        username="unverified_owner",
    )

    response = auth_routes.register_business(payload, db)

    assert response.verification_required is True
    assert response.email_verified is False
    assert response.otp_sent is True
    assert len(sent_codes) == 1 and sent_codes[0].isdigit()
    user = db.query(BackendUser).one()
    assert user.is_email_verified is False
