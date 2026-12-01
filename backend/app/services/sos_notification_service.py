"""SOS notification recipient resolution and dispatch.

This module is responsible for:
1. Identifying which of the SOS sender's trusted contacts have registered
   SafeCircle accounts (matched by phone number, with safe normalization).
2. Retrieving active FCM device tokens for those matched users.
3. Dispatching FCM push notifications via send_push_notifications().

The function is designed to be called from a FastAPI BackgroundTask — it opens
its own database session and swallows all errors so that it never causes the
emergency creation response to fail.
"""

from __future__ import annotations

import logging
import re
import uuid

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.session import async_session_factory
from app.models.device_token import DeviceToken
from app.models.trusted_contact import TrustedContact
from app.models.user import User
from app.services.fcm_service import send_push_notifications

logger = logging.getLogger(__name__)


# ---------------------------------------------------------------------------
# Phone-number normalisation helpers
# ---------------------------------------------------------------------------

def _normalize_phone(phone: str) -> str:
    """Return only the digit characters of *phone* for comparison purposes.

    This handles common formatting differences such as:
        +1 (202) 555-0101  →  12025550101
        +12025550101       →  12025550101
    """
    return re.sub(r"\D", "", phone)


# ---------------------------------------------------------------------------
# Public interface (called from emergencies router via BackgroundTasks)
# ---------------------------------------------------------------------------

async def notify_trusted_contacts_of_sos(
    *,
    sender_id: uuid.UUID,
    sender_full_name: str,
    sender_phone: str,
    emergency_id: uuid.UUID,
    latitude: float,
    longitude: float,
) -> None:
    """Identify registered trusted contacts of the SOS sender and dispatch
    FCM push notifications to their active device tokens.

    Opens its own database session so it can safely run as a FastAPI
    BackgroundTask after the request session has been closed.

    Design guarantees:
    - The SOS sender is **never** notified.
    - Contacts without a registered SafeCircle account are silently skipped.
    - Contacts without an active FCM token are silently skipped.
    - All exceptions are caught and logged; the caller (emergency creation)
      is never impacted by failures here.
    """
    try:
        async with async_session_factory() as db:
            await _run_notification(
                db=db,
                sender_id=sender_id,
                sender_full_name=sender_full_name,
                sender_phone=sender_phone,
                emergency_id=emergency_id,
                latitude=latitude,
                longitude=longitude,
            )
    except Exception:
        logger.exception(
            "[SOS] Unexpected error in notify_trusted_contacts_of_sos "
            "(emergency_id=%s)",
            emergency_id,
        )


async def notify_trusted_contacts_of_cancellation(
    *,
    sender_id: uuid.UUID,
    sender_full_name: str,
    sender_phone: str,
    emergency_id: uuid.UUID,
) -> None:
    """Identify registered trusted contacts of the sender and dispatch
    FCM push notifications indicating that the SOS emergency has been cancelled.

    Opens its own database session so it can safely run as a FastAPI
    BackgroundTask after the cancellation transaction has been committed.

    Design guarantees:
    - The SOS sender is **never** notified.
    - Dispatched only to the authorized trusted contacts.
    - Delivery failures do not undo the database cancellation.
    - All exceptions are caught and logged.
    """
    try:
        async with async_session_factory() as db:
            await _run_cancellation_notification(
                db=db,
                sender_id=sender_id,
                sender_full_name=sender_full_name,
                sender_phone=sender_phone,
                emergency_id=emergency_id,
            )
    except Exception:
        logger.exception(
            "[SOS] Unexpected error in notify_trusted_contacts_of_cancellation "
            "(emergency_id=%s)",
            emergency_id,
        )


# ---------------------------------------------------------------------------
# Internal implementation — separated so unit tests can call it directly
# with an injected AsyncSession.
# ---------------------------------------------------------------------------

async def _resolve_trusted_contact_recipients(
    *,
    db: AsyncSession,
    sender_id: uuid.UUID,
    sender_phone: str,
) -> tuple[list[str], list[DeviceToken], list[User]]:
    """Identify registered trusted contacts of the sender and return their active tokens.

    Returns:
        (tokens, device_tokens, matched_users)
    """
    sender_phone_norm = _normalize_phone(sender_phone)

    # Step 1: Load the sender's trusted contacts
    stmt = select(TrustedContact).where(TrustedContact.user_id == sender_id)
    result = await db.execute(stmt)
    contacts: list[TrustedContact] = list(result.scalars().all())

    if not contacts:
        logger.info(
            "[SOS] No trusted contacts for sender user_id=%s — skipping notifications.",
            sender_id,
        )
        return [], [], []

    # Build a map: normalised_phone → TrustedContact
    contact_norm_map: dict[str, TrustedContact] = {
        _normalize_phone(c.phone_number): c for c in contacts
    }

    # Step 2: Find registered SafeCircle users whose phone matches a trusted contact
    contact_phone_raw_list = [c.phone_number for c in contacts]
    stmt2 = select(User).where(
        User.phone_number.in_(contact_phone_raw_list),
        User.id != sender_id,
        User.is_active == True,  # noqa: E712
    )
    result2 = await db.execute(stmt2)
    candidate_users: list[User] = list(result2.scalars().all())

    matched_users: list[User] = [
        u
        for u in candidate_users
        if _normalize_phone(u.phone_number) in contact_norm_map
        and u.id != sender_id
        and _normalize_phone(u.phone_number) != sender_phone_norm
    ]

    if not matched_users:
        logger.info(
            "[SOS] No registered trusted contacts found for sender user_id=%s "
            "— no FCM notifications sent.",
            sender_id,
        )
        return [], [], []

    # Step 3: Retrieve active FCM device tokens for the matched users
    matched_user_ids = [u.id for u in matched_users]
    stmt3 = select(DeviceToken).where(
        DeviceToken.user_id.in_(matched_user_ids),
        DeviceToken.is_active == True,  # noqa: E712
    )
    result3 = await db.execute(stmt3)
    device_tokens: list[DeviceToken] = list(result3.scalars().all())

    if not device_tokens:
        logger.info(
            "[SOS] Matched %d trusted contact(s) for sender user_id=%s "
            "but none have active FCM tokens.",
            len(matched_users),
            sender_id,
        )
        return [], [], matched_users

    tokens = list(dict.fromkeys(dt.token for dt in device_tokens if dt.token))
    return tokens, device_tokens, matched_users


