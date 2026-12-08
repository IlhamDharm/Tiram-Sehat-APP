"""Unit and route tests for the Administrator web dashboard & API module."""
from __future__ import annotations

import asyncio
import gzip
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, MagicMock, patch

from fastapi.testclient import TestClient
from starlette.requests import Request

from app.core.config import settings
from app.core.deps import require_admin
from app.core.exceptions import AppException
from app.core.security import create_access_token, hash_pin
from app.main import create_app
from app.modules.admin import service as admin_service
from app.modules.kumbungs import repository as kumbungs_repo


def _make_request(
    method: str = "GET",
    headers: list[tuple[bytes, bytes]] | None = None,
) -> Request:
    scope = {
        "type": "http",
        "method": method,
        "path": "/api/v1/admin/managers",
        "headers": headers or [],
    }
    return Request(scope)


def _fake_with_transaction(mock_conn: object):
    async def _runner(fn, *args, **kwargs):
        return await fn(mock_conn, *args, **kwargs)

    return _runner


class AdminDependencyTests(unittest.TestCase):
    def test_require_admin_rejects_missing_credentials(self) -> None:
        req = _make_request("GET")
        with self.assertRaises(AppException) as ctx:
            asyncio.run(require_admin(req, None))
        self.assertEqual(ctx.exception.status_code, 401)
        self.assertEqual(ctx.exception.code, "UNAUTHENTICATED")

    def test_require_admin_blocks_farmer_and_officer_tokens(self) -> None:
        for role in ("farmer", "officer"):
            token = create_access_token("u-1", role)
            req = _make_request("GET")
            with self.assertRaises(AppException) as ctx:
                asyncio.run(require_admin(req, f"Bearer {token}"))
            self.assertEqual(ctx.exception.status_code, 403)
            self.assertEqual(ctx.exception.code, "FORBIDDEN")

    def test_require_admin_allows_admin_bearer_token(self) -> None:
        token = create_access_token("adm-1", "admin")
        req = _make_request("POST")
        claims = asyncio.run(require_admin(req, f"Bearer {token}"))
        self.assertEqual(claims["user_id"], "adm-1")
        self.assertEqual(claims["role"], "admin")

    def test_require_admin_cookie_get_and_csrf_enforcement_on_mutations(self) -> None:
        token = create_access_token("adm-2", "admin")
        cookie_hdr = (
            b"cookie",
            f"{settings.ADMIN_COOKIE_NAME}={token}".encode("ascii"),
        )

        # GET with cookie succeeds without CSRF header
        get_req = _make_request("GET", headers=[cookie_hdr])
        claims = asyncio.run(require_admin(get_req, None))
        self.assertEqual(claims["user_id"], "adm-2")

        # Mutating methods with cookie require X-Admin-CSRF: 1
        for method in ("POST", "PATCH", "DELETE"):
            bad_req = _make_request(method, headers=[cookie_hdr])
            with self.assertRaises(AppException) as ctx:
                asyncio.run(require_admin(bad_req, None))
            self.assertEqual(ctx.exception.status_code, 403)
            self.assertEqual(ctx.exception.code, "CSRF_FAILED")

        # Mutating method with cookie + CSRF header succeeds
        ok_req = _make_request(
            "POST",
            headers=[cookie_hdr, (b"x-admin-csrf", b"1")],
        )
        ok_claims = asyncio.run(require_admin(ok_req, None))
        self.assertEqual(ok_claims["user_id"], "adm-2")


class AdminAuthAndRateLimitTests(unittest.TestCase):
    def setUp(self) -> None:
        admin_service.login_rate_limiter.reset()

    def tearDown(self) -> None:
        admin_service.login_rate_limiter.reset()

    def test_admin_login_rejects_wrong_password_and_rate_limits_after_five_failures(self) -> None:
        fake_admin = {
            "id": "a0000000-0000-0000-0000-000000000099",
            "name": "Admin Utama",
            "phone": "081200000001",
            "email": "admin@tiramsehat.id",
            "pin_hash": hash_pin("secret123"),
            "role": "admin",
            "is_active": True,
        }
        with patch(
            "app.modules.admin.repository.find_admin_by_identifier",
            new=AsyncMock(return_value=fake_admin),
        ):
            for _ in range(5):
                with self.assertRaises(AppException) as ctx:
                    asyncio.run(
                        admin_service.admin_login(
                            "admin@tiramsehat.id", "wrongpass", ip="10.0.0.5"
                        )
                    )
                self.assertEqual(ctx.exception.status_code, 401)

            with self.assertRaises(AppException) as blocked:
                asyncio.run(
                    admin_service.admin_login(
                        "admin@tiramsehat.id", "secret123", ip="10.0.0.5"
                    )
                )
            self.assertEqual(blocked.exception.status_code, 429)
            self.assertEqual(blocked.exception.code, "RATE_LIMITED")

    def test_admin_login_blocks_inactive_admin(self) -> None:
        inactive_admin = {
            "id": "a0000000-0000-0000-0000-000000000098",
            "name": "Admin Nonaktif",
            "phone": "081200000002",
            "email": "inactive@tiramsehat.id",
            "pin_hash": hash_pin("secret123"),
            "role": "admin",
            "is_active": False,
        }
        with patch(
            "app.modules.admin.repository.find_admin_by_identifier",
            new=AsyncMock(return_value=inactive_admin),
        ):
            with self.assertRaises(AppException) as ctx:
                asyncio.run(
                    admin_service.admin_login(
                        "inactive@tiramsehat.id", "secret123", ip="10.0.0.6"
                    )
                )
            self.assertEqual(ctx.exception.status_code, 403)
            self.assertEqual(ctx.exception.code, "ACCOUNT_INACTIVE")


