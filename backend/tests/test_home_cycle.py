"""Unit tests for Home baglog cycle calculation and baglog-total endpoint."""
from __future__ import annotations

import asyncio
import unittest
from unittest.mock import AsyncMock, patch

from fastapi import FastAPI
from fastapi.testclient import TestClient
from pydantic import ValidationError

from app.core.exceptions import register_exception_handlers
from app.core.security import create_access_token
from app.modules.home.router import router as home_router
from app.modules.home.schemas import (
    UpdateBaglogTotalRequest,
    UpdateSelfCheckTargetRequest,
)
from app.modules.home.service import compute_baglog_cycle, get_summary


class HomeCycleUnitTests(unittest.TestCase):
    def test_compute_baglog_cycle_follows_healthy_as_active(self) -> None:
        result = compute_baglog_cycle(
            total_kumbung_baglogs=1000,
            treatable_count=15,
            discarded_count=5,
        )
        self.assertEqual(result["total_kumbung_baglogs"], 1000)
        self.assertEqual(result["healthy_baglogs"], 980)
        self.assertEqual(result["active_baglogs"], 980)
        self.assertEqual(result["contaminated_baglogs"], 20)
        self.assertEqual(
            result["baglog_breakdown"],
            {"sehat": 980, "bisa_diobati": 15, "dibuang": 5},
        )

    def test_compute_baglog_cycle_clamps_healthy_at_zero(self) -> None:
        result = compute_baglog_cycle(
            total_kumbung_baglogs=3,
            treatable_count=4,
            discarded_count=2,
        )
        self.assertEqual(result["healthy_baglogs"], 0)
        self.assertEqual(result["active_baglogs"], 0)
        self.assertEqual(result["baglog_breakdown"]["bisa_diobati"], 4)  # type: ignore[index]
        self.assertEqual(result["baglog_breakdown"]["dibuang"], 2)  # type: ignore[index]

    def test_get_summary_maps_dynamic_scan_counts_and_kumbung_total(self) -> None:
        mock_row = {
            "today_kg": 24.5,
            "today_income": 367500,
            "delta_pct": 12.0,
            "kumbung_id": "a0000000-0000-0000-0000-000000000001",
            "kumbung_name": "Kumbung Blok A",
            "batch_id": "f0000000-0000-0000-0000-000000000001",
            "batch_code": "Batch Panen K-04 Margomulyo",
            "total_kumbung_baglogs": 1240,
            "treatable_count": 3,
            "discarded_count": 2,
            "self_check": {"checked": 10, "target": 100},
            "recent_harvests": [],
        }

        with patch(
            "app.modules.home.service.repository.get_home_summary_data",
            new=AsyncMock(return_value=mock_row),
        ):
            summary = asyncio.run(
                get_summary(target_date="2026-11-30", user_id="user-1")
            )

        self.assertEqual(summary.kumbung_name, "Kumbung Blok A")
        self.assertEqual(summary.total_kumbung_baglogs, 1240)
        self.assertEqual(summary.active_baglogs, 1235)
        self.assertEqual(summary.healthy_baglogs, 1235)
        self.assertEqual(summary.baglog_breakdown["bisa_diobati"], 3)
        self.assertEqual(summary.baglog_breakdown["dibuang"], 2)

    def test_update_baglog_total_schema_rejects_negative(self) -> None:
        with self.assertRaises(ValidationError):
            UpdateBaglogTotalRequest(total_baglog=-1)

    def test_update_self_check_target_schema_rejects_non_positive(self) -> None:
        with self.assertRaises(ValidationError):
            UpdateSelfCheckTargetRequest(target=0)

    def test_patch_baglog_total_requires_auth_and_returns_updated_summary(self) -> None:
        app = FastAPI()
        register_exception_handlers(app)
        app.include_router(home_router, prefix="/api/v1/home")
        client = TestClient(app)

        unauth_res = client.patch(
            "/api/v1/home/baglog-total", json={"total_baglog": 1500}
        )
        self.assertEqual(unauth_res.status_code, 401)

        token = create_access_token("a0000000-0000-0000-0000-000000000001", "farmer")
        mock_saved = {
            "kumbung_id": "a0000000-0000-0000-0000-000000000001",
            "kumbung_name": "Kumbung Blok A",
            "batch_id": "f0000000-0000-0000-0000-000000000001",
            "batch_code": "Batch Panen K-04",
            "total_kumbung_baglogs": 1500,
        }
        mock_summary_row = {
            "today_kg": 0.0,
            "today_income": 0,
            "delta_pct": 0.0,
            "kumbung_id": mock_saved["kumbung_id"],
            "kumbung_name": mock_saved["kumbung_name"],
            "batch_id": mock_saved["batch_id"],
            "batch_code": mock_saved["batch_code"],
            "total_kumbung_baglogs": 1500,
            "treatable_count": 4,
            "discarded_count": 1,
            "self_check": {"checked": 0, "target": 100},
            "recent_harvests": [],
        }

        with (
            patch(
                "app.modules.home.service.repository.upsert_kumbung_total_baglogs",
                new=AsyncMock(return_value=mock_saved),
            ),
            patch(
                "app.modules.home.service.repository.get_home_summary_data",
                new=AsyncMock(return_value=mock_summary_row),
            ),
        ):
            ok_res = client.patch(
                "/api/v1/home/baglog-total",
                headers={"Authorization": f"Bearer {token}"},
                json={"total_baglog": 1500},
            )

        self.assertEqual(ok_res.status_code, 200)
        data = ok_res.json()["data"]
        self.assertEqual(data["total_kumbung_baglogs"], 1500)
        self.assertEqual(data["active_baglogs"], 1495)
        self.assertEqual(data["healthy_baglogs"], 1495)
        self.assertEqual(data["baglog_breakdown"]["bisa_diobati"], 4)
        self.assertEqual(data["baglog_breakdown"]["dibuang"], 1)

    def test_patch_self_check_target_requires_auth_and_updates_target(self) -> None:
        app = FastAPI()
        register_exception_handlers(app)
        app.include_router(home_router, prefix="/api/v1/home")
        client = TestClient(app)

        unauth_res = client.patch(
            "/api/v1/home/self-check-target", json={"target": 50}
        )
        self.assertEqual(unauth_res.status_code, 401)

        token = create_access_token("a0000000-0000-0000-0000-000000000001", "farmer")
        mock_saved = {
            "kumbung_id": "a0000000-0000-0000-0000-000000000001",
            "date": "2026-12-12",
            "target": 50,
            "checked": 3,
        }
        mock_summary_row = {
            "today_kg": 0.0,
            "today_income": 0,
            "delta_pct": 0.0,
            "kumbung_id": mock_saved["kumbung_id"],
            "kumbung_name": "Kumbung Blok A",
            "batch_id": "f0000000-0000-0000-0000-000000000001",
            "batch_code": "Batch Panen K-04",
            "total_kumbung_baglogs": 1000,
            "treatable_count": 2,
            "discarded_count": 1,
            "self_check": {"checked": 3, "target": 50},
            "recent_harvests": [],
        }

        with (
            patch(
                "app.modules.home.service.repository.upsert_daily_check_target",
                new=AsyncMock(return_value=mock_saved),
            ),
            patch(
                "app.modules.home.service.repository.get_home_summary_data",
                new=AsyncMock(return_value=mock_summary_row),
            ),
        ):
            ok_res = client.patch(
                "/api/v1/home/self-check-target",
                headers={"Authorization": f"Bearer {token}"},
                json={"target": 50},
            )

        self.assertEqual(ok_res.status_code, 200)
        data = ok_res.json()["data"]
        self.assertEqual(data["self_check"]["checked"], 3)
        self.assertEqual(data["self_check"]["target"], 50)


if __name__ == "__main__":
    unittest.main()
