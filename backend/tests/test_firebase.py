"""Unit tests for Firebase Admin SDK integration and FCM notification service.

Tests are fully offline — no real Firebase credentials or network calls are
used. The firebase_admin SDK and its internals are patched with unittest.mock.

Test groups
-----------
1. Firebase initialisation behaviour (credentials found / missing / SDK error)
2. FCM send_push_notifications — successful dispatch
3. FCM send_push_notifications — invalid/unregistered token handling
4. FCM send_push_notifications — firebase not available (graceful degradation)
5. FCM send_push_notifications — SDK raises unexpected exception
6. FCM send_push_notifications — empty token list
"""

from __future__ import annotations

import os
import sys
import types
import unittest
from unittest.mock import MagicMock, patch, PropertyMock

# ---------------------------------------------------------------------------
# Ensure backend root is on sys.path regardless of CWD
# ---------------------------------------------------------------------------
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

# Pre-import the fcm_service module so sys.modules is populated for all tests
import app.services.fcm_service as _fcm_svc_module  # noqa: E402


# ===========================================================================
# Helpers — build realistic-looking mock batch responses
# ===========================================================================


def _make_send_response(success: bool, error_code: str | None = None) -> MagicMock:
    resp = MagicMock()
    resp.success = success
    if success:
        resp.exception = None
    else:
        exc = MagicMock()
        exc.code = error_code or "internal-error"
        exc.__str__ = lambda self: f"Firebase error: {self.code}"
        resp.exception = exc
    return resp


def _make_batch_response(responses: list[MagicMock]) -> MagicMock:
    batch = MagicMock()
    batch.responses = responses
    batch.success_count = sum(1 for r in responses if r.success)
    batch.failure_count = sum(1 for r in responses if not r.success)
    return batch


# ===========================================================================
# 1. Firebase initialisation tests
# ===========================================================================


class TestFirebaseInitialisation(unittest.TestCase):
    """Tests for app.core.firebase._initialize_firebase()."""

    def _fresh_import(self) -> types.ModuleType:
        """Remove cached module so we can test fresh initialisation."""
        for mod_name in list(sys.modules.keys()):
            if "app.core.firebase" in mod_name:
                del sys.modules[mod_name]
        # Clear the firebase_admin internal app registry to prevent
        # "app already exists" errors between test runs.
        try:
            import firebase_admin
            for app_name in list(firebase_admin._apps.keys()):  # noqa: SLF001
                firebase_admin.delete_app(firebase_admin.get_app(app_name))
        except Exception:
            pass
        import importlib
        return importlib.import_module("app.core.firebase")

    def test_initialises_successfully_when_credentials_found(self):
        """firebase_available becomes True when credentials file is found."""
        mock_cred = MagicMock()
        mock_app = MagicMock()

        with (
            patch(
                "app.core.config.Settings.resolved_firebase_credentials_path",
                new_callable=PropertyMock,
                return_value="/fake/path.json",
            ),
            patch("firebase_admin._apps", {}),
            patch("firebase_admin.credentials.Certificate", return_value=mock_cred),
            patch("firebase_admin.initialize_app", return_value=mock_app),
        ):
            module = self._fresh_import()

        self.assertTrue(module.firebase_available)
        self.assertIsNotNone(module.firebase_app)

    def test_degrades_gracefully_when_credentials_not_found(self):
        """firebase_available stays False when no credentials path resolves."""
        with (
            patch(
                "app.core.config.Settings.resolved_firebase_credentials_path",
                new_callable=PropertyMock,
                return_value=None,
            ),
            patch("firebase_admin._apps", {}),
        ):
            module = self._fresh_import()

        self.assertFalse(module.firebase_available)
        self.assertIsNone(module.firebase_app)

    def test_degrades_gracefully_on_sdk_exception(self):
        """firebase_available stays False when Certificate() raises."""
        with (
            patch(
                "app.core.config.Settings.resolved_firebase_credentials_path",
                new_callable=PropertyMock,
                return_value="/fake/path.json",
            ),
            patch("firebase_admin._apps", {}),
            patch(
                "firebase_admin.credentials.Certificate",
                side_effect=Exception("Corrupted credentials"),
            ),
        ):
            module = self._fresh_import()

        self.assertFalse(module.firebase_available)
        self.assertIsNone(module.firebase_app)


# ===========================================================================
# 2. Successful dispatch
# ===========================================================================


