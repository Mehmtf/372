-- 005: Kurye sipariş üstlenme ve teslim işlemleri (rapor 5.3 ve 6.2).
-- Önceki migration'ların ardından uygulanır; tekrar uygulanabilir.
-- Aynı işlev ve izinler sıfırdan kurulum için database/schema.sql içinde de yer alır.

BEGIN;

-- ---------------------------------------------------------------------
-- Kurye işlevleri (rapor 5.3, 6.2). Sipariş satırı her zaman kuryeden önce
-- kilitlenir; iptal ve atama işlemleri de aynı sırayı kullanır. COMMIT'i
-- çağıran yapar. İş kuralı hataları P0001 ile, ayrıntı varsa DETAIL JSON ile döner.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION kurye_siparis_ustlen(p_siparis_id INT, p_kurye_id INT)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_durum VARCHAR(15);
    v_atanan_kurye INT;
    v_calisma_durumu VARCHAR(10);
BEGIN
    SELECT s.durum, s.kurye_id INTO v_durum, v_atanan_kurye
      FROM siparis s
     WHERE s.siparis_id = p_siparis_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SIPARIS_BULUNAMADI';
    END IF;

    SELECT k.calisma_durumu INTO v_calisma_durumu
      FROM kurye k
     WHERE k.kullanici_id = p_kurye_id
       FOR UPDATE;
    IF NOT FOUND OR NOT EXISTS (
        SELECT 1 FROM kullanici
         WHERE kullanici_id = p_kurye_id AND rol = 'KURYE' AND aktif_mi
    ) THEN
        RAISE EXCEPTION 'KURYE_HESAP_GECERSIZ';
    END IF;

    -- Önceki atamanın tekrarı yeni bir atama veya çalışma durumu değişikliği değildir.
    IF v_atanan_kurye = p_kurye_id AND v_durum IN ('HAZIR', 'YOLDA', 'TESLIM_EDILDI', 'IPTAL') THEN
        RETURN v_durum;
    END IF;
    IF v_durum <> 'HAZIR' OR v_atanan_kurye IS NOT NULL THEN
        RAISE EXCEPTION 'KURYE_SIPARIS_USTLENILEMEZ';
    END IF;
    IF v_calisma_durumu <> 'MUSAIT' THEN
        RAISE EXCEPTION 'KURYE_MUSAIT_DEGIL';
    END IF;
    IF EXISTS (
        SELECT 1 FROM siparis s
         WHERE s.kurye_id = p_kurye_id AND s.durum IN ('HAZIR', 'YOLDA')
    ) THEN
        RAISE EXCEPTION 'KURYE_AKTIF_TESLIMAT_VAR';
    END IF;

    UPDATE siparis SET kurye_id = p_kurye_id WHERE siparis_id = p_siparis_id;
    UPDATE kurye SET calisma_durumu = 'MESGUL' WHERE kullanici_id = p_kurye_id;
    RETURN v_durum;
END;
$$;

CREATE OR REPLACE FUNCTION kurye_teslimata_basla(p_siparis_id INT, p_kurye_id INT)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_durum VARCHAR(15);
BEGIN
    SELECT s.durum INTO v_durum
      FROM siparis s
     WHERE s.siparis_id = p_siparis_id AND s.kurye_id = p_kurye_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SIPARIS_BULUNAMADI';
    END IF;

    PERFORM 1 FROM kurye WHERE kullanici_id = p_kurye_id FOR UPDATE;
    IF NOT FOUND OR NOT EXISTS (
        SELECT 1 FROM kullanici
         WHERE kullanici_id = p_kurye_id AND rol = 'KURYE' AND aktif_mi
    ) THEN
        RAISE EXCEPTION 'KURYE_HESAP_GECERSIZ';
    END IF;

    IF v_durum IN ('YOLDA', 'TESLIM_EDILDI') THEN
        RETURN v_durum;
    END IF;
    IF v_durum <> 'HAZIR' THEN
        RAISE EXCEPTION 'KURYE_DURUM_GECERSIZ'
            USING DETAIL = json_build_object('durum', v_durum)::text;
    END IF;

    CALL siparis_durum_guncelle(p_siparis_id, 'YOLDA');
    RETURN 'YOLDA';
END;
$$;

CREATE OR REPLACE FUNCTION kurye_siparis_teslim_et(p_siparis_id INT, p_kurye_id INT)
RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
    v_siparis siparis%ROWTYPE;
    v_odeme odeme%ROWTYPE;
    v_puan INT;
    v_kazanilan INT;
