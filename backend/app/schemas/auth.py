import re
from typing import Any, Dict, List, Optional
from pydantic import BaseModel, EmailStr, Field, field_validator


# ─── Email / identifier validation ────────────────────────────────────────────
#
# Requests previously declared `email: str`, so any malformed address that got
# past the Flutter client was stored and used for login lookups. These rules
# mirror lib/core/utils/email_validator.dart: dot-atom local part, DNS-shaped
# domain labels, 2-63 character alphabetic (or punycode) extension.

_EMAIL_LOCAL_PATTERN = re.compile(r"^[A-Za-z0-9!#$%&'*+/=?^_`{|}~.-]+$")
_EMAIL_LABEL_PATTERN = re.compile(r"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$")
_EMAIL_TLD_PATTERN = re.compile(r"^(?:[A-Za-z]{2,63}|xn--[A-Za-z0-9-]{2,59})$")
_WHITESPACE_PATTERN = re.compile(r"\s")


def normalize_email(value: str) -> str:
    """Trims, validates and lower-cases an email address.

    Raises ValueError so Pydantic reports it as a 422 field error on the
    offending request, which the Flutter client already renders per field.
    """
    text = (value or "").strip()
    if not text:
        raise ValueError("Email address is required.")
    if len(text) > 254:
        raise ValueError("Email address is too long.")
    if _WHITESPACE_PATTERN.search(text):
        raise ValueError("Email addresses cannot contain spaces.")

    parts = text.split("@")
    if len(parts) != 2:
        raise ValueError('Email must contain a single "@" symbol.')

    local, domain = parts
    if not local:
        raise ValueError('Email must include a name before "@".')
    if len(local) > 64:
        raise ValueError('The part before "@" is too long.')
    if local.startswith(".") or local.endswith(".") or ".." in local:
        raise ValueError("Dots in the email name cannot be first, last or doubled.")
    if not _EMAIL_LOCAL_PATTERN.fullmatch(local):
        raise ValueError("Email contains characters that are not allowed.")

    if not domain:
        raise ValueError('Email must include a domain after "@".')
    if domain.startswith(".") or domain.endswith(".") or ".." in domain:
        raise ValueError("Email domain has an invalid dot.")

    labels = domain.split(".")
    if len(labels) < 2:
        raise ValueError("Email domain needs an extension, e.g. name@example.com.")
    for label in labels:
        if not _EMAIL_LABEL_PATTERN.fullmatch(label):
            raise ValueError("Email domain is not valid.")
    if not _EMAIL_TLD_PATTERN.fullmatch(labels[-1]):
        raise ValueError("Email domain extension is not valid.")

    return text.lower()


# ─── Business Registration ────────────────────────────────────────────────────

class BusinessRegisterRequest(BaseModel):
    business_name: str = Field(..., min_length=2, max_length=255)
    email: str = Field(..., description="Admin owner email")
    password: str = Field(..., min_length=8, description="Admin owner password")
    phone: Optional[str] = None
    subscription_plan: str = "free"
    business_id: Optional[str] = None
    user_id: Optional[str] = None
    username: Optional[str] = None
    full_name: Optional[str] = None

    # Proof that the signup email code was verified (see /auth/verify-email-otp).
    # Optional so older clients and offline retries still register; those
    # accounts are created unverified and receive a fresh code.
    email_verification_token: Optional[str] = None

    # Device identifies the first device registering this business
    device_uuid: str = Field(..., description="Stable device UUID from DeviceIdService")
    device_name: Optional[str] = None
    platform: Optional[str] = None  # windows | android | ios | web

    @field_validator("email")
    @classmethod
    def _validate_email(cls, value: str) -> str:
        return normalize_email(value)


class BusinessRegisterResponse(BaseModel):
    business_id: str
    user_id: str
    device_id: str
    branch_id: str
    email_verified: bool = False
    verification_required: bool = False
    otp_sent: bool = False
    message: str = "Business registered successfully."


# ─── Auth Login ───────────────────────────────────────────────────────────────

class LoginRequest(BaseModel):
    email: str
    password: str
    device_uuid: str = Field(..., description="Stable device UUID from DeviceIdService")
    device_name: Optional[str] = None
    platform: Optional[str] = None
    business_id: Optional[str] = None

    @field_validator("email")
    @classmethod
    def _validate_identifier(cls, value: str) -> str:
        """Sign-in accepts an email *or* a username.

        Anything containing "@" must be a well-formed address; plain text is
        treated as a username so existing username logins keep working.
        """
        text = (value or "").strip()
        if not text:
            raise ValueError("Username or email is required.")
        if "@" in text:
            return normalize_email(text)
        return text.lower()