class TestSendPushNotificationsSuccess(unittest.TestCase):
    """FCM send succeeds for all tokens."""

    def setUp(self):
        import app.services.fcm_service as svc
        self.svc = svc
        self._patcher = patch.object(svc, "firebase_available", True)
        self._patcher.start()

    def tearDown(self):
        self._patcher.stop()

    def test_all_tokens_succeed(self):
        tokens = ["token_aaa111", "token_bbb222"]
        responses = [_make_send_response(True), _make_send_response(True)]
        batch = _make_batch_response(responses)

        mock_messaging = MagicMock()
        mock_messaging.send_each.return_value = batch
        mock_messaging.Notification = MagicMock(return_value=MagicMock())
        mock_messaging.Message = MagicMock(return_value=MagicMock())
        mock_messaging.BatchResponse = MagicMock()

        with patch.dict("sys.modules", {"firebase_admin.messaging": mock_messaging}):
            result = self.svc.send_push_notifications(
                tokens=tokens,
                title="SOS Alert",
                body="Alice needs help!",
                data={"emergency_id": "abc-123", "latitude": "37.7749"},
            )

        self.assertEqual(result.total, 2)
        self.assertEqual(result.success_count, 2)
        self.assertEqual(result.failure_count, 0)
        self.assertEqual(result.invalid_tokens, [])
        self.assertEqual(result.failures, [])

    def test_data_values_coerced_to_strings(self):
        """Non-string data values must be coerced — FCM requires string values."""
        tokens = ["token_ccc333"]
        responses = [_make_send_response(True)]
        batch = _make_batch_response(responses)

        mock_messaging = MagicMock()
        mock_messaging.send_each.return_value = batch
        mock_messaging.Notification = MagicMock(return_value=MagicMock())
        mock_messaging.Message = MagicMock(return_value=MagicMock())

        with patch.dict("sys.modules", {"firebase_admin.messaging": mock_messaging}):
            self.svc.send_push_notifications(
                tokens=tokens,
                title="Test",
                body="Test body",
                data={"count": 3, "active": True},  # type: ignore[arg-type]
            )

        mock_messaging.send_each.assert_called_once()


# ===========================================================================
# 3. Invalid / unregistered token handling
# ===========================================================================


class TestSendPushNotificationsInvalidTokens(unittest.TestCase):
    """FCM correctly identifies and reports invalid/unregistered tokens."""

    def setUp(self):
        import app.services.fcm_service as svc
        self.svc = svc
        self._patcher = patch.object(svc, "firebase_available", True)
        self._patcher.start()

    def tearDown(self):
        self._patcher.stop()

    def test_invalid_token_identified_and_returned(self):
        tokens = ["valid_token_1234", "invalid_token_5678"]
        responses = [
            _make_send_response(True),
            _make_send_response(False, error_code="registration-token-not-registered"),
        ]
        batch = _make_batch_response(responses)

        mock_messaging = MagicMock()
        mock_messaging.send_each.return_value = batch
        mock_messaging.Notification = MagicMock(return_value=MagicMock())
        mock_messaging.Message = MagicMock(return_value=MagicMock())

        with patch.dict("sys.modules", {"firebase_admin.messaging": mock_messaging}):
            result = self.svc.send_push_notifications(
                tokens=tokens,
                title="Alert",
                body="Help needed",
            )

        self.assertEqual(result.success_count, 1)
        self.assertEqual(result.failure_count, 1)
        self.assertIn("invalid_token_5678", result.invalid_tokens)
        self.assertEqual(len(result.failures), 1)
        self.assertTrue(result.failures[0].is_invalid)
        self.assertEqual(result.failures[0].token_prefix, "invalid_")

    def test_non_invalid_error_not_in_invalid_tokens(self):
        """Transient errors (e.g. internal-error) must not mark token as invalid."""
        tokens = ["token_xyz_abcde"]
        responses = [_make_send_response(False, error_code="internal-error")]
        batch = _make_batch_response(responses)

        mock_messaging = MagicMock()
        mock_messaging.send_each.return_value = batch
        mock_messaging.Notification = MagicMock(return_value=MagicMock())
        mock_messaging.Message = MagicMock(return_value=MagicMock())

        with patch.dict("sys.modules", {"firebase_admin.messaging": mock_messaging}):
            result = self.svc.send_push_notifications(
                tokens=tokens,
                title="Alert",
                body="Body",
            )

        self.assertEqual(result.failure_count, 1)
        self.assertEqual(result.invalid_tokens, [])
        self.assertFalse(result.failures[0].is_invalid)


