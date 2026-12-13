-- Ubah nilai transaction_type ke Bahasa Indonesia ('panen', 'penjualan', 'lama')
-- agar mudah dibaca langsung di database.

DO $$
DECLARE
    con_name text;
BEGIN
    FOR con_name IN
        SELECT c.conname
        FROM pg_constraint c
        JOIN pg_class t ON c.conrelid = t.oid
        WHERE t.relname = 'harvest_entries'
          AND c.contype = 'c'
          AND pg_get_constraintdef(c.oid) ILIKE '%transaction_type%'
    LOOP
        EXECUTE format('ALTER TABLE harvest_entries DROP CONSTRAINT IF EXISTS %I', con_name);
    END LOOP;
END $$;

UPDATE harvest_entries
SET transaction_type = CASE LOWER(TRIM(transaction_type))
    WHEN 'harvest' THEN 'panen'
    WHEN 'sale' THEN 'penjualan'
    WHEN 'legacy' THEN 'lama'
    ELSE LOWER(TRIM(transaction_type))
END
WHERE LOWER(TRIM(transaction_type)) IN ('harvest', 'sale', 'legacy');

ALTER TABLE harvest_entries
  ALTER COLUMN transaction_type SET DEFAULT 'lama';

ALTER TABLE harvest_entries
  ADD CONSTRAINT harvest_entries_transaction_type_check
  CHECK (transaction_type IN ('panen', 'penjualan', 'lama'));
