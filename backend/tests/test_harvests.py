"""Unit tests for harvest future-date validation and edit/delete endpoints."""
from __future__ import annotations

import asyncio
import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import AsyncMock, patch

from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.core.exceptions import AppException, register_exception_handlers
from app.core.security import create_access_token
from app.modules.harvests.router import router as harvests_router
from app.modules.harvests.schemas import CreateHarvestRequest, UpdateHarvestRequest
from app.modules.harvests.service import (
    _WIB_TZ,
    create_harvest,
    update_harvest,
    validate_harvest_date_not_future,
)


class HarvestValidationAndCrudTests(unittest.TestCase):
    def test_validate_harvest_date_rejects_future_wib_date(self) -> None:
        now_wib = datetime(2026, 12, 12, 21, 30, tzinfo=_WIB_TZ)
        tomorrow = "2026-12-13T08:00:00+07:00"
        with self.assertRaises(AppException) as ctx:
            validate_harvest_date_not_future(tomorrow, today_wib=now_wib)
        self.assertEqual(ctx.exception.status_code, 400)
        self.assertEqual(ctx.exception.code, "VALIDATION_ERROR")

        # Same WIB calendar date or yesterday passes
        validate_harvest_date_not_future("2026-12-12T23:55:00+07:00", today_wib=now_wib)
        validate_harvest_date_not_future("2026-12-11T10:00:00Z", today_wib=now_wib)

    def test_create_harvest_rejects_future_date_via_api(self) -> None:
        app = FastAPI()
        register_exception_handlers(app)
        app.include_router(harvests_router, prefix="/api/v1/harvests")
        client = TestClient(app)

        token = create_access_token("a0000000-0000-0000-0000-000000000001", "officer")
        future_iso = (datetime.now(_WIB_TZ) + timedelta(days=2)).isoformat()

        res = client.post(
            "/api/v1/harvests",
            headers={"Authorization": f"Bearer {token}"},
            json={
                "harvested_at": future_iso,
                "weight_kg": 10.0,
                "price_per_kg": 14000,
                "note": "tes prediktif",
            },
        )
        self.assertEqual(res.status_code, 400)
        self.assertEqual(res.json()["error"]["code"], "VALIDATION_ERROR")

    def test_update_and_delete_harvest_endpoints(self) -> None:
        app = FastAPI()
        register_exception_handlers(app)
        app.include_router(harvests_router, prefix="/api/v1/harvests")
        client = TestClient(app)

        token = create_access_token("a0000000-0000-0000-0000-000000000001", "officer")
        today_iso = datetime.now(_WIB_TZ).date().isoformat() + "T09:00:00+07:00"
        existing = {
            "id": "20000000-0000-0000-0000-000000000099",
            "user_id": "a0000000-0000-0000-0000-000000000001",
            "batch_id": None,
            "kumbung_id": None,
            "harvested_at": today_iso,
            "weight_kg": 10.0,
            "price_per_kg": 14000,
            "gross_income": 140000,
            "note": "lama",
            "created_at": today_iso,
            "updated_at": today_iso,
        }
        updated_row = {
            **existing,
            "weight_kg": 12.5,
            "price_per_kg": 15000,
            "gross_income": 187500,
            "note": None,
        }

        async def _fake_tx(fn):
            return await fn(None)

        with (
            patch(
                "app.modules.harvests.service.repository.get_harvest_by_id",
                new=AsyncMock(return_value=existing),
            ),
            patch(
                "app.modules.harvests.service.repository.update_harvest",
                new=AsyncMock(return_value=updated_row),
            ) as mock_update,
            patch(
                "app.modules.harvests.service.repository.delete_harvest",
                new=AsyncMock(return_value=1),
            ) as mock_delete,
            patch(
                "app.modules.harvests.service.with_transaction",
                new=AsyncMock(side_effect=_fake_tx),
            ),
        ):
            # Future date on PATCH is rejected
            future_iso = (datetime.now(_WIB_TZ) + timedelta(days=1)).isoformat()
            bad_patch = client.patch(
                f"/api/v1/harvests/{existing['id']}",
                headers={"Authorization": f"Bearer {token}"},
                json={"harvested_at": future_iso},
            )
            self.assertEqual(bad_patch.status_code, 400)

            # Valid PATCH updates weight, price, gross_income, and clears note
            ok_patch = client.patch(
                f"/api/v1/harvests/{existing['id']}",
                headers={"Authorization": f"Bearer {token}"},
                json={
                    "harvested_at": today_iso,
                    "weight_kg": 12.5,
                    "price_per_kg": 15000,
                    "note": "",
                },
            )
            self.assertEqual(ok_patch.status_code, 200)
            self.assertEqual(ok_patch.json()["data"]["gross_income"], 187500)
            passed_data = mock_update.call_args.args[2]
            self.assertIsNone(passed_data["note"])
            self.assertEqual(passed_data["gross_income"], 187500)

            # DELETE succeeds with 204
            ok_del = client.delete(
                f"/api/v1/harvests/{existing['id']}",
                headers={"Authorization": f"Bearer {token}"},
            )
            self.assertEqual(ok_del.status_code, 204)
            mock_delete.assert_awaited_once()


if __name__ == "__main__":
    unittest.main()
