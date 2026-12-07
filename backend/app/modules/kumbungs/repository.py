"""Kumbungs repository — SQL queries for managers and kumbungs."""
from __future__ import annotations

from psycopg import AsyncConnection

from app.core.database import fetch_all, fetch_one


async def list_managers() -> list[dict]:
    """Return active Pengelola (officer/admin) users with their kumbung counts."""
    return await fetch_all(
        """
        SELECT u.id::text AS id,
               u.name,
               u.phone,
               COUNT(DISTINCT km_k.kumbung_id)::int AS kumbung_count
        FROM users u
        LEFT JOIN (
            SELECT id AS kumbung_id, manager_id FROM kumbungs WHERE is_active = TRUE AND manager_id IS NOT NULL
            UNION
            SELECT km.kumbung_id, km.manager_id
            FROM kumbung_managers km
            JOIN kumbungs k ON k.id = km.kumbung_id
            WHERE k.is_active = TRUE
        ) km_k ON km_k.manager_id = u.id
        WHERE u.role IN ('officer', 'admin') AND u.is_active = TRUE
        GROUP BY u.id, u.name, u.phone
        ORDER BY u.name ASC
        """
    )


async def list_kumbungs_by_manager(manager_id: str) -> list[dict]:
    """Return active kumbungs owned/managed by a specific Pengelola."""
    return await fetch_all(
        """
        SELECT DISTINCT k.id::text AS id,
               k.code,
               k.name,
               k.address,
               k.manager_id::text AS manager_id,
               k.is_active
        FROM kumbungs k
        LEFT JOIN kumbung_managers km ON km.kumbung_id = k.id
        WHERE k.is_active = TRUE
          AND (k.manager_id = %(mid)s::uuid OR km.manager_id = %(mid)s::uuid)
        ORDER BY k.code ASC
        """,
        {"mid": manager_id},
    )


async def find_kumbung_by_id(kumbung_id: str) -> dict | None:
    return await fetch_one(
        """
        SELECT id::text AS id,
               code,
               name,
               address,
               manager_id::text AS manager_id,
               is_active
        FROM kumbungs
        WHERE id = %(kid)s::uuid AND is_active = TRUE
        """,
        {"kid": kumbung_id},
    )


async def find_kumbung_by_code(code: str) -> dict | None:
    return await fetch_one(
        """
        SELECT id::text AS id, code, name, manager_id::text AS manager_id
        FROM kumbungs
        WHERE UPPER(code) = UPPER(%(code)s)
        LIMIT 1
        """,
        {"code": code},
    )


async def list_accessible_kumbungs(user_id: str, role: str) -> list[dict]:
    """Return kumbungs accessible by the user (supports M2M Pengelola & Petani)."""
    if role in ("officer", "admin", "pengelola"):
        rows = await fetch_all(
            """
            SELECT DISTINCT k.id::text AS id,
                   k.code,
                   k.name,
                   k.address,
                   k.manager_id::text AS manager_id,
                   k.is_active,
                   COALESCE(up.active_kumbung_id = k.id, FALSE) AS is_primary
            FROM kumbungs k
            LEFT JOIN kumbung_managers km ON km.kumbung_id = k.id
            LEFT JOIN user_preferences up ON up.user_id = %(uid)s::uuid
            LEFT JOIN user_kumbung_assignments uka
              ON uka.kumbung_id = k.id AND uka.user_id = %(uid)s::uuid
            WHERE k.is_active = TRUE
              AND (
                k.manager_id = %(uid)s::uuid
                OR km.manager_id = %(uid)s::uuid
                OR uka.user_id = %(uid)s::uuid
              )
            ORDER BY k.code ASC
            """,
            {"uid": user_id},
        )
        return rows

    # Petani: hanya kumbung yang secara eksplisit di-assign oleh Pengelola
    rows = await fetch_all(
        """
        SELECT DISTINCT k.id::text AS id,
               k.code,
               k.name,
               k.address,
               k.manager_id::text AS manager_id,
               k.is_active,
               COALESCE(up.active_kumbung_id = k.id, uka.is_primary, FALSE) AS is_primary
        FROM user_kumbung_assignments uka
        JOIN kumbungs k ON k.id = uka.kumbung_id
        LEFT JOIN user_preferences up ON up.user_id = %(uid)s::uuid
        WHERE uka.user_id = %(uid)s::uuid
          AND k.is_active = TRUE
        ORDER BY k.code ASC
        """,
        {"uid": user_id},
    )
    return rows


