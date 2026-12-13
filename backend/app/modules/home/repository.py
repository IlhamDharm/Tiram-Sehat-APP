"""Home repository — aggregated SQL query for dashboard summary and kumbung baglog totals."""
from __future__ import annotations

import logging
import uuid
from datetime import datetime, timezone
from typing import Any

from app.core.database import fetch_all, fetch_one, with_transaction

logger = logging.getLogger(__name__)


async def get_home_summary_data(
    date_str: str,
    kumbung_id: str | None = None,
    user_id: str | None = None,
) -> dict[str, Any] | None:
    """Fetch aggregated dashboard summary data in a single SQL query."""
    query = """
    WITH active_kumbung AS (
      SELECT k.id, k.name, k.code
      FROM kumbungs k
      WHERE k.is_active = TRUE
        AND (%(kumbung_id)s::uuid IS NULL OR k.id = %(kumbung_id)s::uuid)
      ORDER BY
        CASE
          WHEN %(user_id)s::uuid IS NOT NULL
           AND k.id = (
             SELECT up.active_kumbung_id
             FROM user_preferences up
             WHERE up.user_id = %(user_id)s::uuid
             LIMIT 1
           ) THEN 0
          ELSE 1
        END,
        CASE
          WHEN %(user_id)s::uuid IS NOT NULL
           AND k.id = (
             SELECT uka.kumbung_id
             FROM user_kumbung_assignments uka
             WHERE uka.user_id = %(user_id)s::uuid
             ORDER BY uka.is_primary DESC, uka.assigned_at ASC
             LIMIT 1
           ) THEN 0
          ELSE 1
        END,
        k.code ASC
      LIMIT 1
    ),
    active_batch AS (
      SELECT bb.id, bb.code, bb.total_baglog
      FROM baglog_batches bb
      WHERE bb.kumbung_id = (SELECT id FROM active_kumbung)
         OR bb.kumbung_id IS NULL
      ORDER BY
        CASE
          WHEN %(user_id)s::uuid IS NOT NULL
           AND bb.id = (
             SELECT up.active_batch_id
             FROM user_preferences up
             WHERE up.user_id = %(user_id)s::uuid
             LIMIT 1
           ) THEN 0
          ELSE 1
        END,
        CASE WHEN bb.kumbung_id = (SELECT id FROM active_kumbung) THEN 0 ELSE 1 END,
        CASE WHEN bb.status IN ('active', 'harvesting') THEN 0 ELSE 1 END,
        bb.planted_at DESC NULLS LAST,
        bb.created_at DESC
      LIMIT 1
    ),
    today AS (
      SELECT COALESCE(
               SUM(weight_kg) FILTER (WHERE transaction_type IN ('panen', 'lama')),
               0
             )::float8 AS today_kg,
             COALESCE(
               SUM(gross_income) FILTER (WHERE transaction_type IN ('penjualan', 'lama')),
               0
             )::bigint AS today_income
      FROM harvest_entries
      WHERE (%(kumbung_id)s::uuid IS NULL OR kumbung_id = %(kumbung_id)s::uuid)
        AND (harvested_at AT TIME ZONE 'Asia/Jakarta')::date = %(date)s::date
    ),
    yesterday AS (
      SELECT COALESCE(
               SUM(weight_kg) FILTER (WHERE transaction_type IN ('panen', 'lama')),
               0
             )::float8 AS kg
      FROM harvest_entries
      WHERE (%(kumbung_id)s::uuid IS NULL OR kumbung_id = %(kumbung_id)s::uuid)
        AND (harvested_at AT TIME ZONE 'Asia/Jakarta')::date = (%(date)s::date - 1)
    ),
    scan_stats AS (
      SELECT
        COUNT(*) FILTER (
          WHERE s.status IN ('action_required', 'in_treatment')
            AND s.severity NOT IN ('healthy', 'must_discard')
        )::int AS treatable_count,
        COUNT(*) FILTER (
          WHERE s.status = 'discarded'
             OR (s.status IN ('action_required', 'in_treatment') AND s.severity = 'must_discard')
        )::int AS discarded_count,
        COUNT(*) FILTER (
          WHERE (COALESCE(s.scanned_at, s.created_at) AT TIME ZONE 'Asia/Jakarta')::date = %(date)s::date
        )::int AS today_checked_count
      FROM scans s
      LEFT JOIN raks r ON r.id = s.rak_id
      WHERE (%(kumbung_id)s::uuid IS NOT NULL AND r.kumbung_id = %(kumbung_id)s::uuid)
         OR (%(kumbung_id)s::uuid IS NULL AND (%(user_id)s::uuid IS NULL OR s.user_id = %(user_id)s::uuid))
    ),
    today_di AS (
      SELECT di.target, di.checked_count
      FROM daily_inspections di
      WHERE di.kumbung_id = (SELECT id FROM active_kumbung)
        AND di.date = %(date)s::date
      LIMIT 1
    ),
    pref_target AS (
      SELECT up.daily_check_target
      FROM user_preferences up
      WHERE %(user_id)s::uuid IS NOT NULL
        AND up.user_id = %(user_id)s::uuid
      LIMIT 1
    ),
    recent AS (
      SELECT id::text,
             to_char(harvested_at AT TIME ZONE 'Asia/Jakarta', 'YYYY-MM-DD"T"HH24:MI:SS+07:00') AS harvested_at,
             weight_kg::float8 AS weight_kg,
             gross_income
      FROM harvest_entries
      WHERE (%(kumbung_id)s::uuid IS NULL OR kumbung_id = %(kumbung_id)s::uuid)
        AND transaction_type IN ('penjualan', 'lama')
      ORDER BY harvested_at DESC
      LIMIT 5
    )
    SELECT today.today_kg,
           today.today_income,
           CASE WHEN yesterday.kg = 0 THEN 0.0
                ELSE ROUND(((today.today_kg - yesterday.kg) / yesterday.kg)::numeric * 100, 1)::float8
           END AS delta_pct,
           (SELECT id::text FROM active_kumbung) AS kumbung_id,
           COALESCE((SELECT name FROM active_kumbung), 'Kumbung Blok A') AS kumbung_name,
           (SELECT id::text FROM active_batch) AS batch_id,
           (SELECT code FROM active_batch) AS batch_code,
           COALESCE((SELECT total_baglog FROM active_batch), 0)::int AS total_kumbung_baglogs,
           scan_stats.treatable_count,
           scan_stats.discarded_count,
           jsonb_build_object(
             'checked', GREATEST(scan_stats.today_checked_count, COALESCE((SELECT checked_count FROM today_di), 0)),
             'target',  COALESCE((SELECT target FROM today_di), (SELECT daily_check_target FROM pref_target), 100)
           ) AS self_check,
           (SELECT COALESCE(json_agg(r), '[]'::json) FROM recent r) AS recent_harvests
    FROM today, yesterday, scan_stats;
    """

    params = {
        "date": date_str,
        "kumbung_id": kumbung_id,
        "user_id": user_id,
    }

    try:
        return await fetch_one(query, params)
    except Exception:
        logger.exception("Failed to fetch home summary via SQL query")
        raise


