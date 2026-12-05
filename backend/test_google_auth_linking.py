import os
from unittest.mock import patch

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

os.environ.setdefault("JWT_SECRET_KEY", "test-secret-key-for-google-auth")

from app.config.settings import settings
from app.database.session import Base, get_db
from app.main import app
from app.models.identity import BackendUser, Business
from app.services import identity_service
from app.routes import auth as auth_routes


@pytest.fixture()
def client_and_session():
    # The login route rate-limits globally; a test module must not inherit
    # attempts from the previous test.
    auth_routes._security_attempts.clear()
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
    Base.metadata.create_all(bind=engine)

    def override_get_db():
        db = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = override_get_db
    with TestClient(app) as client:
        yield client, TestingSessionLocal
    app.dependency_overrides.clear()
    Base.metadata.drop_all(bind=engine)


def _google_payload(email="owner@example.com"):
    return {
        "id_token": "fake.jwt.token",
        "google_id": "google-sub-123",
        "email": email,
        "name": "Owner Name",
        "device_uuid": "device-uuid-1",
        "device_name": "Pixel",
        "platform": "android",
    }


def test_google_signin_links_existing_password_account(client_and_session):
    client, SessionLocal = client_and_session
    db = SessionLocal()
    biz = identity_service.create_business(db, name="Shop One", email="owner@example.com", plain_password="Password1!")
    user = identity_service.create_admin_user(db, biz.id, "Owner", "owner@example.com", "Password1!")
    db.commit()
    user_id = user.id
    db.close()

    claims = {"sub": "google-sub-123", "email": "owner@example.com", "email_verified": True, "name": "Owner"}
    with patch.object(settings, "GOOGLE_CLIENT_ID", "test-client-id"), \
         patch("app.routes.auth.verify_google_id_token", return_value=claims):
        resp = client.post("/auth/google", json=_google_payload())

    assert resp.status_code == 200, resp.text
    data = resp.json()
    assert data["user"]["id"] == user_id
    assert data["user"]["oauth_provider"] == "google"
    assert data["user"]["oauth_id"] == "google-sub-123"


def test_google_signin_releases_inactive_business_email_case_insensitive(client_and_session):
    client, SessionLocal = client_and_session
    db = SessionLocal()
    biz = identity_service.create_business(db, name="Old Shop", email="Owner@Example.com", plain_password="Password1!")
    biz.is_active = False
    db.commit()
    db.close()

    claims = {"sub": "google-sub-456", "email": "owner@example.com", "email_verified": True, "name": "Owner"}
    with patch.object(settings, "GOOGLE_CLIENT_ID", "test-client-id"), \
         patch("app.routes.auth.verify_google_id_token", return_value=claims):
        resp = client.post("/auth/google", json=_google_payload())

    assert resp.status_code == 200, resp.text
    assert resp.json()["is_new_account"] is True


def test_google_signin_attaches_to_orphaned_active_business(client_and_session):
    client, SessionLocal = client_and_session
    db = SessionLocal()
    biz = identity_service.create_business(db, name="Orphan Shop", email="owner@example.com", plain_password="Password1!")
    db.commit()
    biz_id = biz.id
    db.close()

    claims = {"sub": "google-sub-789", "email": "owner@example.com", "email_verified": True, "name": "Owner"}
    with patch.object(settings, "GOOGLE_CLIENT_ID", "test-client-id"), \
         patch("app.routes.auth.verify_google_id_token", return_value=claims):
        resp = client.post("/auth/google", json=_google_payload())

    assert resp.status_code == 200, resp.text
    assert resp.json()["business"]["id"] == biz_id


def test_google_signin_rejects_unverified_email_for_existing_account(client_and_session):
    client, SessionLocal = client_and_session
    db = SessionLocal()
    biz = identity_service.create_business(db, name="Shop Two", email="owner@example.com", plain_password="Password1!")
    identity_service.create_admin_user(db, biz.id, "Owner", "owner@example.com", "Password1!")
    db.commit()
    db.close()

    claims = {"sub": "google-sub-999", "email": "owner@example.com", "email_verified": False, "name": "Owner"}
    with patch.object(settings, "GOOGLE_CLIENT_ID", "test-client-id"), \
         patch("app.routes.auth.verify_google_id_token", return_value=claims):
        resp = client.post("/auth/google", json=_google_payload())

    assert resp.status_code == 409, resp.text


