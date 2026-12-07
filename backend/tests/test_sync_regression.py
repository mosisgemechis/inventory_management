"""Regression tests for the sync bugs fixed in v1.1.1.

Each scenario below broke in production before the fix:

  * a partial debt payment arrived on a second device as "paid in full";
  * a disposed refund restocked the product everywhere and its money came back;
  * an unrelated partial update erased debt, refunds and the customer name.

The tests drive the real FastAPI app through its HTTP surface, so they cover the
request schemas, the processor and the /sync/pull projection together.

Run from `backend/`:

    pytest tests/test_sync_regression.py -q
"""

import uuid

import pytest
from fastapi.testclient import TestClient

from app.main import app

DEVICE_A = "device-a-test"
DEVICE_B = "device-b-test"
PASSWORD = "Passw0rd!23"


@pytest.fixture(scope="module")
def client():
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture(scope="module")
def shop(client):
    suffix = uuid.uuid4().hex[:10]
    email = f"sync-{suffix}@gmail.com"
    password = PASSWORD

    register = client.post(
        "/auth/register",
        json={
            "business_name": f"Sync Test {suffix}",
            "email": email,
            "password": password,
            "device_uuid": DEVICE_A,
            "platform": "windows",
            "full_name": "Sync Tester",
        },
    )
    assert register.status_code in (200, 201), register.text

    login = client.post(
        "/auth/login",
        json={"email": email, "password": password, "device_uuid": DEVICE_A},
    )
    assert login.status_code == 200, login.text
    body = login.json()
    return {
        "id": body["business"]["id"],
        "user_id": body["user"]["id"],
        "token": body["access_token"],
    }


def _post_events(client, shop, device, events):
    response = client.post(
        "/sync/events",
        headers={"Authorization": f"Bearer {shop['token']}"},
        json={"shopId": shop["id"], "deviceId": device, "events": events},
    )
    assert response.status_code == 200, response.text
    payload = response.json()
    assert payload["rejectedEvents"] == [], payload["rejectedEvents"]
    return payload


def _pull(client, shop):
    response = client.get(
        "/sync/pull",
        headers={"Authorization": f"Bearer {shop['token']}"},
        params={"shopId": shop["id"], "deviceId": DEVICE_B, "cursor": "0"},
    )
    assert response.status_code == 200, response.text
    return response.json()["changes"]


def _last_sale(changes, sale_id):
    matches = [c for c in changes if c["recordId"] == sale_id]
    assert matches, f"no sale event for {sale_id}"
    return matches[-1]["payload"]


def _product_stock(client, shop, product_id):
    response = client.get(
        "/sync/initial",
        headers={"Authorization": f"Bearer {shop['token']}"},
        params={"business_id": shop["id"]},
    )
    assert response.status_code == 200, response.text
    products = response.json().get("products", [])
    for product in products:
        if product.get("id") == product_id:
            return float(product.get("stockQuantity") or product.get("quantity") or 0)
    return None


def _seed_sale(client, shop):
    """Product with 10 units, then a debt sale of all 10 for 100.00."""
    item_id = f"item-{uuid.uuid4().hex[:8]}"
    item_name = f"Test Item {item_id[-4:]}"
    sale_id = f"sale-{uuid.uuid4().hex[:8]}"

    _post_events(
        client,
        shop,
        DEVICE_A,
        [
            {
                "id": f"ev-{item_id}",
                "shopId": shop["id"],
                "deviceId": DEVICE_A,
                "branchId": "main",
                "eventType": "PRODUCT_CREATED",
                "entityType": "products",
                "entityId": item_id,
                "payload": {
                    "id": item_id,
                    "shopId": shop["id"],
                    "branchId": "main",
                    "name": item_name,
                    "quantity": 10,
                    "stockQuantity": 10,
                    "sellingPrice": 10.0,
                    "buyingPrice": 8.0,
                },
            }
        ],
    )

    _post_events(
        client,
        shop,
        DEVICE_A,
        [
            {
                "id": f"ev-{sale_id}",
                "shopId": shop["id"],
                "deviceId": DEVICE_A,
                "branchId": "main",
                "eventType": "SALE_CREATED",
                "entityType": "sales",
                "entityId": sale_id,
                "payload": {
                    "id": sale_id,
                    "shopId": shop["id"],
                    "branchId": "main",
                    "itemId": item_id,
                    "itemName": "Test Item",
                    "quantity": 10,
                    "totalPrice": 100.0,
                    "profit": 20.0,
                    "userId": shop["user_id"],
                    "username": "synctester",
                    "customerName": "Debtor",
                    "isDebt": True,
                    "amountPaid": 0.0,
                    "debtRemaining": 100.0,
                    "timestamp": "2026-12-01T10:00:00",
                },
            }
        ],
    )
    return item_id, sale_id


