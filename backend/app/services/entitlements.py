"""Server-side subscription entitlement enforcement.

The ``subscriptions`` table (:class:`SubscriptionModel`) is the authoritative
subscription record for a business. Devices keep a local cache so the app can
run offline, but every write event that reaches ``POST /sync/events`` is checked
here. That means an expired plan, or a locally modified cache on a device, can
never unlock functionality on the server.

A business with no subscription row is left unrestricted: that is the legacy /
pre-subscription state, and blocking it would break offline-first setups that
have not synced a plan yet. Once a row exists it is enforced.
"""
from datetime import datetime, timezone
from typing import Any, Dict, Iterable, Optional

from sqlalchemy.orm import Session

from app.models.business_data import SubscriptionModel
from app.models.identity import BackendBranch, BackendUser

# Events that consume licensed functionality. Deletes, settings and account
# clean-up events are intentionally absent: an expired shop must still be able
# to remove users, products and its own business record.
WRITE_EVENT_TYPES = {
    "SALE_CREATED",
    "SALE",
    "PURCHASE_CREATED",
    "PURCHASE",
    "REFUND_CREATED",
    "REFUND",
    "INVENTORY_ADJUSTED",
    "STOCK_ADJUSTED",
    "TRANSFER_CREATED",
    "TRANSFER",
    "PRODUCT_CREATED",
    "PRODUCT_UPDATED",
    "BULK_IMPORT_COMPLETED",
}

WRITE_ENTITY_TYPES = {
    "sale",
    "sales",
    "purchase",
    "purchases",
    "refund",
    "refunds",
    "product",
    "products",
    "batch",
    "batches",
    "transfer",
    "transfers",
}

# Batch writes arrive as child records of a product/purchase; a stock receipt
# is still a licensed write operation.
_WRITE_VERBS = {"CREATE", "UPDATE", "UPSERT", "ADJUST", "COMPLETE"}


def _utc_now() -> datetime:
    return datetime.now(timezone.utc)


def _as_aware(value: Optional[datetime]) -> Optional[datetime]:
    if value is None:
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value


def get_subscription(db: Session, business_id: Optional[str]) -> Optional[SubscriptionModel]:
    if not business_id:
        return None
    return (
        db.query(SubscriptionModel)
        .filter(SubscriptionModel.business_id == business_id)
        .first()
    )


def subscription_is_active(sub: Optional[SubscriptionModel]) -> bool:
    if sub is None:
        return True  # no record yet: nothing to enforce
    if (sub.plan or "").strip().lower() == "free":
        return False
    expiry = _as_aware(sub.expiry_date)
    if expiry is None:
        return True
    return expiry > _utc_now()


def _add_on_names(sub: SubscriptionModel) -> Iterable[str]:
    import json

    raw = sub.add_ons or "[]"
    try:
        parsed = json.loads(raw) if isinstance(raw, str) else raw
    except (TypeError, ValueError):
        return ()
    if not isinstance(parsed, list):
        return ()
    return [str(item) for item in parsed]


def entitlements_for(sub: Optional[SubscriptionModel]) -> Dict[str, Any]:
    """Public snapshot of the authoritative plan, safe to return to devices."""
    if sub is None:
        return {
            "plan": "trial",
            "isActive": True,
            "userLimit": 3,
            "branchLimit": 1,
            "addOns": [],
            "expiryDate": None,
            "authoritative": True,
        }
    return {
        "plan": (sub.plan or "trial").lower(),
        "isActive": subscription_is_active(sub),
        "userLimit": sub.user_limit if sub.user_limit is not None else 3,
        "branchLimit": sub.branch_limit if sub.branch_limit is not None else 1,
        "addOns": list(_add_on_names(sub)),
        "expiryDate": sub.expiry_date.isoformat() if sub.expiry_date else None,
        "authoritative": True,
    }


def _is_write_operation(event_type: str, entity_type: str) -> bool:
    normalized_event = (event_type or "").upper()
    if normalized_event in WRITE_EVENT_TYPES:
        return True
    normalized_entity = (entity_type or "").lower()
    if normalized_entity not in WRITE_ENTITY_TYPES:
        return False
    return any(verb in normalized_event for verb in _WRITE_VERBS)


def _active_user_count(db: Session, business_id: str) -> int:
    return (
        db.query(BackendUser)
        .filter(
            BackendUser.business_id == business_id,
            BackendUser.is_active == True,  # noqa: E712 - SQLAlchemy expression
        )
        .count()
    )


def _active_branch_count(db: Session, business_id: str) -> int:
    return (
        db.query(BackendBranch)
        .filter(
            BackendBranch.business_id == business_id,
            BackendBranch.is_active == True,  # noqa: E712 - SQLAlchemy expression
        )
        .count()
    )


def rejection_reason(
    db: Session,
    business_id: Optional[str],
    event_type: str,
    entity_type: str,
    payload: Optional[Dict[str, Any]] = None,
) -> Optional[str]:
    """Return a rejection reason when the event is not covered by the plan.

    ``None`` means the event is allowed.
    """
    sub = get_subscription(db, business_id)
    if sub is None:
        return None

    if not subscription_is_active(sub):
        if _is_write_operation(event_type, entity_type):
            expiry = _as_aware(sub.expiry_date)
            when = f" on {expiry.isoformat()}" if expiry else ""
            return (
                "subscription_expired: this shop's subscription ended"
                f"{when}. Renew the plan to record sales, purchases or stock changes."
            )
        return None

    normalized_event = (event_type or "").upper()

    if normalized_event in {"USER_CREATED", "USER_UPDATED"} or entity_type in {"user", "users"}:
        if normalized_event == "USER_CREATED":
            limit = sub.user_limit if sub.user_limit is not None else 3
            existing = _active_user_count(db, business_id)
            if existing >= limit:
                return (
                    f"user_limit_reached: the {sub.plan or 'current'} plan allows "
                    f"{limit} active user(s)."
                )

    if normalized_event in {"BRANCH_CREATED", "BRANCH_UPDATED"} or entity_type in {
        "branch",
        "branches",
    }:
        if normalized_event == "BRANCH_CREATED":
            limit = sub.branch_limit if sub.branch_limit is not None else 1
            existing = _active_branch_count(db, business_id)
            if existing >= limit:
                return (
                    f"branch_limit_reached: the {sub.plan or 'current'} plan allows "
                    f"{limit} active branch(es)."
                )

    return None