class AdminManagerServiceTests(unittest.TestCase):
    VALID_UUID = "11111111-2222-3333-4444-555555555555"

    def test_create_manager_validates_numeric_pin(self) -> None:
        for bad_pin in ("123", "abcdef", "123456789"):
            with self.assertRaises(AppException) as ctx:
                asyncio.run(
                    admin_service.create_manager(
                        name="Pengelola Uji",
                        phone="081234567890",
                        pin=bad_pin,
                    )
                )
            self.assertEqual(ctx.exception.status_code, 400)
            self.assertEqual(ctx.exception.code, "VALIDATION_ERROR")

    def test_create_manager_rejects_duplicate_phone_or_email(self) -> None:
        with patch(
            "app.modules.admin.repository.find_conflict_user",
            new=AsyncMock(return_value={"id": "x", "phone": "081234567890", "email": None}),
        ):
            with self.assertRaises(AppException) as ctx:
                asyncio.run(
                    admin_service.create_manager(
                        name="Pengelola Uji",
                        phone="0812-3456-7890",
                        pin="123456",
                    )
                )
            self.assertEqual(ctx.exception.status_code, 409)

        with patch(
            "app.modules.admin.repository.find_conflict_user",
            new=AsyncMock(
                return_value={
                    "id": "x",
                    "phone": "08999999999",
                    "email": "dup@tiramsehat.id",
                }
            ),
        ):
            with self.assertRaises(AppException) as ctx2:
                asyncio.run(
                    admin_service.create_manager(
                        name="Pengelola Uji",
                        phone="081234567890",
                        email="DUP@TiramSehat.id",
                        pin="123456",
                    )
                )
            self.assertEqual(ctx2.exception.status_code, 409)

    def test_create_manager_rejects_duplicate_initial_kumbung_code(self) -> None:
        with (
            patch(
                "app.modules.admin.repository.find_conflict_user",
                new=AsyncMock(return_value=None),
            ),
            patch(
                "app.modules.kumbungs.repository.find_kumbung_by_code",
                new=AsyncMock(return_value={"id": "k1", "code": "K-01"}),
            ),
        ):
            with self.assertRaises(AppException) as ctx:
                asyncio.run(
                    admin_service.create_manager(
                        name="Pengelola Uji",
                        phone="081234567890",
                        pin="123456",
                        initial_kumbung={"code": "k-01", "name": "Kumbung Satu"},
                    )
                )
            self.assertEqual(ctx.exception.status_code, 409)

    def test_create_manager_succeeds_and_normalizes_fields(self) -> None:
        mock_conn = object()
        mock_create = AsyncMock(
            return_value={
                "id": self.VALID_UUID,
                "name": "Pengelola Baru",
                "phone": "081234567890",
                "email": "mgr@tiramsehat.id",
                "is_active": True,
                "kumbung_count": 1,
                "farmer_count": 0,
            }
        )
        with (
            patch(
                "app.modules.admin.repository.find_conflict_user",
                new=AsyncMock(return_value=None),
            ),
            patch(
                "app.modules.kumbungs.repository.find_kumbung_by_code",
                new=AsyncMock(return_value=None),
            ),
            patch(
                "app.modules.admin.service.with_transaction",
                new=_fake_with_transaction(mock_conn),
            ),
            patch("app.modules.admin.repository.create_manager", new=mock_create),
        ):
            res = asyncio.run(
                admin_service.create_manager(
                    name="  Pengelola Baru ",
                    phone="0812-3456 7890",
                    email="  MGR@TiramSehat.ID ",
                    pin="654321",
                    initial_kumbung={
                        "code": " k-09 ",
                        "name": " Kumbung Sembilan ",
                        "address": " Margomulyo ",
                    },
                )
            )
        self.assertEqual(res["id"], self.VALID_UUID)
        kwargs = mock_create.call_args.kwargs
        self.assertEqual(kwargs["name"], "Pengelola Baru")
        self.assertEqual(kwargs["phone"], "081234567890")
        self.assertEqual(kwargs["email"], "mgr@tiramsehat.id")
        self.assertEqual(
            kwargs["initial_kumbung"],
            {"code": "K-09", "name": "Kumbung Sembilan", "address": "Margomulyo"},
        )

    def test_reset_pin_and_toggle_status(self) -> None:
        mock_conn = object()
        mock_update_pin = AsyncMock(return_value=True)
        mock_set_status = AsyncMock(
            return_value={
                "id": self.VALID_UUID,
                "name": "Pengelola",
                "is_active": False,
            }
        )
        with (
            patch(
                "app.modules.admin.service.with_transaction",
                new=_fake_with_transaction(mock_conn),
            ),
            patch(
                "app.modules.admin.repository.update_user_pin_and_revoke",
                new=mock_update_pin,
            ),
            patch(
                "app.modules.admin.repository.set_manager_active_status",
                new=mock_set_status,
            ),
        ):
            asyncio.run(admin_service.reset_manager_pin(self.VALID_UUID, "246810"))
            mock_update_pin.assert_awaited_once()
            self.assertEqual(mock_update_pin.call_args.kwargs["role_filter"], "officer")

            updated = asyncio.run(admin_service.set_manager_status(self.VALID_UUID, False))
            self.assertFalse(updated["is_active"])
            mock_set_status.assert_awaited_once_with(mock_conn, self.VALID_UUID, False)

    def test_delete_manager_blocks_when_operational_records_exist(self) -> None:
        mock_conn = object()
        mock_delete = AsyncMock(return_value=True)
        with (
            patch(
                "app.modules.admin.service.with_transaction",
                new=_fake_with_transaction(mock_conn),
            ),
            patch(
                "app.modules.admin.repository.count_manager_operational_records",
                new=AsyncMock(
                    return_value={
                        "exists_flag": 1,
                        "kumbungs": 1,
                        "kumbung_managers": 1,
                        "farmer_relations": 0,
                        "scans": 0,
                        "harvests": 0,
                    }
                ),
            ),
            patch("app.modules.admin.repository.delete_manager_row", new=mock_delete),
        ):
            with self.assertRaises(AppException) as ctx:
                asyncio.run(admin_service.delete_manager(self.VALID_UUID))
            self.assertEqual(ctx.exception.status_code, 409)
            self.assertEqual(ctx.exception.code, "HAS_OPERATIONAL_DATA")
            mock_delete.assert_not_awaited()

    def test_delete_manager_succeeds_when_unused(self) -> None:
        mock_conn = object()
        mock_delete = AsyncMock(return_value=True)
        with (
            patch(
                "app.modules.admin.service.with_transaction",
                new=_fake_with_transaction(mock_conn),
            ),
            patch(
                "app.modules.admin.repository.count_manager_operational_records",
                new=AsyncMock(
                    return_value={
                        "exists_flag": 1,
                        "kumbungs": 0,
                        "kumbung_managers": 0,
                        "farmer_relations": 0,
                        "scans": 0,
                        "harvests": 0,
                    }
                ),
            ),
            patch("app.modules.admin.repository.delete_manager_row", new=mock_delete),
        ):
            asyncio.run(admin_service.delete_manager(self.VALID_UUID))
            mock_delete.assert_awaited_once_with(mock_conn, self.VALID_UUID)

    def test_invalid_uuid_rejected_with_400(self) -> None:
        for fn in (admin_service.get_manager_detail, admin_service.delete_manager):
            with self.assertRaises(AppException) as ctx:
                asyncio.run(fn("not-a-uuid"))
            self.assertEqual(ctx.exception.status_code, 400)
            self.assertEqual(ctx.exception.code, "VALIDATION_ERROR")


