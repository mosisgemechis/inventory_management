"""Backend email-format validation tests (Bug #001).

These exercise the Pydantic schemas directly, so they need no running server or
database. Run with:  python -m pytest backend/test_email_schema_validation.py
"""
import sys
from pathlib import Path

import pytest
from pydantic import ValidationError

sys.path.insert(0, str(Path(__file__).resolve().parent))

from app.schemas.auth import (  # noqa: E402
    BusinessRegisterRequest,
    CreateAdminRequest,
    LoginRequest,
    RecoveryEmailRequest,
)

REGISTER_BASE = dict(
    business_name="GM Hardware",
    password="Password123!",
    device_uuid="dev-email-validation",
    username="gm_owner",
)


def _register(email):
    return BusinessRegisterRequest(email=email, **REGISTER_BASE)


@pytest.mark.parametrize(
    "email",
    [
        "user@example.com",
        "first.last@example.com",
        "user+tag@example.com",
        "user@mail.example.com",
        "user@a.b.example.co.uk",
        "user@example.technology",  # old client regex rejected >4 char TLDs
        "user@example.travel",
        "  user@example.com  ",  # trimmed, not rejected
    ],
)
def test_valid_addresses_are_accepted(email):
    assert _register(email).email == email.strip().lower()


@pytest.mark.parametrize(
    "email",
    [
        "user@example",  # missing extension
        "userexample.com",  # missing @
        "user@@example.com",  # multiple @
        "a@b@c.com",
        "user name@example.com",  # spaces
        "user@exa mple.com",
        "",  # empty
        "   ",
        ".user@example.com",
        "user.@example.com",
        "us..er@example.com",
        "user@-example.com",
        "user@example-.com",
        "user@example..com",
        "user@example.1a",
    ],
)
def test_malformed_addresses_are_rejected(email):
    with pytest.raises(ValidationError) as err:
        _register(email)
    assert "email" in str(err.value)


def test_register_normalizes_case():
    assert _register("Owner@Example.COM").email == "owner@example.com"


def test_login_allows_username_but_rejects_malformed_email():
    assert LoginRequest(
        email="cashier_1", password="x", device_uuid="d"
    ).email == "cashier_1"
    with pytest.raises(ValidationError):
        LoginRequest(email="bad@@mail.com", password="x", device_uuid="d")


def test_login_requires_an_identifier():
    with pytest.raises(ValidationError):
        LoginRequest(email="  ", password="x", device_uuid="d")


def test_create_admin_rejects_malformed_email():
    with pytest.raises(ValidationError):
        CreateAdminRequest(name="A", username="admin2", email="nope", password="x")
    assert (
        CreateAdminRequest(
            name="A", username="admin2", email="ok@example.com", password="x"
        ).email
        == "ok@example.com"
    )


def test_recovery_email_is_validated():
    with pytest.raises(ValidationError):
        RecoveryEmailRequest(email="not-an-email")
    assert (
        RecoveryEmailRequest(email="Backup@Example.com").email
        == "backup@example.com"
    )
