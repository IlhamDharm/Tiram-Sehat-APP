"""Unit tests for multi-role (Pengelola & Petani) and multi-kumbung scoping."""
from __future__ import annotations

import asyncio
import unittest
from unittest.mock import AsyncMock, patch

from app.core.deps import require_manager
from app.core.exceptions import AppException
from app.core.security import create_access_token
from app.modules.auth.schemas import RegisterRequest
from app.modules.home.service import get_summary
from app.modules.kumbungs.repository import list_accessible_kumbungs
from app.modules.kumbungs.schemas import (
    ManageFarmerRequest,
    UpdateFarmerRequest,
    UpdateKumbungRequest,
)
from app.modules.kumbungs import service as kumbung_service
from pydantic import ValidationError


class RoleAndKumbungTests(unittest.TestCase):
    def test_require_manager_blocks_farmer_and_allows_officer(self) -> None:
        farmer_token = f"Bearer {create_access_token('user-1', 'farmer')}"
        with self.assertRaises(AppException) as ctx:
            asyncio.run(require_manager(farmer_token))
        self.assertEqual(ctx.exception.status_code, 403)
        self.assertEqual(ctx.exception.code, "FORBIDDEN")

        manager_token = f"Bearer {create_access_token('user-2', 'officer')}"
        claims = asyncio.run(require_manager(manager_token))
        self.assertEqual(claims["user_id"], "user-2")
        self.assertEqual(claims["role"], "officer")

    def test_register_request_supports_role_and_manager_kumbung(self) -> None:
        req = RegisterRequest(
            name="Petani Uji",
            phone="081299998888",
            pin="123456",
            role="petani",
            manager_id="mgr-uuid-1",
            kumbung_id="kmb-uuid-1",
        )
        self.assertEqual(req.role, "petani")
        self.assertEqual(req.manager_id, "mgr-uuid-1")
        self.assertEqual(req.kumbung_id, "kmb-uuid-1")

    def test_home_summary_aggregates_all_kumbungs_income_for_pengelola(self) -> None:
        fake_row = {
            "today_kg": 10.0,
            "today_income": 150000,
            "delta_pct": 5.0,
            "kumbung_id": "k1",
            "kumbung_name": "Kumbung A",
            "total_kumbung_baglogs": 500,
            "treatable_count": 2,
            "discarded_count": 1,
            "self_check": {"checked": 10, "target": 100},
            "recent_harvests": [],
        }
        fake_incomes = [
            {
                "kumbung_id": "k1",
                "kumbung_code": "A",
                "kumbung_name": "Kumbung A",
                "total_kg": 40.0,
                "total_income": 600000,
                "today_income": 150000,
            },
            {
                "kumbung_id": "k2",
                "kumbung_code": "B",
                "kumbung_name": "Kumbung B",
                "total_kg": 30.0,
                "total_income": 450000,
                "today_income": 0,
            },
        ]
        with (
            patch(
                "app.modules.home.repository.get_home_summary_data",
                new=AsyncMock(return_value=fake_row),
            ),
            patch(
                "app.modules.home.repository.get_manager_kumbungs_income_summary",
                new=AsyncMock(return_value=fake_incomes),
            ),
        ):
            res = asyncio.run(
                get_summary(
                    target_date="2026-12-07",
                    kumbung_id="k1",
                    user_id="mgr-1",
                    role="officer",
                )
            )
            self.assertEqual(res.all_kumbungs_total_income, 1050000)
            self.assertAlmostEqual(res.all_kumbungs_total_kg, 70.0)
            self.assertEqual(res.all_kumbungs_today_income, 150000)
            self.assertEqual(len(res.kumbung_incomes), 2)

    def test_farmer_accessible_kumbungs_only_queries_assignments(self) -> None:
        mock_fetch = AsyncMock(return_value=[{"id": "k1", "code": "A", "name": "Kumbung A"}])
        with patch("app.modules.kumbungs.repository.fetch_all", new=mock_fetch):
            rows = asyncio.run(list_accessible_kumbungs("farmer-1", "farmer"))

        self.assertEqual(len(rows), 1)
        sql_used = mock_fetch.call_args.args[0]
        self.assertIn("FROM user_kumbung_assignments uka", sql_used)
        self.assertNotIn("manager_farmer_relations", sql_used)
        self.assertNotIn("kumbung_managers", sql_used)

    def test_manage_and_update_farmer_schemas(self) -> None:
        create_req = ManageFarmerRequest(
            name="Amin",
            phone="081234567890",
            pin="123456",
            kumbung_ids=["k1", "k2"],
        )
        self.assertEqual(create_req.kumbung_ids, ["k1", "k2"])

        update_without_pin = UpdateFarmerRequest(
            name="Amin Baru",
            phone="081234567891",
            kumbung_ids=["k2"],
        )
        self.assertIsNone(update_without_pin.pin)
        self.assertEqual(update_without_pin.kumbung_ids, ["k2"])

        with self.assertRaises(ValidationError):
            UpdateFarmerRequest(
                name="Amin",
                phone="081234567890",
                pin="12",
                kumbung_ids=[],
            )

    def test_update_kumbung_rejects_duplicate_code(self) -> None:
        req = UpdateKumbungRequest(name="Kumbung Baru", code="B")
        self.assertEqual(req.code, "B")
        with patch(
            "app.modules.kumbungs.repository.find_kumbung_by_code",
            new=AsyncMock(return_value={"id": "k-other", "code": "B"}),
        ):
            with self.assertRaises(AppException) as ctx:
                asyncio.run(
                    kumbung_service.update_kumbung(
                        manager_id="mgr-1",
                        kumbung_id="k-1",
                        code="b",
                        name="Kumbung Baru",
                    )
                )
        self.assertEqual(ctx.exception.status_code, 409)