# ===========================================================================
# 4. Firebase not available — graceful degradation
# ===========================================================================


class TestSendPushNotificationsFirebaseUnavailable(unittest.TestCase):
    """When Firebase Admin is not initialised, function returns empty result."""

    def setUp(self):
        import app.services.fcm_service as svc
        self.svc = svc
        self._patcher = patch.object(svc, "firebase_available", False)
        self._patcher.start()

    def tearDown(self):
        self._patcher.stop()

    def test_returns_empty_result_without_raising(self):
        result = self.svc.send_push_notifications(
            tokens=["any_token"],
            title="Alert",
            body="Body",
        )
        self.assertEqual(result.total, 1)
        self.assertEqual(result.success_count, 0)
        self.assertEqual(result.failure_count, 0)
        self.assertEqual(result.invalid_tokens, [])
        self.assertEqual(result.failures, [])


# ===========================================================================
# 5. SDK raises unexpected exception
# ===========================================================================


class TestSendPushNotificationsSDKException(unittest.TestCase):
    """An unexpected SDK exception is caught and reported as failures."""

    def setUp(self):
        import app.services.fcm_service as svc
        self.svc = svc
        self._patcher = patch.object(svc, "firebase_available", True)
        self._patcher.start()

    def tearDown(self):
        self._patcher.stop()

    def test_sdk_exception_does_not_propagate(self):
        mock_messaging = MagicMock()
        mock_messaging.send_each.side_effect = RuntimeError("Unexpected SDK crash")
        mock_messaging.Notification = MagicMock(return_value=MagicMock())
        mock_messaging.Message = MagicMock(return_value=MagicMock())

        with patch.dict("sys.modules", {"firebase_admin.messaging": mock_messaging}):
            result = self.svc.send_push_notifications(
                tokens=["some_token"],
                title="Alert",
                body="Body",
            )

        self.assertEqual(result.failure_count, 1)
        self.assertEqual(result.success_count, 0)


# ===========================================================================
# 6. Empty token list
# ===========================================================================


class TestSendPushNotificationsEmptyList(unittest.TestCase):
    """Empty token list returns immediately without touching Firebase."""

    def setUp(self):
        import app.services.fcm_service as svc
        self.svc = svc
        self._patcher = patch.object(svc, "firebase_available", True)
        self._patcher.start()

    def tearDown(self):
        self._patcher.stop()

    def test_empty_tokens_returns_zero_counts(self):
        mock_messaging = MagicMock()

        with patch.dict("sys.modules", {"firebase_admin.messaging": mock_messaging}):
            result = self.svc.send_push_notifications(
                tokens=[],
                title="Alert",
                body="Body",
            )

        mock_messaging.send_each.assert_not_called()
        self.assertEqual(result.total, 0)
        self.assertEqual(result.success_count, 0)
        self.assertEqual(result.failure_count, 0)


# ===========================================================================
# Config: resolved_firebase_credentials_path
# ===========================================================================


class TestResolvedFirebaseCredentialsPath(unittest.TestCase):
    """Settings.resolved_firebase_credentials_path returns correct values."""

    def test_returns_none_when_path_not_set(self):
        from app.core.config import Settings
        s = Settings(FIREBASE_CREDENTIALS_PATH=None)
        self.assertIsNone(s.resolved_firebase_credentials_path)

    def test_returns_none_when_path_empty_string(self):
        from app.core.config import Settings
        s = Settings(FIREBASE_CREDENTIALS_PATH="")
        self.assertIsNone(s.resolved_firebase_credentials_path)

    def test_returns_none_when_file_does_not_exist(self):
        from app.core.config import Settings
        s = Settings(FIREBASE_CREDENTIALS_PATH="/nonexistent/path/cred.json")
        self.assertIsNone(s.resolved_firebase_credentials_path)

    def test_returns_path_when_file_exists(self):
        """Uses a real, temporary file to verify resolution succeeds."""
        import tempfile
        from app.core.config import Settings

        with tempfile.NamedTemporaryFile(suffix=".json", delete=False) as f:
            tmp_path = f.name

        try:
            s = Settings(FIREBASE_CREDENTIALS_PATH=tmp_path)
            resolved = s.resolved_firebase_credentials_path
            self.assertIsNotNone(resolved)
            self.assertEqual(resolved, tmp_path)
        finally:
            os.unlink(tmp_path)


# ===========================================================================
# Entry point
# ===========================================================================

if __name__ == "__main__":
    unittest.main(verbosity=2)
