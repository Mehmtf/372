-- 003: Sipariş oluşturma (rapor 6.1) ve kupon doğrulama fonksiyonları.
-- Kurulu veritabanına (Supabase SQL Editor) bir kez çalıştırılır; tekrar çalıştırmak zararsızdır.
-- Aynı tanımlar database/schema.sql bölüm 4.2-4.3 ve 6'da da vardır (sıfırdan kurulum için).

BEGIN;

-- ---------------------------------------------------------------------
-- kupon_dogrula: kupon kurallarının tek kaynağı (rapor 3.6, 6.1 adım 2).
-- Sepet ekranındaki önizleme de, siparis_olustur da bunu çağırır. Kilit KOYMAZ; sipariş
-- sırasında satırı çağıran kilitler (siparis_olustur, FOR UPDATE).
-- Kupon kodu harf duyarsız aranır ("indirim10" = "INDIRIM10").
-- Tarih Türkiye saatine göre: Supabase oturumu UTC'dir; 31 Aralık'ta biten kupon
-- Türkiye'de 1 Ocak 00:00'a kadar geçerli olmalı, 03:00'e kadar değil.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION kupon_dogrula(p_kod VARCHAR, p_ara_toplam NUMERIC)
RETURNS TABLE (kupon_id INT, kod VARCHAR, indirim_orani NUMERIC, indirim_tutari NUMERIC)
LANGUAGE plpgsql
AS $$
DECLARE
    v kupon%ROWTYPE;
BEGIN
    SELECT * INTO v FROM kupon k WHERE upper(k.kod) = upper(trim(p_kod));
    IF NOT FOUND OR NOT v.aktif_mi THEN
        RAISE EXCEPTION 'KUPON_GECERSIZ';
    END IF;
    IF v.son_kullanma_tarihi < (now() AT TIME ZONE 'Europe/Istanbul')::date THEN
        RAISE EXCEPTION 'KUPON_SURESI_DOLMUS';
    END IF;
    IF v.kullanim_limiti <= 0 THEN
        RAISE EXCEPTION 'KUPON_TUKENDI';
    END IF;
    -- Minimum tutar indirim ÖNCESİ ara toplama uygulanır (rapor 3.7)
    IF p_ara_toplam < v.min_tutar THEN
        RAISE EXCEPTION 'KUPON_MIN_TUTAR'
            USING DETAIL = json_build_object('min_tutar', v.min_tutar)::text;
    END IF;
    RETURN QUERY SELECT v.kupon_id, v.kod, v.indirim_orani,
                        ROUND(p_ara_toplam * v.indirim_orani / 100, 2);
END;
$$;

