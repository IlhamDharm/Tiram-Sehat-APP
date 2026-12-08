"""Admin repository — SQL queries for Administrator auth, stats, and Pengelola CRUD."""
from __future__ import annotations

from psycopg import AsyncConnection

from app.core.database import fetch_all, fetch_one


async def find_admin_by_identifier(identifier: str) -> dict | None:
    """Find an administrator account by phone or case-insensitive email."""
    return await fetch_one(
        """
        SELECT id::text AS id,
               name,
               phone,
               email,
               pin_hash,
               role,
               is_active
        FROM users
        WHERE role = 'admin'
          AND (phone = %(id)s OR LOWER(email) = LOWER(%(id)s))
        LIMIT 1
        """,
        {"id": identifier},
    )


async def find_user_by_id(user_id: str) -> dict | None:
    """Fetch basic user profile and credential hash by UUID."""
    return await fetch_one(
        """
        SELECT id::text AS id,
               name,
               phone,
               email,
               pin_hash,
               role,
               is_active,
               created_at,
               updated_at
        FROM users
        WHERE id = %(uid)s::uuid
        LIMIT 1
        """,
        {"uid": user_id},
    )


async def find_conflict_user(
    phone: str,
    email: str | None = None,
    exclude_user_id: str | None = None,
) -> dict | None:
    """Check if another user already uses the given phone or email."""
    return await fetch_one(
        """
        SELECT id::text AS id, phone, email
        FROM users
        WHERE (
            phone = %(phone)s
            OR (%(email)s::text IS NOT NULL AND LOWER(email) = LOWER(%(email)s::text))
        )
          AND (%(exclude_id)s::uuid IS NULL OR id <> %(exclude_id)s::uuid)
        LIMIT 1
        """,
        {"phone": phone, "email": email, "exclude_id": exclude_user_id},
    )


async def get_dashboard_stats() -> dict:
    """Return compact aggregate counts for the Admin overview cards."""
    row = await fetch_one(
        """
        SELECT
            (SELECT COUNT(*)::int FROM users WHERE role = 'officer') AS managers_total,
            (SELECT COUNT(*)::int FROM users WHERE role = 'officer' AND is_active = TRUE) AS managers_active,
            (SELECT COUNT(*)::int FROM users WHERE role = 'officer' AND is_active = FALSE) AS managers_inactive,
            (SELECT COUNT(*)::int FROM kumbungs WHERE is_active = TRUE) AS kumbungs_active,
            (SELECT COUNT(*)::int FROM users WHERE role = 'farmer') AS farmers_total,
            (SELECT COUNT(*)::int FROM users WHERE role = 'farmer' AND is_active = TRUE) AS farmers_active
        """
    )
    return row or {
        "managers_total": 0,
        "managers_active": 0,
        "managers_inactive": 0,
        "kumbungs_active": 0,
        "farmers_total": 0,
        "farmers_active": 0,
    }


async def list_managers_paginated(
    *,
    query: str | None = None,
    status: str = "all",
    limit: int = 20,
    offset: int = 0,
) -> tuple[list[dict], int]:
    """Return paginated Pengelola (`officer`) accounts with kumbung and farmer counts."""
    conditions = ["u.role = 'officer'"]
    params: dict = {"limit": limit, "offset": offset}

    if status == "active":
        conditions.append("u.is_active = TRUE")
    elif status == "inactive":
        conditions.append("u.is_active = FALSE")

    if query:
        conditions.append(
            "(u.name ILIKE %(q)s OR COALESCE(u.phone, '') ILIKE %(q)s OR COALESCE(u.email, '') ILIKE %(q)s)"
        )
        params["q"] = f"%{query}%"

    where_sql = " AND ".join(conditions)

    rows = await fetch_all(
        f"""
        SELECT u.id::text AS id,
               u.name,
               u.phone,
               u.email,
               u.is_active,
               u.created_at,
               u.updated_at,
               COALESCE(k_counts.kumbung_count, 0)::int AS kumbung_count,
               COALESCE(f_counts.farmer_count, 0)::int AS farmer_count,
               COUNT(*) OVER()::int AS _total_count
        FROM users u
        LEFT JOIN (
            SELECT manager_id, COUNT(DISTINCT kumbung_id)::int AS kumbung_count
            FROM (
                SELECT id AS kumbung_id, manager_id
                FROM kumbungs
                WHERE is_active = TRUE AND manager_id IS NOT NULL
                UNION
                SELECT km.kumbung_id, km.manager_id
                FROM kumbung_managers km
                JOIN kumbungs k ON k.id = km.kumbung_id
                WHERE k.is_active = TRUE
            ) all_km
            GROUP BY manager_id
        ) k_counts ON k_counts.manager_id = u.id
        LEFT JOIN (
            SELECT mfr.manager_id, COUNT(DISTINCT mfr.farmer_id)::int AS farmer_count
            FROM manager_farmer_relations mfr
            JOIN users fu ON fu.id = mfr.farmer_id
            WHERE mfr.status = 'active' AND fu.is_active = TRUE
            GROUP BY mfr.manager_id
        ) f_counts ON f_counts.manager_id = u.id
        WHERE {where_sql}
        ORDER BY u.is_active DESC, u.created_at DESC, u.name ASC
        LIMIT %(limit)s OFFSET %(offset)s
        """,
        params,
    )

    if rows:
        total = int(rows[0].get("_total_count", len(rows)))
        for r in rows:
            r.pop("_total_count", None)
        return rows, total

    count_row = await fetch_one(
        f"SELECT COUNT(*)::int AS total FROM users u WHERE {where_sql}",
        params,
    )
    return [], int(count_row["total"]) if count_row else 0


