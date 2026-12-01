-- 002: Katalog kuralları (admin katalog ekranı için).
--   1) trg_urun_koru: ürünün işletmesi (isletme_id) değiştirilemez (rapor 3.7).
--   2) uq_kategori_ad_kucuk: kategori adı harf büyüklüğünden bağımsız tekildir.
-- Kurulu veritabanına (Supabase SQL Editor) bir kez çalıştırılır; tekrar çalıştırmak zararsızdır.
-- Aynı tanımlar database/schema.sql içinde de vardır (sıfırdan kurulum için).
-- Not: Yalnız harf büyüklüğü farklı iki kategori zaten varsa (ör. "Pizza" ve "pizza")
--      indeks oluşturulamaz ve tüm migration geri alınır; önce biri yeniden adlandırılmalı.

BEGIN;

CREATE OR REPLACE FUNCTION trg_urun_koru() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Urun % baska isletmeye tasinamaz; yeni urun kaydi acilmali.', OLD.urun_id
        USING ERRCODE = 'integrity_constraint_violation';
END;
$$;

DROP TRIGGER IF EXISTS trg_urun_koru ON urun;
CREATE TRIGGER trg_urun_koru BEFORE UPDATE ON urun
    FOR EACH ROW
    WHEN (NEW.isletme_id IS DISTINCT FROM OLD.isletme_id)
    EXECUTE FUNCTION trg_urun_koru();

CREATE UNIQUE INDEX IF NOT EXISTS uq_kategori_ad_kucuk ON kategori (lower(ad));

COMMIT;
