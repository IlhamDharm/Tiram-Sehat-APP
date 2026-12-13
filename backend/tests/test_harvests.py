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
                "app.modules.harvests.service.repository.get_kumbung_stock_totals",
                new=AsyncMock(
                    return_value={"total_harvested_kg": 0.0, "total_sold_kg": 0.0}
                ),
            ),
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

    def test_create_harvest_only_and_sale_stock_limit(self) -> None:
        app = FastAPI()
        register_exception_handlers(app)
        app.include_router(harvests_router, prefix="/api/v1/harvests")
        client = TestClient(app)

        token = create_access_token("a0000000-0000-0000-0000-000000000001", "officer")
        today_iso = datetime.now(_WIB_TZ).date().isoformat() + "T09:00:00+07:00"

        async def _fake_tx(fn):
            return await fn(None)

        # 1. Catat Panen (50 kg) memaksa price=0, gross_income=0, buyer_name=None
        harvest_row = {
            "id": "20000000-0000-0000-0000-000000000101",
            "user_id": "a0000000-0000-0000-0000-000000000001",
            "batch_id": "f0000000-0000-0000-0000-000000000001",
            "kumbung_id": "a0000000-0000-0000-0000-000000000001",
            "harvested_at": today_iso,
            "transaction_type": "panen",
            "buyer_name": None,
            "weight_kg": 50.0,
            "price_per_kg": 0,
            "gross_income": 0,
            "note": None,
            "created_at": today_iso,
            "updated_at": today_iso,
        }

        with (
            patch(
                "app.modules.harvests.service.repository.create_harvest",
                new=AsyncMock(return_value=harvest_row),
            ) as mock_create,
            patch(
                "app.modules.harvests.service.repository.get_kumbung_stock_totals",
                new=AsyncMock(
                    return_value={"total_harvested_kg": 50.0, "total_sold_kg": 30.0}
                ),
            ),
            patch(
                "app.modules.harvests.service.with_transaction",
                new=AsyncMock(side_effect=_fake_tx),
            ),
        ):
            res_harvest = client.post(
                "/api/v1/harvests",
                headers={"Authorization": f"Bearer {token}"},
                json={
                    "kumbung_id": "a0000000-0000-0000-0000-000000000001",
                    "batch_id": "f0000000-0000-0000-0000-000000000001",
                    "harvested_at": today_iso,
                    "transaction_type": "panen",
                    "weight_kg": 50.0,
                    "price_per_kg": 15000,
                },
            )
            self.assertEqual(res_harvest.status_code, 201)
            created_data = mock_create.call_args.args[1]
            self.assertEqual(created_data["transaction_type"], "panen")
            self.assertEqual(created_data["price_per_kg"], 0)
            self.assertEqual(created_data["gross_income"], 0)
            self.assertIsNone(created_data["buyer_name"])

            # 2. Penjualan 25 kg saat sisa stok 20 kg (50 - 30) harus ditolak 400
            res_over = client.post(
                "/api/v1/harvests",
                headers={"Authorization": f"Bearer {token}"},
                json={
                    "kumbung_id": "a0000000-0000-0000-0000-000000000001",
                    "batch_id": "f0000000-0000-0000-0000-000000000001",
                    "harvested_at": today_iso,
                    "transaction_type": "penjualan",
                    "buyer_name": "Pasar",
                    "weight_kg": 25.0,
                    "price_per_kg": 10000,
                },
            )
            self.assertEqual(res_over.status_code, 400)
            self.assertIn("melebihi sisa stok", res_over.json()["error"]["message"])

            # 3. Penjualan 20 kg ke Pasar @ Rp 10.000 berhasil (= Rp 200.000)
            mock_create.return_value = {
                **harvest_row,
                "id": "20000000-0000-0000-0000-000000000102",
                "transaction_type": "penjualan",
                "buyer_name": "Pasar",
                "weight_kg": 20.0,
                "price_per_kg": 10000,
                "gross_income": 200000,
            }
            res_sale = client.post(
                "/api/v1/harvests",
                headers={"Authorization": f"Bearer {token}"},
                json={
                    "kumbung_id": "a0000000-0000-0000-0000-000000000001",
                    "batch_id": "f0000000-0000-0000-0000-000000000001",
                    "harvested_at": today_iso,
                    "transaction_type": "penjualan",
                    "buyer_name": "Pasar",
                    "weight_kg": 20.0,
                    "price_per_kg": 10000,
                },
            )
            self.assertEqual(res_sale.status_code, 201)
            sale_payload = mock_create.call_args.args[1]
            self.assertEqual(sale_payload["transaction_type"], "penjualan")
            self.assertEqual(sale_payload["buyer_name"], "Pasar")
            self.assertEqual(sale_payload["gross_income"], 200000)


if __name__ == "__main__":
    unittest.main()