class KumbungsPublicDropdownTests(unittest.TestCase):
    def test_list_managers_excludes_admin_role(self) -> None:
        mock_fetch = AsyncMock(return_value=[{"id": "m1", "name": "Pak Budi"}])
        with patch("app.modules.kumbungs.repository.fetch_all", new=mock_fetch):
            rows = asyncio.run(kumbungs_repo.list_managers())

        self.assertEqual(len(rows), 1)
        sql_used = mock_fetch.call_args.args[0]
        self.assertIn("u.role = 'officer'", sql_used)
        self.assertNotIn("'admin'", sql_used)


class AdminWebAndApiRouteTests(unittest.TestCase):
    def setUp(self) -> None:
        admin_service.login_rate_limiter.reset()

    def tearDown(self) -> None:
        admin_service.login_rate_limiter.reset()

    def test_web_dashboard_routes_headers_and_lightweight_bundle(self) -> None:
        with (
            patch("app.main.open_pool", new=AsyncMock()),
            patch("app.main.close_pool", new=AsyncMock()),
            patch("app.main.load_model", return_value=True),
        ):
            with TestClient(create_app()) as client:
                page = client.get("/admin")
                self.assertEqual(page.status_code, 200)
                self.assertIn("text/html", page.headers.get("content-type", ""))
                self.assertEqual(page.headers.get("x-frame-options"), "DENY")
                self.assertEqual(page.headers.get("x-content-type-options"), "nosniff")
                self.assertIn("default-src 'self'", page.headers.get("content-security-policy", ""))
                self.assertEqual(page.headers.get("cache-control"), "no-store")
                self.assertIn("Administrator TiramSehat", page.text)
                self.assertIn("/admin/assets/logo.png", page.text)
                self.assertIn('<dialog id="detailDlg" class="modal modal-wide">', page.text)
                self.assertNotIn('class="modal-card modal-wide', page.text)
                self.assertIn('data-toggle-pwd="loginPwd"', page.text)

                css = client.get("/admin/assets/admin.css")
                self.assertEqual(css.status_code, 200)
                self.assertIn("text/css", css.headers.get("content-type", ""))
                self.assertIn("max-age=3600", css.headers.get("cache-control", ""))

                js = client.get("/admin/assets/admin.js")
                self.assertEqual(js.status_code, 200)
                self.assertIn("javascript", js.headers.get("content-type", ""))
                self.assertIn("max-age=3600", js.headers.get("cache-control", ""))

                logo = client.get("/admin/assets/logo.png")
                self.assertEqual(logo.status_code, 200)
                self.assertIn("image/png", logo.headers.get("content-type", ""))
                self.assertIn("max-age=3600", logo.headers.get("cache-control", ""))
                self.assertLess(len(logo.content), 30_000)

                self.assertEqual(client.get("/admin/assets/unknown.js").status_code, 404)
                self.assertEqual(client.get("/admin/assets/..%2Frouter.py").status_code, 404)

        static_dir = Path(__file__).resolve().parents[1] / "app" / "modules" / "admin" / "static"
        raw_total = 0
        gz_total = 0
        for name in ("index.html", "admin.css", "admin.js"):
            raw = (static_dir / name).read_bytes()
            raw_total += len(raw)
            gz_total += len(gzip.compress(raw, compresslevel=9))

        self.assertLess(raw_total, 45_000)
        self.assertLess(gz_total, 12_000)

    def test_cookie_login_me_and_logout_flow_via_testclient(self) -> None:
        fake_admin = {
            "id": "a0000000-0000-0000-0000-000000000099",
            "name": "Admin Utama",
            "phone": "081200000001",
            "email": "admin@tiramsehat.id",
            "pin_hash": hash_pin("secret123"),
            "role": "admin",
            "is_active": True,
        }
        with (
            patch("app.main.open_pool", new=AsyncMock()),
            patch("app.main.close_pool", new=AsyncMock()),
            patch("app.main.load_model", return_value=True),
            patch(
                "app.modules.admin.repository.find_admin_by_identifier",
                new=AsyncMock(return_value=fake_admin),
            ),
            patch(
                "app.modules.admin.repository.find_user_by_id",
                new=AsyncMock(return_value=fake_admin),
            ),
        ):
            with TestClient(create_app()) as client:
                login_res = client.post(
                    "/api/v1/admin/auth/login",
                    json={"identifier": "admin@tiramsehat.id", "password": "secret123"},
                )
                self.assertEqual(login_res.status_code, 200)
                set_cookie = login_res.headers.get("set-cookie", "")
                self.assertIn(settings.ADMIN_COOKIE_NAME, set_cookie)
                self.assertIn("httponly", set_cookie.lower())
                self.assertIn("samesite=lax", set_cookie.lower())

                me_res = client.get("/api/v1/admin/auth/me")
                self.assertEqual(me_res.status_code, 200)
                self.assertEqual(me_res.json()["data"]["email"], "admin@tiramsehat.id")

                # Logout without CSRF header is blocked
                bad_logout = client.post("/api/v1/admin/auth/logout")
                self.assertEqual(bad_logout.status_code, 403)

                # Logout with CSRF header succeeds and clears cookie
                ok_logout = client.post(
                    "/api/v1/admin/auth/logout",
                    headers={"X-Admin-CSRF": "1"},
                )
                self.assertEqual(ok_logout.status_code, 200)
                self.assertEqual(client.get("/api/v1/admin/auth/me").status_code, 401)


if __name__ == "__main__":
    unittest.main()
