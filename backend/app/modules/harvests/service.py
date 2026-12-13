"""Harvest service."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from app.core.database import fetch_one, with_transaction
from app.core.exceptions import AppException
from app.modules.harvests import repository
from app.modules.harvests.schemas import CreateHarvestRequest, UpdateHarvestRequest

_WIB_TZ = timezone(timedelta(hours=7))


def validate_harvest_date_not_future(
    raw_harvested_at: str,
    *,
    today_wib: datetime | None = None,
) -> None:
    """Reject harvest timestamps whose Asia/Jakarta calendar date is after today."""
    cleaned = (raw_harvested_at or "").strip()
    if not cleaned:
        raise AppException(400, "VALIDATION_ERROR", "Tanggal panen wajib diisi")

    iso_candidate = f"{cleaned[:-1]}+00:00" if cleaned.endswith(("Z", "z")) else cleaned
    try:
        parsed = datetime.fromisoformat(iso_candidate)
    except ValueError as exc:
        raise AppException(
            400, "VALIDATION_ERROR", "Format tanggal panen tidak valid"
        ) from exc

    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=_WIB_TZ)

    ref_now = today_wib or datetime.now(_WIB_TZ)
    if parsed.astimezone(_WIB_TZ).date() > ref_now.astimezone(_WIB_TZ).date():
        raise AppException(
            400,
            "VALIDATION_ERROR",
            "Tanggal panen tidak boleh melebihi hari ini",
        )


_TRANSACTION_TYPE_ALIASES = {
    "panen": "panen",
    "harvest": "panen",
    "penjualan": "penjualan",
    "sale": "penjualan",
    "lama": "lama",
    "legacy": "lama",
}


def _normalize_transaction_type(raw_type: str | None) -> str:
    cleaned = (raw_type or "lama").strip().lower()
    normalized = _TRANSACTION_TYPE_ALIASES.get(cleaned)
    if normalized is None:
        raise AppException(
            400,
            "VALIDATION_ERROR",
            "Tipe transaksi harus 'panen', 'penjualan', atau 'lama'",
        )
    return normalized


async def create_harvest(user_id: str, payload: CreateHarvestRequest) -> dict:
    validate_harvest_date_not_future(payload.harvested_at)
    tx_type = _normalize_transaction_type(payload.transaction_type)
    clean_buyer = (payload.buyer_name or "").strip() or None

    if tx_type == "panen":
        price_per_kg = 0
        gross_income = 0
        buyer_name = None
    elif tx_type == "penjualan":
        if not clean_buyer:
            raise AppException(
                400,
                "VALIDATION_ERROR",
                "Nama pembeli / tengkulak wajib dipilih atau diisi untuk penjualan",
            )
        if payload.price_per_kg <= 0:
            raise AppException(
                400,
                "VALIDATION_ERROR",
                "Harga jual per kg harus lebih dari Rp 0",
            )
        price_per_kg = payload.price_per_kg
        gross_income = int(round(payload.weight_kg * price_per_kg))
        buyer_name = clean_buyer
    else:
        price_per_kg = payload.price_per_kg
        gross_income = int(round(payload.weight_kg * price_per_kg))
        buyer_name = clean_buyer or "Tengkulak Margomulyo"

    kumbung_id = payload.kumbung_id
    batch_id = payload.batch_id

    # Fallback otomatis ke active kumbung & active batch jika tidak dikirim dari form
    if not kumbung_id:
        pref = await fetch_one(
            "SELECT active_kumbung_id FROM user_preferences WHERE user_id = %(user_id)s",
            {"user_id": user_id},
        )
        if pref and pref.get("active_kumbung_id"):
            kumbung_id = str(pref["active_kumbung_id"])
        else:
            kumbung = await fetch_one("SELECT id FROM kumbungs LIMIT 1")
            if kumbung:
                kumbung_id = str(kumbung["id"])

    if not batch_id:
        batch = await fetch_one(
            """
            SELECT id FROM baglog_batches
            WHERE (%(kumbung_id)s::uuid IS NULL OR kumbung_id = %(kumbung_id)s::uuid)
              AND status = 'active'
            ORDER BY planted_at DESC
            LIMIT 1
            """,
            {"kumbung_id": kumbung_id},
        )
        if batch:
            batch_id = str(batch["id"])
        else:
            batch = await fetch_one("SELECT id FROM baglog_batches LIMIT 1")
            if batch:
                batch_id = str(batch["id"])

    data = {
        "user_id": user_id,
        "batch_id": batch_id,
        "kumbung_id": kumbung_id,
        "harvested_at": payload.harvested_at,
        "transaction_type": tx_type,
        "buyer_name": buyer_name,
        "weight_kg": payload.weight_kg,
        "price_per_kg": price_per_kg,
        "gross_income": gross_income,
        "note": (payload.note or "").strip() or None,
    }

    async def _insert(conn):
        if tx_type == "penjualan":
            stock = await repository.get_kumbung_stock_totals(
                conn,
                kumbung_id=kumbung_id,
                user_id=user_id,
            )
            available = stock["total_harvested_kg"] - stock["total_sold_kg"]
            if payload.weight_kg > available + 1e-6:
                raise AppException(
                    400,
                    "VALIDATION_ERROR",
                    f"Jumlah penjualan ({payload.weight_kg:.1f} kg) melebihi sisa stok panen tersedia ({max(0.0, available):.1f} kg)",
                )
        return await repository.create_harvest(conn, data)

    res = await with_transaction(_insert)
    if not res:
        raise AppException(500, "DB_ERROR", "Gagal menyimpan data transaksi")
    return res


async def get_harvest(harvest_id: str, user_id: str | None = None) -> dict:
    res = await repository.get_harvest_by_id(harvest_id, user_id=user_id)
    if not res:
        raise AppException(404, "NOT_FOUND", "Data panen tidak ditemukan")
    return res


async def list_harvests(
    user_id: str | None = None,
    role: str = "farmer",
    kumbung_id: str | None = None,
    scope: str | None = None,
    from_date: str | None = None,
    to_date: str | None = None,
    limit: int = 20,
    cursor: str | None = None,
) -> list[dict]:
    manager_id: str | None = None
    scoped_user_id: str | None = user_id

    if scope == "all" and role in ("officer", "admin", "pengelola") and user_id:
        manager_id = user_id
        scoped_user_id = None
        kumbung_id = None
    elif kumbung_id:
        scoped_user_id = None

    return await repository.list_harvests(
        user_id=scoped_user_id,
        kumbung_id=kumbung_id,
        manager_id=manager_id,
        from_date=from_date,
        to_date=to_date,
        limit=limit,
        cursor=cursor,
    )


async def update_harvest(
    harvest_id: str,
    payload: UpdateHarvestRequest,
    user_id: str | None = None,
) -> dict:
    existing = await get_harvest(harvest_id, user_id=user_id)
    update_data: dict = {}
    if payload.harvested_at is not None:
        validate_harvest_date_not_future(payload.harvested_at)
        update_data["harvested_at"] = payload.harvested_at
    if "note" in payload.model_fields_set:
        clean_note = (payload.note or "").strip()
        update_data["note"] = clean_note if clean_note else None

    next_type = (
        _normalize_transaction_type(payload.transaction_type)
        if payload.transaction_type is not None
        else _normalize_transaction_type(str(existing.get("transaction_type") or "lama"))
    )
    if payload.transaction_type is not None:
        update_data["transaction_type"] = next_type

    weight = float(payload.weight_kg if payload.weight_kg is not None else existing["weight_kg"])
    if next_type == "panen":
        price = 0
        update_data["weight_kg"] = weight
        update_data["price_per_kg"] = 0
        update_data["gross_income"] = 0
        update_data["buyer_name"] = None
    else:
        raw_buyer = (
            payload.buyer_name
            if "buyer_name" in payload.model_fields_set
            else existing.get("buyer_name")
        )
        clean_buyer = (raw_buyer or "").strip() or None
        if next_type == "penjualan" and not clean_buyer:
            raise AppException(
                400,
                "VALIDATION_ERROR",
                "Nama pembeli / tengkulak wajib diisi untuk penjualan",
            )
        price = int(payload.price_per_kg if payload.price_per_kg is not None else existing["price_per_kg"])
        if next_type == "penjualan" and price <= 0:
            raise AppException(
                400,
                "VALIDATION_ERROR",
                "Harga jual per kg harus lebih dari Rp 0",
            )
        update_data["weight_kg"] = weight
        update_data["price_per_kg"] = price
        update_data["gross_income"] = int(round(weight * price))
        if "buyer_name" in payload.model_fields_set or payload.transaction_type is not None:
            update_data["buyer_name"] = clean_buyer

    async def _up(conn):
        stock = await repository.get_kumbung_stock_totals(
            conn,
            kumbung_id=str(existing["kumbung_id"]) if existing.get("kumbung_id") else None,
            user_id=user_id,
            exclude_id=harvest_id,
        )
        next_harvested = stock["total_harvested_kg"] + (
            weight if next_type in ("panen", "lama") else 0.0
        )
        next_sold = stock["total_sold_kg"] + (
            weight if next_type in ("penjualan", "lama") else 0.0
        )
        if next_sold > next_harvested + 1e-6:
            available = max(0.0, stock["total_harvested_kg"] - stock["total_sold_kg"])
            msg = (
                f"Berat panen tidak bisa dikurangi di bawah jumlah terjual ({next_sold:.1f} kg)"
                if next_type == "panen"
                else f"Jumlah penjualan ({weight:.1f} kg) melebihi sisa stok panen tersedia ({available:.1f} kg)"
            )
            raise AppException(400, "VALIDATION_ERROR", msg)
        return await repository.update_harvest(
            conn, harvest_id, update_data, user_id=user_id
        )

    res = await with_transaction(_up)
    if not res:
        raise AppException(404, "NOT_FOUND", "Data transaksi tidak ditemukan")
    return res


async def delete_harvest(harvest_id: str, user_id: str | None = None) -> None:
    existing = await get_harvest(harvest_id, user_id=user_id)

    async def _del(conn):
        if _normalize_transaction_type(str(existing.get("transaction_type") or "lama")) == "panen":
            stock = await repository.get_kumbung_stock_totals(
                conn,
                kumbung_id=str(existing["kumbung_id"]) if existing.get("kumbung_id") else None,
                user_id=user_id,
                exclude_id=harvest_id,
            )
            if stock["total_sold_kg"] > stock["total_harvested_kg"] + 1e-6:
                raise AppException(
                    400,
                    "VALIDATION_ERROR",
                    "Tidak dapat menghapus catatan panen karena stok panen sudah tercatat terjual",
                )
        await repository.delete_harvest(conn, harvest_id, user_id=user_id)

    await with_transaction(_del)

