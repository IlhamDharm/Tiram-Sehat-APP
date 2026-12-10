-- ============================================================================
-- Migrasi 005: Indeks pendukung Web Dashboard Administrator
-- ============================================================================

BEGIN;

CREATE INDEX IF NOT EXISTS idx_users_role_active
    ON users (role, is_active);

CREATE UNIQUE INDEX IF NOT EXISTS uq_users_email_lower
    ON users (LOWER(email))
    WHERE email IS NOT NULL AND BTRIM(email) <> '';

COMMIT;
