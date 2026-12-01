"""Safe Journey trusted-contact notification dispatch.

Reuses the trusted-contact recipient resolution, token deactivation, and FCM
dispatch from ``sos_notification_service`` and ``fcm_service``.

Supported events:
- ``journey_started``
- ``journey_overdue``
- ``journey_completed``
- ``journey_cancelled``

Design guarantees:
- Dispatched only after the caller commits the database transaction.
- Opens its own DB session when invoked from a FastAPI BackgroundTask or monitor.
- The journey owner is never notified for their own journey.
- All DB and FCM errors are caught and logged so status updates are never rolled back.
"""

from __future__ import annotations

from datetime import datetime, timezone
import logging
import uuid

from sqlalchemy.ext.asyncio import AsyncSession

from app.db.session import async_session_factory
from app.services.fcm_service import send_push_notifications
from app.services.sos_notification_service import (
    _deactivate_invalid_tokens,
    _resolve_trusted_contact_recipients,
)

logger = logging.getLogger(__name__)


def _build_journey_notification_copy(
    *,
    event_type: str,
    sender_full_name: str,
    destination: str,
    expected_arrival_time: datetime | None,
) -> tuple[str, str]:
    """Return ``(title, body)`` copy for a given journey notification event."""
    eta_label = (
        expected_arrival_time.astimezone(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
        if expected_arrival_time is not None
        else "unknown"
    )

    if event_type == "journey_started":
        return (
            "SafeCircle Journey Started",
            f"{sender_full_name} started a safe journey to {destination} (ETA: {eta_label}).",
        )
    if event_type == "journey_overdue":
        return (
            "⚠️ SafeCircle Journey Overdue",
            f"{sender_full_name} has not confirmed safe arrival at {destination} by the expected time ({eta_label}).",
        )
    if event_type == "journey_completed":
        return (
            "SafeCircle Safe Arrival Confirmed",
            f"{sender_full_name} arrived safely at {destination}.",
        )
    if event_type == "journey_cancelled":
        return (
            "SafeCircle Journey Cancelled",
            f"{sender_full_name} cancelled their journey to {destination}.",
        )
    return (
        "SafeCircle Journey Update",
        f"{sender_full_name} updated their journey to {destination}.",
    )


async def notify_trusted_contacts_of_journey_event(
    *,
    sender_id: uuid.UUID,
    sender_full_name: str,
    sender_phone: str,
    journey_id: uuid.UUID,
    event_type: str,
    destination: str,
    expected_arrival_time: datetime | None = None,
) -> None:
    """Public background-safe entry point for dispatching journey notifications.

    Opens its own database session and swallows all exceptions so that neither
    route handlers nor the overdue monitor are disrupted by delivery issues.
    """
    try:
        async with async_session_factory() as db:
            await _run_journey_notification(
                db=db,
                sender_id=sender_id,
                sender_full_name=sender_full_name,
                sender_phone=sender_phone,
                journey_id=journey_id,
                event_type=event_type,
                destination=destination,
                expected_arrival_time=expected_arrival_time,
            )
    except Exception:
        logger.exception(
            "[Journey] Unexpected error in notify_trusted_contacts_of_journey_event "
            "(journey_id=%s, event_type=%s)",
            journey_id,
            event_type,
        )


async def _run_journey_notification(
    *,
    db: AsyncSession,
    sender_id: uuid.UUID,
    sender_full_name: str,
    sender_phone: str,
    journey_id: uuid.UUID,
    event_type: str,
    destination: str,
    expected_arrival_time: datetime | None = None,
) -> None:
    """Resolve trusted contact tokens and dispatch a journey FCM notification."""
    tokens, device_tokens, matched_users = await _resolve_trusted_contact_recipients(
        db=db,
        sender_id=sender_id,
        sender_phone=sender_phone,
    )

    if not tokens:
        return

    title, body = _build_journey_notification_copy(
        event_type=event_type,
        sender_full_name=sender_full_name,
        destination=destination,
        expected_arrival_time=expected_arrival_time,
    )

    data = {
        "journey_id": str(journey_id),
        "event_type": event_type,
        "sender_name": sender_full_name,
        "destination": destination,
    }
    if expected_arrival_time is not None:
        data["expected_arrival_time"] = expected_arrival_time.astimezone(
            timezone.utc
        ).isoformat()

    try:
        notification_result = send_push_notifications(
            tokens=tokens,
            title=title,
            body=body,
            data=data,
        )
    except Exception:
        logger.exception(
            "[Journey] Failed to send push notifications for journey_id=%s event_type=%s",
            journey_id,
            event_type,
        )
        return

    logger.info(
        "[Journey] Notifications dispatched for journey_id=%s event=%s — "
        "recipients=%d tokens=%d success=%d failure=%d",
        journey_id,
        event_type,
        len(matched_users),
        notification_result.total,
        notification_result.success_count,
        notification_result.failure_count,
    )

    await _deactivate_invalid_tokens(
        db=db,
        device_tokens=device_tokens,
        invalid_tokens=notification_result.invalid_tokens,
        emergency_id=journey_id,
    )