async def list_farmers_by_manager(manager_id: str) -> list[dict]:
    """List all farmers (active & inactive) under a specific Pengelola."""
    return await fetch_all(
        """
        SELECT u.id::text AS id,
               u.name,
               u.phone,
               u.farmer_id,
               mfr.status,
               (mfr.status = 'active' AND u.is_active) AS is_active,
               mfr.notes,
               COALESCE(
                 (
                   SELECT json_agg(
                     json_build_object('id', k.id::text, 'code', k.code, 'name', k.name)
                     ORDER BY k.code ASC
                   )
                   FROM user_kumbung_assignments uka2
                   JOIN kumbungs k ON k.id = uka2.kumbung_id
                   WHERE uka2.user_id = u.id
                     AND k.is_active = TRUE
                     AND (
                       k.manager_id = %(mid)s::uuid
                       OR EXISTS (
                         SELECT 1 FROM kumbung_managers km2
                         WHERE km2.kumbung_id = k.id AND km2.manager_id = %(mid)s::uuid
                       )
                     )
                 ),
                 '[]'::json
               ) AS kumbungs
        FROM manager_farmer_relations mfr
        JOIN users u ON u.id = mfr.farmer_id
        WHERE mfr.manager_id = %(mid)s::uuid
        ORDER BY (mfr.status = 'active' AND u.is_active) DESC, u.name ASC
        """,
        {"mid": manager_id},
    )


async def link_or_create_farmer_for_manager(
    conn: AsyncConnection,
    *,
    manager_id: str,
    name: str,
    phone: str,
    pin_hash: str,
    farmer_id: str | None = None,
    kumbung_id: str | None = None,
    kumbung_ids: list[str] | None = None,
    notes: str | None = None,
) -> dict:
    """Create a new farmer or link an existing farmer to this Pengelola (M2M)."""
    cur = await conn.execute(
        "SELECT id, name, phone, farmer_id, role FROM users WHERE phone = %(phone)s LIMIT 1",
        {"phone": phone},
    )
    existing = await cur.fetchone()
    if existing:
        farmer_uuid = str(existing["id"])
        farmer_row = existing
    else:
        cur = await conn.execute(
            """
            INSERT INTO users (name, phone, farmer_id, pin_hash, role, is_active)
            VALUES (%(name)s, %(phone)s, %(fid)s, %(pin_hash)s, 'farmer', TRUE)
            RETURNING id, name, phone, farmer_id, role
            """,
            {
                "name": name,
                "phone": phone,
                "fid": farmer_id,
                "pin_hash": pin_hash,
            },
        )
        farmer_row = await cur.fetchone()
        assert farmer_row is not None
        farmer_uuid = str(farmer_row["id"])

    await conn.execute(
        """
        INSERT INTO manager_farmer_relations (manager_id, farmer_id, status, notes)
        VALUES (%(mid)s::uuid, %(fid)s::uuid, 'active', %(notes)s)
        ON CONFLICT (manager_id, farmer_id) DO UPDATE
        SET status = 'active',
            notes = COALESCE(EXCLUDED.notes, manager_farmer_relations.notes),
            updated_at = now()
        """,
        {"mid": manager_id, "fid": farmer_uuid, "notes": notes},
    )

    target_kids: list[str] = []
    if kumbung_ids:
        target_kids = [kid for kid in kumbung_ids if kid]
    elif kumbung_id:
        target_kids = [kumbung_id]

    if not target_kids:
        k_cur = await conn.execute(
            """
            SELECT k.id::text AS id
            FROM kumbungs k
            LEFT JOIN kumbung_managers km ON km.kumbung_id = k.id
            WHERE k.is_active = TRUE
              AND (k.manager_id = %(mid)s::uuid OR km.manager_id = %(mid)s::uuid)
            ORDER BY k.code ASC
            LIMIT 1
            """,
            {"mid": manager_id},
        )
        k_row = await k_cur.fetchone()
        if k_row:
            target_kids = [str(k_row["id"])]

    for idx, kid in enumerate(target_kids):
        await conn.execute(
            """
            INSERT INTO user_kumbung_assignments (user_id, kumbung_id, is_primary)
            SELECT %(uid)s::uuid, k.id, %(is_primary)s
            FROM kumbungs k
            LEFT JOIN kumbung_managers km ON km.kumbung_id = k.id
            WHERE k.id = %(kid)s::uuid
              AND k.is_active = TRUE
              AND (k.manager_id = %(mid)s::uuid OR km.manager_id = %(mid)s::uuid)
            ON CONFLICT (user_id, kumbung_id) DO NOTHING
            """,
            {
                "uid": farmer_uuid,
                "kid": kid,
                "mid": manager_id,
                "is_primary": idx == 0,
            },
        )

    if target_kids:
        await conn.execute(
            """
            INSERT INTO user_preferences (user_id, active_kumbung_id, onboarding_completed)
            VALUES (%(uid)s::uuid, %(kid)s::uuid, TRUE)
            ON CONFLICT (user_id) DO NOTHING
            """,
            {"uid": farmer_uuid, "kid": target_kids[0]},
        )

    return {
        "id": farmer_uuid,
        "name": str(farmer_row["name"]),
        "phone": str(farmer_row["phone"]),
        "farmer_id": farmer_row.get("farmer_id"),
        "status": "active",
        "notes": notes,
    }


