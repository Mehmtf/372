-- 008: Kupon kodu kuralları (admin kupon ekranı için).
--   1) uq_kupon_kod_buyuk: kod harf büyüklüğünden bağımsız tekildir. kupon_dogrula kodu
--      upper(kod) ile aradığı için "INDIRIM10" ve "indirim10" birlikte var olursa hangisinin
--      seçileceği belirsizdi. İndeks aynı zamanda bu aramayı hızlandırır.
--   2) ck_kupon_kod: kod büyük harf, rakam, _ ve - ile 3-20 karakterdir. Türkçe harfler kapsam
--      dışıdır: upper('i') sonucu ortama göre değişebilir (İ/I).
-- Supabase SQL Editor'da çalıştırılır; tekrar çalıştırmak zararsızdır.
-- Aynı tanımlar database/schema.sql içinde de vardır (sıfırdan kurulum için).
-- Not: Mevcut kayıtlarda harf duyarsız tekrar eden kod varsa indeks oluşturulamaz; önce
--   SELECT upper(kod), count(*) FROM kupon GROUP BY 1 HAVING count(*) > 1;  ile bakılır.

BEGIN;

CREATE UNIQUE INDEX IF NOT EXISTS uq_kupon_kod_buyuk ON kupon (upper(kod));

-- NOT VALID: yalnız yeni ve güncellenen satırlar denetlenir; ortak veritabanındaki eski
-- kayıtlar yüzünden migration başarısız olmaz.
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ck_kupon_kod' AND conrelid = 'kupon'::regclass
    ) THEN
        ALTER TABLE kupon ADD CONSTRAINT ck_kupon_kod CHECK (kod ~ '^[A-Z0-9_-]{3,20}$') NOT VALID;
    END IF;
    -- Eski kayıtların hepsi kurala uyuyorsa kısıt tam doğrulanır (schema.sql'deki gibi VALID olur).
    -- Uymayan varsa NOT VALID kalır ve hangi kodlar olduğu bildirilir (düzeltilip bu dosya tekrar
    -- çalıştırılınca doğrulanır).
    IF EXISTS (SELECT 1 FROM kupon WHERE kod !~ '^[A-Z0-9_-]{3,20}$') THEN
        RAISE NOTICE 'ck_kupon_kod NOT VALID kaldı; kurala uymayan kodlar: %',
            (SELECT string_agg(kod, ', ') FROM kupon WHERE kod !~ '^[A-Z0-9_-]{3,20}$');
    ELSE
        ALTER TABLE kupon VALIDATE CONSTRAINT ck_kupon_kod;
    END IF;
END;
$$;

COMMIT;
