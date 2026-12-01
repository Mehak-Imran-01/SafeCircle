"""Unit tests for Safe Journey notifications and periodic overdue monitoring.

All Firebase / FCM calls are mocked — no real credentials or live DB required.

Run:
    python tests/test_journey_notifications_and_monitor.py
"""

from __future__ import annotations

import asyncio
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
import os
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import AsyncMock, MagicMock, patch
import uuid

_HERE = os.path.dirname(os.path.abspath(__file__))
_BACKEND = os.path.dirname(_HERE)
if _BACKEND not in sys.path:
    sys.path.insert(0, _BACKEND)

import app.services.journey_monitor as _monitor_mod  # noqa: E402
import app.services.journey_notification_service as _j_notif_mod  # noqa: E402
import app.services.sos_notification_service as _sos_mod  # noqa: E402
from app.models.journey import JourneyStatus  # noqa: E402


def run_async(coro):
    return asyncio.run(coro)


def _make_uuid() -> uuid.UUID:
    return uuid.uuid4()


def _make_user(*, full_name="Alice Journey", phone="+12025550100") -> SimpleNamespace:
    return SimpleNamespace(
        id=_make_uuid(),
        full_name=full_name,
        phone_number=phone,
        is_active=True,
    )


def _make_contact(*, user_id: uuid.UUID, phone: str) -> SimpleNamespace:
    return SimpleNamespace(
        id=_make_uuid(),
        user_id=user_id,
        phone_number=phone,
        name="Trusted Contact",
    )


def _make_device_token(*, user_id: uuid.UUID, token="fcm-tok-1") -> SimpleNamespace:
    return SimpleNamespace(
        id=_make_uuid(),
        user_id=user_id,
        token=token,
        is_active=True,
    )


@dataclass
class FakeNotificationResult:
    total: int = 0
    success_count: int = 0
    failure_count: int = 0
    invalid_tokens: list[str] = field(default_factory=list)
    failures: list = field(default_factory=list)


def _build_recipient_db(
    *,
    contacts: list,
    matched_users: list,
    device_tokens: list,
) -> AsyncMock:
    call_count = 0
    datasets = [contacts, matched_users, device_tokens]

    async def fake_execute(_stmt):
        nonlocal call_count
        rows = datasets[call_count] if call_count < len(datasets) else []
        call_count += 1
        mock_result = MagicMock()
        mock_result.scalars.return_value.all.return_value = rows
        return mock_result

    session = AsyncMock()
    session.execute = AsyncMock(side_effect=fake_execute)
    session.commit = AsyncMock()
    return session


class TestJourneyNotificationService(unittest.TestCase):
    def test_all_four_journey_events_dispatch_expected_payload(self):
        sender = _make_user(full_name="Alice Journey", phone="+12025550100")
        contact_user = _make_user(full_name="Bob Trusted", phone="+12025550101")
        contact = _make_contact(user_id=sender.id, phone="+12025550101")
        token = _make_device_token(user_id=contact_user.id, token="bob-fcm-token")
        journey_id = _make_uuid()
        eta = datetime.now(timezone.utc) + timedelta(minutes=30)

        events = [
            ("journey_started", "Started"),
            ("journey_overdue", "Overdue"),
            ("journey_completed", "Safe Arrival Confirmed"),
            ("journey_cancelled", "Cancelled"),
        ]

        for event_type, expected_title_part in events:
            with self.subTest(event_type=event_type):
                db = _build_recipient_db(
                    contacts=[contact],
                    matched_users=[contact_user],
                    device_tokens=[token],
                )
                with patch.object(_j_notif_mod, "send_push_notifications") as mock_send:
                    mock_send.return_value = FakeNotificationResult(
                        total=1, success_count=1, failure_count=0
                    )
                    run_async(
                        _j_notif_mod._run_journey_notification(
                            db=db,
                            sender_id=sender.id,
                            sender_full_name=sender.full_name,
                            sender_phone=sender.phone_number,
                            journey_id=journey_id,
                            event_type=event_type,
                            destination="Central Station",
                            expected_arrival_time=eta,
                        )
                    )
                    mock_send.assert_called_once()
                    _, kwargs = mock_send.call_args
                    self.assertIn("bob-fcm-token", kwargs["tokens"])
                    self.assertIn(expected_title_part, kwargs["title"])
                    self.assertEqual(kwargs["data"]["journey_id"], str(journey_id))
                    self.assertEqual(kwargs["data"]["event_type"], event_type)
                    self.assertEqual(kwargs["data"]["sender_name"], "Alice Journey")
                    self.assertEqual(kwargs["data"]["destination"], "Central Station")

    def test_fcm_failure_does_not_raise(self):
        sender = _make_user(phone="+12025550100")
        contact_user = _make_user(phone="+12025550101")
        contact = _make_contact(user_id=sender.id, phone="+12025550101")
        token = _make_device_token(user_id=contact_user.id)
        db = _build_recipient_db(
            contacts=[contact],
            matched_users=[contact_user],
            device_tokens=[token],
        )

        with patch.object(
            _j_notif_mod,
            "send_push_notifications",
            side_effect=RuntimeError("FCM unavailable"),
        ):
            run_async(
                _j_notif_mod._run_journey_notification(
                    db=db,
                    sender_id=sender.id,
                    sender_full_name=sender.full_name,
                    sender_phone=sender.phone_number,
                    journey_id=_make_uuid(),
                    event_type="journey_overdue",
                    destination="Home",
                )
            )


