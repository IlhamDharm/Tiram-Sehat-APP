"""Admin service — business logic, input validation, and lightweight rate limiting."""
from __future__ import annotations

import re
import time
import uuid

from app.core.config import settings
from app.core.database import with_transaction
from app.core.exceptions import AppException
from app.core.security import create_access_token, hash_pin, verify_pin
from app.modules.admin import repository as repo
from app.modules.kumbungs import repository as kumbung_repo

_PHONE_PATTERN = re.compile(r"^\+?\d{8,24}$")
_EMAIL_PATTERN = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
_PIN_PATTERN = re.compile(r"^\d{4,8}$")


class _LoginRateLimiter:
    """Bounded in-memory rate limiter for admin login attempts (low-RAM safe)."""

    def __init__(self, max_attempts: int = 5, window_seconds: int = 300, max_keys: int = 500) -> None:
        self.max_attempts = max_attempts
        self.window_seconds = window_seconds
        self.max_keys = max_keys
        self._attempts: dict[str, list[float]] = {}

    def _prune(self, key: str, now: float) -> list[float]:
        cutoff = now - self.window_seconds
        kept = [ts for ts in self._attempts.get(key, ()) if ts > cutoff]
        if kept:
            self._attempts[key] = kept
        else:
            self._attempts.pop(key, None)
        return kept

    def check(self, key: str) -> None:
        now = time.monotonic()
        kept = self._prune(key, now)
        if len(kept) >= self.max_attempts:
            raise AppException(
                429,
                "RATE_LIMITED",
                "Terlalu banyak percobaan login gagal. Silakan coba lagi dalam beberapa menit.",
            )

    def record_failure(self, key: str) -> None:
        now = time.monotonic()
        if len(self._attempts) >= self.max_keys and key not in self._attempts:
            # Prune expired keys; if still full, drop oldest entry to cap memory.
            for existing_key in list(self._attempts.keys()):
                self._prune(existing_key, now)
            if len(self._attempts) >= self.max_keys:
                oldest = next(iter(self._attempts))
                self._attempts.pop(oldest, None)

        kept = self._prune(key, now)
        kept.append(now)
        self._attempts[key] = kept

    def clear(self, key: str) -> None:
        self._attempts.pop(key, None)

    def reset(self) -> None:
        self._attempts.clear()


login_rate_limiter = _LoginRateLimiter()


def validate_uuid(value: str, label: str = "ID") -> str:
    """Validate UUID path parameter and return canonical UUID string."""
    try:
        return str(uuid.UUID(str(value).strip()))
    except (ValueError, AttributeError) as exc:
        raise AppException(400, "VALIDATION_ERROR", f"{label} tidak valid") from exc


def normalize_phone(phone: str) -> str:
    """Strip common separators and validate phone number length/digits."""
    cleaned = re.sub(r"[\s\-()]+", "", (phone or "").strip())
    if not _PHONE_PATTERN.fullmatch(cleaned):
        raise AppException(
            400,
            "VALIDATION_ERROR",
            "Nomor WhatsApp harus berisi 8–24 digit angka",
        )
    return cleaned


def normalize_email(email: str | None) -> str | None:
    """Normalize optional email address and verify basic syntax."""
    if email is None:
        return None
    cleaned = email.strip().lower()
    if not cleaned:
        return None
    if not _EMAIL_PATTERN.fullmatch(cleaned):
        raise AppException(400, "VALIDATION_ERROR", "Format email tidak valid")
    return cleaned


def validate_pin_digits(pin: str) -> str:
    """Ensure Pengelola PIN is 4–8 numeric digits so Flutter mobile login works."""
    cleaned = (pin or "").strip()
    if not _PIN_PATTERN.fullmatch(cleaned):
        raise AppException(
            400,
            "VALIDATION_ERROR",
            "PIN pengelola harus terdiri dari 4–8 digit angka",
        )
    return cleaned


