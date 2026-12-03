-- 007: Admin hesap yönetimi (rapor 5.3): hesabı aktif/pasif yapma.
-- Önceki migration'ların ardından Supabase SQL Editor'da çalıştırılır; tekrar çalıştırmak zararsızdır.
-- Aynı tanımlar sıfırdan kurulum için database/schema.sql bölüm 4.7 ve 6'da da vardır.

BEGIN;

-- ---------------------------------------------------------------------
-- 4.7 admin_hesap_aktiflik: hesabı aktif/pasif yapar, sonuç durumunu döner. COMMIT'i çağıran yapar.
-- Kurallar: admin kendi hesabını pasife alamaz (sistem admin'siz kalmaz); aktif teslimatı
-- (HAZIR/YOLDA) olan kurye pasife alınamaz (rapor 5.3); pasife alınan kurye PASIF olur.
-- Kilit sırası kullanici -> kurye. Sipariş işlevleri siparis -> kurye kilitler ve kullanici
-- satırını kilitlemez; döngü olmadığından kilitlenme (deadlock) oluşmaz. Eşzamanlı bir
-- üstlenme ya önce biter (burada aktif teslimat görülür) ya da kurye kilidini bekler ve
-- COMMIT sonrası hesabı pasif görüp reddedilir.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION admin_hesap_aktiflik(p_admin_id INT, p_kullanici_id INT, p_aktif BOOLEAN)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_rol VARCHAR(10);
    v_aktif BOOLEAN;
BEGIN
    IF p_kullanici_id = p_admin_id AND NOT p_aktif THEN
        RAISE EXCEPTION 'KENDI_HESABI_PASIFE_ALINAMAZ';
    END IF;

    SELECT rol, aktif_mi INTO v_rol, v_aktif
      FROM kullanici
     WHERE kullanici_id = p_kullanici_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'HESAP_BULUNAMADI';
    END IF;
    -- Aynı isteğin tekrarı hata değildir
    IF v_aktif = p_aktif THEN
        RETURN v_aktif;
    END IF;

    IF v_rol = 'KURYE' AND NOT p_aktif THEN
        PERFORM 1 FROM kurye WHERE kullanici_id = p_kullanici_id FOR UPDATE;
        IF EXISTS (
            SELECT 1 FROM siparis s
             WHERE s.kurye_id = p_kullanici_id AND s.durum IN ('HAZIR', 'YOLDA')
        ) THEN
            RAISE EXCEPTION 'KURYE_AKTIF_TESLIMAT_VAR';
        END IF;
        UPDATE kurye SET calisma_durumu = 'PASIF' WHERE kullanici_id = p_kullanici_id;
    END IF;

    UPDATE kullanici SET aktif_mi = p_aktif WHERE kullanici_id = p_kullanici_id;
    RETURN p_aktif;
END;
$$;

REVOKE ALL ON FUNCTION admin_hesap_aktiflik(INT, INT, BOOLEAN) FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON FUNCTION admin_hesap_aktiflik(INT, INT, BOOLEAN) FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON FUNCTION admin_hesap_aktiflik(INT, INT, BOOLEAN) FROM authenticated;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hs_admin') THEN
        GRANT EXECUTE ON FUNCTION admin_hesap_aktiflik(INT, INT, BOOLEAN) TO hs_admin;
    END IF;
END;
$$;

COMMIT;
