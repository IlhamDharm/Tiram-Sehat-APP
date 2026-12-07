-- ============================================================================
-- TiramSehat — Kolom Lokasi Baglog (rak, baris, kolom) di Tabel raks
-- ============================================================================
-- Menyelaraskan penyimpanan lokasi baglog di database dengan input UI:
--   - raks.rak   (TEXT)    : nomor rak, mis. '1', '2'
--   - raks.baris (TEXT)    : huruf baris, mis. 'A', 'B'
--   - raks.kolom (INTEGER) : nomor kolom, mis. 1, 4
--
-- Sekaligus memastikan kolom row_no / baris pada baglogs & scans tersedia
-- secara idempoten.
-- ============================================================================

BEGIN;

-- 1. Pastikan kolom raks.block sudah bernama raks.rak (jika belum dimigrasi)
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

-- 2. Tambah kolom baris (huruf) dan kolom (angka) di tabel raks
ALTER TABLE raks
  ADD COLUMN IF NOT EXISTS baris TEXT;

ALTER TABLE raks
  ADD COLUMN IF NOT EXISTS kolom INTEGER;

COMMENT ON COLUMN raks.rak IS 'Nomor rak di dalam kumbung (angka, mis. 2)';
COMMENT ON COLUMN raks.baris IS 'Huruf baris baglog di dalam rak (huruf A-Z, mis. A)';
COMMENT ON COLUMN raks.kolom IS 'Nomor kolom baglog di dalam baris (angka, mis. 4)';

CREATE INDEX IF NOT EXISTS idx_raks_location
  ON raks(kumbung_id, rak, baris, kolom);

-- 3. Pastikan baglogs & scans memiliki kolom row_no dan scans memiliki baris
ALTER TABLE baglogs
  ADD COLUMN IF NOT EXISTS row_no INTEGER NOT NULL DEFAULT 1;

ALTER TABLE scans
  ADD COLUMN IF NOT EXISTS row_no INTEGER NOT NULL DEFAULT 1;

ALTER TABLE scans
  ADD COLUMN IF NOT EXISTS baris TEXT;

ALTER TABLE baglogs
  DROP CONSTRAINT IF EXISTS baglogs_rak_id_column_no_batch_id_key;

ALTER TABLE baglogs
  DROP CONSTRAINT IF EXISTS baglogs_rak_id_row_no_column_no_batch_id_key;

ALTER TABLE baglogs
  ADD CONSTRAINT baglogs_rak_id_row_no_column_no_batch_id_key
  UNIQUE (rak_id, row_no, column_no, batch_id);

CREATE INDEX IF NOT EXISTS idx_baglogs_location
  ON baglogs(rak_id, row_no, column_no);

CREATE INDEX IF NOT EXISTS idx_scans_location
  ON scans(rak_id, row_no, column_no);

COMMIT;
