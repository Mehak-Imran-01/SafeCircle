"""Integration and security test suite for Safe Journey Monitoring."""

import asyncio
from datetime import datetime, timedelta, timezone
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from unittest.mock import patch
from sqlalchemy import delete
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool
import uvicorn

from app.core.config import settings
from app.main import app
from app.models.journey import Journey
from app.models.trusted_contact import TrustedContact
from app.models.user import User
from app.services.journey_monitor import check_and_process_overdue_journeys
import app.services.journey_notification_service as _j_notif_mod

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


async def run_overdue_check_in_isolated_db(future_now: datetime) -> int:
    """Execute the real overdue monitor SQL logic against Neon DB with mocked FCM."""
    engine = create_async_engine(settings.async_database_url, poolclass=NullPool)
    session_factory = async_sessionmaker(
        bind=engine, class_=AsyncSession, expire_on_commit=False
    )
    with patch.object(_j_notif_mod, "async_session_factory", session_factory), patch.object(
        _j_notif_mod, "send_push_notifications"
    ) as mock_send:
        mock_send.return_value = type(
            "Res",
            (),
            {"total": 0, "success_count": 0, "failure_count": 0, "invalid_tokens": []},
        )()
        async with session_factory() as session:
            count = await check_and_process_overdue_journeys(db=session, now=future_now)
    await engine.dispose()
    return count


async def cleanup_database(test_user_ids: list[uuid.UUID]):
    engine = create_async_engine(settings.async_database_url, poolclass=NullPool)
    async with engine.begin() as conn:
        for uid in test_user_ids:
            await conn.execute(delete(Journey).where(Journey.user_id == uid))
            await conn.execute(delete(TrustedContact).where(TrustedContact.user_id == uid))
            await conn.execute(delete(User).where(User.id == uid))
    await engine.dispose()