BEGIN
    SELECT s.* INTO v_siparis
      FROM siparis s
     WHERE s.siparis_id = p_siparis_id AND s.kurye_id = p_kurye_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'SIPARIS_BULUNAMADI';
    END IF;

    PERFORM 1 FROM kurye WHERE kullanici_id = p_kurye_id FOR UPDATE;
    IF NOT FOUND OR NOT EXISTS (
        SELECT 1 FROM kullanici
         WHERE kullanici_id = p_kurye_id AND rol = 'KURYE' AND aktif_mi
    ) THEN
        RAISE EXCEPTION 'KURYE_HESAP_GECERSIZ';
    END IF;

    IF v_siparis.durum = 'TESLIM_EDILDI' THEN
        RETURN v_siparis.durum;
    END IF;
    IF v_siparis.durum <> 'YOLDA' THEN
        RAISE EXCEPTION 'KURYE_DURUM_GECERSIZ'
            USING DETAIL = json_build_object('durum', v_siparis.durum)::text;
    END IF;

    SELECT o.* INTO v_odeme
      FROM odeme o
     WHERE o.siparis_id = p_siparis_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'KURYE_TESLIMAT_VERI_EKSIK'
            USING DETAIL = json_build_object('kayit', 'odeme')::text;
    END IF;
    -- Kart ödemesi sipariş oluşturulurken simüle edilir; burada yalnız doğrulanır.
    IF v_odeme.durum <> 'BASARILI' AND NOT (v_odeme.yontem = 'NAKIT' AND v_odeme.durum = 'BEKLIYOR') THEN
        RAISE EXCEPTION 'KURYE_ODEME_GECERSIZ'
            USING DETAIL = json_build_object('odeme_durum', v_odeme.durum, 'yontem', v_odeme.yontem)::text;
    END IF;

    SELECT m.sadakat_puani INTO v_puan
      FROM musteri m
     WHERE m.kullanici_id = v_siparis.musteri_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'KURYE_TESLIMAT_VERI_EKSIK'
            USING DETAIL = json_build_object('kayit', 'musteri')::text;
    END IF;
    v_kazanilan := floor(v_siparis.toplam_tutar / 20)::int;
    IF v_puan::bigint + v_kazanilan > 2147483647 THEN
        RAISE EXCEPTION 'KURYE_SADAKAT_PUANI_ASIMI';
    END IF;

    IF v_odeme.durum = 'BEKLIYOR' THEN
        UPDATE odeme SET durum = 'BASARILI', odeme_zamani = now()
         WHERE odeme_id = v_odeme.odeme_id;
    END IF;
    CALL siparis_durum_guncelle(p_siparis_id, 'TESLIM_EDILDI');
    IF v_kazanilan > 0 THEN
        UPDATE musteri SET sadakat_puani = sadakat_puani + v_kazanilan
         WHERE kullanici_id = v_siparis.musteri_id;
    END IF;

    UPDATE kurye kr
       SET calisma_durumu = 'MUSAIT'
     WHERE kr.kullanici_id = p_kurye_id AND kr.calisma_durumu = 'MESGUL'
       AND EXISTS (
           SELECT 1 FROM kullanici ku
            WHERE ku.kullanici_id = kr.kullanici_id AND ku.rol = 'KURYE' AND ku.aktif_mi
       )
       AND NOT EXISTS (
           SELECT 1 FROM siparis s
            WHERE s.kurye_id = kr.kullanici_id AND s.durum IN ('HAZIR', 'YOLDA')
       );
    RETURN 'TESLIM_EDILDI';
END;
$$;

REVOKE ALL ON FUNCTION kurye_siparis_ustlen(INT, INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION kurye_teslimata_basla(INT, INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION kurye_siparis_teslim_et(INT, INT) FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON FUNCTION kurye_siparis_ustlen(INT, INT) FROM anon;
        REVOKE ALL ON FUNCTION kurye_teslimata_basla(INT, INT) FROM anon;
        REVOKE ALL ON FUNCTION kurye_siparis_teslim_et(INT, INT) FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON FUNCTION kurye_siparis_ustlen(INT, INT) FROM authenticated;
        REVOKE ALL ON FUNCTION kurye_teslimata_basla(INT, INT) FROM authenticated;
        REVOKE ALL ON FUNCTION kurye_siparis_teslim_et(INT, INT) FROM authenticated;
    END IF;
    -- SECURITY INVOKER aynen korunur; tablo izinleri genişletilmez.
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hs_kurye') THEN
        GRANT EXECUTE ON FUNCTION kurye_siparis_ustlen(INT, INT) TO hs_kurye;
        GRANT EXECUTE ON FUNCTION kurye_teslimata_basla(INT, INT) TO hs_kurye;
        GRANT EXECUTE ON FUNCTION kurye_siparis_teslim_et(INT, INT) TO hs_kurye;
    END IF;
END;
$$;

COMMIT;