async def _resolve_or_create_active_kumbung_tx(
    conn,
    *,
    kumbung_id: str | None = None,
    user_id: str | None = None,
) -> dict[str, Any]:
    """Resolve the active kumbung row (or create default Kumbung Blok A)."""
    cur = await conn.execute(
        """
        SELECT k.id, k.code, k.name
        FROM kumbungs k
        WHERE k.is_active = TRUE
          AND (%(kumbung_id)s::uuid IS NULL OR k.id = %(kumbung_id)s::uuid)
        ORDER BY
          CASE
            WHEN %(user_id)s::uuid IS NOT NULL
             AND k.id = (
               SELECT up.active_kumbung_id
               FROM user_preferences up
               WHERE up.user_id = %(user_id)s::uuid
               LIMIT 1
             ) THEN 0
            ELSE 1
          END,
          CASE
            WHEN %(user_id)s::uuid IS NOT NULL
             AND k.id = (
               SELECT uka.kumbung_id
               FROM user_kumbung_assignments uka
               WHERE uka.user_id = %(user_id)s::uuid
               ORDER BY uka.is_primary DESC, uka.assigned_at ASC
               LIMIT 1
             ) THEN 0
            ELSE 1
          END,
          k.code ASC
        LIMIT 1
        """,
        {"kumbung_id": kumbung_id, "user_id": user_id},
    )
    kumbung = await cur.fetchone()
    if not kumbung:
        cur = await conn.execute(
            """
            INSERT INTO kumbungs (code, name, is_active)
            VALUES ('A', 'Kumbung Blok A', TRUE)
            ON CONFLICT (code) DO UPDATE SET is_active = TRUE
            RETURNING id, code, name
            """
        )
        kumbung = await cur.fetchone()
    assert kumbung is not None
    return kumbung


