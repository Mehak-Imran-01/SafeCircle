"""Integration and security test suite for FCM Device Token Registration."""

import asyncio
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request
import uuid

# Add backend directory to sys.path
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import create_async_engine
from sqlalchemy.pool import NullPool
import uvicorn

from app.core.config import settings
from app.main import app
from app.models.device_token import DeviceToken
from app.models.emergency import Emergency
from app.models.trusted_contact import TrustedContact
from app.models.user import User

SERVER_HOST = "127.0.0.1"
SERVER_PORT = 8000
BASE_URL = f"http://{SERVER_HOST}:{SERVER_PORT}"


class Server(uvicorn.Server):
    def install_signal_handlers(self):
        pass


def make_request(url: str, method: str = "GET", data: dict | None = None, token: str | None = None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"

    encoded_data = json.dumps(data).encode("utf-8") if data is not None else None
    req = urllib.request.Request(url, data=encoded_data, headers=headers, method=method)

    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            body = resp.read().decode("utf-8")
            return resp.status, json.loads(body) if body else {}
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8")
        try:
            parsed = json.loads(body)
        except Exception:
            parsed = {"raw": body}
        return e.code, parsed


async def cleanup_database(test_user_ids: list[uuid.UUID]):
    """Clean up test users, device tokens, contacts, and emergencies using an isolated NullPool engine."""
    engine = create_async_engine(settings.async_database_url, poolclass=NullPool)
    async with engine.begin() as conn:
        for uid in test_user_ids:
            await conn.execute(delete(DeviceToken).where(DeviceToken.user_id == uid))
            await conn.execute(delete(Emergency).where(Emergency.user_id == uid))
            await conn.execute(delete(TrustedContact).where(TrustedContact.user_id == uid))
            await conn.execute(delete(User).where(User.id == uid))
    await engine.dispose()


def run_tests():
    print("=" * 60)
    print("SafeCircle FCM Device Token Integration & Security Test Suite")
    print("=" * 60)

    config = uvicorn.Config(app=app, host=SERVER_HOST, port=SERVER_PORT, log_level="warning")
    server = Server(config=config)
    server_thread = threading.Thread(target=server.run, daemon=True)
    server_thread.start()

    # Wait for server readiness
    ready = False
    for attempt in range(15):
        try:
            status, _ = make_request(f"{BASE_URL}/health")
            if status == 200:
                ready = True
                print("[OK] FastAPI server is live and responsive.")
                break
        except Exception:
            time.sleep(0.5)

    if not ready:
        print("[FAIL] Server failed to start within timeout.")
        sys.exit(1)

    test_user_ids = []

    try:
        # 1. Register User A
        email_a = f"alice_fcm_{uuid.uuid4().hex[:6]}@safecircle.app"
        pw_a = "SecretPassAlice123!"
        status, resp_a = make_request(
            f"{BASE_URL}/api/v1/auth/register",
            method="POST",
            data={
                "full_name": "Alice FCMTester",
                "email": email_a,
                "phone_number": "+12025550111",
                "password": pw_a,
            },
        )
        assert status == 201, f"User A registration failed: {resp_a}"
        user_a_id = uuid.UUID(resp_a["id"])
        test_user_ids.append(user_a_id)

        # Login User A
        status, login_a = make_request(
            f"{BASE_URL}/api/v1/auth/login",
            method="POST",
            data={"email": email_a, "password": pw_a},
        )
        assert status == 200, f"User A login failed: {login_a}"
        token_a = login_a["access_token"]
        print(f"[OK] Registered and authenticated User A ({email_a}).")

        # 2. Register User B (for cross-user testing)
        email_b = f"bob_fcm_{uuid.uuid4().hex[:6]}@safecircle.app"
        pw_b = "SecretPassBob456!"
        status, resp_b = make_request(
            f"{BASE_URL}/api/v1/auth/register",
            method="POST",
            data={
                "full_name": "Bob FCMTester",
                "email": email_b,
                "phone_number": "+12025550122",
                "password": pw_b,
            },
        )
        assert status == 201, f"User B registration failed: {resp_b}"
        user_b_id = uuid.UUID(resp_b["id"])
        test_user_ids.append(user_b_id)

        # Login User B
        status, login_b = make_request(
            f"{BASE_URL}/api/v1/auth/login",
            method="POST",
            data={"email": email_b, "password": pw_b},
        )
        assert status == 200, f"User B login failed: {login_b}"
        token_b = login_b["access_token"]
        print(f"[OK] Registered and authenticated User B ({email_b}).")

        # -------------------------------------------------------------
        # Test 1: Unauthorized Access Rejection -> 401
        # -------------------------------------------------------------
        status, _ = make_request(
            f"{BASE_URL}/api/v1/devices/register",
            method="POST",
            data={"token": "sample_fcm_token_1234567890", "platform": "android"},
        )
        assert status == 401, f"Expected 401, got {status}"

        status, _ = make_request(
            f"{BASE_URL}/api/v1/devices/unregister",
            method="POST",
            data={"token": "sample_fcm_token_1234567890"},
        )
        assert status == 401, f"Expected 401, got {status}"
        print("[OK] Unauthenticated device requests properly rejected with 401.")

        # -------------------------------------------------------------
        # Test 2: Authenticated Device Token Registration -> 200
        # -------------------------------------------------------------
        sample_token_1 = f"fcm_token_alice_{uuid.uuid4().hex}"
        status, reg_resp = make_request(
            f"{BASE_URL}/api/v1/devices/register",
            method="POST",
            data={"token": sample_token_1, "platform": "android"},
            token=token_a,
        )
        assert status == 200, f"Device registration failed ({status}): {reg_resp}"
        assert reg_resp["is_active"] is True
        assert reg_resp["platform"] == "android"
        assert "id" in reg_resp
        device_1_id = reg_resp["id"]
        # Notice token itself is NOT leaked in the response
        assert "token" not in reg_resp
        print(f"[OK] Device token registered successfully for User A (device_id={device_1_id}).")

        # -------------------------------------------------------------
        # Test 3: Duplicate Token Handling -> Update instead of duplicate
        # -------------------------------------------------------------
        # Re-registering same token with User A
        status, dup_resp = make_request(
            f"{BASE_URL}/api/v1/devices/register",
            method="POST",
            data={"token": sample_token_1, "platform": "android"},
            token=token_a,
        )
        assert status == 200, f"Re-registration failed: {dup_resp}"
        assert dup_resp["id"] == device_1_id, "Same token should update existing record, not duplicate"
        assert dup_resp["is_active"] is True

        # Reassigning same device token to User B (e.g. account switch on same physical device)
        status, switch_resp = make_request(
            f"{BASE_URL}/api/v1/devices/register",
            method="POST",
            data={"token": sample_token_1, "platform": "android"},
            token=token_b,
        )
        assert status == 200
        assert switch_resp["id"] == device_1_id, "Token record ID must remain unchanged and unique"
        print("[OK] Duplicate token handling verified: updates user association without duplicating rows.")

        # -------------------------------------------------------------
        # Test 4: Cross-User Protection -> User A cannot unregister User B's token
        # -------------------------------------------------------------
        # Token 1 now belongs to User B. User A attempts to unregister it.
        status, unauth_unreg = make_request(
            f"{BASE_URL}/api/v1/devices/unregister",
            method="POST",
            data={"token": sample_token_1},
            token=token_a,
        )
        assert status == 404, f"Cross-user unregister expected 404, got {status}"
        print("[OK] Cross-user token deactivation strictly blocked with 404 Not Found.")

        # -------------------------------------------------------------
        # Test 5: Unregistering User's Own Token -> 200
        # -------------------------------------------------------------
        # User B unregisters their token
        status, unreg_resp = make_request(
            f"{BASE_URL}/api/v1/devices/unregister",
            method="POST",
            data={"token": sample_token_1},
            token=token_b,
        )
        assert status == 200, f"Unregister failed: {unreg_resp}"
        assert unreg_resp["status"] == "success"
        print("[OK] User successfully unregistered own device token.")

        # Unregistering non-existent token -> 404
        status, fake_unreg = make_request(
            f"{BASE_URL}/api/v1/devices/unregister",
            method="POST",
            data={"token": "non_existent_token_1234567890"},
            token=token_b,
        )
        assert status == 404, f"Expected 404 for unknown token, got {status}"
        print("[OK] Nonexistent token unregistration correctly returns 404.")

        # -------------------------------------------------------------
        # Test 6: Reactivation on Re-registration
        # -------------------------------------------------------------
        # Now User B re-registers the deactivated token
        status, reactivate_resp = make_request(
            f"{BASE_URL}/api/v1/devices/register",
            method="POST",
            data={"token": sample_token_1, "platform": "android"},
            token=token_b,
        )
        assert status == 200
        assert reactivate_resp["is_active"] is True, "Token must be reactivated upon re-registration"
        print("[OK] Previously unregistered token reactivated upon re-registration.")

        # -------------------------------------------------------------
        # Test 7: Regression Check - Auth, Contacts, Emergencies, Health
        # -------------------------------------------------------------
        status_root, _ = make_request(f"{BASE_URL}/")
        assert status_root == 200
        status_health, _ = make_request(f"{BASE_URL}/health")
        assert status_health == 200
        status_v1_health, _ = make_request(f"{BASE_URL}/api/v1/health")
        assert status_v1_health == 200

        # Auth profile
        status_me, resp_me = make_request(f"{BASE_URL}/api/v1/auth/me", token=token_a)
        assert status_me == 200 and resp_me["email"] == email_a

        # Contacts endpoint
        status_c_list, contacts_list = make_request(f"{BASE_URL}/api/v1/contacts/", token=token_a)
        assert status_c_list == 200

        # Emergencies active endpoint
        status_sos_active, _ = make_request(f"{BASE_URL}/api/v1/emergencies/active", token=token_a)
        assert status_sos_active == 404  # No active emergency

        print("[OK] Full regression check passed: root, health, auth/me, contacts, and emergencies healthy.")

        print("=" * 60)
        print("ALL FCM DEVICE TOKEN INTEGRATION TESTS PASSED SUCCESSFULLY!")
        print("=" * 60)

    finally:
        # Cleanup test records in Neon database
        print("\nCleaning up test records from database...")
        asyncio.run(cleanup_database(test_user_ids))
        print("[OK] Database cleanup completed.")


if __name__ == "__main__":
    run_tests()