async def update_farmer_for_manager(
    conn: AsyncConnection,
    *,
    manager_id: str,
    farmer_uuid: str,
    name: str,
    phone: str,
    farmer_id: str | None = None,
    pin_hash: str | None = None,
    kumbung_ids: list[str] | None = None,
    notes: str | None = None,
) -> dict | None:
    """Update a managed farmer's profile, optional PIN, and assigned kumbungs."""
    rel_cur = await conn.execute(
        """
        SELECT id FROM manager_farmer_relations
        WHERE manager_id = %(mid)s::uuid AND farmer_id = %(fid)s::uuid
        LIMIT 1
        """,
        {"mid": manager_id, "fid": farmer_uuid},
    )
    if not await rel_cur.fetchone():
        return None

    if pin_hash:
        cur = await conn.execute(
            """
            UPDATE users
            SET name = %(name)s,
                phone = %(phone)s,
                farmer_id = %(farmer_id)s,
                pin_hash = %(pin_hash)s,
                updated_at = now()
            WHERE id = %(uid)s::uuid
            RETURNING id::text AS id, name, phone, farmer_id, is_active
            """,
            {
                "uid": farmer_uuid,
                "name": name,
                "phone": phone,
                "farmer_id": farmer_id,
                "pin_hash": pin_hash,
            },
        )
    else:
        cur = await conn.execute(
            """
            UPDATE users
            SET name = %(name)s,
                phone = %(phone)s,
                farmer_id = %(farmer_id)s,
                updated_at = now()
            WHERE id = %(uid)s::uuid
            RETURNING id::text AS id, name, phone, farmer_id, is_active
            """,
            {
                "uid": farmer_uuid,
                "name": name,
                "phone": phone,
                "farmer_id": farmer_id,
            },
        )
    updated_user = await cur.fetchone()
    if not updated_user:
        return None

    if notes is not None:
        await conn.execute(
            """
            UPDATE manager_farmer_relations
            SET notes = %(notes)s, updated_at = now()
            WHERE manager_id = %(mid)s::uuid AND farmer_id = %(fid)s::uuid
            """,
            {"notes": notes, "mid": manager_id, "fid": farmer_uuid},
        )

    if kumbung_ids is not None:
        # Hapus assignment hanya untuk kumbung yang dikelola Pengelola ini
        await conn.execute(
            """
            DELETE FROM user_kumbung_assignments uka
            WHERE uka.user_id = %(uid)s::uuid
              AND uka.kumbung_id IN (
                SELECT k.id FROM kumbungs k
                LEFT JOIN kumbung_managers km ON km.kumbung_id = k.id
                WHERE k.manager_id = %(mid)s::uuid OR km.manager_id = %(mid)s::uuid
              )
            """,
            {"uid": farmer_uuid, "mid": manager_id},
        )

        clean_kids = [kid for kid in kumbung_ids if kid]
        for idx, kid in enumerate(clean_kids):
            await conn.execute(
                """
                INSERT INTO user_kumbung_assignments (user_id, kumbung_id, is_primary)
                SELECT %(uid)s::uuid, k.id, %(is_primary)s
                FROM kumbungs k
                LEFT JOIN kumbung_managers km ON km.kumbung_id = k.id
                WHERE k.id = %(kid)s::uuid
                  AND k.is_active = TRUE
                  AND (k.manager_id = %(mid)s::uuid OR km.manager_id = %(mid)s::uuid)
                ON CONFLICT (user_id, kumbung_id) DO NOTHING
                """,
                {
                    "uid": farmer_uuid,
                    "kid": kid,
                    "mid": manager_id,
                    "is_primary": idx == 0,
                },
            )

        # Pastikan active_kumbung_id user selalu menunjuk ke kumbung yang masih di-assign
        await conn.execute(
            """
            UPDATE user_preferences up
            SET active_kumbung_id = (
                SELECT uka.kumbung_id
                FROM user_kumbung_assignments uka
                WHERE uka.user_id = %(uid)s::uuid
                ORDER BY uka.is_primary DESC, uka.assigned_at ASC
                LIMIT 1
            ),
            updated_at = now()
            WHERE up.user_id = %(uid)s::uuid
              AND (
                up.active_kumbung_id IS NULL
                OR NOT EXISTS (
                  SELECT 1 FROM user_kumbung_assignments uka2
                  WHERE uka2.user_id = %(uid)s::uuid
                    AND uka2.kumbung_id = up.active_kumbung_id
                )
              )
            """,
            {"uid": farmer_uuid},
        )

    return dict(updated_user)