async def admin_login(identifier: str, password: str, ip: str | None = None) -> dict:
    """Verify Administrator credentials and return JWT + profile payload."""
    rate_key = (ip or "unknown").strip() or "unknown"
    login_rate_limiter.check(rate_key)

    clean_identifier = (identifier or "").strip()
    if not clean_identifier or not password:
        login_rate_limiter.record_failure(rate_key)
        raise AppException(401, "UNAUTHENTICATED", "Identifier dan sandi wajib diisi")

    user = await repo.find_admin_by_identifier(clean_identifier)
    if not user or not verify_pin(password, user["pin_hash"]):
        login_rate_limiter.record_failure(rate_key)
        raise AppException(
            401,
            "UNAUTHENTICATED",
            "Email/nomor HP atau sandi administrator salah",
        )

    if not user.get("is_active"):
        login_rate_limiter.record_failure(rate_key)
        raise AppException(
            403,
            "ACCOUNT_INACTIVE",
            "Akun administrator sedang dinonaktifkan",
        )

    login_rate_limiter.clear(rate_key)
    token = create_access_token(
        user["id"],
        "admin",
        ttl_seconds=settings.ADMIN_ACCESS_TTL_SECONDS,
    )
    return {
        "access_token": token,
        "expires_in": settings.ADMIN_ACCESS_TTL_SECONDS,
        "admin": {
            "id": str(user["id"]),
            "name": user["name"],
            "phone": user.get("phone"),
            "email": user.get("email"),
            "role": "admin",
            "is_active": True,
        },
    }


async def get_admin_profile(admin_id: str) -> dict:
    """Return active Administrator profile."""
    uid = validate_uuid(admin_id, "ID administrator")
    user = await repo.find_user_by_id(uid)
    if not user or user.get("role") != "admin" or not user.get("is_active"):
        raise AppException(401, "UNAUTHENTICATED", "Sesi administrator tidak valid")
    return {
        "id": str(user["id"]),
        "name": user["name"],
        "phone": user.get("phone"),
        "email": user.get("email"),
        "role": "admin",
        "is_active": True,
    }


async def change_admin_password(
    admin_id: str,
    current_password: str,
    new_password: str,
) -> None:
    """Update Administrator's own password/PIN after verifying current password."""
    uid = validate_uuid(admin_id, "ID administrator")
    clean_new = (new_password or "").strip()
    if len(clean_new) < 6:
        raise AppException(
            400, "VALIDATION_ERROR", "Sandi baru minimal terdiri dari 6 karakter"
        )

    user = await repo.find_user_by_id(uid)
    if not user or user.get("role") != "admin" or not user.get("is_active"):
        raise AppException(404, "NOT_FOUND", "Akun administrator tidak ditemukan")
    if not verify_pin(current_password, user["pin_hash"]):
        raise AppException(401, "UNAUTHENTICATED", "Sandi saat ini salah")

    new_hash = hash_pin(clean_new)

    async def _op(conn):
        return await repo.update_user_pin_and_revoke(
            conn, uid, new_hash, role_filter="admin"
        )

    await with_transaction(_op)


async def get_stats() -> dict:
    """Return dashboard overview statistics."""
    return await repo.get_dashboard_stats()


async def list_managers(
    *,
    query: str | None = None,
    status: str = "all",
    limit: int = 20,
    offset: int = 0,
) -> dict:
    """List Pengelola accounts with search, status filter, and pagination."""
    clean_status = (status or "all").strip().lower()
    if clean_status not in {"all", "active", "inactive"}:
        raise AppException(400, "VALIDATION_ERROR", "Filter status tidak valid")

    safe_limit = max(1, min(int(limit), 100))
    safe_offset = max(0, int(offset))
    clean_query = query.strip() if query and query.strip() else None

    items, total = await repo.list_managers_paginated(
        query=clean_query,
        status=clean_status,
        limit=safe_limit,
        offset=safe_offset,
    )
    return {
        "items": items,
        "total": total,
        "limit": safe_limit,
        "offset": safe_offset,
    }


async def get_manager_detail(manager_id: str) -> dict:
    """Return detail view for a single Pengelola account."""
    mid = validate_uuid(manager_id, "ID pengelola")
    detail = await repo.get_manager_detail(mid)
    if not detail:
        raise AppException(404, "NOT_FOUND", "Akun pengelola tidak ditemukan")
    return detail