-- ---------------------------------------------------------------------
-- siparis_olustur: rapor 6.1 sipariş transaction'ı. Yeni siparis_id döner.
--
-- Fonksiyon COMMIT yapmaz; çağıranın transaction'ında çalışır. Herhangi bir RAISE bütün
-- değişiklikleri geri alır. Ertelenmiş chk_siparis tetikleyicisi (kalem, ödeme, log, tutar,
-- tek işletme) çağıranın COMMIT'inde ikinci bir güvence olarak çalışır.
--
-- p_kalemler: [{"urun_id": 3, "adet": 2, "birim_fiyat": "135.50"}, ...]
--   birim_fiyat müşterinin sepette GÖRDÜĞÜ fiyattır; güncel fiyattan farklıysa sipariş
--   oluşmaz (FIYAT_DEGISTI). Kaydedilen fiyat her zaman veritabanındaki güncel fiyattır.
--   birim_fiyat verilmezse (ör. SQL Editor'da demo) fiyat kontrolü yapılmaz.
--
-- Kilit sırası her siparişte aynıdır: adres -> işletme -> ürünler (urun_id artan) -> kupon.
-- İki sipariş aynı ürünleri farklı sırayla kilitleseydi birbirini sonsuza dek bekleyebilirdi
-- (deadlock); sabit sıra bunu önler.
--
-- Hatalar sabit anahtarla fırlatılır (SQLSTATE P0001, mesaj = anahtar, ayrıntı DETAIL'de JSON):
--   ODEME_YONTEMI_GECERSIZ, SEPET_BOS, KALEM_GECERSIZ, MUSTERI_GECERSIZ, ADRES_GECERSIZ,
--   ISLETME_GECERSIZ, URUN_GECERSIZ, STOK_YETERSIZ, FIYAT_DEGISTI, TUTAR_ASIMI, MIN_SEPET,
--   KUPON_GECERSIZ, KUPON_SURESI_DOLMUS, KUPON_TUKENDI, KUPON_MIN_TUTAR
-- Örnek: SELECT siparis_olustur(1, 1, 2, '[{"urun_id": 5, "adet": 2}]', 'NAKIT');
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION siparis_olustur(
    p_musteri_id   INT,
    p_adres_id     INT,
    p_isletme_id   INT,
    p_kalemler     JSONB,
    p_odeme_yontem VARCHAR,
    p_kupon_kod    VARCHAR DEFAULT NULL
) RETURNS INT
LANGUAGE plpgsql
AS $$
DECLARE
    v_isletme     isletme%ROWTYPE;
    v_urun        urun%ROWTYPE;
    k             RECORD;
    v_kupon_id    INT;
    v_ara_toplam  NUMERIC := 0;
    v_indirim     NUMERIC := 0;
    v_toplam      NUMERIC;
    v_siparis_id  INT;
BEGIN
    -- 0) Girdi biçimi
    IF p_odeme_yontem IS NULL OR p_odeme_yontem NOT IN ('KREDI_KARTI', 'NAKIT') THEN
        RAISE EXCEPTION 'ODEME_YONTEMI_GECERSIZ';
    END IF;
    IF p_kalemler IS NULL OR jsonb_typeof(p_kalemler) <> 'array' OR jsonb_array_length(p_kalemler) = 0 THEN
        RAISE EXCEPTION 'SEPET_BOS';
    END IF;
    -- Her kalemde urun_id ve pozitif adet olmalı; aynı ürün tek kalemdir (rapor 2.3)
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_kalemler) e
               WHERE e->>'urun_id' IS NULL OR e->>'adet' IS NULL OR (e->>'adet')::int <= 0)
       OR (SELECT COUNT(*) <> COUNT(DISTINCT (e->>'urun_id')::int)
           FROM jsonb_array_elements(p_kalemler) e) THEN
        RAISE EXCEPTION 'KALEM_GECERSIZ';
    END IF;

    -- 1) Aktif müşteri ve kendi aktif adresi. Adres FOR SHARE: sipariş bitene kadar adres
    --    değiştirilemez veya pasife alınamaz (o işlemler bu siparişin COMMIT'ini bekler).
    PERFORM 1 FROM kullanici WHERE kullanici_id = p_musteri_id AND rol = 'MUSTERI' AND aktif_mi;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'MUSTERI_GECERSIZ';
    END IF;
    PERFORM 1 FROM adres
     WHERE adres_id = p_adres_id AND musteri_id = p_musteri_id AND aktif_mi
       FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ADRES_GECERSIZ';
    END IF;

    -- 2) İşletme aktif olmalı. FOR SHARE: admin aynı anda pasife alıyorsa onun bitmesi
    --    beklenir ve satır yeniden okunur (pasif olduysa sipariş reddedilir).
    SELECT * INTO v_isletme FROM isletme
     WHERE isletme_id = p_isletme_id AND aktif_mi
       FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ISLETME_GECERSIZ';
    END IF;

    -- 3) Ürünler urun_id sırasıyla tek tek kilitlenir (FOR UPDATE) ve denetlenir. Kilit
    --    alındıktan sonra okunan stok günceldir: aynı ürünü alan başka sipariş önce
    --    bitirdiyse onun düşürdüğü stok görülür.
    FOR k IN
        SELECT (e->>'urun_id')::int       AS urun_id,
               (e->>'adet')::int          AS adet,
               (e->>'birim_fiyat')::numeric AS gorulen_fiyat
          FROM jsonb_array_elements(p_kalemler) e
         ORDER BY 1
    LOOP
        SELECT * INTO v_urun FROM urun WHERE urun_id = k.urun_id FOR UPDATE;
        IF NOT FOUND OR v_urun.isletme_id <> p_isletme_id OR NOT v_urun.aktif_mi THEN
            RAISE EXCEPTION 'URUN_GECERSIZ'
                USING DETAIL = json_build_object('urun_id', k.urun_id)::text;
        END IF;
        IF v_urun.stok < k.adet THEN
            RAISE EXCEPTION 'STOK_YETERSIZ'
                USING DETAIL = json_build_object('urun_id', k.urun_id, 'stok', v_urun.stok)::text;
        END IF;
        IF k.gorulen_fiyat IS NOT NULL AND k.gorulen_fiyat <> v_urun.fiyat THEN
            RAISE EXCEPTION 'FIYAT_DEGISTI'
                USING DETAIL = json_build_object('urun_id', k.urun_id, 'fiyat', v_urun.fiyat)::text;
        END IF;
        v_ara_toplam := v_ara_toplam + v_urun.fiyat * k.adet;
    END LOOP;

    -- siparis.ara_toplam NUMERIC(10,2): en fazla 99.999.999,99
    IF v_ara_toplam > 99999999.99 THEN
        RAISE EXCEPTION 'TUTAR_ASIMI';
    END IF;

    -- 4) İşletmenin minimum sepet tutarı, indirim ÖNCESİ ara toplama uygulanır (rapor 3.5)
    IF v_ara_toplam < v_isletme.min_sepet_tutari THEN
        RAISE EXCEPTION 'MIN_SEPET'
            USING DETAIL = json_build_object('min_sepet_tutari', v_isletme.min_sepet_tutari)::text;
    END IF;

    -- 5) Kupon: önce satır kilitlenir (aynı kuponun son hakkını iki sipariş birden
    --    kullanamasın), sonra kurallar kupon_dogrula ile denetlenir. Kilitten sonra
    --    okunduğu için kalan hak günceldir.
    IF NULLIF(trim(p_kupon_kod), '') IS NOT NULL THEN
        PERFORM 1 FROM kupon WHERE upper(kod) = upper(trim(p_kupon_kod)) FOR UPDATE;
        SELECT d.kupon_id, d.indirim_tutari INTO v_kupon_id, v_indirim
          FROM kupon_dogrula(p_kupon_kod, v_ara_toplam) d;
    END IF;
    v_toplam := v_ara_toplam - v_indirim;

    -- 6) Kayıtlar. Tarihsel birim fiyat = sipariş anındaki güncel katalog fiyatı (rapor 3.8)
    INSERT INTO siparis (musteri_id, adres_id, isletme_id, kupon_id, ara_toplam, indirim_tutari, toplam_tutar)
    VALUES (p_musteri_id, p_adres_id, p_isletme_id, v_kupon_id, v_ara_toplam, v_indirim, v_toplam)
    RETURNING siparis_id INTO v_siparis_id;

    INSERT INTO siparis_kalemi (siparis_id, urun_id, adet, birim_fiyat)
    SELECT v_siparis_id, u.urun_id, (e->>'adet')::int, u.fiyat
      FROM jsonb_array_elements(p_kalemler) e
      JOIN urun u ON u.urun_id = (e->>'urun_id')::int;

    UPDATE urun u
       SET stok = u.stok - (e->>'adet')::int
      FROM jsonb_array_elements(p_kalemler) e
     WHERE u.urun_id = (e->>'urun_id')::int;

    -- Tek ödeme kaydı BEKLIYOR açılır (rapor 3.8). Kart ödemesi ders demosunda simüle edilir:
    -- aynı transaction'da onaylanmış sayılır. Nakit teslimatta BASARILI olur (rapor 6.2).
    INSERT INTO odeme (siparis_id, yontem, tutar) VALUES (v_siparis_id, p_odeme_yontem, v_toplam);
    IF p_odeme_yontem = 'KREDI_KARTI' THEN
        UPDATE odeme SET durum = 'BASARILI', odeme_zamani = now() WHERE siparis_id = v_siparis_id;
    END IF;

    INSERT INTO siparis_durum_log (siparis_id, eski_durum, yeni_durum)
    VALUES (v_siparis_id, NULL, 'HAZIRLANIYOR');

    IF v_kupon_id IS NOT NULL THEN
        UPDATE kupon SET kullanim_limiti = kullanim_limiti - 1 WHERE kupon_id = v_kupon_id;
    END IF;

    RETURN v_siparis_id;