async def _run_notification(
    *,
    db: AsyncSession,
    sender_id: uuid.UUID,
    sender_full_name: str,
    sender_phone: str,
    emergency_id: uuid.UUID,
    latitude: float,
    longitude: float,
) -> None:
    """Core notification logic operating on the provided *db* session."""
    tokens, device_tokens, matched_users = await _resolve_trusted_contact_recipients(
        db=db,
        sender_id=sender_id,
        sender_phone=sender_phone,
    )

    if not tokens:
        return

    # Dispatch FCM push notifications
    try:
        notification_result = send_push_notifications(
            tokens=tokens,
            title="🚨 SafeCircle Emergency Alert",
            body=f"{sender_full_name} needs help! An SOS emergency has been triggered.",
            data={
                "emergency_id": str(emergency_id),
                "event_type": "sos_emergency",
                "latitude": str(latitude),
                "longitude": str(longitude),
                "sender_name": sender_full_name,
            },
        )
    except Exception:
        logger.exception(
            "[SOS] Failed to send push notifications for emergency_id=%s",
            emergency_id,
        )
        return

    logger.info(
        "[SOS] Notifications dispatched for emergency_id=%s — "
        "recipients=%d tokens=%d success=%d failure=%d",
        emergency_id,
        len(matched_users),
        notification_result.total,
        notification_result.success_count,
        notification_result.failure_count,
    )

    # Best-effort deactivation of invalid/unregistered FCM tokens
    await _deactivate_invalid_tokens(
        db=db,
        device_tokens=device_tokens,
        invalid_tokens=notification_result.invalid_tokens,
        emergency_id=emergency_id,
    )


async def _run_cancellation_notification(
    *,
    db: AsyncSession,
    sender_id: uuid.UUID,
    sender_full_name: str,
    sender_phone: str,
    emergency_id: uuid.UUID,
) -> None:
    """Dispatches cancellation push notifications to trusted contacts."""
    tokens, device_tokens, matched_users = await _resolve_trusted_contact_recipients(
        db=db,
        sender_id=sender_id,
        sender_phone=sender_phone,
    )

    if not tokens:
        return

    # Dispatch FCM cancellation notifications
    try:
        notification_result = send_push_notifications(
            tokens=tokens,
            title="SafeCircle Alert Cancelled",
            body=f"{sender_full_name} has cancelled their SOS emergency alert.",
            data={
                "emergency_id": str(emergency_id),
                "event_type": "emergency_cancelled",
                "sender_name": sender_full_name,
            },
        )
    except Exception:
        logger.exception(
            "[SOS] Failed to send cancellation notifications for emergency_id=%s",
            emergency_id,
        )
        return

    logger.info(
        "[SOS] Cancellation notifications dispatched for emergency_id=%s — "
        "recipients=%d tokens=%d success=%d failure=%d",
        emergency_id,
        len(matched_users),
        notification_result.total,
        notification_result.success_count,
        notification_result.failure_count,
    )

    # Best-effort deactivation of invalid/unregistered FCM tokens
    await _deactivate_invalid_tokens(
        db=db,
        device_tokens=device_tokens,
        invalid_tokens=notification_result.invalid_tokens,
        emergency_id=emergency_id,
    )


async def _deactivate_invalid_tokens(
    *,
    db: AsyncSession,
    device_tokens: list[DeviceToken],
    invalid_tokens: list[str],
    emergency_id: uuid.UUID,
) -> None:
    """Deactivate any FCM tokens reported as invalid by Firebase."""
    if not invalid_tokens:
        return

    invalid_set = set(invalid_tokens)
    deactivated = 0
    for dt in device_tokens:
        if dt.token in invalid_set:
            dt.is_active = False
            deactivated += 1
    try:
        await db.commit()
        logger.info(
            "[SOS] Deactivated %d invalid FCM token(s) in the database.",
            deactivated,
        )
    except Exception:
        logger.exception(
            "[SOS] Failed to persist deactivation of invalid FCM tokens "
            "(emergency_id=%s).",
            emergency_id,
        )