async def set_farmer_active_status(
    conn: AsyncConnection,
    *,
    manager_id: str,
    farmer_uuid: str,
    is_active: bool,
) -> None:
    new_status = "active" if is_active else "inactive"
    await conn.execute(
        """
        UPDATE manager_farmer_relations
        SET status = %(status)s, updated_at = now()
        WHERE manager_id = %(mid)s::uuid AND farmer_id = %(fid)s::uuid
        """,
        {"status": new_status, "mid": manager_id, "fid": farmer_uuid},
    )
    if is_active:
        await conn.execute(
            """
            UPDATE users
            SET is_active = TRUE, updated_at = now()
            WHERE id = %(fid)s::uuid
            """,
            {"fid": farmer_uuid},
        )
    else:
        await conn.execute(
            """
            UPDATE users
            SET is_active = EXISTS (
                SELECT 1 FROM manager_farmer_relations
                WHERE farmer_id = %(fid)s::uuid AND status = 'active'
            ),
            updated_at = now()
            WHERE id = %(fid)s::uuid
            """,
            {"fid": farmer_uuid},
        )


async def unlink_farmer_from_manager(
    conn: AsyncConnection, *, manager_id: str, farmer_uuid: str
) -> None:
    await set_farmer_active_status(
        conn, manager_id=manager_id, farmer_uuid=farmer_uuid, is_active=False
    )


async def create_kumbung(
    conn: AsyncConnection,
    *,
    manager_id: str,
    code: str,
    name: str,
    address: str | None = None,
) -> dict:
    cur = await conn.execute(
        """
        INSERT INTO kumbungs (code, name, address, manager_id, is_active)
        VALUES (%(code)s, %(name)s, %(address)s, %(manager_id)s::uuid, TRUE)
        RETURNING id::text AS id, code, name, address, manager_id::text AS manager_id, is_active
        """,
        {
            "code": code,
            "name": name,
            "address": address,
            "manager_id": manager_id,
        },
    )
    kumbung = await cur.fetchone()
    assert kumbung is not None
    kid = kumbung["id"]

    # Buat rak default ('1') agar scan langsung bisa menyimpan lokasi di kumbung baru
    await conn.execute(
        """
        INSERT INTO raks (kumbung_id, code, rak, column_count, capacity, is_active)
        VALUES (%(kid)s::uuid, '1', '1', 8, 200, TRUE)
        ON CONFLICT (kumbung_id, code) DO NOTHING
        """,
        {"kid": kid},
    )

    # Assign pengelola ke kumbung barunya (M2M kumbung_managers + assignment)
    await conn.execute(
        """
        INSERT INTO kumbung_managers (kumbung_id, manager_id, is_owner)
        VALUES (%(kid)s::uuid, %(uid)s::uuid, TRUE)
        ON CONFLICT (kumbung_id, manager_id) DO NOTHING
        """,
        {"uid": manager_id, "kid": kid},
    )
    await conn.execute(
        """
        INSERT INTO user_kumbung_assignments (user_id, kumbung_id, is_primary)
        VALUES (%(uid)s::uuid, %(kid)s::uuid, FALSE)
        ON CONFLICT (user_id, kumbung_id) DO NOTHING
        """,
        {"uid": manager_id, "kid": kid},
    )
    return kumbung  # type: ignore[return-value]


