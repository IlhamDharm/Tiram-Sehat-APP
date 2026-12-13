-- Pisahkan transaksi buku panen menjadi Catat Panen ('harvest') dan Penjualan ('sale')
-- sambil menjaga kompatibilitas entri lama ('legacy') yang menggabungkan panen + jual.

ALTER TABLE harvest_entries
  ADD COLUMN IF NOT EXISTS transaction_type TEXT NOT NULL DEFAULT 'legacy'
    CHECK (transaction_type IN ('harvest', 'sale', 'legacy')),
  ADD COLUMN IF NOT EXISTS buyer_name TEXT;

UPDATE harvest_entries
SET transaction_type = CASE
    WHEN price_per_kg = 0 AND gross_income = 0 THEN 'harvest'
    ELSE 'legacy'
  END
WHERE transaction_type = 'legacy';
