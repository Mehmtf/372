-- 001: Siparişte kullanılmış adresin sahibi, başlığı ve adres metni değişmez (trg_adres_koru).
-- Kurulu veritabanına (Supabase SQL Editor) bir kez çalıştırılır; tekrar çalıştırmak zararsızdır.
-- Aynı tanım database/schema.sql bölüm 5.3'te de vardır (sıfırdan kurulum için).

BEGIN;

CREATE OR REPLACE FUNCTION trg_adres_koru() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF (NEW.musteri_id, NEW.baslik, NEW.il, NEW.ilce, NEW.mahalle, NEW.acik_adres)
       IS DISTINCT FROM
       (OLD.musteri_id, OLD.baslik, OLD.il, OLD.ilce, OLD.mahalle, OLD.acik_adres) THEN

        PERFORM 1 FROM adres WHERE adres_id = OLD.adres_id FOR UPDATE;

        IF EXISTS (SELECT 1 FROM siparis WHERE adres_id = OLD.adres_id) THEN
            RAISE EXCEPTION 'Adres % sipariste kullanildi; sahibi, basligi ve adres metni degistirilemez. Yeni adres kaydi acilmali.', OLD.adres_id
                USING ERRCODE = 'integrity_constraint_violation';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_adres_koru ON adres;
CREATE TRIGGER trg_adres_koru BEFORE UPDATE ON adres
    FOR EACH ROW EXECUTE FUNCTION trg_adres_koru();

COMMIT;
