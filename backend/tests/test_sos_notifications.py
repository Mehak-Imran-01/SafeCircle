"""Unit tests for the SOS notification service.

All Firebase / FCM calls are mocked — no real credentials or network
access required. The async DB session is replaced with an AsyncMock that
yields controlled data, so no live Neon connection is needed either.

Run:
    python tests/test_sos_notifications.py           (from backend/ dir)
    python -m tests.test_sos_notifications           (from project root)
"""

from __future__ import annotations

import asyncio
import sys
import unittest
import uuid
from dataclasses import dataclass, field
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

# ---------------------------------------------------------------------------
# Ensure the backend package is importable when running from backend/ or root
# ---------------------------------------------------------------------------
import os

_HERE = os.path.dirname(os.path.abspath(__file__))
_BACKEND = os.path.dirname(_HERE)
if _BACKEND not in sys.path:
    sys.path.insert(0, _BACKEND)

# Pre-import the module under test so patches can target it by module path.
import app.services.sos_notification_service as _sos_mod  # noqa: E402


# ---------------------------------------------------------------------------
# Shared helpers
# ---------------------------------------------------------------------------

def _make_uuid() -> uuid.UUID:
    return uuid.uuid4()


def _make_user(
    *,
    id: uuid.UUID | None = None,
    full_name: str = "Test User",
    phone: str = "+12025550100",
    is_active: bool = True,
) -> SimpleNamespace:
    return SimpleNamespace(
        id=id or _make_uuid(),
        full_name=full_name,
        phone_number=phone,
        is_active=is_active,
    )


def _make_contact(
    *,
    user_id: uuid.UUID,
    phone: str,
    name: str = "Contact Person",
) -> SimpleNamespace:
    return SimpleNamespace(
        id=_make_uuid(),
        user_id=user_id,
        phone_number=phone,
        name=name,
    )


def _make_device_token(
    *,
    user_id: uuid.UUID,
    token: str = "fcm-token-abc123",
    is_active: bool = True,
) -> SimpleNamespace:
    return SimpleNamespace(
        id=_make_uuid(),
        user_id=user_id,
        token=token,
        is_active=is_active,
    )


@dataclass
class FakeNotificationResult:
    """Mirrors app.services.fcm_service.NotificationResult."""
    total: int = 0
    success_count: int = 0
    failure_count: int = 0
    invalid_tokens: list[str] = field(default_factory=list)
    failures: list = field(default_factory=list)


def _build_async_session(
    *,
    contacts: list,
    matched_users: list,
    device_tokens: list,
) -> AsyncMock:
    """Return an AsyncMock that simulates AsyncSession.execute() returning
    controlled query results.

    Calls are matched positionally in the order _run_notification issues them:
      1st execute → contacts
      2nd execute → matched_users
      3rd execute → device_tokens
    """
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
    session.execute = fake_execute
    session.commit = AsyncMock()
    return session


def run_async(coro):
    """Run an async coroutine in the test's sync context."""
    return asyncio.get_event_loop().run_until_complete(coro)


# ---------------------------------------------------------------------------
# Test class
# ---------------------------------------------------------------------------

