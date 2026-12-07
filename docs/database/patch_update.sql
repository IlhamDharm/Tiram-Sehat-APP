-- ============================================================================
-- TiramSehat — Patch Migrasi Skema (PostgreSQL / Neon)
-- ============================================================================
-- Jalankan file ini di Neon SQL Editor jika Anda SUDAH menjalankan skema awal
-- sebelumnya, sehingga tidak perlu drop/menghapus tabel yang sudah ada.
-- Skrip ini IDEMPOTENT (aman dijalankan berulang kali).
-- ============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Penambahan Kolom & Penyesuaian Constraint Tabel: diseases
-- ---------------------------------------------------------------------------

-- Tambahkan kolom ml_label dan is_healthy
ALTER TABLE diseases
  ADD COLUMN IF NOT EXISTS ml_label TEXT UNIQUE,
  ADD COLUMN IF NOT EXISTS is_healthy BOOLEAN NOT NULL DEFAULT FALSE;

-- Perbarui CHECK constraint category agar mengizinkan 'sehat'
ALTER TABLE diseases DROP CONSTRAINT IF EXISTS diseases_category_check;
ALTER TABLE diseases
  ADD CONSTRAINT diseases_category_check
  CHECK (category IN ('jamur', 'bakteri', 'virus', 'nutrisi', 'hama', 'sehat', 'lainnya'));

-- Perbarui CHECK constraint default_severity agar mengizinkan 'healthy'
ALTER TABLE diseases DROP CONSTRAINT IF EXISTS diseases_default_severity_check;
ALTER TABLE diseases
  ADD CONSTRAINT diseases_default_severity_check
  CHECK (default_severity IN ('healthy', 'treatable', 'must_discard'));

-- Index pencarian label ML
CREATE INDEX IF NOT EXISTS idx_diseases_ml_label ON diseases (ml_label);

-- ---------------------------------------------------------------------------
-- 2. Penambahan Kolom Status Inferensi Tabel: scans
-- ---------------------------------------------------------------------------

ALTER TABLE scans
  ADD COLUMN IF NOT EXISTS image_local_path TEXT,
  ADD COLUMN IF NOT EXISTS image_public_id TEXT,
  ADD COLUMN IF NOT EXISTS image_url TEXT,
  ADD COLUMN IF NOT EXISTS image_version BIGINT,
  ADD COLUMN IF NOT EXISTS image_thumbnail_url TEXT,
  ADD COLUMN IF NOT EXISTS inference_status TEXT NOT NULL DEFAULT 'completed'
    CHECK (inference_status IN ('pending', 'processing', 'completed', 'failed')),
  ADD COLUMN IF NOT EXISTS inference_error TEXT,
  ADD COLUMN IF NOT EXISTS inference_attempts INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS model_version TEXT,
  ADD COLUMN IF NOT EXISTS inference_started_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS inference_completed_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS raw_response JSONB,
  ADD COLUMN IF NOT EXISTS ml_label TEXT;

-- Index status inferensi
CREATE INDEX IF NOT EXISTS idx_scans_inference_status ON scans (inference_status);
CREATE INDEX IF NOT EXISTS idx_scans_inference_pending
  ON scans (created_at)
  WHERE inference_status IN ('pending', 'failed');

-- Perbarui CHECK constraint scan_method agar mengizinkan 'on_device_tflite'
ALTER TABLE scans DROP CONSTRAINT IF EXISTS scans_scan_method_check;
ALTER TABLE scans ADD CONSTRAINT scans_scan_method_check
  CHECK (scan_method IN ('camera', 'manual', 'on_device_tflite'));

-- ---------------------------------------------------------------------------
-- 3. Pelacakan lokasi baglog: <KUMBUNG>-<RAK>-<BARIS>-<KOLOM>
-- ---------------------------------------------------------------------------

-- raks.block -> raks.rak (nomor rak di dalam kumbung)
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'raks'
      AND column_name = 'block'
  ) AND NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'raks'
      AND column_name = 'rak'
  ) THEN
    ALTER TABLE raks RENAME COLUMN block TO rak;
  END IF;
END $$;

ALTER TABLE raks
  ALTER COLUMN rak TYPE TEXT USING rak::text;

COMMENT ON COLUMN raks.rak IS 'Nomor rak di dalam kumbung (angka, mis. 2)';

-- Nomor baris di dalam rak
ALTER TABLE baglogs
  ADD COLUMN IF NOT EXISTS row_no INTEGER NOT NULL DEFAULT 1;

ALTER TABLE scans
  ADD COLUMN IF NOT EXISTS row_no INTEGER NOT NULL DEFAULT 1;

COMMENT ON COLUMN baglogs.row_no IS 'Nomor baris baglog di dalam rak (angka)';
COMMENT ON COLUMN scans.row_no IS 'Nomor baris baglog di dalam rak (angka)';

-- Unique constraint baglog menyertakan baris
ALTER TABLE baglogs
  DROP CONSTRAINT IF EXISTS baglogs_rak_id_column_no_batch_id_key;

ALTER TABLE baglogs
  DROP CONSTRAINT IF EXISTS baglogs_rak_id_row_no_column_no_batch_id_key;

ALTER TABLE baglogs
  ADD CONSTRAINT baglogs_rak_id_row_no_column_no_batch_id_key
  UNIQUE (rak_id, row_no, column_no, batch_id);

-- Index pencarian lokasi
CREATE INDEX IF NOT EXISTS idx_baglogs_location
  ON baglogs(rak_id, row_no, column_no);

CREATE INDEX IF NOT EXISTS idx_scans_location
  ON scans(rak_id, row_no, column_no);

COMMIT;
