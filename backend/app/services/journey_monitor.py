"""Periodic Safe Journey overdue monitoring service.

Periodically scans PostgreSQL for ``ACTIVE`` journeys whose
``expected_arrival_time`` has passed and transitions them to ``OVERDUE``,
notifying the sender's trusted contacts via FCM.

Design & Limitations:
- Runs inside FastAPI's async lifespan as a background asyncio task on a
  configurable interval (``JOURNEY_MONITOR_INTERVAL_SECONDS``).
- Executes an immediate pass at startup so journeys whose ETA elapsed while the
  server was stopped/restarting are recovered without delay.
- Uses ``FOR UPDATE SKIP LOCKED`` and stamps ``overdue_notified_at`` inside the
  same DB commit before calling FCM so concurrent workers or subsequent ticks
  never emit duplicate overdue alerts.
- Limitation: If the process crashes in the small window after committing
  ``overdue_notified_at`` and before FCM completes, that alert is not retried
  (at-most-once delivery guarantee to prevent duplicate alerts). Detection
  latency is bounded by the polling interval when the server is running.
"""

from __future__ import annotations

import asyncio
from datetime import datetime, timezone
import logging

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.db.session import async_session_factory
from app.models.journey import Journey, JourneyStatus
from app.services.journey_notification_service import (
    notify_trusted_contacts_of_journey_event,
)

logger = logging.getLogger(__name__)


async def check_and_process_overdue_journeys(
    *,
    db: AsyncSession | None = None,
    now: datetime | None = None,
) -> int:
    """Find ``ACTIVE`` journeys past ETA, mark them ``OVERDUE``, and notify contacts.

    Returns the number of journeys transitioned to ``OVERDUE``.
    """
    current_utc = (now or datetime.now(timezone.utc)).astimezone(timezone.utc)

    if db is not None:
        return await _process_overdue_batch(db=db, current_utc=current_utc)

    async with async_session_factory() as session:
        return await _process_overdue_batch(db=session, current_utc=current_utc)


async def _process_overdue_batch(
    *,
    db: AsyncSession,
    current_utc: datetime,
) -> int:
    stmt = (
        select(Journey)
        .options(selectinload(Journey.user))
        .where(
            Journey.status == JourneyStatus.ACTIVE.value,
            Journey.expected_arrival_time <= current_utc,
            Journey.overdue_notified_at.is_(None),
        )
        .with_for_update(skip_locked=True)
    )
    result = await db.execute(stmt)
    due_journeys = list(result.scalars().all())

    if not due_journeys:
        return 0

    pending_notifications: list[dict] = []
    for journey in due_journeys:
        journey.status = JourneyStatus.OVERDUE.value
        journey.overdue_notified_at = current_utc
        journey.updated_at = current_utc

        owner = getattr(journey, "user", None)
        if owner is not None:
            pending_notifications.append(
                {
                    "sender_id": owner.id,
                    "sender_full_name": owner.full_name,
                    "sender_phone": owner.phone_number,
                    "journey_id": journey.id,
                    "destination": journey.destination,
                    "expected_arrival_time": journey.expected_arrival_time,
                }
            )

    # Persist OVERDUE + overdue_notified_at BEFORE dispatching push notifications
    # so failures in FCM never roll back the status transition and subsequent ticks
    # never re-select these rows.
    await db.commit()
    logger.info(
        "[JourneyMonitor] Marked %d journey(s) as OVERDUE at %s.",
        len(due_journeys),
        current_utc.isoformat(),
    )

    for payload in pending_notifications:
        try:
            await notify_trusted_contacts_of_journey_event(
                sender_id=payload["sender_id"],
                sender_full_name=payload["sender_full_name"],
                sender_phone=payload["sender_phone"],
                journey_id=payload["journey_id"],
                event_type="journey_overdue",
                destination=payload["destination"],
                expected_arrival_time=payload["expected_arrival_time"],
            )
        except Exception:
            logger.exception(
                "[JourneyMonitor] Failed overdue notification dispatch for journey_id=%s",
                payload["journey_id"],
            )

    return len(due_journeys)


async def run_journey_overdue_monitor(
    stop_event: asyncio.Event,
    interval_seconds: int = 30,
) -> None:
    """Periodic loop checking overdue journeys until ``stop_event`` is set."""
    safe_interval = max(5, interval_seconds)
    logger.info(
        "[JourneyMonitor] Started periodic overdue monitor (interval=%ss).",
        safe_interval,
    )

    while not stop_event.is_set():
        try:
            await check_and_process_overdue_journeys()
        except asyncio.CancelledError:
            raise
        except Exception:
            logger.exception(
                "[JourneyMonitor] Error during overdue check cycle; will retry next interval."
            )

        try:
            await asyncio.wait_for(stop_event.wait(), timeout=safe_interval)
        except asyncio.TimeoutError:
            continue

    logger.info("[JourneyMonitor] Periodic overdue monitor stopped cleanly.")
