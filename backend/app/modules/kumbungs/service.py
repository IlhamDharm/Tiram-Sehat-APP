"""Kumbungs service — business logic for managers and kumbung switching."""
from __future__ import annotations

from app.core.database import with_transaction
from app.core.exceptions import AppException
from app.core.security import hash_pin
from app.modules.kumbungs import repository as repo


async def list_managers() -> list[dict]:
    return await repo.list_managers()


async def list_kumbungs_by_manager(manager_id: str) -> list[dict]:
    return await repo.list_kumbungs_by_manager(manager_id)


async def list_mine(user_id: str, role: str) -> list[dict]:
    return await repo.list_accessible_kumbungs(user_id, role)


async def create_kumbung(
    *,
    manager_id: str,
    code: str,
    name: str,
    address: str | None = None,
) -> dict:
    clean_code = code.strip().upper()
    clean_name = name.strip()
    if not clean_code:
        raise AppException(400, "VALIDATION_ERROR", "Kode kumbung wajib diisi")
    if not clean_name:
        raise AppException(400, "VALIDATION_ERROR", "Nama kumbung wajib diisi")

    existing = await repo.find_kumbung_by_code(clean_code)
    if existing:
        raise AppException(
            409,
            "CONFLICT",
            f"Kode kumbung '{clean_code}' sudah digunakan",
        )

    async def _op(conn):
        return await repo.create_kumbung(
            conn,
            manager_id=manager_id,
            code=clean_code,
            name=clean_name,
            address=address.strip() if address and address.strip() else None,
        )

    return await with_transaction(_op)


async def update_kumbung(
    *,
    manager_id: str,
    kumbung_id: str,
    code: str,
    name: str,
    address: str | None = None,
) -> dict:
    clean_code = code.strip().upper()
    clean_name = name.strip()
    if not clean_code:
        raise AppException(400, "VALIDATION_ERROR", "Kode kumbung wajib diisi")
    if not clean_name:
        raise AppException(400, "VALIDATION_ERROR", "Nama kumbung wajib diisi")

    existing = await repo.find_kumbung_by_code(clean_code)
    if existing and str(existing["id"]) != kumbung_id:
        raise AppException(
            409,
            "CONFLICT",
            f"Kode kumbung '{clean_code}' sudah digunakan",
        )

    async def _op(conn):
        return await repo.update_kumbung(
            conn,
            manager_id=manager_id,
            kumbung_id=kumbung_id,
            code=clean_code,
            name=clean_name,
            address=address.strip() if address and address.strip() else None,
        )

    updated = await with_transaction(_op)
    if not updated:
        raise AppException(404, "NOT_FOUND", "Kumbung tidak ditemukan atau bukan milik Anda")
    return updated


async def delete_kumbung(*, manager_id: str, kumbung_id: str) -> None:
    async def _op(conn):
        return await repo.delete_kumbung(
            conn, manager_id=manager_id, kumbung_id=kumbung_id
        )

    deleted = await with_transaction(_op)
    if not deleted:
        raise AppException(404, "NOT_FOUND", "Kumbung tidak ditemukan atau bukan milik Anda")


async def switch_kumbung(
    *,
    user_id: str,
    role: str,
    kumbung_id: str,
) -> dict:
    target = await repo.find_kumbung_by_id(kumbung_id)
    if not target:
        raise AppException(404, "NOT_FOUND", "Kumbung tidak ditemukan")

    accessible = await repo.list_accessible_kumbungs(user_id, role)
    allowed_ids = {k["id"] for k in accessible}
    if kumbung_id not in allowed_ids:
        raise AppException(
            403,
            "FORBIDDEN",
            "Anda hanya dapat berpindah ke kumbung yang telah ditugaskan oleh Pengelola.",
        )

    async def _op(conn):
        await repo.set_active_kumbung(
            conn, user_id=user_id, kumbung_id=kumbung_id
        )

    await with_transaction(_op)
    return {**target, "is_primary": True}


async def list_farmers_for_manager(manager_id: str) -> list[dict]:
    return await repo.list_farmers_by_manager(manager_id)