async def set_active_kumbung(
    conn: AsyncConnection,
    *,
    user_id: str,
    kumbung_id: str,
) -> None:
    await conn.execute(
        """
        INSERT INTO user_kumbung_assignments (user_id, kumbung_id, is_primary)
        VALUES (%(uid)s::uuid, %(kid)s::uuid, TRUE)
        ON CONFLICT (user_id, kumbung_id) DO NOTHING
        """,
        {"uid": user_id, "kid": kumbung_id},
    )
    await conn.execute(
        """
        INSERT INTO user_preferences (user_id, active_kumbung_id, onboarding_completed)
        VALUES (%(uid)s::uuid, %(kid)s::uuid, TRUE)
        ON CONFLICT (user_id) DO UPDATE
        SET active_kumbung_id = EXCLUDED.active_kumbung_id,
            updated_at = now()
        """,
        {"uid": user_id, "kid": kumbung_id},
    )


async def update_kumbung(
    conn: AsyncConnection,
    *,
    manager_id: str,
    kumbung_id: str,
    code: str,
    name: str,
    address: str | None = None,
) -> dict | None:
    """Update kumbung name/code/address if managed by manager_id."""
    cur = await conn.execute(
        """
        UPDATE kumbungs k
        SET code = %(code)s,
            name = %(name)s,
            address = %(address)s,
            updated_at = now()
        WHERE k.id = %(kid)s::uuid
          AND k.is_active = TRUE
          AND (
            k.manager_id = %(mid)s::uuid
            OR EXISTS (
              SELECT 1 FROM kumbung_managers km
              WHERE km.kumbung_id = k.id AND km.manager_id = %(mid)s::uuid
            )
          )
        RETURNING k.id::text AS id, k.code, k.name, k.address, k.manager_id::text AS manager_id, k.is_active
        """,
        {
            "kid": kumbung_id,
            "mid": manager_id,
            "code": code,
            "name": name,
            "address": address,
        },
    )
    row = await cur.fetchone()
    return dict(row) if row else None


async def delete_kumbung(
    conn: AsyncConnection,
    *,
    manager_id: str,
    kumbung_id: str,
) -> bool:
    """Delete a kumbung and its dependent records if managed by manager_id."""
    owner_cur = await conn.execute(
        """
        SELECT k.id
        FROM kumbungs k
        WHERE k.id = %(kid)s::uuid
          AND (
            k.manager_id = %(mid)s::uuid
            OR EXISTS (
              SELECT 1 FROM kumbung_managers km
              WHERE km.kumbung_id = k.id AND km.manager_id = %(mid)s::uuid
            )
          )
        LIMIT 1
        """,
        {"kid": kumbung_id, "mid": manager_id},
    )
    if not await owner_cur.fetchone():
        return False

    await conn.execute(
        "DELETE FROM harvest_entries WHERE kumbung_id = %(kid)s::uuid",
        {"kid": kumbung_id},
    )
    await conn.execute(
        "DELETE FROM baglog_batches WHERE kumbung_id = %(kid)s::uuid",
        {"kid": kumbung_id},
    )
    await conn.execute(
        "DELETE FROM kumbungs WHERE id = %(kid)s::uuid",
        {"kid": kumbung_id},
    )
    return True
