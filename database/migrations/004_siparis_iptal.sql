-- 004: Müşteri sipariş iptali (rapor 6.2).
-- Kurulu veritabanında önceki migration'ların ardından uygulanabilir ve tekrarlanabilir.
-- Aynı işlev ve yetkiler yeni kurulum için database/schema.sql içinde de yer alır.

BEGIN;

-- ---------------------------------------------------------------------
-- siparis_iptal: rapor 6.2 müşteri sipariş iptali. COMMIT'i çağıran yapar.
-- Kilit sırası: sipariş -> varsa kurye -> ürünler (urun_id artan) -> kupon -> ödeme.
-- Sipariş kilidi tekrar isteklerinde stok, kupon ve durum logunun bir kez işlenmesini sağlar.
-- Hata anahtarları P0001 ile döner. Varsa ayrıntı DETAIL alanında JSON'dur.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION siparis_iptal(p_siparis_id INT, p_musteri_id INT)
RETURNS INT
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_siparis siparis%ROWTYPE;
    k RECORD;
    v_stok INT;
    v_kalan_hak INT;
BEGIN
    SELECT s.* INTO v_siparis
      FROM siparis s
     WHERE s.siparis_id = p_siparis_id AND s.musteri_id = p_musteri_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SIPARIS_BULUNAMADI';
    END IF;
    IF v_siparis.durum = 'IPTAL' THEN
        RETURN v_siparis.siparis_id;
    END IF;
    IF v_siparis.durum NOT IN ('HAZIRLANIYOR', 'HAZIR') THEN
        RAISE EXCEPTION 'SIPARIS_IPTAL_EDILEMEZ'
            USING DETAIL = json_build_object('durum', v_siparis.durum)::text;
    END IF;

    IF v_siparis.kurye_id IS NOT NULL THEN
        PERFORM 1 FROM kurye WHERE kullanici_id = v_siparis.kurye_id FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'SIPARIS_IPTAL_VERI_EKSIK'
                USING DETAIL = json_build_object('kayit', 'kurye')::text;
        END IF;
    END IF;

    FOR k IN
        SELECT sk.urun_id, sk.adet
          FROM siparis_kalemi sk
         WHERE sk.siparis_id = v_siparis.siparis_id
         ORDER BY sk.urun_id
           FOR SHARE
    LOOP
        SELECT u.stok INTO v_stok
          FROM urun u
         WHERE u.urun_id = k.urun_id AND u.isletme_id = v_siparis.isletme_id
           FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'SIPARIS_IPTAL_VERI_EKSIK'
                USING DETAIL = json_build_object('kayit', 'urun', 'urun_id', k.urun_id)::text;
        END IF;
        IF v_stok::bigint + k.adet > 2147483647 THEN
            RAISE EXCEPTION 'SIPARIS_IPTAL_STOK_ASIMI'
                USING DETAIL = json_build_object('urun_id', k.urun_id)::text;
        END IF;
    END LOOP;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SIPARIS_IPTAL_VERI_EKSIK'
            USING DETAIL = json_build_object('kayit', 'siparis_kalemi')::text;
    END IF;

    IF v_siparis.kupon_id IS NOT NULL THEN
        SELECT kullanim_limiti INTO v_kalan_hak
          FROM kupon
         WHERE kupon_id = v_siparis.kupon_id
           FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'SIPARIS_IPTAL_VERI_EKSIK'
                USING DETAIL = json_build_object('kayit', 'kupon')::text;
        END IF;
        IF v_kalan_hak = 2147483647 THEN
            RAISE EXCEPTION 'SIPARIS_IPTAL_KUPON_ASIMI';
        END IF;
    END IF;

    PERFORM 1 FROM odeme WHERE siparis_id = v_siparis.siparis_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SIPARIS_IPTAL_VERI_EKSIK'
            USING DETAIL = json_build_object('kayit', 'odeme')::text;
    END IF;

    CALL siparis_durum_guncelle(v_siparis.siparis_id, 'IPTAL');
    UPDATE urun u
       SET stok = u.stok + sk.adet
      FROM siparis_kalemi sk
     WHERE sk.siparis_id = v_siparis.siparis_id AND sk.urun_id = u.urun_id;
    IF v_siparis.kupon_id IS NOT NULL THEN
        UPDATE kupon
           SET kullanim_limiti = kullanim_limiti + 1
         WHERE kupon_id = v_siparis.kupon_id;
    END IF;

    UPDATE odeme
       SET durum = CASE WHEN durum = 'BASARILI' THEN 'IADE' ELSE 'BASARISIZ' END,
           odeme_zamani = CASE WHEN durum = 'BASARILI' THEN odeme_zamani ELSE NULL END
     WHERE siparis_id = v_siparis.siparis_id AND durum IN ('BASARILI', 'BEKLIYOR');

    -- Kurye ataması geçmişte kalır. Başka bir teslimat varsa çalışma durumu değişmez.
    IF v_siparis.kurye_id IS NOT NULL THEN
        UPDATE kurye kr
           SET calisma_durumu = 'MUSAIT'
         WHERE kr.kullanici_id = v_siparis.kurye_id AND kr.calisma_durumu = 'MESGUL'
           AND EXISTS (
               SELECT 1 FROM kullanici ku
                WHERE ku.kullanici_id = kr.kullanici_id AND ku.rol = 'KURYE' AND ku.aktif_mi
           )
           AND NOT EXISTS (
               SELECT 1 FROM siparis s
                WHERE s.kurye_id = kr.kullanici_id AND s.durum IN ('HAZIR', 'YOLDA')
           );
    END IF;

    RETURN v_siparis.siparis_id;
END;
$$;

REVOKE ALL ON FUNCTION siparis_iptal(INT, INT) FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON FUNCTION siparis_iptal(INT, INT) FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON FUNCTION siparis_iptal(INT, INT) FROM authenticated;
    END IF;
    -- Mevcut SECURITY INVOKER düzeninde tablo yetkileri genişletilmez.
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hs_musteri') THEN
        GRANT EXECUTE ON FUNCTION siparis_iptal(INT, INT) TO hs_musteri;
    END IF;
END;
$$;

COMMIT;
