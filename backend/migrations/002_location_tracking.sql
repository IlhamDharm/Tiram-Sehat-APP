-- ============================================================================
-- TiramSehat — Migrasi Pelacakan Lokasi Baglog (PostgreSQL / Neon)
-- ============================================================================
-- Format kode lokasi: <KUMBUNG>-<RAK>-<BARIS>-<KOLOM>
-- Seluruh bagian berupa angka dan diisi manual oleh pengguna, mis. 1-2-3-4.
--
-- Perubahan:
--   1. raks.block  -> raks.rak   (nomor rak di dalam kumbung)
--   2. baglogs.row_no  (nomor baris di dalam rak)
--   3. scans.row_no    (nomor baris di dalam rak)
--
-- Skrip ini IDEMPOTENT dan aman dijalankan berulang kali.
-- ============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Rename raks.block menjadi raks.rak
-- ---------------------------------------------------------------------------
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

-- Pastikan kolom rak tetap berupa teks agar kompatibel dengan data lama,
-- tetapi nilai baru diisi angka (mis. '2').
ALTER TABLE raks
  ALTER COLUMN rak TYPE TEXT USING rak::text;

COMMENT ON COLUMN raks.rak IS 'Nomor rak di dalam kumbung (angka, mis. 2)';
COMMENT ON COLUMN raks.code IS 'Kode internal rak (angka, mis. 2)';

-- ---------------------------------------------------------------------------
-- 2. Tambah nomor baris pada baglogs & scans
-- ---------------------------------------------------------------------------
ALTER TABLE baglogs
  ADD COLUMN IF NOT EXISTS row_no INTEGER NOT NULL DEFAULT 1;

ALTER TABLE scans
  ADD COLUMN IF NOT EXISTS row_no INTEGER NOT NULL DEFAULT 1;

COMMENT ON COLUMN baglogs.row_no IS 'Nomor baris baglog di dalam rak (angka)';
COMMENT ON COLUMN scans.row_no IS 'Nomor baris baglog di dalam rak (angka)';

-- ---------------------------------------------------------------------------
-- 3. Perbarui unique constraint baglog agar baris ikut diperhitungkan
-- ---------------------------------------------------------------------------
ALTER TABLE baglogs
  DROP CONSTRAINT IF EXISTS baglogs_rak_id_column_no_batch_id_key;

ALTER TABLE baglogs
  DROP CONSTRAINT IF EXISTS baglogs_rak_id_row_no_column_no_batch_id_key;

ALTER TABLE baglogs
  ADD CONSTRAINT baglogs_rak_id_row_no_column_no_batch_id_key
  UNIQUE (rak_id, row_no, column_no, batch_id);

-- ---------------------------------------------------------------------------
-- 4. Index pencarian lokasi
-- ---------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_baglogs_location
  ON baglogs(rak_id, row_no, column_no);

CREATE INDEX IF NOT EXISTS idx_scans_location
  ON scans(rak_id, row_no, column_no);

COMMIT;