def test_delete_account_after_transfer_frees_business_email_for_google(client_and_session):
    client, SessionLocal = client_and_session
    db = SessionLocal()
    biz = identity_service.create_business(db, name="mmmm", email="mosisgemechis@gmail.com", plain_password="Password1!")
    owner = identity_service.create_admin_user(db, biz.id, "Mosis", "mosisgemechis@gmail.com", "Password1!")
    new_admin = identity_service.create_admin_user(db, biz.id, "Kebe", "kebe@11.com", "Password2!")
    owner.role = "staff"
    from datetime import datetime, timedelta, timezone
    import hashlib
    owner.deletion_token_hash = hashlib.sha256(b"tok123").hexdigest()
    owner.deletion_token_expires_at = datetime.now(timezone.utc) + timedelta(minutes=10)
    db.commit()
    from app.services import auth_service
    token = auth_service.create_access_token(owner.id, biz.id, owner.role)
    biz_id = biz.id
    db.close()

    del_resp = client.post(
        "/auth/account/delete",
        json={"deletion_token": "tok123", "confirmation": "DELETE"},
        headers={"Authorization": f"Bearer {token}"},
    )
    assert del_resp.status_code == 200, del_resp.text

    claims = {"sub": "google-sub-new", "email": "mosisgemechis@gmail.com", "email_verified": True, "name": "Mosis"}
    with patch.object(settings, "GOOGLE_CLIENT_ID", "test-client-id"), \
         patch("app.routes.auth.verify_google_id_token", return_value=claims):
        resp = client.post("/auth/google", json=_google_payload("mosisgemechis@gmail.com"))

    assert resp.status_code == 200, resp.text
    assert resp.json()["business"]["id"] != biz_id




def test_google_signin_logs_in_user_whose_email_differs_from_business(client_and_session):
    """A staff/owner user keeps their own email; Google with that email logs in."""
    client, SessionLocal = client_and_session
    db = SessionLocal()
    biz = identity_service.create_business(
        db, name="Clinic", email="clinic@example.com", plain_password="Password1!"
    )
    user = identity_service.create_admin_user(
        db, biz.id, "Owner", "owner@example.com", "Password1!"
    )
    db.commit()
    user_id = user.id
    db.close()

    claims = {
        "sub": "google-sub-diff",
        "email": "owner@example.com",
        "email_verified": True,
        "name": "Owner",
    }
    with patch.object(settings, "GOOGLE_CLIENT_ID", "test-client-id"), patch(
        "app.routes.auth.verify_google_id_token", return_value=claims
    ):
        resp = client.post("/auth/google", json=_google_payload("owner@example.com"))

    assert resp.status_code == 200, resp.text
    assert resp.json()["user"]["id"] == user_id
    assert resp.json()["business"]["email"] == "clinic@example.com"


def test_google_signin_relinks_a_changed_google_subject(client_and_session):
    client, SessionLocal = client_and_session
    db = SessionLocal()
    biz = identity_service.create_business(
        db, name="Shop", email="owner@example.com", plain_password="Password1!"
    )
    user = identity_service.create_admin_user(
        db, biz.id, "Owner", "owner@example.com", "Password1!"
    )
    user.oauth_provider = "google"
    user.oauth_id = "old-google-sub"
    db.commit()
    db.close()

    claims = {
        "sub": "new-google-sub",
        "email": "owner@example.com",
        "email_verified": True,
        "name": "Owner",
    }
    with patch.object(settings, "GOOGLE_CLIENT_ID", "test-client-id"), patch(
        "app.routes.auth.verify_google_id_token", return_value=claims
    ):
        resp = client.post("/auth/google", json=_google_payload())

    assert resp.status_code == 200, resp.text
    assert resp.json()["user"]["oauth_id"] == "new-google-sub"