async def upsert_kumbung_total_baglogs(
    total_baglog: int,
    kumbung_id: str | None = None,
    user_id: str | None = None,
) -> dict[str, Any]:
    """Set or update total_baglog for the active kumbung's batch."""
    now = datetime.now(timezone.utc)

    async def _tx(conn) -> dict[str, Any]:
        kumbung = await _resolve_or_create_active_kumbung_tx(
            conn,
            kumbung_id=kumbung_id,
            user_id=user_id,
        )
        target_kid = str(kumbung["id"])

        # 2. Find an existing batch specifically linked to this kumbung
        cur = await conn.execute(
            """
            SELECT bb.id, bb.code
            FROM baglog_batches bb
            WHERE bb.kumbung_id = %(kid)s::uuid
            ORDER BY
              CASE WHEN bb.status IN ('active', 'harvesting') THEN 0 ELSE 1 END,
              bb.planted_at DESC NULLS LAST,
              bb.created_at DESC
            LIMIT 1
            """,
            {"kid": target_kid},
        )
        batch = await cur.fetchone()

        if batch:
            cur = await conn.execute(
                """
                UPDATE baglog_batches
                SET total_baglog = %(total)s,
                    updated_at = %(now)s
                WHERE id = %(bid)s::uuid
                RETURNING id, code, total_baglog
                """,
                {"total": total_baglog, "now": now, "bid": str(batch["id"])},
            )
            updated_batch = await cur.fetchone()
        else:
            v_cur = await conn.execute(
                "SELECT id FROM mushroom_varieties WHERE is_active = TRUE ORDER BY created_at ASC LIMIT 1"
            )
            variety = await v_cur.fetchone()
            variety_id = str(variety["id"]) if variety else None
            batch_code = f"Batch Aktif {kumbung['name']} ({uuid.uuid4().hex[:6].upper()})"
            cur = await conn.execute(
                """
                INSERT INTO baglog_batches (
                    code, variety_id, kumbung_id, planted_at, status, grade, total_baglog, note, created_at, updated_at
                ) VALUES (
                    %(code)s, %(vid)s::uuid, %(kid)s::uuid, %(now)s, 'active', 'Grade A', %(total)s, 'Input stok awal kumbung', %(now)s, %(now)s
                )
                RETURNING id, code, total_baglog
                """,
                {
                    "code": batch_code,
                    "vid": variety_id,
                    "kid": target_kid,
                    "now": now,
                    "total": total_baglog,
                },
            )
            updated_batch = await cur.fetchone()

        assert updated_batch is not None
        batch_id = str(updated_batch["id"])

        # 3. Ensure user_preferences points to active kumbung & batch
        if user_id:
            await conn.execute(
                """
                INSERT INTO user_preferences (user_id, active_kumbung_id, active_batch_id, updated_at)
                VALUES (%(uid)s::uuid, %(kid)s::uuid, %(bid)s::uuid, %(now)s)
                ON CONFLICT (user_id) DO UPDATE SET
                  active_kumbung_id = COALESCE(user_preferences.active_kumbung_id, EXCLUDED.active_kumbung_id),
                  active_batch_id = EXCLUDED.active_batch_id,
                  updated_at = EXCLUDED.updated_at
                """,
                {"uid": user_id, "kid": target_kid, "bid": batch_id, "now": now},
            )

        return {
            "kumbung_id": target_kid,
            "kumbung_name": str(kumbung["name"]),
            "batch_id": batch_id,
            "batch_code": str(updated_batch["code"]),
            "total_kumbung_baglogs": int(updated_batch["total_baglog"]),
        }

    return await with_transaction(_tx)