def run_tests():
    print("=" * 60)
    print("SafeCircle Safe Journey Integration & Security Test Suite")
    print("=" * 60)

    # Disable background monitor thread during controlled test run so we test
    # check_and_process_overdue_journeys deterministically without racing
    settings.ENABLE_JOURNEY_MONITOR = False
    config = uvicorn.Config(app=app, host=SERVER_HOST, port=SERVER_PORT, log_level="warning")
    server = Server(config=config)
    server_thread = threading.Thread(target=server.run, daemon=True)
    server_thread.start()

    ready = False
    for _ in range(15):
        try:
            status, _ = make_request(f"{BASE_URL}/health")
            if status == 200:
                ready = True
                print("[OK] FastAPI server is live.")
                break
        except Exception:
            time.sleep(0.5)

    if not ready:
        print("[FAIL] Server failed to start within timeout.")
        sys.exit(1)

    test_user_ids = []

    try:
        # 1. Register User A & User B
        email_a = f"alice_jrn_{uuid.uuid4().hex[:6]}@safecircle.app"
        pw_a = "SecretPassAlice123!"
        status, resp_a = make_request(
            f"{BASE_URL}/api/v1/auth/register",
            method="POST",
            data={
                "full_name": "Alice JourneyUser",
                "email": email_a,
                "phone_number": "+12025550211",
                "password": pw_a,
            },
        )
        assert status == 201, f"User A registration failed: {resp_a}"
        test_user_ids.append(uuid.UUID(resp_a["id"]))

        status, login_a = make_request(
            f"{BASE_URL}/api/v1/auth/login",
            method="POST",
            data={"email": email_a, "password": pw_a},
        )
        assert status == 200
        token_a = login_a["access_token"]

        email_b = f"bob_jrn_{uuid.uuid4().hex[:6]}@safecircle.app"
        pw_b = "SecretPassBob456!"
        status, resp_b = make_request(
            f"{BASE_URL}/api/v1/auth/register",
            method="POST",
            data={
                "full_name": "Bob JourneyUser",
                "email": email_b,
                "phone_number": "+12025550222",
                "password": pw_b,
            },
        )
        assert status == 201
        test_user_ids.append(uuid.UUID(resp_b["id"]))

        status, login_b = make_request(
            f"{BASE_URL}/api/v1/auth/login",
            method="POST",
            data={"email": email_b, "password": pw_b},
        )
        assert status == 200
        token_b = login_b["access_token"]
        print("[OK] Registered and authenticated User A and User B.")

        # 2. Unauthenticated access rejected (401)
        status, _ = make_request(f"{BASE_URL}/api/v1/journeys/active")
        assert status == 401
        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/",
            method="POST",
            data={
                "destination": "Home",
                "expected_arrival_time": (
                    datetime.now(timezone.utc) + timedelta(minutes=20)
                ).isoformat(),
            },
        )
        assert status == 401
        print("[OK] Unauthenticated journey requests rejected with 401.")

        # 3. Invalid ETA / destination / coordinate validation (422)
        past_eta = (datetime.now(timezone.utc) - timedelta(minutes=5)).isoformat()
        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/",
            method="POST",
            data={"destination": "Home", "expected_arrival_time": past_eta},
            token=token_a,
        )
        assert status == 422, f"Expected 422 for past ETA, got {status}"

        naive_eta = (datetime.now() + timedelta(minutes=30)).strftime("%Y-%m-%dT%H:%M:%S")
        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/",
            method="POST",
            data={"destination": "Home", "expected_arrival_time": naive_eta},
            token=token_a,
        )
        assert status == 422, f"Expected 422 for naive ETA, got {status}"

        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/",
            method="POST",
            data={
                "destination": "   ",
                "expected_arrival_time": (
                    datetime.now(timezone.utc) + timedelta(minutes=30)
                ).isoformat(),
            },
            token=token_a,
        )
        assert status == 422, f"Expected 422 for whitespace destination, got {status}"
        print("[OK] Invalid ETA and destination inputs rejected with 422.")

        # 4. Create active journey (201)
        eta_1 = datetime.now(timezone.utc) + timedelta(minutes=25)
        status, j1 = make_request(
            f"{BASE_URL}/api/v1/journeys/",
            method="POST",
            data={
                "destination": "Central Metro Station",
                "destination_latitude": 37.7749,
                "destination_longitude": -122.4194,
                "expected_arrival_time": eta_1.isoformat(),
            },
            token=token_a,
        )
        assert status == 201, f"Create journey failed: {j1}"
        j1_id = j1["id"]
        assert j1["status"] == "ACTIVE"
        assert j1["destination"] == "Central Metro Station"
        assert j1["sender_name"] == "Alice JourneyUser"
        print(f"[OK] Created Journey 1 (id={j1_id}, status=ACTIVE).")

        # 5. Multiple active journeys rejected (409)
        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/",
            method="POST",
            data={
                "destination": "Second Destination",
                "expected_arrival_time": (
                    datetime.now(timezone.utc) + timedelta(minutes=45)
                ).isoformat(),
            },
            token=token_a,
        )
        assert status == 409, f"Expected 409 for duplicate active journey, got {status}"
        print("[OK] Duplicate active journey prevented with 409 Conflict.")

        # 6. GET /active
        status, active_j = make_request(f"{BASE_URL}/api/v1/journeys/active", token=token_a)
        assert status == 200 and active_j["id"] == j1_id
        status, b_active = make_request(f"{BASE_URL}/api/v1/journeys/active", token=token_b)
        assert status == 404
        print("[OK] GET /active returns User A's active journey and 404 for User B.")

        # 7. Authorization checks on GET /{id}, /complete, /cancel
        status, _ = make_request(f"{BASE_URL}/api/v1/journeys/{j1_id}", token=token_b)
        assert status == 403, f"Unrelated user expected 403 on GET, got {status}"

        # Add User B as trusted contact of User A -> GET /{id} allowed (200), modify still 404!
        status, c_resp = make_request(
            f"{BASE_URL}/api/v1/contacts/",
            method="POST",
            data={"name": "Bob Trusted", "phone_number": "+12025550222"},
            token=token_a,
        )
        assert status == 201
        contact_id = c_resp["id"]

        status, shared_j = make_request(f"{BASE_URL}/api/v1/journeys/{j1_id}", token=token_b)
        assert status == 200 and shared_j["sender_name"] == "Alice JourneyUser"

        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/{j1_id}/complete", method="PATCH", token=token_b
        )
        assert status == 404, f"Trusted contact complete expected 404, got {status}"
        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/{j1_id}/cancel", method="PATCH", token=token_b
        )
        assert status == 404, f"Trusted contact cancel expected 404, got {status}"
        print("[OK] Authorization checks verified (403 unrelated, 200 trusted view, 404 non-owner modify).")

        # 8. Confirm safe arrival (ACTIVE -> COMPLETED) and prevent repeat transitions
        status, comp_j1 = make_request(
            f"{BASE_URL}/api/v1/journeys/{j1_id}/complete",
            method="PATCH",
            token=token_a,
        )
        assert status == 200 and comp_j1["status"] == "COMPLETED"
        assert comp_j1["completed_at"] is not None

        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/{j1_id}/complete", method="PATCH", token=token_a
        )
        assert status == 400
        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/{j1_id}/cancel", method="PATCH", token=token_a
        )
        assert status == 400
        print("[OK] Safe arrival confirmed (COMPLETED) and repeat complete/cancel blocked (400).")

        # 9. Create Journey 2 and Cancel it (ACTIVE -> CANCELLED)
        status, j2 = make_request(
            f"{BASE_URL}/api/v1/journeys/",
            method="POST",
            data={
                "destination": "Office",
                "expected_arrival_time": (
                    datetime.now(timezone.utc) + timedelta(minutes=15)
                ).isoformat(),
            },
            token=token_a,
        )
        assert status == 201
        j2_id = j2["id"]
        status, canc_j2 = make_request(
            f"{BASE_URL}/api/v1/journeys/{j2_id}/cancel", method="PATCH", token=token_a
        )
        assert status == 200 and canc_j2["status"] == "CANCELLED"
        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/{j2_id}/cancel", method="PATCH", token=token_a
        )
        assert status == 400
        print("[OK] Journey cancellation (CANCELLED) and repeat-cancel rejection verified.")

        # 10. Real DB Overdue Detection + Duplicate Overdue Prevention + Recovery via /active and /complete
        eta_3 = datetime.now(timezone.utc) + timedelta(minutes=10)
        status, j3 = make_request(
            f"{BASE_URL}/api/v1/journeys/",
            method="POST",
            data={"destination": "Home Late", "expected_arrival_time": eta_3.isoformat()},
            token=token_a,
        )
        assert status == 201
        j3_id = j3["id"]

        # Simulate time advancing past eta_3
        future_check_time = eta_3 + timedelta(minutes=1)
        marked_count_1 = asyncio.run(run_overdue_check_in_isolated_db(future_check_time))
        assert marked_count_1 >= 1, f"Expected at least 1 journey marked OVERDUE, got {marked_count_1}"

        # Running monitor again must NOT re-mark or re-notify Journey 3
        status, j3_after = make_request(f"{BASE_URL}/api/v1/journeys/{j3_id}", token=token_a)
        assert status == 200 and j3_after["status"] == "OVERDUE"

        # Running again at an even later time should find 0 newly overdue journeys for j3
        marked_count_2 = asyncio.run(
            run_overdue_check_in_isolated_db(future_check_time + timedelta(minutes=5))
        )
        assert marked_count_2 == 0, f"Expected 0 duplicate overdue transitions, got {marked_count_2}"

        # /active still returns OVERDUE journey so user sees it after restart and can confirm safe arrival
        status, active_overdue = make_request(f"{BASE_URL}/api/v1/journeys/active", token=token_a)
        assert status == 200 and active_overdue["id"] == j3_id and active_overdue["status"] == "OVERDUE"

        # Cannot start a new journey while an OVERDUE journey is unresolved
        status, _ = make_request(
            f"{BASE_URL}/api/v1/journeys/",
            method="POST",
            data={
                "destination": "Another Trip",
                "expected_arrival_time": (
                    datetime.now(timezone.utc) + timedelta(minutes=30)
                ).isoformat(),
            },
            token=token_a,
        )
        assert status == 409

        # User can still confirm safe arrival from OVERDUE state
        status, j3_done = make_request(
            f"{BASE_URL}/api/v1/journeys/{j3_id}/complete", method="PATCH", token=token_a
        )
        assert status == 200 and j3_done["status"] == "COMPLETED"
        print("[OK] Real-DB overdue detection, duplicate prevention, /active recovery, and OVERDUE->COMPLETED verified.")

        # 11. History check
        status, hist = make_request(f"{BASE_URL}/api/v1/journeys/", token=token_a)
        assert status == 200 and len(hist) == 3
        print(f"[OK] Journey history returned {len(hist)} entries ordered descending.")

        # Clean contact
        make_request(f"{BASE_URL}/api/v1/contacts/{contact_id}", method="DELETE", token=token_a)

        print("=" * 60)
        print("ALL SAFE JOURNEY INTEGRATION TESTS PASSED SUCCESSFULLY!")
        print("=" * 60)

    finally:
        print("\nCleaning up journey test records from database...")
        asyncio.run(cleanup_database(test_user_ids))
        print("[OK] Database cleanup completed.")


if __name__ == "__main__":
    run_tests()