class OAuthGoogleRequest(BaseModel):
    id_token: str = Field(..., description="Google OAuth ID Token or Access Token")
    email: str
    name: Optional[str] = None
    google_id: str
    device_uuid: str
    device_name: Optional[str] = None
    platform: Optional[str] = None


class OAuthAppleRequest(BaseModel):
    id_token: str = Field(..., description="Apple OAuth ID Token")
    email: str
    name: Optional[str] = None
    apple_id: str
    device_uuid: str
    device_name: Optional[str] = None
    platform: Optional[str] = None


class UserIdentity(BaseModel):
    id: str
    business_id: str
    name: str
    username: str
    email: str
    role: str
    branch_id: Optional[str] = "main"
    permissions: Optional[Any] = None
    oauth_provider: Optional[str] = None
    oauth_id: Optional[str] = None
    email_verified: bool = False


class BusinessInfo(BaseModel):
    id: str
    name: str
    email: str
    subscription_plan: str
    currency: Optional[str] = None
    country: Optional[str] = None
    business_type: Optional[str] = None
    onboarding_completed: bool = True


class DeviceInfo(BaseModel):
    id: str
    device_uuid: str
    device_name: Optional[str]
    platform: Optional[str]


class LoginResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    user: UserIdentity
    business: BusinessInfo
    device: DeviceInfo
    is_new_account: bool = False
    onboarding_completed: bool = True


class CompleteProfileRequest(BaseModel):
    business_name: str = Field(..., min_length=2, max_length=255)
    business_type: str = Field(..., min_length=2, max_length=50)
    currency: str = Field(..., min_length=2, max_length=10)
    country: str = Field(..., min_length=2, max_length=100)
    display_name: Optional[str] = Field(None, max_length=255)


# ─── Token Refresh ────────────────────────────────────────────────────────────

class TokenRefreshRequest(BaseModel):
    refresh_token: str
    device_uuid: Optional[str] = None


class TokenRefreshResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"


# ─── Logout ───────────────────────────────────────────────────────────────────

class LogoutRequest(BaseModel):
    refresh_token: str


# ─── Device Registration ──────────────────────────────────────────────────────

class DeviceRegisterRequest(BaseModel):
    business_id: str
    user_id: str
    device_uuid: str
    device_name: Optional[str] = None
    platform: Optional[str] = None


class DeviceHeartbeatRequest(BaseModel):
    device_uuid: str


# ─── Password Change ──────────────────────────────────────────────────────────

class ChangePasswordRequest(BaseModel):
    old_password: str
    new_password: str = Field(..., min_length=8)



class SetPasswordRequest(BaseModel):
    username: str = Field(..., min_length=3, max_length=64)
    password: str = Field(..., min_length=8, max_length=128)


class SecurityMethodsResponse(BaseModel):
    google_connected: bool
    google_email: Optional[str] = None
    account_email: Optional[str] = None
    username: Optional[str] = None
    password_configured: bool = False
    recovery_email: Optional[str] = None
    recovery_email_verified: bool = False


class RecoveryEmailRequest(BaseModel):
    email: str

    @field_validator("email")
    @classmethod
    def _validate_email(cls, value: str) -> str:
        return normalize_email(value)


class RecoveryEmailVerifyRequest(BaseModel):
    code: str = Field(..., min_length=6, max_length=6)


# ─── Signup email verification (6-digit OTP) ─────────────────────────────────

class SendVerificationOtpRequest(BaseModel):
    email: str

    @field_validator("email")
    @classmethod
    def _validate_email(cls, value: str) -> str:
        return normalize_email(value)


class VerifyEmailOtpRequest(BaseModel):
    email: str
    code: str = Field(..., pattern=r"^\d{6}$", description="6-digit code")

    @field_validator("email")
    @classmethod
    def _validate_email(cls, value: str) -> str:
        return normalize_email(value)


class VerifyEmailOtpResponse(BaseModel):
    verified: bool = True
    email: str
    verification_token: str
    expires_in: int = 1800


class RecoveryRequest(BaseModel):
    identifier: str


class RecoveryConfirmRequest(BaseModel):
    token: str
    new_password: str = Field(..., min_length=8, max_length=128)


class DeletionVerifyRequest(BaseModel):
    password: Optional[str] = None
    google_id_token: Optional[str] = None


class DeletionConfirmRequest(BaseModel):
    deletion_token: str
    confirmation: str


class UsernameUpdateRequest(BaseModel):
    username: str = Field(..., min_length=3, max_length=64)


class TransferOwnerRequest(BaseModel):
    new_owner_id: str


class CreateAdminRequest(BaseModel):
    name: str = Field(..., min_length=1, max_length=120)
    username: str = Field(..., min_length=3, max_length=64)
    email: str
    password: str

    @field_validator("email")
    @classmethod
    def _validate_email(cls, value: str) -> str:
        return normalize_email(value)
