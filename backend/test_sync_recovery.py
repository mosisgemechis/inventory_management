"""Recovery / idempotency tests for the sync lifecycle (Task 8).

The Flutter engine retries unacknowledged outbox events after a backend
outage. These tests pin the server-side guarantees the retry loop depends on:

* the same event id can be retried without duplicating data,
* a previously rejected event is never reported as synced,
* an expired access token produces 401 (so the client refreshes instead of
  dropping events),
* a refresh token still yields a new access token, so recovery after a long
  outage (access tokens live 30 minutes) does not need a re-login.

Run with:  pytest backend/test_sync_recovery.py -q
"""
import uuid
from datetime import datetime, timedelta, timezone

from fastapi.testclient import TestClient
from jose import jwt
from sqlalchemy import text

from app.config.settings import settings
from app.database.session import SessionLocal
from app.main import app
from app.models.identity import BackendUser, Business, RefreshToken
from app.models.outbox import OutboxEvent
from app.services import auth_service
from app.services.auth_service import create_access_token, hash_password

client = TestClient(app)


def _cleanup(business_id: str, user_id: str):
    db = SessionLocal()
    try:
        for table in (
            "outbox_events",
            "products",
            "batches",
            "sales",
            "purchases",
            "audit_logs",
            "product_stocks",
            "notifications",
            "app_settings",
            "categories",
            "customers",
            "suppliers",
            "product_identity_aliases",
            "branches",
            "devices",
        ):
            db.execute(
                text(f"DELETE FROM {table} WHERE business_id = :b"),
                {"b": business_id},
            )
        db.query(RefreshToken).filter(RefreshToken.user_id == user_id).delete(
            synchronize_session=False
        )
        db.query(BackendUser).filter(BackendUser.business_id == business_id).delete(
            synchronize_session=False
        )
        db.query(Business).filter(Business.id == business_id).delete(
            synchronize_session=False
        )
        db.commit()
    finally:
        db.close()


def _account():
    business_id = str(uuid.uuid4())
    user_id = str(uuid.uuid4())
    db = SessionLocal()
    try:
        db.add(
            Business(
                id=business_id,
                name="Recovery Test",
                email=f"{business_id}@test.local",
                password_hash=hash_password("pw"),
                subscription_plan="free",
                is_active=True,
            )
        )
        db.add(
            BackendUser(
                id=user_id,
                business_id=business_id,
                name="Owner",
                email=f"{user_id}@test.local",
                password_hash=hash_password("pw"),
                role="admin",
                is_active=True,
                security_revision=1,
            )
        )
        db.commit()
    finally:
        db.close()
    return business_id, user_id


def _headers(token: str):
    return {"Authorization": f"Bearer {token}"}


def _event(event_id, business_id, user_id):
    product_id = f"prod_{uuid.uuid4()}"
    return {
        "id": event_id,
        "shopId": business_id,
        "deviceId": "dev-recovery",
        "userId": user_id,
        "branchId": "main",
        "eventType": "PRODUCT_CREATED",
        "entityType": "products",
        "entityId": product_id,
        "payload": {
            "id": product_id,
            "name": "Recovery Product",
            "price": 5.0,
            "costPrice": 2.0,
            "stockQuantity": 3,
        },
    }


def test_retried_event_is_acked_without_duplication():
    """An interrupted request retried with the same id must not duplicate."""
    bid, uid = _account()
    try:
        token = create_access_token(uid, bid, "admin", sec_rev=1)
        event_id = f"evt_retry_{uuid.uuid4()}"
        body = {
            "shopId": bid,
            "deviceId": "dev-recovery",
            "events": [_event(event_id, bid, uid)],
        }

        first = client.post("/sync/events", json=body, headers=_headers(token))
        assert first.status_code == 200, first.text
        assert event_id in first.json()["synced"]

        second = client.post("/sync/events", json=body, headers=_headers(token))
        assert second.status_code == 200, second.text
        assert event_id in second.json()["synced"]

        db = SessionLocal()
        try:
            rows = (
                db.query(OutboxEvent)
                .filter(OutboxEvent.event_id == event_id)
                .all()
            )
        finally:
            db.close()
        assert len(rows) == 1
    finally:
        _cleanup(bid, uid)


def test_previously_rejected_event_is_not_marked_synced():
    """A CONFLICT row must never be ACKed on retry."""
    bid, uid = _account()
    try:
        token = create_access_token(uid, bid, "admin", sec_rev=1)
        event_id = f"evt_conflict_{uuid.uuid4()}"
        db = SessionLocal()
        try:
            db.add(
                OutboxEvent(
                    event_id=event_id,
                    business_id=bid,
                    device_id="dev-recovery",
                    branch_id="main",
                    user_id=uid,
                    event_type="PRODUCT_CREATED",
                    entity_type="products",
                    entity_id=f"prod_{uuid.uuid4()}",
                    payload="{}",
                    sync_status="CONFLICT",
                    last_error="insufficient_stock",
                )
            )
            db.commit()
        finally:
            db.close()

        resp = client.post(
            "/sync/events",
            json={
                "shopId": bid,
                "deviceId": "dev-recovery",
                "events": [_event(event_id, bid, uid)],
            },
            headers=_headers(token),
        )
        assert resp.status_code == 200, resp.text
        body = resp.json()
        assert event_id not in body["synced"]
        assert event_id not in body["ackedEventIds"]
        reasons = {r["id"]: r["reason"] for r in body["rejectedEvents"]}
        assert reasons.get(event_id) == "insufficient_stock"
    finally:
        _cleanup(bid, uid)


def test_expired_access_token_returns_401():
    """The client must be able to detect an expired token and refresh it."""
    bid, uid = _account()
    try:
        now = datetime.now(timezone.utc)
        expired = jwt.encode(
            {
                "sub": uid,
                "business_id": bid,
                "role": "admin",
                "sec_rev": 1,
                "iat": int((now - timedelta(hours=2)).timestamp()),
                "exp": now - timedelta(minutes=1),
                "type": "access",
            },
            settings.JWT_SECRET,
            algorithm=settings.JWT_ALGORITHM,
        )
        resp = client.get("/sync/subscription", headers=_headers(expired))
        assert resp.status_code == 401
    finally:
        _cleanup(bid, uid)


def test_refresh_token_still_works_after_access_token_expiry():
    """Recovery after a 30+ minute outage: silent refresh, no re-login."""
    bid, uid = _account()
    try:
        db = SessionLocal()
        try:
            record = auth_service.create_refresh_token_record(
                db, uid, device_uuid="dev-recovery"
            )
            refresh_value = record.token
        finally:
            db.close()

        resp = client.post(
            "/auth/refresh",
            json={"refresh_token": refresh_value, "device_uuid": "dev-recovery"},
        )
        assert resp.status_code == 200, resp.text
        access = resp.json()["access_token"]

        claims = auth_service.decode_access_token(access)
        assert claims is not None
        assert claims["sub"] == uid

        # The refreshed token immediately works for sync pulls.
        pulled = client.get("/sync/subscription", headers=_headers(access))
        assert pulled.status_code == 200
    finally:
        _cleanup(bid, uid)


def test_revoked_refresh_token_is_rejected():
    """A revoked session must fail closed (client then forces a re-login)."""
    bid, uid = _account()
    try:
        db = SessionLocal()
        try:
            record = auth_service.create_refresh_token_record(db, uid)
            value = record.token
            auth_service.revoke_refresh_token(db, value)
        finally:
            db.close()

        resp = client.post("/auth/refresh", json={"refresh_token": value})
        assert resp.status_code == 401
    finally:
        _cleanup(bid, uid)
