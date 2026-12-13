-- =============================================================================
-- Migrasi 009: Wajibkan setiap Petani (role = 'farmer') memiliki >= 1 Kumbung
-- =============================================================================
-- Menggunakan DEFERRABLE INITIALLY DEFERRED CONSTRAINT TRIGGER pada:
--   1. users (AFTER INSERT OR UPDATE OF role)
--   2. user_kumbung_assignments (AFTER DELETE OR UPDATE OF user_id)
-- sehingga transaksi yang membuat farmer + assignment atau mengganti assignment
-- dalam satu transaksi tetap berjalan normal, namun commit akan ditolak jika
-- ada farmer tanpa baris di user_kumbung_assignments.
-- =============================================================================

-- 1. Backfill farmer yang belum memiliki kumbung (ambil dari kumbung pengelolanya,
--    atau fallback ke kumbung aktif pertama).
INSERT INTO user_kumbung_assignments (user_id, kumbung_id, is_primary)
SELECT
    u.id,
    COALESCE(
        (
            SELECT k.id
            FROM manager_farmer_relations mfr
            JOIN kumbungs k ON k.is_active = TRUE
            LEFT JOIN kumbung_managers km ON km.kumbung_id = k.id
            WHERE mfr.farmer_id = u.id
              AND (k.manager_id = mfr.manager_id OR km.manager_id = mfr.manager_id)
            ORDER BY k.code ASC
            LIMIT 1
        ),
        (
            SELECT k.id
            FROM kumbungs k
            WHERE k.is_active = TRUE
            ORDER BY k.code ASC
            LIMIT 1
        )
    ) AS kumbung_id,
    TRUE
FROM users u
WHERE u.role = 'farmer'
  AND NOT EXISTS (
      SELECT 1 FROM user_kumbung_assignments uka WHERE uka.user_id = u.id
  )
ON CONFLICT (user_id, kumbung_id) DO NOTHING;

-- Pastikan active_kumbung_id pada user_preferences ikut terisi jika masih NULL
UPDATE user_preferences up
SET active_kumbung_id = (
        SELECT uka.kumbung_id
        FROM user_kumbung_assignments uka
        WHERE uka.user_id = up.user_id
        ORDER BY uka.is_primary DESC, uka.assigned_at ASC
        LIMIT 1
    ),
    updated_at = now()
WHERE up.active_kumbung_id IS NULL
  AND EXISTS (
      SELECT 1 FROM users u WHERE u.id = up.user_id AND u.role = 'farmer'
  )
  AND EXISTS (
      SELECT 1 FROM user_kumbung_assignments uka WHERE uka.user_id = up.user_id
  );

-- 2. Trigger function untuk memastikan farmer selalu punya minimal 1 kumbung
CREATE OR REPLACE FUNCTION ensure_farmer_has_kumbung()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    target_user_id UUID;
    target_role    TEXT;
BEGIN
    IF TG_TABLE_NAME = 'users' THEN
        target_user_id := NEW.id;
        target_role    := NEW.role;
    ELSE
        -- TG_TABLE_NAME = 'user_kumbung_assignments' (DELETE / UPDATE OF user_id)
        IF TG_OP = 'UPDATE' AND NEW.user_id = OLD.user_id THEN
            RETURN NULL;
        END IF;
        target_user_id := OLD.user_id;
        SELECT role INTO target_role FROM users WHERE id = target_user_id;
        -- Jika user sudah ikut terhapus (mis. ON DELETE CASCADE), tidak perlu cek
        IF NOT FOUND THEN
            RETURN NULL;
        END IF;
    END IF;

    IF target_role = 'farmer' THEN
        IF NOT EXISTS (
            SELECT 1
            FROM user_kumbung_assignments
            WHERE user_id = target_user_id
        ) THEN
            RAISE EXCEPTION 'Petani (user_id=%) harus memiliki minimal 1 kumbung di user_kumbung_assignments', target_user_id
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;

    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_users_farmer_require_kumbung ON users;
CREATE CONSTRAINT TRIGGER trg_users_farmer_require_kumbung
    AFTER INSERT OR UPDATE OF role ON users
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW
    EXECUTE FUNCTION ensure_farmer_has_kumbung();

DROP TRIGGER IF EXISTS trg_uka_farmer_require_kumbung ON user_kumbung_assignments;
CREATE CONSTRAINT TRIGGER trg_uka_farmer_require_kumbung
    AFTER DELETE OR UPDATE OF user_id ON user_kumbung_assignments
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW
    EXECUTE FUNCTION ensure_farmer_has_kumbung();