async def get_manager_detail(manager_id: str) -> dict | None:
    """Return full Pengelola profile together with managed kumbungs and farmers."""
    manager = await fetch_one(
        """
        SELECT id::text AS id,
               name,
               phone,
               email,
               is_active,
               created_at,
               updated_at
        FROM users
        WHERE id = %(mid)s::uuid AND role = 'officer'
        LIMIT 1
        """,
        {"mid": manager_id},
    )
    if not manager:
        return None

    kumbungs = await fetch_all(
        """
        SELECT DISTINCT k.id::text AS id,
               k.code,
               k.name,
               k.address,
               k.is_active
        FROM kumbungs k
        LEFT JOIN kumbung_managers km ON km.kumbung_id = k.id
        WHERE k.manager_id = %(mid)s::uuid OR km.manager_id = %(mid)s::uuid
        ORDER BY k.code ASC
        """,
        {"mid": manager_id},
    )

    farmers = await fetch_all(
        """
        SELECT u.id::text AS id,
               u.name,
               u.phone,
               u.farmer_id,
               mfr.status,
               (mfr.status = 'active' AND u.is_active) AS is_active
        FROM manager_farmer_relations mfr
        JOIN users u ON u.id = mfr.farmer_id
        WHERE mfr.manager_id = %(mid)s::uuid
        ORDER BY (mfr.status = 'active' AND u.is_active) DESC, u.name ASC
        """,
        {"mid": manager_id},
    )

    manager["kumbungs"] = kumbungs
    manager["farmers"] = farmers
    manager["kumbung_count"] = sum(1 for k in kumbungs if k.get("is_active"))
    manager["farmer_count"] = sum(1 for f in farmers if f.get("is_active"))
    return manager


async def create_manager(
    conn: AsyncConnection,
    *,
    name: str,
    phone: str,
    email: str | None,
    pin_hash: str,
    initial_kumbung: dict | None = None,
) -> dict:
    """Create a Pengelola (`officer`) account and optionally create an initial kumbung."""
    cur = await conn.execute(
        """
        INSERT INTO users (name, phone, email, pin_hash, role, is_active)
        VALUES (%(name)s, %(phone)s, %(email)s, %(pin_hash)s, 'officer', TRUE)
        RETURNING id::text AS id, name, phone, email, is_active, created_at, updated_at
        """,
        {
            "name": name,
            "phone": phone,
            "email": email,
            "pin_hash": pin_hash,
        },
    )
    user = await cur.fetchone()
    assert user is not None
    manager_id = str(user["id"])

    active_kumbung_id: str | None = None
    kumbung_count = 0

    if initial_kumbung is not None:
        k_cur = await conn.execute(
            """
            INSERT INTO kumbungs (code, name, address, manager_id, is_active)
            VALUES (%(code)s, %(name)s, %(address)s, %(mid)s::uuid, TRUE)
            RETURNING id::text AS id
            """,
            {
                "code": initial_kumbung["code"],
                "name": initial_kumbung["name"],
                "address": initial_kumbung.get("address"),
                "mid": manager_id,
            },
        )
        k_row = await k_cur.fetchone()
        assert k_row is not None
        active_kumbung_id = str(k_row["id"])
        kumbung_count = 1

        await conn.execute(
            """
            INSERT INTO raks (kumbung_id, code, rak, column_count, capacity, is_active)
            VALUES (%(kid)s::uuid, '1', '1', 8, 200, TRUE)
            ON CONFLICT (kumbung_id, code) DO NOTHING
            """,
            {"kid": active_kumbung_id},
        )
        await conn.execute(
            """
            INSERT INTO kumbung_managers (kumbung_id, manager_id, is_owner)
            VALUES (%(kid)s::uuid, %(mid)s::uuid, TRUE)
            ON CONFLICT (kumbung_id, manager_id) DO NOTHING
            """,
            {"kid": active_kumbung_id, "mid": manager_id},
        )
        await conn.execute(
            """
            INSERT INTO user_kumbung_assignments (user_id, kumbung_id, is_primary)
            VALUES (%(mid)s::uuid, %(kid)s::uuid, TRUE)
            ON CONFLICT (user_id, kumbung_id) DO NOTHING
            """,
            {"mid": manager_id, "kid": active_kumbung_id},
        )

    await conn.execute(
        """
        INSERT INTO user_preferences (user_id, active_kumbung_id, onboarding_completed)
        VALUES (%(uid)s::uuid, %(kid)s::uuid, TRUE)
        ON CONFLICT (user_id) DO NOTHING
        """,
        {"uid": manager_id, "kid": active_kumbung_id},
    )

    result = dict(user)
    result["kumbung_count"] = kumbung_count
    result["farmer_count"] = 0
    return result


