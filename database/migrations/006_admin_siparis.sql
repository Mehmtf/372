-- 006: Admin sipariş yönetimi (rapor 5.3): HAZIRLANIYOR -> HAZIR, kurye atama ve iptal.
-- Önceki migration'ların ardından Supabase SQL Editor'da çalıştırılır; tekrar çalıştırmak zararsızdır.
-- Aynı tanımlar sıfırdan kurulum için database/schema.sql bölüm 4.6 ve 6'da da vardır.

BEGIN;

-- ---------------------------------------------------------------------
-- 4.6 Admin sipariş işlevleri. Kurallar yeniden yazılmaz: durum geçişi
-- siparis_durum_guncelle, atama kurye_siparis_ustlen, iptal siparis_iptal
-- içindedir. Kilit sırası (sipariş -> kurye -> ürün -> kupon -> ödeme) korunur.
-- COMMIT'i çağıran yapar. Hata anahtarları P0001 ile döner.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION admin_siparis_hazirla(p_siparis_id INT)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_durum VARCHAR(15);
BEGIN
    SELECT durum INTO v_durum FROM siparis WHERE siparis_id = p_siparis_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SIPARIS_BULUNAMADI';
    END IF;
    -- Aynı isteğin tekrarı (çift tıklama) hata değildir; yeni log yazılmaz.
    IF v_durum = 'HAZIR' THEN
        RETURN v_durum;
    END IF;
    IF v_durum <> 'HAZIRLANIYOR' THEN
        RAISE EXCEPTION 'ADMIN_DURUM_GECERSIZ'
            USING DETAIL = json_build_object('durum', v_durum)::text;
    END IF;

    CALL siparis_durum_guncelle(p_siparis_id, 'HAZIR');
    RETURN 'HAZIR';
END;
$$;

-- Kuralları kurye_siparis_ustlen uygular: sipariş HAZIR ve atanmamış, kurye aktif ve MUSAIT,
-- başka aktif teslimatı yok; atanınca MESGUL. Kuryenin hesabı geçersizse o işlev
-- KURYE_HESAP_GECERSIZ döner; API bunu "oturum geçersiz" (401) sayar. Admin'in oturumu
-- kapanmasın diye bu hata burada ATANACAK_KURYE_GECERSIZ'e çevrilir.
CREATE OR REPLACE FUNCTION admin_kurye_ata(p_siparis_id INT, p_kurye_id INT)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
BEGIN
    RETURN kurye_siparis_ustlen(p_siparis_id, p_kurye_id);
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM = 'KURYE_HESAP_GECERSIZ' THEN
        RAISE EXCEPTION 'ATANACAK_KURYE_GECERSIZ';
    END IF;
    RAISE;
END;
$$;

-- Admin her müşterinin siparişini iptal edebilir. Siparişin müşterisi kabulden sonra
-- değişmediği için kilitsiz okunur; kilit ve bütün iade işlemleri siparis_iptal içindedir.
CREATE OR REPLACE FUNCTION admin_siparis_iptal(p_siparis_id INT)
RETURNS INT
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_musteri_id INT;
BEGIN
    SELECT musteri_id INTO v_musteri_id FROM siparis WHERE siparis_id = p_siparis_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SIPARIS_BULUNAMADI';
    END IF;
    RETURN siparis_iptal(p_siparis_id, v_musteri_id);
END;
$$;

REVOKE ALL ON FUNCTION admin_siparis_hazirla(INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin_kurye_ata(INT, INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin_siparis_iptal(INT) FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON FUNCTION admin_siparis_hazirla(INT) FROM anon;
        REVOKE ALL ON FUNCTION admin_kurye_ata(INT, INT) FROM anon;
        REVOKE ALL ON FUNCTION admin_siparis_iptal(INT) FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON FUNCTION admin_siparis_hazirla(INT) FROM authenticated;
        REVOKE ALL ON FUNCTION admin_kurye_ata(INT, INT) FROM authenticated;
        REVOKE ALL ON FUNCTION admin_siparis_iptal(INT) FROM authenticated;
    END IF;
    -- SECURITY INVOKER: iç işlevler de çağıranın yetkisiyle çalışır, onlara da EXECUTE gerekir.
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hs_admin') THEN
        GRANT EXECUTE ON FUNCTION admin_siparis_hazirla(INT) TO hs_admin;
        GRANT EXECUTE ON FUNCTION admin_kurye_ata(INT, INT) TO hs_admin;
        GRANT EXECUTE ON FUNCTION admin_siparis_iptal(INT) TO hs_admin;
        GRANT EXECUTE ON FUNCTION kurye_siparis_ustlen(INT, INT) TO hs_admin;
        GRANT EXECUTE ON FUNCTION siparis_iptal(INT, INT) TO hs_admin;
    END IF;
END;
$$;

COMMIT;
