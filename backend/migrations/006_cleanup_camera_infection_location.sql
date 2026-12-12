-- Bersihkan kolom infection_location bawaan statis pada hasil scan kamera,
-- karena model klasifikasi tidak mendeteksi lokasi gejala pada baglog.
-- Nilai untuk inspeksi manual (scan_method = 'manual') tetap dipertahankan.

UPDATE scans
SET infection_location = NULL,
    updated_at = now()
WHERE scan_method = 'camera'
  AND infection_location IS NOT NULL;

UPDATE scans
SET infection_location = NULLIF(BTRIM(infection_location), ''),
    updated_at = now()
WHERE scan_method = 'manual'
  AND infection_location IS NOT NULL
  AND BTRIM(infection_location) = '';