async def create_manager(
    *,
    name: str,
    phone: str,
    pin: str,
    email: str | None = None,
    initial_kumbung: dict | None = None,
) -> dict:
    """Create a new Pengelola (`officer`) account with optional initial kumbung."""
    clean_name = (name or "").strip()
    if len(clean_name) < 2:
        raise AppException(400, "VALIDATION_ERROR", "Nama pengelola minimal 2 karakter")

    clean_phone = normalize_phone(phone)
    clean_email = normalize_email(email)
    clean_pin = validate_pin_digits(pin)

    conflict = await repo.find_conflict_user(clean_phone, clean_email)
    if conflict:
        if conflict.get("phone") == clean_phone:
            raise AppException(409, "CONFLICT", "Nomor WhatsApp sudah terdaftar")
        raise AppException(409, "CONFLICT", "Email sudah digunakan oleh akun lain")

    kumbung_payload: dict | None = None
    if initial_kumbung is not None:
        k_code = (initial_kumbung.get("code") or "").strip().upper()
        k_name = (initial_kumbung.get("name") or "").strip()
        k_addr = (initial_kumbung.get("address") or "").strip() or None
        if not k_code:
            raise AppException(400, "VALIDATION_ERROR", "Kode kumbung awal wajib diisi")
        if len(k_name) < 2:
            raise AppException(400, "VALIDATION_ERROR", "Nama kumbung awal minimal 2 karakter")
        existing_kumbung = await kumbung_repo.find_kumbung_by_code(k_code)
        if existing_kumbung:
            raise AppException(
                409,
                "CONFLICT",
                f"Kode kumbung '{k_code}' sudah digunakan",
            )
        kumbung_payload = {"code": k_code, "name": k_name, "address": k_addr}

    pin_hash = hash_pin(clean_pin)

    async def _op(conn):
        return await repo.create_manager(
            conn,
            name=clean_name,
            phone=clean_phone,
            email=clean_email,
            pin_hash=pin_hash,
            initial_kumbung=kumbung_payload,
        )

    return await with_transaction(_op)


async def update_manager(
    *,
    manager_id: str,
    name: str,
    phone: str,
    email: str | None = None,
) -> dict:
    """Edit an existing Pengelola's name, phone, and email."""
    mid = validate_uuid(manager_id, "ID pengelola")
    clean_name = (name or "").strip()
    if len(clean_name) < 2:
        raise AppException(400, "VALIDATION_ERROR", "Nama pengelola minimal 2 karakter")

    clean_phone = normalize_phone(phone)
    clean_email = normalize_email(email)

    conflict = await repo.find_conflict_user(clean_phone, clean_email, exclude_user_id=mid)
    if conflict:
        if conflict.get("phone") == clean_phone:
            raise AppException(409, "CONFLICT", "Nomor WhatsApp sudah digunakan akun lain")
        raise AppException(409, "CONFLICT", "Email sudah digunakan oleh akun lain")

    async def _op(conn):
        return await repo.update_manager(
            conn,
            manager_id=mid,
            name=clean_name,
            phone=clean_phone,
            email=clean_email,
        )

    updated = await with_transaction(_op)
    if not updated:
        raise AppException(404, "NOT_FOUND", "Akun pengelola tidak ditemukan")
    return updated


async def reset_manager_pin(manager_id: str, new_pin: str) -> None:
    """Reset a Pengelola's PIN and revoke all existing refresh tokens."""
    mid = validate_uuid(manager_id, "ID pengelola")
    clean_pin = validate_pin_digits(new_pin)
    pin_hash = hash_pin(clean_pin)

    async def _op(conn):
        return await repo.update_user_pin_and_revoke(
            conn, mid, pin_hash, role_filter="officer"
        )

    updated = await with_transaction(_op)
    if not updated:
        raise AppException(404, "NOT_FOUND", "Akun pengelola tidak ditemukan")


async def set_manager_status(manager_id: str, is_active: bool) -> dict:
    """Activate or deactivate a Pengelola account."""
    mid = validate_uuid(manager_id, "ID pengelola")

    async def _op(conn):
        return await repo.set_manager_active_status(conn, mid, bool(is_active))

    updated = await with_transaction(_op)
    if not updated:
        raise AppException(404, "NOT_FOUND", "Akun pengelola tidak ditemukan")
    return updated


async def delete_manager(manager_id: str) -> None:
    """Hard-delete a Pengelola account only when it has zero operational records."""
    mid = validate_uuid(manager_id, "ID pengelola")

    async def _op(conn):
        counts = await repo.count_manager_operational_records(conn, mid)
        if not counts.get("exists_flag"):
            raise AppException(404, "NOT_FOUND", "Akun pengelola tidak ditemukan")

        linked_total = (
            int(counts.get("kumbungs", 0))
            + int(counts.get("kumbung_managers", 0))
            + int(counts.get("farmer_relations", 0))
            + int(counts.get("scans", 0))
            + int(counts.get("harvests", 0))
        )
        if linked_total > 0:
            raise AppException(
                409,
                "HAS_OPERATIONAL_DATA",
                "Akun pengelola masih terhubung dengan data kumbung, petani, atau aktivitas operasional. Gunakan fitur Nonaktifkan Akun agar data tidak hilang.",
            )

        deleted = await repo.delete_manager_row(conn, mid)
        if not deleted:
            raise AppException(404, "NOT_FOUND", "Akun pengelola tidak ditemukan")

    await with_transaction(_op)
