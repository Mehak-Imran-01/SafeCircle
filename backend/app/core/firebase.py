"""Firebase Admin SDK initialization for SafeCircle backend.

Initializes Firebase Admin only once at module import time.
Reads credentials from the FIREBASE_CREDENTIALS_PATH setting (resolved to a
physical path before passing to the SDK — private key contents are never
logged or exposed).

If credentials are unavailable (file missing, env var not set, or SDK error),
the module degrades gracefully: `firebase_app` is None and
`firebase_available` is False. Health endpoints are unaffected; callers
that need FCM must check `firebase_available` before proceeding.
"""

import logging

import firebase_admin
from firebase_admin import credentials

from app.core.config import settings

logger = logging.getLogger(__name__)

firebase_app: firebase_admin.App | None = None
firebase_available: bool = False


def _initialize_firebase() -> None:
    """Initialize Firebase Admin SDK using service account credentials.

    Called once at module import. All exceptions are caught so that an
    unavailable or mis-configured credentials file does not crash the server.
    """
    global firebase_app, firebase_available

    # Prevent double-initialisation if the module is somehow reloaded
    if firebase_admin._apps:  # noqa: SLF001  (accessing internal registry is safe here)
        firebase_app = firebase_admin.get_app()
        firebase_available = True
        logger.info("[Firebase] Admin SDK already initialised (existing app reused).")
        return

    resolved_path = settings.resolved_firebase_credentials_path
    if not resolved_path:
        raw = settings.FIREBASE_CREDENTIALS_PATH or "<not set>"
        logger.warning(
            "[Firebase] Service account credentials not found at '%s'. "
            "Firebase Cloud Messaging is UNAVAILABLE — push notifications will be skipped. "
            "Set FIREBASE_CREDENTIALS_PATH in backend/.env to enable FCM.",
            raw,
        )
        return

    try:
        # Build credentials from file — private key remains inside the SDK,
        # never read or logged by application code.
        cred = credentials.Certificate(resolved_path)
        firebase_app = firebase_admin.initialize_app(cred)
        firebase_available = True
        logger.info(
            "[Firebase] Admin SDK initialised successfully. FCM delivery is available."
        )
    except Exception:  # noqa: BLE001
        logger.exception(
            "[Firebase] Failed to initialise Admin SDK from '%s'. "
            "FCM notifications will be unavailable.",
            resolved_path,
        )


_initialize_firebase()