async def update_manager(
    conn: AsyncConnection,
    *,
    manager_id: str,
    name: str,
    phone: str,
    email: str | None,
) -> dict | None:
    """Update a Pengelola account's profile fields."""
    cur = await conn.execute(
        """
        UPDATE users
        SET name = %(name)s,
            phone = %(phone)s,
            email = %(email)s,
            updated_at = now()
        WHERE id = %(mid)s::uuid AND role = 'officer'
        RETURNING id::text AS id, name, phone, email, is_active, created_at, updated_at
        """,
        {
            "mid": manager_id,
            "name": name,
            "phone": phone,
            "email": email,
        },
    )
    row = await cur.fetchone()
    return dict(row) if row else None


async def revoke_user_refresh_tokens(conn: AsyncConnection, user_id: str) -> int:
    """Revoke all active refresh tokens belonging to a user."""
    cur = await conn.execute(
        """
        UPDATE refresh_tokens
        SET revoked_at = now()
        WHERE user_id = %(uid)s::uuid AND revoked_at IS NULL
        """,
        {"uid": user_id},
    )
    return cur.rowcount or 0


async def update_user_pin_and_revoke(
    conn: AsyncConnection,
    user_id: str,
    pin_hash: str,
    *,
    role_filter: str | None = None,
) -> bool:
    """Update user credential hash and revoke all active refresh tokens."""
    if role_filter:
        cur = await conn.execute(
            """
            UPDATE users
            SET pin_hash = %(pin_hash)s, updated_at = now()
            WHERE id = %(uid)s::uuid AND role = %(role)s
            RETURNING id
            """,
            {"uid": user_id, "pin_hash": pin_hash, "role": role_filter},
        )
    else:
        cur = await conn.execute(
            """
            UPDATE users
            SET pin_hash = %(pin_hash)s, updated_at = now()
            WHERE id = %(uid)s::uuid
            RETURNING id
            """,
            {"uid": user_id, "pin_hash": pin_hash},
        )
    updated = await cur.fetchone()
    if not updated:
        return False

    await revoke_user_refresh_tokens(conn, user_id)
    return True


async def set_manager_active_status(
    conn: AsyncConnection,
    manager_id: str,
    is_active: bool,
) -> dict | None:
    """Activate or deactivate a Pengelola account; revoke tokens on deactivation."""
    cur = await conn.execute(
        """
        UPDATE users
        SET is_active = %(is_active)s, updated_at = now()
        WHERE id = %(mid)s::uuid AND role = 'officer'
        RETURNING id::text AS id, name, phone, email, is_active, created_at, updated_at
        """,
        {"mid": manager_id, "is_active": is_active},
    )
    row = await cur.fetchone()
    if not row:
        return None
    if not is_active:
        await revoke_user_refresh_tokens(conn, manager_id)
    return dict(row)


async def count_manager_operational_records(conn: AsyncConnection, manager_id: str) -> dict:
    """Count operational records referencing a Pengelola to guard against cascade data loss."""
    cur = await conn.execute(
        """
        SELECT
            (SELECT COUNT(*)::int FROM users WHERE id = %(mid)s::uuid AND role = 'officer') AS exists_flag,
            (SELECT COUNT(*)::int FROM kumbungs WHERE manager_id = %(mid)s::uuid) AS kumbungs,
            (SELECT COUNT(*)::int FROM kumbung_managers WHERE manager_id = %(mid)s::uuid) AS kumbung_managers,
            (SELECT COUNT(*)::int FROM manager_farmer_relations WHERE manager_id = %(mid)s::uuid) AS farmer_relations,
            (SELECT COUNT(*)::int FROM scans WHERE user_id = %(mid)s::uuid) AS scans,
            (SELECT COUNT(*)::int FROM harvest_entries WHERE user_id = %(mid)s::uuid) AS harvests
        """,
        {"mid": manager_id},
    )
    row = await cur.fetchone()
    return dict(row) if row else {
        "exists_flag": 0,
        "kumbungs": 0,
        "kumbung_managers": 0,
        "farmer_relations": 0,
        "scans": 0,
        "harvests": 0,
    }


async def delete_manager_row(conn: AsyncConnection, manager_id: str) -> bool:
    """Hard-delete a Pengelola user row (only after confirming zero operational links)."""
    cur = await conn.execute(
        """
        DELETE FROM users
        WHERE id = %(mid)s::uuid AND role = 'officer'
        RETURNING id
        """,
        {"mid": manager_id},
    )
    return (await cur.fetchone()) is not None
