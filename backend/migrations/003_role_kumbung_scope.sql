-- ============================================================================
-- Migrasi 003: Indeks & dukungan scoping Multi-Role (Pengelola & Petani)
--              dan Multi-Kumbung
-- ============================================================================

BEGIN;

CREATE INDEX IF NOT EXISTS idx_kumbungs_manager
    ON kumbungs (manager_id)
    WHERE is_active = TRUE;

CREATE INDEX IF NOT EXISTS idx_harvests_kumbung_time
    ON harvest_entries (kumbung_id, harvested_at DESC);

CREATE INDEX IF NOT EXISTS idx_scans_rak_time
    ON scans (rak_id, scanned_at DESC);

CREATE INDEX IF NOT EXISTS idx_uka_user
    ON user_kumbung_assignments (user_id);

COMMIT;
