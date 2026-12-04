"""Subscription synchronisation + entitlement enforcement tests.

Covers the Task 9 required checks that can be exercised on the backend:

* A. multiple devices read the same authoritative record
* B. an offline device refreshes from the server on reconnect (pull)
* C. a restart pulls the latest server record (pull path is identical)
* D. a stale/modified device push cannot overwrite the authoritative record
* E. the server enforces entitlements for expired plans
* F. cancel/add-on/expiry state stays consistent

Run with:  pytest backend/test_subscription_sync.py -q
"""
import uuid
from datetime import datetime, timedelta, timezone

from fastapi.testclient import TestClient
from sqlalchemy import text

from app.database.session import SessionLocal
from app.main import app
from app.models.business_data import SubscriptionModel
from app.models.identity import BackendUser, Business
from app.services.auth_service import create_access_token, hash_password

client = TestClient(app)


def _now():
    return datetime.now(timezone.utc)


def _parse(value: str) -> datetime:
    """Parse an API datetime; SQLite round-trips may drop the timezone."""
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)


def _cleanup(business_id: str, user_id: str):
    db = SessionLocal()
    try:
        db.query(SubscriptionModel).filter(
            SubscriptionModel.business_id == business_id
        ).delete(synchronize_session=False)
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
                name="Subscription Sync Test",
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


def _token(user_id: str, business_id: str) -> str:
    return create_access_token(user_id, business_id, "admin", sec_rev=1)


def _headers(token: str):
    return {"Authorization": f"Bearer {token}"}


def _push_subscription(token, *, plan, days, add_ons=None, replace=True):
    expiry = (_now() + timedelta(days=days)).isoformat()
    payload = {
        "plan": plan,
        "activationDate": _now().isoformat(),
        "expiryDate": expiry,
        "addOns": add_ons or [],
        "isTrial": plan == "trial",
        "userLimit": 10,
        "branchLimit": 3,
    }
    if replace:
        payload["replace"] = True
    return client.post("/sync/subscription", json=payload, headers=_headers(token))


def test_subscription_propagates_between_devices():
    """A: change on one device, every device reads the same record."""
    bid, uid = _account()
    try:
        token = _token(uid, bid)
        pushed = _push_subscription(token, plan="business", days=30)
        assert pushed.status_code == 200, pushed.text
        assert pushed.json()["applied"] is True

        # "Device B" performs its pull (same as reconnect / restart load).
        pulled = client.get("/sync/subscription", headers=_headers(token))
        assert pulled.status_code == 200
        sub = pulled.json()["subscription"]
        assert sub["plan"] == "business"
        assert sub["isActive"] is True
        assert sub["entitlements"]["authoritative"] is True
    finally:
        _cleanup(bid, uid)


def test_downgrade_replaces_longer_expiry_and_addons_sync():
    """A/B: a shorter paid term on a deliberate change must win."""
    bid, uid = _account()
    try:
        token = _token(uid, bid)
        _push_subscription(
            token, plan="enterprise", days=60, add_ons=["advancedReports", "auditLogs"]
        )
        downgraded = _push_subscription(token, plan="starter", days=10, add_ons=[])
        assert downgraded.status_code == 200
        assert downgraded.json()["applied"] is True

        sub = client.get("/sync/subscription", headers=_headers(token)).json()[
            "subscription"
        ]
        assert sub["plan"] == "starter"
        assert sub["addOns"] == "[]"
        expiry = _parse(sub["expiryDate"])
        assert expiry <= _now() + timedelta(days=11)
    finally:
        _cleanup(bid, uid)


def test_stale_device_cache_cannot_overwrite_authoritative_record():
    """D: a routine (non-replace) push with a modified local cache is ignored."""
    bid, uid = _account()
    try:
        token = _token(uid, bid)
        _push_subscription(token, plan="business", days=30)

        tampered = _push_subscription(
            token, plan="enterprise", days=365, replace=False
        )
        assert tampered.status_code == 200
        assert tampered.json()["applied"] is False

        sub = client.get("/sync/subscription", headers=_headers(token)).json()[
            "subscription"
        ]
        assert sub["plan"] == "business"
        assert _parse(sub["expiryDate"]) < _now() + timedelta(days=31)
    finally:
        _cleanup(bid, uid)


def test_cancelled_subscription_is_removed_for_all_devices():
    """B/F: cancellation propagates as an empty authoritative record."""
    bid, uid = _account()
    try:
        token = _token(uid, bid)
        _push_subscription(token, plan="business", days=30)
        cancelled = client.post(
            "/sync/subscription/cancel", json={}, headers=_headers(token)
        )
        assert cancelled.status_code == 200
        assert cancelled.json()["cancelled"] is True
        assert (
            client.get("/sync/subscription", headers=_headers(token)).json()[
                "subscription"
            ]
            is None
        )
    finally:
        _cleanup(bid, uid)


def test_expired_subscription_blocks_server_side_writes():
    """E: backend (not the local cache) enforces the entitlement."""
    bid, uid = _account()
    try:
        token = _token(uid, bid)
        _push_subscription(token, plan="starter", days=-1)

        pulled = client.get("/sync/subscription", headers=_headers(token)).json()[
            "subscription"
        ]
        assert pulled["isActive"] is False

        event_id = f"evt_expired_{uuid.uuid4()}"
        product_id = f"prod_{uuid.uuid4()}"
        resp = client.post(
            "/sync/events",
            json={
                "shopId": bid,
                "deviceId": "dev-expired",
                "events": [
                    {
                        "id": event_id,
                        "shopId": bid,
                        "deviceId": "dev-expired",
                        "userId": uid,
                        "branchId": "main",
                        "eventType": "PRODUCT_CREATED",
                        "entityType": "products",
                        "entityId": product_id,
                        "payload": {
                            "id": product_id,
                            "name": "Blocked Product",
                            "price": 10.0,
                            "costPrice": 5.0,
                            "stockQuantity": 1,
                        },
                    }
                ],
            },
            headers=_headers(token),
        )
        assert resp.status_code == 200, resp.text
        body = resp.json()
        assert event_id not in body["synced"]
        reasons = {r["id"]: r["reason"] for r in body["rejectedEvents"]}
        assert event_id in reasons
        assert reasons[event_id].startswith("subscription_expired")
    finally:
        _cleanup(bid, uid)


def test_active_subscription_allows_writes():
    """E (control): an active plan is not blocked."""
    bid, uid = _account()
    try:
        token = _token(uid, bid)
        _push_subscription(token, plan="enterprise", days=30)

        event_id = f"evt_active_{uuid.uuid4()}"
        product_id = f"prod_{uuid.uuid4()}"
        resp = client.post(
            "/sync/events",
            json={
                "shopId": bid,
                "deviceId": "dev-active",
                "events": [
                    {
                        "id": event_id,
                        "shopId": bid,
                        "deviceId": "dev-active",
                        "userId": uid,
                        "branchId": "main",
                        "eventType": "PRODUCT_CREATED",
                        "entityType": "products",
                        "entityId": product_id,
                        "payload": {
                            "id": product_id,
                            "name": "Allowed Product",
                            "price": 20.0,
                            "costPrice": 10.0,
                            "stockQuantity": 5,
                        },
                    }
                ],
            },
            headers=_headers(token),
        )
        assert resp.status_code == 200, resp.text
        body = resp.json()
        assert event_id in body["synced"]
        assert not [r for r in body["rejectedEvents"] if r["id"] == event_id]
    finally:
        _cleanup(bid, uid)


def test_subscription_requires_authentication():
    resp = client.get("/sync/subscription")
    assert resp.status_code == 401
