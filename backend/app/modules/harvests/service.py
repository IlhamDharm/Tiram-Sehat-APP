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


async def create_harvest(user_id: str, payload: CreateHarvestRequest) -> dict:
    validate_harvest_date_not_future(payload.harvested_at)
    gross_income = int(round(payload.weight_kg * payload.price_per_kg))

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
        "weight_kg": payload.weight_kg,
        "price_per_kg": payload.price_per_kg,
        "gross_income": gross_income,
        "note": payload.note,
    }

    async def _insert(conn):
        return await repository.create_harvest(conn, data)

    res = await with_transaction(_insert)
    if not res:
        raise AppException(500, "DB_ERROR", "Gagal menyimpan data panen")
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

    weight = payload.weight_kg if payload.weight_kg is not None else existing["weight_kg"]
    price = payload.price_per_kg if payload.price_per_kg is not None else existing["price_per_kg"]
    if payload.weight_kg is not None or payload.price_per_kg is not None:
        update_data["weight_kg"] = weight
        update_data["price_per_kg"] = price
        update_data["gross_income"] = int(round(weight * price))

    async def _up(conn):
        return await repository.update_harvest(
            conn, harvest_id, update_data, user_id=user_id
        )

    res = await with_transaction(_up)
    if not res:
        raise AppException(404, "NOT_FOUND", "Data panen tidak ditemukan")
    return res


async def delete_harvest(harvest_id: str, user_id: str | None = None) -> None:
    await get_harvest(harvest_id, user_id=user_id)

    async def _del(conn):
        await repository.delete_harvest(conn, harvest_id, user_id=user_id)

    await with_transaction(_del)

