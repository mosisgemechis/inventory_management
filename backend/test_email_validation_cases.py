"""Backend enforcement for the requested email validation cases.

Run from the backend folder:
    python -m pytest test_email_validation_cases.py -q
"""
import sys
from pathlib import Path

import pytest
from pydantic import ValidationError

sys.path.insert(0, str(Path(__file__).resolve().parent))

from app.schemas.auth import BusinessRegisterRequest  # noqa: E402

BASE = dict(
    business_name="GM Hardware",
    password="Password123!",
    device_uuid="dev-email-cases",
    username="gm_owner",
)


def _model(email: str) -> BusinessRegisterRequest:
    return BusinessRegisterRequest(email=email, **BASE)


@pytest.mark.parametrize(
    "email",
    [
        "test@gmail.com",
        "test.email@gmail.com",
        "  test@gmail.com  ",
        "test+orders@gmail.com",
    ],
)
def test_valid_emails_are_accepted(email):
    model = _model(email)
    # Surrounding whitespace is removed before storage.
    assert model.email == email.strip().lower()


@pytest.mark.parametrize(
    "email",
    [
        "test@gmail",
        "test@",
        "@gmail.com",
        "test@@gmail.com",
        "test gmail@gmail.com",
        "",
        "test@gmail..com",
        ".test@gmail.com",
    ],
)
def test_invalid_emails_are_rejected(email):
    with pytest.raises(ValidationError):
        _model(email)