class TestSosNotificationService(unittest.TestCase):
    """Unit tests for _run_notification() (the core logic function)."""

    def setUp(self):
        """Patch send_push_notifications for every test."""
        self._patcher = patch.object(
            _sos_mod,
            "send_push_notifications",
            return_value=FakeNotificationResult(total=1, success_count=1),
        )
        self.mock_send = self._patcher.start()

    def tearDown(self):
        self._patcher.stop()

    # ------------------------------------------------------------------
    # Helper
    # ------------------------------------------------------------------

    def _call(self, *, db, sender_id, sender_full_name, sender_phone,
               emergency_id, latitude=37.77, longitude=-122.42):
        return run_async(
            _sos_mod._run_notification(
                db=db,
                sender_id=sender_id,
                sender_full_name=sender_full_name,
                sender_phone=sender_phone,
                emergency_id=emergency_id,
                latitude=latitude,
                longitude=longitude,
            )
        )

    # ------------------------------------------------------------------
    # Test 1: Notification dispatched to matching registered trusted contact
    # ------------------------------------------------------------------
    def test_notification_sent_to_matching_trusted_contact(self):
        sender = _make_user(phone="+12025550100")
        contact_user = _make_user(phone="+12025550101")
        contact = _make_contact(user_id=sender.id, phone="+12025550101")
        token = _make_device_token(user_id=contact_user.id, token="tok-abc")

        db = _build_async_session(
            contacts=[contact],
            matched_users=[contact_user],
            device_tokens=[token],
        )
        self._call(
            db=db,
            sender_id=sender.id,
            sender_full_name=sender.full_name,
            sender_phone=sender.phone_number,
            emergency_id=_make_uuid(),
        )

        self.mock_send.assert_called_once()
        call_kwargs = self.mock_send.call_args
        sent_tokens = call_kwargs[1]["tokens"] if call_kwargs[1] else call_kwargs[0][0]
        self.assertIn("tok-abc", sent_tokens)

    # ------------------------------------------------------------------
    # Test 2: Notification NOT sent to the SOS sender themselves
    # ------------------------------------------------------------------
    def test_notification_not_sent_to_sender(self):
        sender = _make_user(phone="+12025550100")
        # DB returns the sender as a "matched" user — should be excluded
        db = _build_async_session(
            contacts=[_make_contact(user_id=sender.id, phone=sender.phone_number)],
            matched_users=[sender],      # sender is returned; must be filtered
            device_tokens=[_make_device_token(user_id=sender.id)],
        )
        self._call(
            db=db,
            sender_id=sender.id,
            sender_full_name=sender.full_name,
            sender_phone=sender.phone_number,
            emergency_id=_make_uuid(),
        )
        # sender is filtered out; no registered contact remains → no call
        self.mock_send.assert_not_called()

    # ------------------------------------------------------------------
    # Test 3: Notification NOT sent to unrelated users
    # ------------------------------------------------------------------
    def test_notification_not_sent_to_unrelated_users(self):
        sender = _make_user(phone="+12025550100")
        # No contacts → no DB query for users needed
        db = _build_async_session(
            contacts=[],
            matched_users=[],
            device_tokens=[],
        )
        self._call(
            db=db,
            sender_id=sender.id,
            sender_full_name=sender.full_name,
            sender_phone=sender.phone_number,
            emergency_id=_make_uuid(),
        )
        self.mock_send.assert_not_called()

    # ------------------------------------------------------------------
    # Test 4: Trusted contact without a SafeCircle account → no notification
    # ------------------------------------------------------------------
    def test_no_notification_when_contact_not_registered(self):
        sender = _make_user(phone="+12025550100")
        contact = _make_contact(user_id=sender.id, phone="+19995550199")
        # No matching users found in DB
        db = _build_async_session(
            contacts=[contact],
            matched_users=[],
            device_tokens=[],
        )
        self._call(
            db=db,
            sender_id=sender.id,
            sender_full_name=sender.full_name,
            sender_phone=sender.phone_number,
            emergency_id=_make_uuid(),
        )
        self.mock_send.assert_not_called()

    # ------------------------------------------------------------------
    # Test 5: Trusted contact without active FCM token → no notification
    # ------------------------------------------------------------------
    def test_no_notification_when_contact_has_no_active_token(self):
        sender = _make_user(phone="+12025550100")
        contact_user = _make_user(phone="+12025550101")
        contact = _make_contact(user_id=sender.id, phone="+12025550101")
        # DB returns the matched user but no device tokens
        db = _build_async_session(
            contacts=[contact],
            matched_users=[contact_user],
            device_tokens=[],
        )
        self._call(
            db=db,
            sender_id=sender.id,
            sender_full_name=sender.full_name,
            sender_phone=sender.phone_number,
            emergency_id=_make_uuid(),
        )
        self.mock_send.assert_not_called()

    # ------------------------------------------------------------------
    # Test 6: FCM delivery failure → function completes without raising
    # ------------------------------------------------------------------
    def test_fcm_failure_does_not_raise(self):
        self.mock_send.side_effect = Exception("Firebase unavailable")
        sender = _make_user(phone="+12025550100")
        contact_user = _make_user(phone="+12025550101")
        contact = _make_contact(user_id=sender.id, phone="+12025550101")
        token = _make_device_token(user_id=contact_user.id)
        db = _build_async_session(
            contacts=[contact],
            matched_users=[contact_user],
            device_tokens=[token],
        )
        # Must NOT raise
        try:
            self._call(
                db=db,
                sender_id=sender.id,
                sender_full_name=sender.full_name,
                sender_phone=sender.phone_number,
                emergency_id=_make_uuid(),
            )
        except Exception as exc:  # pragma: no cover
            self.fail(f"_run_notification raised unexpectedly: {exc}")

    # ------------------------------------------------------------------
    # Test 7: Invalid tokens are deactivated in DB
    # ------------------------------------------------------------------
    def test_invalid_tokens_deactivated(self):
        self.mock_send.return_value = FakeNotificationResult(
            total=1,
            success_count=0,
            failure_count=1,
            invalid_tokens=["bad-token"],
        )
        sender = _make_user(phone="+12025550100")
        contact_user = _make_user(phone="+12025550101")
        contact = _make_contact(user_id=sender.id, phone="+12025550101")
        token = _make_device_token(user_id=contact_user.id, token="bad-token")
        db = _build_async_session(
            contacts=[contact],
            matched_users=[contact_user],
            device_tokens=[token],
        )
        self._call(
            db=db,
            sender_id=sender.id,
            sender_full_name=sender.full_name,
            sender_phone=sender.phone_number,
            emergency_id=_make_uuid(),
        )
        # Token should have been marked inactive
        self.assertFalse(token.is_active)
        # DB commit should have been called
        db.commit.assert_awaited()

    # ------------------------------------------------------------------
    # Test 8: Phone normalisation — different formatting, same digits
    # ------------------------------------------------------------------
    def test_phone_normalisation_matches_different_formats(self):
        """Contact stored as '+1 (202) 555-0101' should match a user stored
        as '+12025550101' (and vice versa)."""
        sender = _make_user(phone="+10000000000")
        # Contact stored with spaces and dashes
        contact = _make_contact(user_id=sender.id, phone="+1 (202) 555-0101")
        # User stored without formatting
        contact_user = _make_user(phone="+12025550101")
        token = _make_device_token(user_id=contact_user.id, token="tok-norm")

        db = _build_async_session(
            contacts=[contact],
            matched_users=[contact_user],
            device_tokens=[token],
        )
        self._call(
            db=db,
            sender_id=sender.id,
            sender_full_name=sender.full_name,
            sender_phone=sender.phone_number,
            emergency_id=_make_uuid(),
        )
        self.mock_send.assert_called_once()

    # ------------------------------------------------------------------
    # Test 9: Multiple trusted contacts → all matching tokens dispatched
    # ------------------------------------------------------------------
    def test_multiple_contacts_all_notified(self):
        sender = _make_user(phone="+10000000000")
        contact_user_1 = _make_user(phone="+12025550101")
        contact_user_2 = _make_user(phone="+12025550102")
        contacts = [
            _make_contact(user_id=sender.id, phone="+12025550101"),
            _make_contact(user_id=sender.id, phone="+12025550102"),
        ]
        token_1 = _make_device_token(user_id=contact_user_1.id, token="tok-1")
        token_2 = _make_device_token(user_id=contact_user_2.id, token="tok-2")

        db = _build_async_session(
            contacts=contacts,
            matched_users=[contact_user_1, contact_user_2],
            device_tokens=[token_1, token_2],
        )
        self._call(
            db=db,
            sender_id=sender.id,
            sender_full_name=sender.full_name,
            sender_phone=sender.phone_number,
            emergency_id=_make_uuid(),
        )
        self.mock_send.assert_called_once()
        call_kwargs = self.mock_send.call_args
        sent_tokens = (
            call_kwargs[1]["tokens"] if call_kwargs[1] else call_kwargs[0][0]
        )
        self.assertIn("tok-1", sent_tokens)
        self.assertIn("tok-2", sent_tokens)

    # ------------------------------------------------------------------
    # Test 10: Correct notification payload structure
    # ------------------------------------------------------------------
    def test_notification_payload_structure(self):
        sender = _make_user(full_name="Alice Test", phone="+12025550100")
        contact_user = _make_user(phone="+12025550101")
        contact = _make_contact(user_id=sender.id, phone="+12025550101")
        token = _make_device_token(user_id=contact_user.id, token="tok-xyz")
        em_id = _make_uuid()

        db = _build_async_session(
            contacts=[contact],
            matched_users=[contact_user],
            device_tokens=[token],
        )
        self._call(
            db=db,
            sender_id=sender.id,
            sender_full_name=sender.full_name,
            sender_phone=sender.phone_number,
            emergency_id=em_id,
            latitude=37.77,
            longitude=-122.42,
        )
        _, kwargs = self.mock_send.call_args
        self.assertIn("SafeCircle", kwargs["title"])
        self.assertIn("Alice Test", kwargs["body"])
        self.assertEqual(kwargs["data"]["event_type"], "sos_emergency")
        self.assertEqual(kwargs["data"]["emergency_id"], str(em_id))
        self.assertEqual(kwargs["data"]["latitude"], "37.77")
        self.assertEqual(kwargs["data"]["longitude"], "-122.42")
        self.assertEqual(kwargs["data"]["sender_name"], "Alice Test")