class TestJourneyOverdueMonitor(unittest.TestCase):
    def test_overdue_detection_marks_overdue_and_notifies_once(self):
        owner = _make_user(full_name="Alice Overdue", phone="+12025550100")
        now_utc = datetime.now(timezone.utc)
        journey = SimpleNamespace(
            id=_make_uuid(),
            user_id=owner.id,
            user=owner,
            destination="Home",
            expected_arrival_time=now_utc - timedelta(minutes=2),
            status=JourneyStatus.ACTIVE.value,
            overdue_notified_at=None,
            updated_at=now_utc - timedelta(minutes=10),
        )

        # First run: query returns [journey]
        # Second run: query returns [] (because status is OVERDUE & overdue_notified_at set)
        call_idx = 0

        async def fake_execute(_stmt):
            nonlocal call_idx
            call_idx += 1
            res = MagicMock()
            res.scalars.return_value.all.return_value = (
                [journey] if call_idx == 1 else []
            )
            return res

        db = AsyncMock()
        db.execute = AsyncMock(side_effect=fake_execute)
        db.commit = AsyncMock()

        with patch.object(
            _monitor_mod, "notify_trusted_contacts_of_journey_event", new_callable=AsyncMock
        ) as mock_notify:
            count_1 = run_async(
                _monitor_mod.check_and_process_overdue_journeys(db=db, now=now_utc)
            )
            self.assertEqual(count_1, 1)
            self.assertEqual(journey.status, JourneyStatus.OVERDUE.value)
            self.assertIsNotNone(journey.overdue_notified_at)
            db.commit.assert_awaited_once()
            mock_notify.assert_awaited_once()
            _, kwargs = mock_notify.call_args
            self.assertEqual(kwargs["event_type"], "journey_overdue")
            self.assertEqual(kwargs["journey_id"], journey.id)
            self.assertEqual(kwargs["sender_name"] if "sender_name" in kwargs else kwargs["sender_full_name"], "Alice Overdue")

            # Second monitor tick must NOT notify again
            count_2 = run_async(
                _monitor_mod.check_and_process_overdue_journeys(db=db, now=now_utc)
            )
            self.assertEqual(count_2, 0)
            self.assertEqual(mock_notify.await_count, 1)

    def test_fcm_failure_does_not_undo_overdue_commit(self):
        owner = _make_user(full_name="Alice Outage", phone="+12025550100")
        now_utc = datetime.now(timezone.utc)
        journey = SimpleNamespace(
            id=_make_uuid(),
            user_id=owner.id,
            user=owner,
            destination="Airport",
            expected_arrival_time=now_utc - timedelta(minutes=5),
            status=JourneyStatus.ACTIVE.value,
            overdue_notified_at=None,
            updated_at=now_utc - timedelta(minutes=15),
        )

        mock_res = MagicMock()
        mock_res.scalars.return_value.all.return_value = [journey]
        db = AsyncMock()
        db.execute = AsyncMock(return_value=mock_res)
        db.commit = AsyncMock()

        with patch.object(
            _monitor_mod,
            "notify_trusted_contacts_of_journey_event",
            new_callable=AsyncMock,
            side_effect=RuntimeError("Firebase down"),
        ):
            count = run_async(
                _monitor_mod.check_and_process_overdue_journeys(db=db, now=now_utc)
            )
            self.assertEqual(count, 1)
            db.commit.assert_awaited_once()
            self.assertEqual(journey.status, JourneyStatus.OVERDUE.value)
            self.assertIsNotNone(journey.overdue_notified_at)


if __name__ == "__main__":
    print("=" * 60)
    print("Safe Journey Notifications & Overdue Monitor — Unit Tests")
    print("=" * 60)
    loader = unittest.TestLoader()
    suite = unittest.TestSuite()
    suite.addTests(loader.loadTestsFromTestCase(TestJourneyNotificationService))
    suite.addTests(loader.loadTestsFromTestCase(TestJourneyOverdueMonitor))
    runner = unittest.TextTestRunner(verbosity=2)
    result = runner.run(suite)
    if not result.wasSuccessful():
        sys.exit(1)
    print("ALL JOURNEY UNIT TESTS PASSED SUCCESSFULLY!")