def test_partial_payment_stays_partial_on_other_devices(client, shop):
    _, sale_id = _seed_sale(client, shop)

    # The app's outbox sends only the changed fields for a payment.
    _post_events(
        client,
        shop,
        DEVICE_A,
        [
            {
                "id": f"ev-pay-{sale_id}",
                "shopId": shop["id"],
                "deviceId": DEVICE_A,
                "branchId": "main",
                "eventType": "SALE_UPDATED",
                "entityType": "sales",
                "entityId": sale_id,
                "payload": {
                    "id": sale_id,
                    "shopId": shop["id"],
                    "branchId": "main",
                    "debtRemaining": 40.0,
                    "amountPaid": 60.0,
                    "isDebt": 1,
                },
            }
        ],
    )

    sale = _last_sale(_pull(client, shop), sale_id)
    assert sale["debtRemaining"] == 40.0
    assert sale["amountPaid"] == 60.0
    assert sale["isDebt"] is True
    assert sale["refundedQuantity"] == 0.0


def test_disposed_refund_does_not_restock_and_is_recorded_as_loss(client, shop):
    item_id, sale_id = _seed_sale(client, shop)
    stock_after_sale = _product_stock(client, shop, item_id)
    assert stock_after_sale is not None

    _post_events(
        client,
        shop,
        DEVICE_A,
        [
            {
                "id": f"ev-dispose-{sale_id}",
                "shopId": shop["id"],
                "deviceId": DEVICE_A,
                "branchId": "main",
                "eventType": "REFUND_CREATED",
                "entityType": "sales",
                "entityId": sale_id,
                "payload": {
                    "id": sale_id,
                    "shopId": shop["id"],
                    "branchId": "main",
                    "itemId": item_id,
                    "itemName": "Test Item",
                    "quantity": 10,
                    "refundQuantity": 2,
                    "returnToInventory": False,
                    "disposition": "disposed",
                },
            }
        ],
    )

    sale = _last_sale(_pull(client, shop), sale_id)
    assert sale["refundedQuantity"] == 2.0
    assert sale["returnToInventory"] is False
    assert sale["disposedQuantity"] == 2.0
    # Disposed units stay off the shelf.
    assert _product_stock(client, shop, item_id) == stock_after_sale


def test_unrelated_partial_update_keeps_debt_refund_and_customer(client, shop):
    item_id, sale_id = _seed_sale(client, shop)
    _post_events(
        client,
        shop,
        DEVICE_A,
        [
            {
                "id": f"ev-pay2-{sale_id}",
                "shopId": shop["id"],
                "deviceId": DEVICE_A,
                "branchId": "main",
                "eventType": "SALE_UPDATED",
                "entityType": "sales",
                "entityId": sale_id,
                "payload": {
                    "id": sale_id,
                    "shopId": shop["id"],
                    "branchId": "main",
                    "debtRemaining": 40.0,
                    "amountPaid": 60.0,
                    "isDebt": 1,
                },
            },
            {
                "id": f"ev-dispose2-{sale_id}",
                "shopId": shop["id"],
                "deviceId": DEVICE_A,
                "branchId": "main",
                "eventType": "REFUND_CREATED",
                "entityType": "sales",
                "entityId": sale_id,
                "payload": {
                    "id": sale_id,
                    "shopId": shop["id"],
                    "branchId": "main",
                    "itemId": item_id,
                    "itemName": "Test Item",
                    "quantity": 10,
                    "refundQuantity": 2,
                    "returnToInventory": False,
                },
            },
            {
                "id": f"ev-rename-{sale_id}",
                "shopId": shop["id"],
                "deviceId": DEVICE_A,
                "branchId": "main",
                "eventType": "SALE_UPDATED",
                "entityType": "sales",
                "entityId": sale_id,
                "payload": {
                    "id": sale_id,
                    "shopId": shop["id"],
                    "branchId": "main",
                    "customerName": "Debtor (renamed)",
                },
            },
        ],
    )

    sale = _last_sale(_pull(client, shop), sale_id)
    assert sale["refundedQuantity"] == 2.0
    assert sale["debtRemaining"] == 40.0
    assert sale["customerName"] == "Debtor (renamed)"


def test_returned_refund_restocks(client, shop):
    item_id, sale_id = _seed_sale(client, shop)
    stock_after_sale = _product_stock(client, shop, item_id)

    _post_events(
        client,
        shop,
        DEVICE_A,
        [
            {
                "id": f"ev-return-{sale_id}",
                "shopId": shop["id"],
                "deviceId": DEVICE_A,
                "branchId": "main",
                "eventType": "REFUND_CREATED",
                "entityType": "sales",
                "entityId": sale_id,
                "payload": {
                    "id": sale_id,
                    "shopId": shop["id"],
                    "branchId": "main",
                    "itemId": item_id,
                    "itemName": "Test Item",
                    "quantity": 10,
                    "refundQuantity": 1,
                    "returnToInventory": True,
                    "disposition": "returned",
                },
            }
        ],
    )

    sale = _last_sale(_pull(client, shop), sale_id)
    assert sale["refundedQuantity"] == 1.0
    assert sale["returnToInventory"] is True
    assert _product_stock(client, shop, item_id) == stock_after_sale + 1
