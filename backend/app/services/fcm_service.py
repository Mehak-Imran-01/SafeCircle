"""Reusable Firebase Cloud Messaging (FCM) notification service.

Provides `send_push_notifications`, a single function that accepts a list
of active FCM device tokens and dispatches a push notification via the
Firebase Admin SDK.

Design principles
-----------------
* Only active tokens are targeted; callers must pre-filter by is_active.
* FCM token values are NEVER written to logs (only their count or a masked
  prefix is used for diagnostics).
* Invalid / unregistered tokens are reported individually so callers can
  deactivate them in the database.
* If Firebase Admin was not initialised (credentials unavailable), the
  function returns immediately with an empty result — it never raises.
* All Firebase-level exceptions are caught and surfaced as structured
  ``NotificationResult`` objects so callers stay decoupled from the SDK.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass, field

from app.core.firebase import firebase_available

logger = logging.getLogger(__name__)


# ---------------------------------------------------------------------------
# Result types
# ---------------------------------------------------------------------------


@dataclass
class TokenFailure:
    """Describes a single token that could not receive a notification."""

    token_prefix: str  # first 8 chars — enough for diagnostics, not the full value
    error_code: str
    error_message: str
    is_invalid: bool  # True → token should be deactivated in the database


@dataclass
class NotificationResult:
    """Aggregate outcome of a send_push_notifications call."""

    total: int = 0
    success_count: int = 0
    failure_count: int = 0
    invalid_tokens: list[str] = field(default_factory=list)
    """Full tokens that are definitively invalid (safe to deactivate)."""
    failures: list[TokenFailure] = field(default_factory=list)


# ---------------------------------------------------------------------------
# Error codes that Firebase returns for defunct/unregistered tokens
# ---------------------------------------------------------------------------

_INVALID_TOKEN_ERROR_CODES: frozenset[str] = frozenset(
    {
        "registration-token-not-registered",
        "invalid-registration-token",
        "invalid-argument",
    }
)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------


def send_push_notifications(
    tokens: list[str],
    title: str,
    body: str,
    data: dict[str, str] | None = None,
) -> NotificationResult:
    """Send a push notification to one or more FCM device tokens.

    Parameters
    ----------
    tokens:
        List of **active** FCM registration token strings.  The caller is
        responsible for filtering out inactive tokens before calling this
        function.
    title:
        Notification title shown on the device.
    body:
        Notification body text shown on the device.
    data:
        Optional key/value string dict attached as a data payload.  Values
        must be strings; non-string values are silently coerced.

    Returns
    -------
    NotificationResult
        A structured summary of success / failure counts and any invalid
        tokens that the caller should deactivate in the database.
    """
    result = NotificationResult(total=len(tokens))

    if not tokens:
        return result

    if not firebase_available:
        logger.warning(
            "[FCM] Firebase Admin SDK is not initialised. "
            "Skipping notification dispatch for %d token(s).",
            len(tokens),
        )
        return result

    # Import here so the module can be safely imported without firebase-admin
    # installed (e.g. in minimal test environments).
    try:
        from firebase_admin import messaging  # noqa: PLC0415
    except ImportError:
        logger.error(
            "[FCM] firebase_admin.messaging could not be imported. "
            "Ensure firebase-admin is installed in the virtual environment."
        )
        return result

    # Coerce data values to strings as required by FCM
    safe_data: dict[str, str] | None = None
    if data:
        safe_data = {k: str(v) for k, v in data.items()}

    notification = messaging.Notification(title=title, body=body)

    # Build one Message per token (MulticastMessage is deprecated in newer SDKs
    # and batching via send_each is the recommended approach).
    messages = [
        messaging.Message(
            token=token,
            notification=notification,
            data=safe_data,
            android=messaging.AndroidConfig(priority="high"),
            apns=messaging.APNSConfig(
                headers={"apns-priority": "10"},
            ),
        )
        for token in tokens
    ]

    try:
        batch_response: messaging.BatchResponse = messaging.send_each(messages)
    except Exception:  # noqa: BLE001
        logger.exception(
            "[FCM] Unexpected error during send_each for %d token(s).", len(tokens)
        )
        result.failure_count = len(tokens)
        return result

    result.success_count = batch_response.success_count
    result.failure_count = batch_response.failure_count

    if batch_response.failure_count:
        for idx, send_response in enumerate(batch_response.responses):
            if send_response.success:
                continue

            token = tokens[idx]
            token_prefix = token[:8] if len(token) >= 8 else token

            exc = send_response.exception
            error_code = getattr(exc, "code", "unknown") if exc else "unknown"
            error_message = str(exc) if exc else "unknown error"
            is_invalid = str(error_code) in _INVALID_TOKEN_ERROR_CODES

            logger.warning(
                "[FCM] Delivery failed for token prefix '%s...': code=%s is_invalid=%s",
                token_prefix,
                error_code,
                is_invalid,
            )

            if is_invalid:
                result.invalid_tokens.append(token)

            result.failures.append(
                TokenFailure(
                    token_prefix=token_prefix,
                    error_code=str(error_code),
                    error_message=error_message,
                    is_invalid=is_invalid,
                )
            )

    logger.info(
        "[FCM] Notification dispatched — total=%d success=%d failure=%d",
        result.total,
        result.success_count,
        result.failure_count,
    )
    return result
