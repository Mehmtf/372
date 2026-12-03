-- 009: Yorum kuralları (rapor 3.8): yorum yalnız TESLIM_EDILDI siparişe eklenir veya
-- güncellenir; yorumun siparişi sonradan değiştirilemez. Sahiplik (yalnız sipariş sahibi)
-- veritabanı oturumundan bilinemediği için API'de WHERE musteri_id = :kullanici_id ile sağlanır.
-- Supabase SQL Editor'da çalıştırılır; tekrar çalıştırmak zararsızdır.
-- Aynı tanımlar database/schema.sql bölüm 5.5'te de vardır (sıfırdan kurulum için).

BEGIN;

-- ---------------------------------------------------------------------
-- 5.5 trg_yorum_koru: TESLIM_EDILDI son durum olduğu için kontrol sonrası sipariş durumu
-- değişemez; ayrıca satır kilidi gerekmez. INSERT ... ON CONFLICT DO UPDATE'te önce BEFORE
-- INSERT, çakışmada BEFORE UPDATE tetiklenir; ikisi de aynı kontrolü yapar.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_yorum_koru() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_durum VARCHAR(15);
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.siparis_id IS DISTINCT FROM OLD.siparis_id THEN
        RAISE EXCEPTION 'YORUM_SIPARISI_DEGISEMEZ';
    END IF;
    SELECT durum INTO v_durum FROM siparis WHERE siparis_id = NEW.siparis_id;
    IF v_durum IS DISTINCT FROM 'TESLIM_EDILDI' THEN
        RAISE EXCEPTION 'YORUM_TESLIM_EDILMEMIS'
            USING DETAIL = json_build_object('durum', v_durum)::text;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_yorum_koru ON yorum;
CREATE TRIGGER trg_yorum_koru BEFORE INSERT OR UPDATE ON yorum
    FOR EACH ROW EXECUTE FUNCTION trg_yorum_koru();

COMMIT;