# ---------------------------------------------------------------------------
# Phone normalisation unit tests (pure function, no mocking needed)
# ---------------------------------------------------------------------------

class TestNormalizePhone(unittest.TestCase):
    def test_strips_non_digits(self):
        self.assertEqual(_sos_mod._normalize_phone("+1 (202) 555-0101"), "12025550101")

    def test_e164_unchanged_digits(self):
        self.assertEqual(_sos_mod._normalize_phone("+12025550101"), "12025550101")

    def test_no_plus_sign(self):
        self.assertEqual(_sos_mod._normalize_phone("2025550101"), "2025550101")

    def test_spaces_only(self):
        self.assertEqual(_sos_mod._normalize_phone("202 555 0101"), "2025550101")


# ---------------------------------------------------------------------------
# Top-level wrapper test for notify_trusted_contacts_of_sos and cancellation
# ---------------------------------------------------------------------------

class TestCancellationNotifications(unittest.TestCase):
    """Tests for cancellation notification dispatch to trusted contacts."""

    def test_cancellation_notification_sent_to_matching_trusted_contact(self):
        """When an emergency is cancelled, trusted contacts receive an emergency_cancelled event."""
        sender = _make_user(phone="+12025550100", full_name="Alice Test")
        contact_user = _make_user(phone="+12025550101", full_name="Bob Contact")
        contact = _make_contact(user_id=sender.id, phone="+12025550101")
        device_token = _make_device_token(user_id=contact_user.id, token="fcm-token-bob")

        db = _build_async_session(
            contacts=[contact],
            matched_users=[contact_user],
            device_tokens=[device_token],
        )

        with patch.object(_sos_mod, "send_push_notifications") as mock_send:
            mock_send.return_value = FakeNotificationResult(
                total=1, success_count=1, failure_count=0
            )

            emergency_id = _make_uuid()
            run_async(
                _sos_mod._run_cancellation_notification(
                    db=db,
                    sender_id=sender.id,
                    sender_full_name=sender.full_name,
                    sender_phone=sender.phone_number,
                    emergency_id=emergency_id,
                )
            )

            mock_send.assert_called_once()
            _, kwargs = mock_send.call_args
            self.assertIn("fcm-token-bob", kwargs["tokens"])
            self.assertIn("Cancelled", kwargs["title"])
            self.assertEqual(kwargs["data"]["event_type"], "emergency_cancelled")
            self.assertEqual(kwargs["data"]["emergency_id"], str(emergency_id))
            self.assertEqual(kwargs["data"]["sender_name"], "Alice Test")

    def test_cancellation_not_sent_to_sender(self):
        """Sender should never receive a cancellation push notification for their own alert."""
        sender = _make_user(phone="+12025550100", full_name="Alice Test")
        contact = _make_contact(user_id=sender.id, phone="+12025550100")
        sender_token = _make_device_token(user_id=sender.id, token="sender-token")

        db = _build_async_session(
            contacts=[contact],
            matched_users=[],
            device_tokens=[sender_token],
        )

        with patch.object(_sos_mod, "send_push_notifications") as mock_send:
            run_async(
                _sos_mod._run_cancellation_notification(
                    db=db,
                    sender_id=sender.id,
                    sender_full_name=sender.full_name,
                    sender_phone=sender.phone_number,
                    emergency_id=_make_uuid(),
                )
            )
            mock_send.assert_not_called()

    def test_cancellation_fcm_failure_does_not_raise(self):
        """Failure during FCM dispatch must not raise or propagate."""
        sender = _make_user(phone="+12025550100")
        contact_user = _make_user(phone="+12025550101")
        contact = _make_contact(user_id=sender.id, phone="+12025550101")
        token = _make_device_token(user_id=contact_user.id)

        db = _build_async_session(
            contacts=[contact],
            matched_users=[contact_user],
            device_tokens=[token],
        )

        with patch.object(
            _sos_mod,
            "send_push_notifications",
            side_effect=RuntimeError("FCM network error"),
        ):
            try:
                run_async(
                    _sos_mod._run_cancellation_notification(
                        db=db,
                        sender_id=sender.id,
                        sender_full_name="Alice",
                        sender_phone="+12025550100",
                        emergency_id=_make_uuid(),
                    )
                )
            except Exception as exc:  # pragma: no cover
                self.fail(f"_run_cancellation_notification raised unexpectedly: {exc}")

    def test_cancellation_deduplicates_duplicate_tokens(self):
        """Duplicate active device tokens must not result in duplicate push dispatches."""
        sender = _make_user(phone="+12025550100", full_name="Alice Test")
        contact_user = _make_user(phone="+12025550101", full_name="Bob Contact")
        contact = _make_contact(user_id=sender.id, phone="+12025550101")
        dup_token_1 = _make_device_token(user_id=contact_user.id, token="dup-token-1")
        dup_token_2 = _make_device_token(user_id=contact_user.id, token="dup-token-1")

        db = _build_async_session(
            contacts=[contact],
            matched_users=[contact_user],
            device_tokens=[dup_token_1, dup_token_2],
        )

        with patch.object(_sos_mod, "send_push_notifications") as mock_send:
            mock_send.return_value = FakeNotificationResult(
                total=1, success_count=1, failure_count=0
            )
            run_async(
                _sos_mod._run_cancellation_notification(
                    db=db,
                    sender_id=sender.id,
                    sender_full_name=sender.full_name,
                    sender_phone=sender.phone_number,
                    emergency_id=_make_uuid(),
                )
            )
            mock_send.assert_called_once()
            _, kwargs = mock_send.call_args
            self.assertEqual(kwargs["tokens"], ["dup-token-1"])