END;
$$;

-- Yetkiler: fonksiyonlar varsayılan olarak herkese (PUBLIC) açıktır; kapatılır.
-- Supabase ayrıca anon/authenticated rollerine kendi REST API'si üzerinden açabilir;
-- o roller varsa onlardan da geri alınır (yerel PostgreSQL'de bu roller yoktur).
REVOKE ALL ON FUNCTION siparis_olustur(INT, INT, INT, JSONB, VARCHAR, VARCHAR) FROM PUBLIC;
REVOKE ALL ON FUNCTION kupon_dogrula(VARCHAR, NUMERIC) FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON FUNCTION siparis_olustur(INT, INT, INT, JSONB, VARCHAR, VARCHAR) FROM anon;
        REVOKE ALL ON FUNCTION kupon_dogrula(VARCHAR, NUMERIC) FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON FUNCTION siparis_olustur(INT, INT, INT, JSONB, VARCHAR, VARCHAR) FROM authenticated;
        REVOKE ALL ON FUNCTION kupon_dogrula(VARCHAR, NUMERIC) FROM authenticated;
    END IF;
END
$$;
GRANT EXECUTE ON FUNCTION siparis_olustur(INT, INT, INT, JSONB, VARCHAR, VARCHAR) TO hs_musteri;
GRANT EXECUTE ON FUNCTION kupon_dogrula(VARCHAR, NUMERIC) TO hs_musteri;

COMMIT;