async def upsert_daily_check_target(
    target: int,
    date_str: str,
    kumbung_id: str | None = None,
    user_id: str | None = None,
) -> dict[str, Any]:
    """Set or update the daily self-check baglog target for today and user preference."""
    now = datetime.now(timezone.utc)

    async def _tx(conn) -> dict[str, Any]:
        kumbung = await _resolve_or_create_active_kumbung_tx(
            conn,
            kumbung_id=kumbung_id,
            user_id=user_id,
        )
        target_kid = str(kumbung["id"])

        cur = await conn.execute(
            """
            INSERT INTO daily_inspections (kumbung_id, date, target, checked_count, created_at, updated_at)
            VALUES (%(kid)s::uuid, %(date)s::date, %(target)s, 0, %(now)s, %(now)s)
            ON CONFLICT (kumbung_id, date) DO UPDATE SET
              target = EXCLUDED.target,
              updated_at = EXCLUDED.updated_at
            RETURNING target, checked_count
            """,
            {
                "kid": target_kid,
                "date": date_str,
                "target": target,
                "now": now,
            },
        )
        di_row = await cur.fetchone()

        if user_id:
            await conn.execute(
                """
                INSERT INTO user_preferences (user_id, active_kumbung_id, daily_check_target, updated_at)
                VALUES (%(uid)s::uuid, %(kid)s::uuid, %(target)s, %(now)s)
                ON CONFLICT (user_id) DO UPDATE SET
                  daily_check_target = EXCLUDED.daily_check_target,
                  updated_at = EXCLUDED.updated_at
                """,
                {
                    "uid": user_id,
                    "kid": target_kid,
                    "target": target,
                    "now": now,
                },
            )

        return {
            "kumbung_id": target_kid,
            "date": date_str,
            "target": int(di_row["target"]) if di_row else target,
            "checked": int(di_row["checked_count"]) if di_row else 0,
        }

    return await with_transaction(_tx)


async def get_manager_kumbungs_income_summary(
    manager_id: str,
    date_str: str,
) -> list[dict[str, Any]]:
    """Aggregate harvest weight and income per kumbung managed by a Pengelola (M2M)."""
    query = """
    SELECT DISTINCT k.id::text AS kumbung_id,
           k.code AS kumbung_code,
           k.name AS kumbung_name,
           COALESCE(
             SUM(he.weight_kg) FILTER (WHERE he.transaction_type IN ('panen', 'lama')),
             0
           )::float8 AS total_kg,
           COALESCE(
             SUM(he.gross_income) FILTER (WHERE he.transaction_type IN ('penjualan', 'lama')),
             0
           )::bigint AS total_income,
           COALESCE(
             SUM(he.gross_income) FILTER (
               WHERE he.transaction_type IN ('penjualan', 'lama')
                 AND (he.harvested_at AT TIME ZONE 'Asia/Jakarta')::date = %(date)s::date
             ),
             0
           )::bigint AS today_income
    FROM kumbungs k
    LEFT JOIN harvest_entries he ON he.kumbung_id = k.id
    WHERE k.is_active = TRUE
      AND (
        k.manager_id = %(manager_id)s::uuid
        OR EXISTS (
          SELECT 1 FROM kumbung_managers km
          WHERE km.kumbung_id = k.id AND km.manager_id = %(manager_id)s::uuid
        )
      )
    GROUP BY k.id, k.code, k.name
    ORDER BY k.code ASC
    """
    return await fetch_all(query, {"manager_id": manager_id, "date": date_str})
