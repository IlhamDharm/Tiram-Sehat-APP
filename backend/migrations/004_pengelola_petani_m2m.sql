-- ============================================================================
-- Migrasi 004: Relasi Many-to-Many Pengelola <-> Petani & Kumbung <-> Pengelola
-- ============================================================================
-- Aturan bisnis:
--   1. Satu Pengelola bisa mengelola banyak Kumbung, dan satu Kumbung bisa
--      memiliki lebih dari satu Pengelola (`kumbung_managers`).
--   2. Satu Pengelola bisa memiliki banyak Petani di bawah naungannya, dan
--      satu Petani bisa ikut banyak Pengelola (`manager_farmer_relations`).
-- ============================================================================

BEGIN;

CREATE TABLE IF NOT EXISTS kumbung_managers (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    kumbung_id  UUID NOT NULL REFERENCES kumbungs(id) ON DELETE CASCADE,
    manager_id  UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    is_owner    BOOLEAN NOT NULL DEFAULT FALSE,
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (kumbung_id, manager_id)
);

CREATE INDEX IF NOT EXISTS idx_kumbung_managers_manager
    ON kumbung_managers (manager_id);

CREATE INDEX IF NOT EXISTS idx_kumbung_managers_kumbung
    ON kumbung_managers (kumbung_id);

CREATE TABLE IF NOT EXISTS manager_farmer_relations (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    manager_id  UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    farmer_id   UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    status      TEXT NOT NULL DEFAULT 'active'
                CHECK (status IN ('active', 'inactive')),
    notes       TEXT,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (manager_id, farmer_id),
    CHECK (manager_id <> farmer_id)
);

CREATE INDEX IF NOT EXISTS idx_mfr_manager
    ON manager_farmer_relations (manager_id)
    WHERE status = 'active';

CREATE INDEX IF NOT EXISTS idx_mfr_farmer
    ON manager_farmer_relations (farmer_id)
    WHERE status = 'active';

-- Backfill: pindahkan kumbungs.manager_id yang sudah ada ke kumbung_managers
INSERT INTO kumbung_managers (kumbung_id, manager_id, is_owner)
SELECT id, manager_id, TRUE
FROM kumbungs
WHERE manager_id IS NOT NULL
ON CONFLICT (kumbung_id, manager_id) DO NOTHING;

-- Backfill: buat relasi pengelola-petani dari assignment kumbung yang sudah ada
INSERT INTO manager_farmer_relations (manager_id, farmer_id, status)
SELECT DISTINCT km.manager_id, uka.user_id, 'active'
FROM user_kumbung_assignments uka
JOIN kumbung_managers km ON km.kumbung_id = uka.kumbung_id
JOIN users u ON u.id = uka.user_id
WHERE u.role = 'farmer'
  AND km.manager_id <> uka.user_id
ON CONFLICT (manager_id, farmer_id) DO NOTHING;

COMMIT;