class TestNotifyTrustedContactsWrapper(unittest.TestCase):
    """Tests for the public wrapper that opens its own session."""

    def test_wrapper_does_not_raise_on_db_error(self):
        """If the session factory raises, the wrapper must swallow the error."""
        with patch.object(
            _sos_mod,
            "async_session_factory",
            side_effect=RuntimeError("DB connection failed"),
        ):
            # Should complete without raising
            try:
                run_async(
                    _sos_mod.notify_trusted_contacts_of_sos(
                        sender_id=_make_uuid(),
                        sender_full_name="Test",
                        sender_phone="+10000000000",
                        emergency_id=_make_uuid(),
                        latitude=0.0,
                        longitude=0.0,
                    )
                )
                run_async(
                    _sos_mod.notify_trusted_contacts_of_cancellation(
                        sender_id=_make_uuid(),
                        sender_full_name="Test",
                        sender_phone="+10000000000",
                        emergency_id=_make_uuid(),
                    )
                )
            except Exception as exc:  # pragma: no cover
                self.fail(f"Wrapper raised unexpectedly: {exc}")


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

if __name__ == "__main__":
    print("=" * 60)
    print("SOS Notification Service — Unit Tests")
    print("=" * 60)
    loader = unittest.TestLoader()
    suite = unittest.TestSuite()
    suite.addTests(loader.loadTestsFromTestCase(TestNormalizePhone))
    suite.addTests(loader.loadTestsFromTestCase(TestSosNotificationService))
    suite.addTests(loader.loadTestsFromTestCase(TestCancellationNotifications))
    suite.addTests(loader.loadTestsFromTestCase(TestNotifyTrustedContactsWrapper))
    runner = unittest.TextTestRunner(verbosity=2)
    result = runner.run(suite)
    print("=" * 60)
    if result.wasSuccessful():
        print("ALL SOS NOTIFICATION TESTS PASSED SUCCESSFULLY!")
    else:
        print(
            f"TESTS FAILED: {len(result.failures)} failure(s), "
            f"{len(result.errors)} error(s)."
        )
        sys.exit(1)
    print("=" * 60)