async def add_farmer_for_manager(
    *,
    manager_id: str,
    name: str,
    phone: str,
    pin: str,
    farmer_id: str | None = None,
    kumbung_id: str | None = None,
    kumbung_ids: list[str] | None = None,
    notes: str | None = None,
) -> dict:
    clean_name = name.strip()
    clean_phone = phone.strip()
    if not clean_name:
        raise AppException(400, "VALIDATION_ERROR", "Nama petani wajib diisi")
    if not clean_phone:
        raise AppException(400, "VALIDATION_ERROR", "Nomor WhatsApp wajib diisi")
    if not pin.isdigit():
        raise AppException(400, "VALIDATION_ERROR", "PIN harus berupa angka")

    pin_hash = hash_pin(pin)

    async def _op(conn):
        return await repo.link_or_create_farmer_for_manager(
            conn,
            manager_id=manager_id,
            name=clean_name,
            phone=clean_phone,
            pin_hash=pin_hash,
            farmer_id=farmer_id.strip() if farmer_id and farmer_id.strip() else None,
            kumbung_id=kumbung_id,
            kumbung_ids=kumbung_ids,
            notes=notes.strip() if notes and notes.strip() else None,
        )

    return await with_transaction(_op)


async def update_farmer_for_manager(
    *,
    manager_id: str,
    farmer_uuid: str,
    name: str,
    phone: str,
    pin: str | None = None,
    farmer_id: str | None = None,
    kumbung_ids: list[str] | None = None,
    notes: str | None = None,
) -> dict:
    clean_name = name.strip()
    clean_phone = phone.strip()
    if not clean_name:
        raise AppException(400, "VALIDATION_ERROR", "Nama petani wajib diisi")
    if not clean_phone:
        raise AppException(400, "VALIDATION_ERROR", "Nomor WhatsApp wajib diisi")

    pin_hash: str | None = None
    if pin is not None and pin.strip():
        clean_pin = pin.strip()
        if not clean_pin.isdigit() or not (4 <= len(clean_pin) <= 8):
            raise AppException(
                400, "VALIDATION_ERROR", "PIN harus terdiri dari 4–8 digit angka"
            )
        pin_hash = hash_pin(clean_pin)

    from app.modules.auth import repository as auth_repo

    existing_phone = await auth_repo.find_existing_user(clean_phone, None)
    if existing_phone and str(existing_phone["id"]) != farmer_uuid:
        raise AppException(
            409, "CONFLICT", "Nomor WhatsApp sudah digunakan akun lain"
        )

    clean_fid = farmer_id.strip() if farmer_id and farmer_id.strip() else None
    if clean_fid:
        existing_fid = await auth_repo.find_existing_user("__never__", clean_fid)
        if existing_fid and str(existing_fid["id"]) != farmer_uuid:
            raise AppException(
                409, "CONFLICT", "ID Petani sudah digunakan akun lain"
            )

    async def _op(conn):
        return await repo.update_farmer_for_manager(
            conn,
            manager_id=manager_id,
            farmer_uuid=farmer_uuid,
            name=clean_name,
            phone=clean_phone,
            farmer_id=clean_fid,
            pin_hash=pin_hash,
            kumbung_ids=kumbung_ids,
            notes=notes.strip() if notes and notes.strip() else None,
        )

    updated = await with_transaction(_op)
    if not updated:
        raise AppException(
            404, "NOT_FOUND", "Akun petani tidak ditemukan di bawah naungan Anda"
        )
    return updated


async def set_farmer_status_for_manager(
    *, manager_id: str, farmer_uuid: str, is_active: bool
) -> None:
    async def _op(conn):
        await repo.set_farmer_active_status(
            conn,
            manager_id=manager_id,
            farmer_uuid=farmer_uuid,
            is_active=is_active,
        )

    await with_transaction(_op)


async def remove_farmer_for_manager(*, manager_id: str, farmer_uuid: str) -> None:
    await set_farmer_status_for_manager(
        manager_id=manager_id, farmer_uuid=farmer_uuid, is_active=False
    )
