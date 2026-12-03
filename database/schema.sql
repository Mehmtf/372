-- =====================================================================
-- HızlıSepet - Yemek / Market Siparişi Veritabanı  (Ara Rapor sürümü)
-- BIL372 Veritabanı Sistemleri Projesi
-- VTYS: PostgreSQL 15+ (security_invoker görünümleri; PostgreSQL 16 ve 18'de test edildi)
-- Çalıştırma: psql -U postgres -d hizlisepet -f schema.sql
--
-- Not 1: Bütün yabancı anahtarlarda ON DELETE RESTRICT, ON UPDATE NO ACTION
--        kullanılır. Kayıtlar fiziksel silinmez, aktif_mi ile pasife alınır.
-- Not 2: Bölüm 5'teki ertelenmiş kısıt tetikleyicileri (ISA ve sipariş
--        bütünlüğü) COMMIT anında çalışır. Toplu veri yüklemesinde (COPY)
--        yükleme süresince şu komutla devre dışı bırakılmalıdır:
--          ALTER TABLE siparis DISABLE TRIGGER USER;  (ve ilgili tablolar)
--        Yükleme sonrası ENABLE TRIGGER USER ile açılır.
-- Not 3: Sipariş oluşturma, iptal, kurye ve admin işlevleri bölüm 4.3-4.7'de, rol yetkileri
--        bölüm 6'da, satır düzeyi güvenlik (RLS) ve kullanıcı bağlamı bölüm 7'dedir.
-- =====================================================================

DROP VIEW  IF EXISTS v_siparis_ozet, v_isletme_ciro, v_isletme_puan, v_kurye_hazir_siparis CASCADE;
DROP TABLE IF EXISTS siparis_durum_log, yorum, odeme, siparis_kalemi, siparis,
                     kupon, urun, kategori, isletme, adres,
                     admin, kurye, musteri, kullanici CASCADE;
DROP FUNCTION IF EXISTS trg_isa_kontrol(), trg_siparis_butunluk(), chk_isa(INT), chk_siparis(INT),
                        trg_adres_koru(), trg_urun_koru(), trg_yorum_koru(),
                        siparis_olustur(INT, INT, INT, JSONB, VARCHAR, VARCHAR),
                        siparis_iptal(INT, INT),
                        kurye_siparis_ustlen(INT, INT), kurye_teslimata_basla(INT, INT),
                        kurye_siparis_teslim_et(INT, INT),
                        admin_siparis_hazirla(INT), admin_kurye_ata(INT, INT), admin_siparis_iptal(INT),
                        admin_hesap_aktiflik(INT, INT, BOOLEAN),
                        kupon_dogrula(VARCHAR, NUMERIC),
                        hs_kullanici_id(), hs_siparis_olustur(INT, INT, JSONB, VARCHAR, VARCHAR),
                        hs_siparis_iptal(INT), hs_kurye_siparis_ustlen(INT),
                        hs_kurye_teslimata_basla(INT), hs_kurye_siparis_teslim_et(INT) CASCADE;
DROP PROCEDURE IF EXISTS siparis_durum_guncelle(INT, VARCHAR);

-- =====================================================================
-- 1. TABLOLAR
-- =====================================================================

CREATE TABLE kullanici (
    kullanici_id  SERIAL       PRIMARY KEY,
    ad            VARCHAR(50)  NOT NULL,
    soyad         VARCHAR(50)  NOT NULL,
    email         VARCHAR(100) NOT NULL UNIQUE,
    telefon       VARCHAR(20),
    sifre_hash    VARCHAR(255) NOT NULL,
    rol           VARCHAR(10)  NOT NULL,
    kayit_tarihi  TIMESTAMP    NOT NULL DEFAULT now(),
    aktif_mi      BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT ck_kullanici_rol CHECK (rol IN ('MUSTERI','KURYE','ADMIN'))
);

CREATE TABLE musteri (
    kullanici_id   INT PRIMARY KEY,
    sadakat_puani  INT NOT NULL DEFAULT 0,
    CONSTRAINT fk_musteri_kullanici FOREIGN KEY (kullanici_id)
        REFERENCES kullanici(kullanici_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT ck_musteri_puan CHECK (sadakat_puani >= 0)
);

CREATE TABLE kurye (
    kullanici_id    INT PRIMARY KEY,
    arac_tipi       VARCHAR(20) NOT NULL,
    plaka           VARCHAR(15) UNIQUE,
    calisma_durumu  VARCHAR(10) NOT NULL DEFAULT 'PASIF',
    CONSTRAINT fk_kurye_kullanici FOREIGN KEY (kullanici_id)
        REFERENCES kullanici(kullanici_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT ck_kurye_arac  CHECK (arac_tipi IN ('MOTOSIKLET','ARABA','BISIKLET','SCOOTER')),
    CONSTRAINT ck_kurye_durum CHECK (calisma_durumu IN ('MUSAIT','MESGUL','PASIF'))
);

CREATE TABLE admin (
    kullanici_id    INT PRIMARY KEY,
    yetki_seviyesi  INT NOT NULL DEFAULT 1,
    CONSTRAINT fk_admin_kullanici FOREIGN KEY (kullanici_id)
        REFERENCES kullanici(kullanici_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT ck_admin_yetki CHECK (yetki_seviyesi BETWEEN 1 AND 5)
);

CREATE TABLE adres (
    adres_id    SERIAL       PRIMARY KEY,
    musteri_id  INT          NOT NULL,
    baslik      VARCHAR(30),
    il          VARCHAR(40)  NOT NULL,
    ilce        VARCHAR(40)  NOT NULL,
    mahalle     VARCHAR(60),
    acik_adres  VARCHAR(255) NOT NULL,
    aktif_mi    BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT fk_adres_musteri FOREIGN KEY (musteri_id)
        REFERENCES musteri(kullanici_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    -- siparis tablosundaki bileşik FK için gerekli (adres sahibini doğrular)
    CONSTRAINT uq_adres_sahip UNIQUE (adres_id, musteri_id)
);

CREATE TABLE isletme (
    isletme_id        SERIAL       PRIMARY KEY,
    ad                VARCHAR(100) NOT NULL,
    tur               VARCHAR(10)  NOT NULL,
    telefon           VARCHAR(20),
    il                VARCHAR(40)  NOT NULL,
    ilce              VARCHAR(40)  NOT NULL,
    min_sepet_tutari  NUMERIC(8,2) NOT NULL DEFAULT 0,
    aktif_mi          BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT ck_isletme_tur CHECK (tur IN ('RESTORAN','MARKET')),
    CONSTRAINT ck_isletme_min CHECK (min_sepet_tutari >= 0)
);

CREATE TABLE kategori (
    kategori_id  SERIAL      PRIMARY KEY,
    ad           VARCHAR(50) NOT NULL UNIQUE
);

CREATE TABLE urun (
    urun_id      SERIAL       PRIMARY KEY,
    isletme_id   INT          NOT NULL,
    kategori_id  INT          NOT NULL,
    ad           VARCHAR(100) NOT NULL,
    fiyat        NUMERIC(8,2) NOT NULL,
    stok         INT          NOT NULL DEFAULT 0,
    aktif_mi     BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT fk_urun_isletme FOREIGN KEY (isletme_id)
        REFERENCES isletme(isletme_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT fk_urun_kategori FOREIGN KEY (kategori_id)
        REFERENCES kategori(kategori_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT ck_urun_fiyat CHECK (fiyat > 0),
    CONSTRAINT ck_urun_stok  CHECK (stok >= 0)
);

CREATE TABLE kupon (
    kupon_id             SERIAL       PRIMARY KEY,
    kod                  VARCHAR(20)  NOT NULL UNIQUE,
    indirim_orani        NUMERIC(5,2) NOT NULL,      -- yüzde; 100.00 desteklenir
    min_tutar            NUMERIC(8,2) NOT NULL DEFAULT 0,
    son_kullanma_tarihi  DATE         NOT NULL,
    kullanim_limiti      INT          NOT NULL DEFAULT 1,   -- kalan kullanım hakkı
    aktif_mi             BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT ck_kupon_oran  CHECK (indirim_orani > 0 AND indirim_orani <= 100),
    CONSTRAINT ck_kupon_min   CHECK (min_tutar >= 0),
    CONSTRAINT ck_kupon_limit CHECK (kullanim_limiti >= 0),
    -- Büyük harf, rakam, _ ve -; Türkçe harf yok (upper('i') ortama göre değişir)
    CONSTRAINT ck_kupon_kod   CHECK (kod ~ '^[A-Z0-9_-]{3,20}$')
);

CREATE TABLE siparis (
    siparis_id        SERIAL        PRIMARY KEY,
    musteri_id        INT           NOT NULL,
    adres_id          INT           NOT NULL,
    isletme_id        INT           NOT NULL,
    kurye_id          INT,
    kupon_id          INT,
    durum             VARCHAR(15)   NOT NULL DEFAULT 'HAZIRLANIYOR',
    ara_toplam        NUMERIC(10,2) NOT NULL,
    indirim_tutari    NUMERIC(10,2) NOT NULL DEFAULT 0,
    toplam_tutar      NUMERIC(10,2) NOT NULL,
    olusturma_zamani  TIMESTAMP     NOT NULL DEFAULT now(),
    teslim_zamani     TIMESTAMP,
    CONSTRAINT fk_siparis_musteri FOREIGN KEY (musteri_id)
        REFERENCES musteri(kullanici_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    -- adres, siparişi veren müşteriye ait olmak zorunda
    CONSTRAINT fk_siparis_adres FOREIGN KEY (adres_id, musteri_id)
        REFERENCES adres(adres_id, musteri_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT fk_siparis_isletme FOREIGN KEY (isletme_id)
        REFERENCES isletme(isletme_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT fk_siparis_kurye FOREIGN KEY (kurye_id)
        REFERENCES kurye(kullanici_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT fk_siparis_kupon FOREIGN KEY (kupon_id)
        REFERENCES kupon(kupon_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT ck_siparis_durum CHECK (durum IN ('HAZIRLANIYOR','HAZIR','YOLDA','TESLIM_EDILDI','IPTAL')),
    CONSTRAINT ck_siparis_tutar CHECK (ara_toplam >= 0
                                       AND indirim_tutari >= 0 AND indirim_tutari <= ara_toplam
                                       AND toplam_tutar = ara_toplam - indirim_tutari),
    CONSTRAINT ck_siparis_kurye CHECK (durum NOT IN ('YOLDA','TESLIM_EDILDI') OR kurye_id IS NOT NULL),
    -- teslim_zamani yalnız TESLIM_EDILDI durumunda dolu, oluşturma anından önce olamaz
    CONSTRAINT ck_siparis_teslim CHECK ((durum = 'TESLIM_EDILDI') = (teslim_zamani IS NOT NULL)
                                        AND (teslim_zamani IS NULL OR teslim_zamani >= olusturma_zamani))
);

CREATE TABLE siparis_kalemi (
    siparis_id   INT           NOT NULL,
    urun_id      INT           NOT NULL,
    adet         INT           NOT NULL,
    birim_fiyat  NUMERIC(8,2)  NOT NULL,           -- sipariş anındaki satış fiyatı
    PRIMARY KEY (siparis_id, urun_id),
    CONSTRAINT fk_kalem_siparis FOREIGN KEY (siparis_id)
        REFERENCES siparis(siparis_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT fk_kalem_urun FOREIGN KEY (urun_id)
        REFERENCES urun(urun_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT ck_kalem_adet  CHECK (adet > 0),
    CONSTRAINT ck_kalem_fiyat CHECK (birim_fiyat > 0)
);

CREATE TABLE odeme (
    odeme_id      SERIAL        PRIMARY KEY,
    siparis_id    INT           NOT NULL UNIQUE,
    yontem        VARCHAR(15)   NOT NULL,
    tutar         NUMERIC(10,2) NOT NULL,
    durum         VARCHAR(10)   NOT NULL DEFAULT 'BEKLIYOR',
    odeme_zamani  TIMESTAMP,
    CONSTRAINT fk_odeme_siparis FOREIGN KEY (siparis_id)
        REFERENCES siparis(siparis_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT ck_odeme_yontem CHECK (yontem IN ('KREDI_KARTI','NAKIT')),
    CONSTRAINT ck_odeme_durum  CHECK (durum IN ('BEKLIYOR','BASARILI','BASARISIZ','IADE')),
    CONSTRAINT ck_odeme_tutar  CHECK (tutar >= 0),
    -- BASARILI/IADE için dolu; BEKLIYOR/BASARISIZ için NULL
    CONSTRAINT ck_odeme_zaman  CHECK ((durum IN ('BASARILI','IADE')) = (odeme_zamani IS NOT NULL))
);

CREATE TABLE yorum (
    yorum_id    SERIAL    PRIMARY KEY,
    siparis_id  INT       NOT NULL UNIQUE,
    puan        INT       NOT NULL,
    metin       TEXT,
    tarih       TIMESTAMP NOT NULL DEFAULT now(),
    CONSTRAINT fk_yorum_siparis FOREIGN KEY (siparis_id)
        REFERENCES siparis(siparis_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT ck_yorum_puan CHECK (puan BETWEEN 1 AND 5)
);

CREATE TABLE siparis_durum_log (
    log_id          BIGSERIAL   PRIMARY KEY,
    siparis_id      INT         NOT NULL,
    eski_durum      VARCHAR(15),                   -- yalnız ilk kayıtta NULL
    yeni_durum      VARCHAR(15) NOT NULL,
    degisim_zamani  TIMESTAMP   NOT NULL DEFAULT now(),
    CONSTRAINT fk_log_siparis FOREIGN KEY (siparis_id)
        REFERENCES siparis(siparis_id) ON DELETE RESTRICT ON UPDATE NO ACTION,
    CONSTRAINT ck_log_eski CHECK (eski_durum IS NULL OR eski_durum IN ('HAZIRLANIYOR','HAZIR','YOLDA','TESLIM_EDILDI','IPTAL')),
    CONSTRAINT ck_log_yeni CHECK (yeni_durum IN ('HAZIRLANIYOR','HAZIR','YOLDA','TESLIM_EDILDI','IPTAL')),
    CONSTRAINT ck_log_gecis CHECK (eski_durum IS NULL OR eski_durum <> yeni_durum)
);

-- =====================================================================
-- 2. İNDEKSLER (başlangıç adayları; kesin liste yürütme planlarına göre seçilecek)
-- Final raporunda EXPLAIN (ANALYZE, BUFFERS) karşılaştırması için veri
-- yüklendikten sonra bu bölüm DROP INDEX ile kaldırılıp tekrar eklenebilir.
-- (PK ve UNIQUE sütunlar için PostgreSQL indeksi otomatik oluşturur.)
-- =====================================================================

CREATE INDEX idx_siparis_musteri_zaman  ON siparis (musteri_id, olusturma_zamani);
CREATE INDEX idx_siparis_isletme_zaman  ON siparis (isletme_id, olusturma_zamani);
CREATE INDEX idx_siparis_kurye_durum    ON siparis (kurye_id, durum);
CREATE INDEX idx_siparis_durum          ON siparis (durum);
CREATE INDEX idx_kalem_urun             ON siparis_kalemi (urun_id);
CREATE INDEX idx_log_siparis_zaman      ON siparis_durum_log (siparis_id, degisim_zamani);
CREATE INDEX idx_urun_isletme_aktif     ON urun (isletme_id, aktif_mi);
CREATE INDEX idx_adres_musteri          ON adres (musteri_id);
CREATE INDEX idx_isletme_il_ilce_tur    ON isletme (il, ilce, tur);

-- Kural indeksi (performans adayı değil): kategori adı harf büyüklüğünden bağımsız tekil.
-- UNIQUE (ad) yalnız birebir aynı yazımı engeller; bu ifade indeksi "Pizza"/"pizza" çiftini de.
CREATE UNIQUE INDEX uq_kategori_ad_kucuk ON kategori (lower(ad));
-- Kupon kodu harf duyarsız tekil; kupon_dogrula'nın upper(kod) araması da bu indeksi kullanır
CREATE UNIQUE INDEX uq_kupon_kod_buyuk ON kupon (upper(kod));

-- =====================================================================
-- 3. GÖRÜNÜMLER (VIEW)
-- =====================================================================

-- security_invoker: görünüm sorgulayanın haklarıyla çalışır, RLS politikaları burada da geçerlidir
-- (müşteri bu görünümde de yalnız kendi siparişlerini görür; bölüm 7).
CREATE VIEW v_siparis_ozet WITH (security_invoker = true) AS
SELECT s.siparis_id,
       s.olusturma_zamani,
       s.durum,
       s.toplam_tutar,
       k.ad || ' ' || k.soyad AS musteri_adi,
       i.ad                   AS isletme_adi,
       o.yontem               AS odeme_yontemi,
       o.durum                AS odeme_durumu
FROM siparis s
JOIN kullanici k ON k.kullanici_id = s.musteri_id
JOIN isletme   i ON i.isletme_id   = s.isletme_id
LEFT JOIN odeme o ON o.siparis_id  = s.siparis_id;

-- İşletme cirosu: yalnız teslim edilmiş ve ödemesi başarılı siparişler
CREATE VIEW v_isletme_ciro WITH (security_invoker = true) AS
SELECT i.isletme_id,
       i.ad,
       COUNT(s.siparis_id)              AS siparis_sayisi,
       COALESCE(SUM(s.toplam_tutar), 0) AS toplam_ciro
FROM isletme i
LEFT JOIN (siparis s JOIN odeme o ON o.siparis_id = s.siparis_id
                                 AND o.durum = 'BASARILI'
                                 AND s.durum = 'TESLIM_EDILDI')
       ON s.isletme_id = i.isletme_id
GROUP BY i.isletme_id, i.ad;

-- İşletme puanı saklanmaz, yorumlardan hesaplanır (yorumu yoksa NULL).
-- Bilinçli olarak sahibinin haklarıyla çalışır: müşteri başkalarının yorumlarını göremez ama
-- işletmenin ortalama puanını (toplu bilgi, rapor 5.2) görebilmelidir.
CREATE VIEW v_isletme_puan AS
SELECT i.isletme_id,
       i.ad,
       ROUND(AVG(y.puan), 2) AS ortalama_puan,
       COUNT(y.yorum_id)     AS yorum_sayisi
FROM isletme i
LEFT JOIN siparis s ON s.isletme_id = i.isletme_id AND s.durum = 'TESLIM_EDILDI'
LEFT JOIN yorum   y ON y.siparis_id = s.siparis_id
GROUP BY i.isletme_id, i.ad;

-- =====================================================================
-- 4. SİPARİŞ DURUM GEÇİŞİ (saklı prosedür)
-- İzin verilen geçişler: HAZIRLANIYOR→HAZIR, HAZIR→YOLDA, YOLDA→TESLIM_EDILDI,
-- HAZIRLANIYOR/HAZIR→IPTAL. TESLIM_EDILDI ve IPTAL son durumlardır.
-- İptalde stok/kupon iadesi ve ödeme durumunu siparis_iptal yönetir. Teslimatta
-- ödeme ve sadakat puanı işlemlerini kurye_siparis_teslim_et yönetir.
-- Çağrı: CALL siparis_durum_guncelle(1, 'HAZIR');
-- =====================================================================

CREATE OR REPLACE PROCEDURE siparis_durum_guncelle(p_siparis_id INT, p_yeni_durum VARCHAR)
LANGUAGE plpgsql
AS $$
DECLARE
    v_eski VARCHAR(15);
BEGIN
    SELECT durum INTO v_eski FROM siparis WHERE siparis_id = p_siparis_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Siparis bulunamadi: %', p_siparis_id;
    END IF;

    IF NOT (   (v_eski = 'HAZIRLANIYOR' AND p_yeni_durum IN ('HAZIR','IPTAL'))
            OR (v_eski = 'HAZIR'        AND p_yeni_durum IN ('YOLDA','IPTAL'))
            OR (v_eski = 'YOLDA'        AND p_yeni_durum = 'TESLIM_EDILDI')) THEN
        RAISE EXCEPTION 'Gecersiz durum gecisi: % -> %', v_eski, p_yeni_durum;
    END IF;

    UPDATE siparis
       SET durum = p_yeni_durum,
           teslim_zamani = CASE WHEN p_yeni_durum = 'TESLIM_EDILDI' THEN now() ELSE teslim_zamani END
     WHERE siparis_id = p_siparis_id;

    INSERT INTO siparis_durum_log (siparis_id, eski_durum, yeni_durum)
    VALUES (p_siparis_id, v_eski, p_yeni_durum);
END;
$$;

-- ---------------------------------------------------------------------
-- 4.2 kupon_dogrula: kupon kurallarının tek kaynağı (rapor 3.6, 6.1 adım 2).
-- Sepet ekranındaki önizleme de, siparis_olustur da bunu çağırır. Kilit KOYMAZ; sipariş
-- sırasında satırı çağıran kilitler (siparis_olustur, FOR UPDATE).
-- Kupon kodu harf duyarsız aranır ("indirim10" = "INDIRIM10").
-- Tarih Türkiye saatine göre: Supabase oturumu UTC'dir; 31 Aralık'ta biten kupon
-- Türkiye'de 1 Ocak 00:00'a kadar geçerli olmalı, 03:00'e kadar değil.
-- SECURITY DEFINER: müşterinin göremediği kalan hakkı ve diğer kuponları sahibinin haklarıyla
-- okur; yalnız verilen kodun sonucunu döner, kupon listesi açılmaz (bölüm 7).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION kupon_dogrula(p_kod VARCHAR, p_ara_toplam NUMERIC)
RETURNS TABLE (kupon_id INT, kod VARCHAR, indirim_orani NUMERIC, indirim_tutari NUMERIC)
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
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
-- 4.3 siparis_olustur: rapor 6.1 sipariş transaction'ı. Yeni siparis_id döner.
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

-- ---------------------------------------------------------------------
-- 4.4 siparis_iptal: rapor 6.2 müşteri sipariş iptali. COMMIT'i çağıran yapar.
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

-- ---------------------------------------------------------------------
-- 4.5 Kurye işlevleri (rapor 5.3, 6.2). Sipariş satırı her zaman kuryeden önce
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

-- =====================================================================
-- 5. TABLOLAR ARASI KURALLAR: TETİKLEYİCİLER
--    5.1-5.2 ertelenmiş kısıt tetikleyicileri (COMMIT anında), 5.3-5.5 anlık BEFORE tetikleyiciler
-- =====================================================================

-- 5.1 Tam ve ayrık özelleştirme: her kullanıcı rolüne uyan tam bir alt sınıf kaydına sahip
CREATE FUNCTION chk_isa(p_id INT) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    v_rol VARCHAR(10);
    n_m INT; n_k INT; n_a INT;
BEGIN
    SELECT rol INTO v_rol FROM kullanici WHERE kullanici_id = p_id;
    IF NOT FOUND THEN
        RETURN;   -- kullanıcı yok; alt sınıf FK'si zaten engeller
    END IF;
    SELECT COUNT(*) INTO n_m FROM musteri WHERE kullanici_id = p_id;
    SELECT COUNT(*) INTO n_k FROM kurye   WHERE kullanici_id = p_id;
    SELECT COUNT(*) INTO n_a FROM admin   WHERE kullanici_id = p_id;
    IF n_m + n_k + n_a <> 1
       OR (v_rol = 'MUSTERI' AND n_m <> 1)
       OR (v_rol = 'KURYE'   AND n_k <> 1)
       OR (v_rol = 'ADMIN'   AND n_a <> 1) THEN
        RAISE EXCEPTION 'ISA ihlali: kullanici % (rol %) icin tam olarak bir uyumlu alt sinif kaydi olmali', p_id, v_rol
            USING ERRCODE = 'integrity_constraint_violation';
    END IF;
END;
$$;

CREATE FUNCTION trg_isa_kontrol() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        PERFORM chk_isa(OLD.kullanici_id);
    ELSE
        PERFORM chk_isa(NEW.kullanici_id);
    END IF;
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER ctrg_isa_kullanici AFTER INSERT OR UPDATE OF rol ON kullanici
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_isa_kontrol();
CREATE CONSTRAINT TRIGGER ctrg_isa_musteri AFTER INSERT OR UPDATE OR DELETE ON musteri
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_isa_kontrol();
CREATE CONSTRAINT TRIGGER ctrg_isa_kurye AFTER INSERT OR UPDATE OR DELETE ON kurye
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_isa_kontrol();
CREATE CONSTRAINT TRIGGER ctrg_isa_admin AFTER INSERT OR UPDATE OR DELETE ON admin
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_isa_kontrol();

-- 5.2 Sipariş bütünlüğü: en az bir kalem, ara_toplam = kalem toplamı, tek ödeme ve
-- tutarı sipariş toplamına eşit, en az bir durum logu, tüm ürünler aynı işletmeden
CREATE FUNCTION chk_siparis(p_id INT) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    s siparis%ROWTYPE;
    v_kalem_sayi INT; v_kalem_toplam NUMERIC; v_yabanci INT;
    v_odeme_sayi INT; v_odeme_tutar NUMERIC; v_log INT;
BEGIN
    SELECT * INTO s FROM siparis WHERE siparis_id = p_id;
    IF NOT FOUND THEN RETURN; END IF;

    SELECT COUNT(*), COALESCE(SUM(k.adet * k.birim_fiyat), 0),
           COUNT(*) FILTER (WHERE u.isletme_id <> s.isletme_id)
      INTO v_kalem_sayi, v_kalem_toplam, v_yabanci
      FROM siparis_kalemi k JOIN urun u ON u.urun_id = k.urun_id
     WHERE k.siparis_id = p_id;
    IF v_kalem_sayi < 1 THEN
        RAISE EXCEPTION 'Siparis % en az bir kalem icermeli', p_id USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF v_kalem_toplam <> s.ara_toplam THEN
        RAISE EXCEPTION 'Siparis %: ara_toplam (%) kalem toplamina (%) esit degil', p_id, s.ara_toplam, v_kalem_toplam
            USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF v_yabanci > 0 THEN
        RAISE EXCEPTION 'Siparis %: tum urunler siparisin isletmesine ait olmali', p_id
            USING ERRCODE = 'integrity_constraint_violation';
    END IF;

    SELECT COUNT(*), COALESCE(MAX(tutar), 0) INTO v_odeme_sayi, v_odeme_tutar FROM odeme WHERE siparis_id = p_id;
    IF v_odeme_sayi <> 1 OR v_odeme_tutar <> s.toplam_tutar THEN
        RAISE EXCEPTION 'Siparis %: tam bir odeme kaydi ve toplam_tutar ile esit tutar gerekli', p_id
            USING ERRCODE = 'integrity_constraint_violation';
    END IF;

    SELECT COUNT(*) INTO v_log FROM siparis_durum_log WHERE siparis_id = p_id;
    IF v_log < 1 THEN
        RAISE EXCEPTION 'Siparis % icin ilk durum logu eksik', p_id USING ERRCODE = 'integrity_constraint_violation';
    END IF;
END;
$$;

CREATE FUNCTION trg_siparis_butunluk() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_id INT;
BEGIN
    IF TG_TABLE_NAME = 'siparis' THEN
        v_id := COALESCE(NEW.siparis_id, OLD.siparis_id);
    ELSE
        v_id := COALESCE(NEW.siparis_id, OLD.siparis_id);
    END IF;
    PERFORM chk_siparis(v_id);
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER ctrg_siparis AFTER INSERT OR UPDATE ON siparis
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_siparis_butunluk();
CREATE CONSTRAINT TRIGGER ctrg_siparis_kalem AFTER INSERT OR UPDATE OR DELETE ON siparis_kalemi
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_siparis_butunluk();
CREATE CONSTRAINT TRIGGER ctrg_siparis_odeme AFTER INSERT OR UPDATE OR DELETE ON odeme
    DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_siparis_butunluk();

-- 5.3 Siparişte kullanılmış adresin sahibi, başlığı ve adres metni değişmez (rapor 3.5, 4.1).
-- Değişiklik için yeni adres kaydı açılır, eskisi aktif_mi = FALSE yapılır; geçmiş sipariş eski
-- kaydı göstermeye devam eder. aktif_mi değişikliği serbesttir.
-- Ertelenmiş değil BEFORE tetikleyici: kural tek satırlık bir güncellemeyle ilgilidir, hemen
-- kontrol edilip reddedilir.
CREATE FUNCTION trg_adres_koru() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    -- Yalnız içerik değişiyorsa kontrol edilir. IS DISTINCT FROM, NULL olabilen baslik ve
    -- mahalle için de doğru karşılaştırır (NULL = NULL sonucu NULL olurdu).
    IF (NEW.musteri_id, NEW.baslik, NEW.il, NEW.ilce, NEW.mahalle, NEW.acik_adres)
       IS DISTINCT FROM
       (OLD.musteri_id, OLD.baslik, OLD.il, OLD.ilce, OLD.mahalle, OLD.acik_adres) THEN

        -- Satır FOR UPDATE ile kilitlenir. Aynı anda bu adresle eklenmekte olan bir siparişin
        -- FK kontrolü satıra FOR KEY SHARE kilidi koyar; FOR UPDATE onunla çakıştığı için o
        -- sipariş bitene kadar beklenir. Kilit olmasaydı EXISTS henüz COMMIT edilmemiş
        -- siparişi göremez ve kural delinebilirdi.
        PERFORM 1 FROM adres WHERE adres_id = OLD.adres_id FOR UPDATE;

        IF EXISTS (SELECT 1 FROM siparis WHERE adres_id = OLD.adres_id) THEN
            RAISE EXCEPTION 'Adres % sipariste kullanildi; sahibi, basligi ve adres metni degistirilemez. Yeni adres kaydi acilmali.', OLD.adres_id
                USING ERRCODE = 'integrity_constraint_violation';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_adres_koru BEFORE UPDATE ON adres
    FOR EACH ROW EXECUTE FUNCTION trg_adres_koru();

-- 5.4 Ürünün işletmesi değişmez (rapor 3.7: siparişin kullandığı ürünün işletmesi geçmiş
-- sipariş bütünlüğünü bozacak şekilde değiştirilemez). Kural bilinçli olarak daha sıkıdır:
-- hiç siparişte kullanılmamış ürün de taşınamaz; başka işletmede satılacaksa yeni ürün açılır.
-- Böylece "kullanıldı mı?" kontrolü ve onun gerektirdiği satır kilidi gerekmez.
-- WHEN koşulu sayesinde fiyat/stok güncellemelerinde fonksiyon hiç çağrılmaz.
CREATE FUNCTION trg_urun_koru() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Urun % baska isletmeye tasinamaz; yeni urun kaydi acilmali.', OLD.urun_id
        USING ERRCODE = 'integrity_constraint_violation';
END;
$$;

CREATE TRIGGER trg_urun_koru BEFORE UPDATE ON urun
    FOR EACH ROW
    WHEN (NEW.isletme_id IS DISTINCT FROM OLD.isletme_id)
    EXECUTE FUNCTION trg_urun_koru();

-- ---------------------------------------------------------------------
-- 5.5 trg_yorum_koru: TESLIM_EDILDI son durum olduğu için kontrol sonrası sipariş durumu
-- değişemez; ayrıca satır kilidi gerekmez. INSERT ... ON CONFLICT DO UPDATE'te önce BEFORE
-- INSERT, çakışmada BEFORE UPDATE tetiklenir; ikisi de aynı kontrolü yapar.
-- ---------------------------------------------------------------------
CREATE FUNCTION trg_yorum_koru() RETURNS trigger LANGUAGE plpgsql AS $$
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

CREATE TRIGGER trg_yorum_koru BEFORE INSERT OR UPDATE ON yorum
    FOR EACH ROW EXECUTE FUNCTION trg_yorum_koru();

-- =====================================================================
-- 6. ROL BAZLI ERİŞİM (GRANT / REVOKE) - en az yetki ilkesi
-- Müşteri ve kurye; stok, kupon sayacı, ödeme sonucu, log ve sadakat puanını
-- doğrudan güncelleyemez. Bu değişiklikler SECURITY DEFINER sarmalayıcılarla
-- (bölüm 7, hs_*) yapılır. Bu bölüm tablo ve sütun yetkilerini verir; hangi
-- satırların görüneceğini bölüm 7'deki RLS politikaları belirler.
-- =====================================================================

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hs_admin')   THEN CREATE ROLE hs_admin   NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hs_musteri') THEN CREATE ROLE hs_musteri NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'hs_kurye')   THEN CREATE ROLE hs_kurye   NOLOGIN; END IF;
END
$$;

REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM PUBLIC, hs_admin, hs_musteri, hs_kurye;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC, hs_admin, hs_musteri, hs_kurye;
REVOKE ALL ON PROCEDURE siparis_durum_guncelle(INT, VARCHAR) FROM PUBLIC;
-- Fonksiyonlar varsayılan olarak herkese (PUBLIC) açıktır; kapatılır. Supabase ayrıca
-- anon/authenticated rollerine kendi REST API'si üzerinden açabilir; o roller varsa onlardan
-- da geri alınır (yerel PostgreSQL'de bu roller yoktur).
REVOKE ALL ON FUNCTION siparis_olustur(INT, INT, INT, JSONB, VARCHAR, VARCHAR) FROM PUBLIC;
REVOKE ALL ON FUNCTION siparis_iptal(INT, INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION kurye_siparis_ustlen(INT, INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION kurye_teslimata_basla(INT, INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION kurye_siparis_teslim_et(INT, INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION kupon_dogrula(VARCHAR, NUMERIC) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin_siparis_hazirla(INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin_kurye_ata(INT, INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin_siparis_iptal(INT) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin_hesap_aktiflik(INT, INT, BOOLEAN) FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON FUNCTION siparis_olustur(INT, INT, INT, JSONB, VARCHAR, VARCHAR) FROM anon;
        REVOKE ALL ON FUNCTION siparis_iptal(INT, INT) FROM anon;
        REVOKE ALL ON FUNCTION kurye_siparis_ustlen(INT, INT) FROM anon;
        REVOKE ALL ON FUNCTION kurye_teslimata_basla(INT, INT) FROM anon;
        REVOKE ALL ON FUNCTION kurye_siparis_teslim_et(INT, INT) FROM anon;
        REVOKE ALL ON FUNCTION kupon_dogrula(VARCHAR, NUMERIC) FROM anon;
        REVOKE ALL ON FUNCTION admin_siparis_hazirla(INT) FROM anon;
        REVOKE ALL ON FUNCTION admin_kurye_ata(INT, INT) FROM anon;
        REVOKE ALL ON FUNCTION admin_siparis_iptal(INT) FROM anon;
        REVOKE ALL ON FUNCTION admin_hesap_aktiflik(INT, INT, BOOLEAN) FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON FUNCTION siparis_olustur(INT, INT, INT, JSONB, VARCHAR, VARCHAR) FROM authenticated;
        REVOKE ALL ON FUNCTION siparis_iptal(INT, INT) FROM authenticated;
        REVOKE ALL ON FUNCTION kurye_siparis_ustlen(INT, INT) FROM authenticated;
        REVOKE ALL ON FUNCTION kurye_teslimata_basla(INT, INT) FROM authenticated;
        REVOKE ALL ON FUNCTION kurye_siparis_teslim_et(INT, INT) FROM authenticated;
        REVOKE ALL ON FUNCTION kupon_dogrula(VARCHAR, NUMERIC) FROM authenticated;
        REVOKE ALL ON FUNCTION admin_siparis_hazirla(INT) FROM authenticated;
        REVOKE ALL ON FUNCTION admin_kurye_ata(INT, INT) FROM authenticated;
        REVOKE ALL ON FUNCTION admin_siparis_iptal(INT) FROM authenticated;
        REVOKE ALL ON FUNCTION admin_hesap_aktiflik(INT, INT, BOOLEAN) FROM authenticated;
    END IF;
END
$$;

-- ADMIN: uygulama yöneticisi, süper kullanıcı değildir
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO hs_admin;   -- DELETE yok: pasife alma
-- (kullanici.sifre_hash okuma yetkisi bölüm 7'de geri alınır: parola özeti admin'e de kapalı)
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO hs_admin;
GRANT EXECUTE ON PROCEDURE siparis_durum_guncelle(INT, VARCHAR) TO hs_admin;
-- Admin sipariş yönetimi (rapor 5.3). SECURITY INVOKER: iç işlevlere de EXECUTE gerekir.
GRANT EXECUTE ON FUNCTION admin_siparis_hazirla(INT), admin_kurye_ata(INT, INT),
                          admin_siparis_iptal(INT) TO hs_admin;
GRANT EXECUTE ON FUNCTION kurye_siparis_ustlen(INT, INT), siparis_iptal(INT, INT) TO hs_admin;
GRANT EXECUTE ON FUNCTION admin_hesap_aktiflik(INT, INT, BOOLEAN) TO hs_admin;   -- hesap yönetimi

-- MÜŞTERİ: katalog okuma, kendi adresini yönetme, sipariş verilerini okuma, yorum ekleme
GRANT SELECT ON isletme, kategori, urun, v_isletme_puan TO hs_musteri;
GRANT SELECT (kupon_id, kod, indirim_orani, min_tutar, son_kullanma_tarihi, aktif_mi) ON kupon TO hs_musteri;
GRANT SELECT, INSERT ON adres TO hs_musteri;
GRANT UPDATE (baslik, il, ilce, mahalle, acik_adres, aktif_mi) ON adres TO hs_musteri;
GRANT SELECT ON siparis, siparis_kalemi, odeme, siparis_durum_log, v_siparis_ozet TO hs_musteri;
GRANT SELECT, INSERT ON yorum TO hs_musteri;
GRANT UPDATE (puan, metin) ON yorum TO hs_musteri;
GRANT SELECT (kullanici_id, ad, soyad, email, telefon, rol, kayit_tarihi, aktif_mi) ON kullanici TO hs_musteri;  -- sifre_hash hariç
GRANT UPDATE (ad, soyad, telefon, sifre_hash) ON kullanici TO hs_musteri;
GRANT SELECT ON musteri TO hs_musteri;
GRANT USAGE ON SEQUENCE adres_adres_id_seq, yorum_yorum_id_seq TO hs_musteri;
-- Kupon önizlemesi (SECURITY DEFINER). Sipariş ve iptal yalnız bölüm 7'deki sarmalayıcılarla:
-- kimliği parametreyle alan siparis_olustur / siparis_iptal müşteri rolüne açık değildir.
GRANT EXECUTE ON FUNCTION kupon_dogrula(VARCHAR, NUMERIC) TO hs_musteri;

-- KURYE: katalog ve kendi teslimatlarını okuma, kendi çalışma durumunu ve profilini güncelleme.
-- odeme: aktif teslimatta ödeme yöntemi; siparis_durum_log: geçmişte teslimat süresi.
-- Üstlenme ve teslimat yalnız bölüm 7'deki sarmalayıcılarla.
GRANT SELECT ON siparis, siparis_kalemi, urun, isletme, adres TO hs_kurye;
GRANT SELECT, UPDATE (calisma_durumu, arac_tipi, plaka) ON kurye TO hs_kurye;
GRANT SELECT (kullanici_id, ad, soyad, telefon, rol, aktif_mi) ON kullanici TO hs_kurye;  -- sifre_hash hariç
GRANT SELECT ON odeme, siparis_durum_log TO hs_kurye;
GRANT SELECT (email, kayit_tarihi) ON kullanici TO hs_kurye;
GRANT UPDATE (ad, soyad, telefon, sifre_hash) ON kullanici TO hs_kurye;

-- Örnek (demo): SET ROLE hs_musteri;  UPDATE urun SET stok = 0;   -- permission denied
--               RESET ROLE;
-- Bütün rollerin uçtan uca denemesi: database/rls_test.sql

-- =====================================================================
-- 7. SATIR DÜZEYİ GÜVENLİK (RLS) VE KULLANICI BAĞLAMI (rapor 5.4; migration 010)
--
-- Kullanıcı bağlamı: sunucu bir işlemi bir kullanıcı adına çalıştırırken transaction başında
--     SET LOCAL ROLE hs_musteri;                          -- veya hs_kurye, hs_admin
--     SELECT set_config('hs.kullanici_id', '42', true);   -- true: yalnız bu transaction
-- yapar; politikalar kimliği hs_kullanici_id() ile okur. Veritabanı bağlantısı son kullanıcıya
-- açılmadığı için (rapor 5.4) bağlamı yalnız sunucu atayabilir.
-- Tablo sahibi RLS'ten muaftır (FORCE ROW LEVEL SECURITY kullanılmadı): uygulama sunucusu tablo
-- sahibi rolle bağlanır ve sahipliği SQL'deki filtrelerle uygular; politikalar hs_* rolleriyle
-- çalışan her bağlantıyı veritabanı düzeyinde sınırlar.
-- =====================================================================

-- Bağlam yoksa NULL döner: politikalar hiçbir satırı eşleştirmez (kapalı varsayılan).
CREATE OR REPLACE FUNCTION hs_kullanici_id() RETURNS INT
LANGUAGE sql STABLE
AS $$ SELECT NULLIF(current_setting('hs.kullanici_id', true), '')::INT $$;

-- Sarmalayıcılar: sahibinin haklarıyla (SECURITY DEFINER) asıl işlevi çağırır, kimliği
-- parametreden değil bağlamdan alır. Müşteri başkası adına sipariş veremez, kurye başkası adına
-- teslim edemez. Kurallar asıl işlevlerdedir, burada tekrar yazılmaz.
CREATE OR REPLACE FUNCTION hs_siparis_olustur(
    p_adres_id     INT,
    p_isletme_id   INT,
    p_kalemler     JSONB,
    p_odeme_yontem VARCHAR,
    p_kupon_kod    VARCHAR DEFAULT NULL
) RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
    IF hs_kullanici_id() IS NULL THEN
        RAISE EXCEPTION 'KULLANICI_BAGLAMI_YOK';
    END IF;
    RETURN siparis_olustur(hs_kullanici_id(), p_adres_id, p_isletme_id, p_kalemler,
                           p_odeme_yontem, p_kupon_kod);
END;
$$;

CREATE OR REPLACE FUNCTION hs_siparis_iptal(p_siparis_id INT) RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
    IF hs_kullanici_id() IS NULL THEN
        RAISE EXCEPTION 'KULLANICI_BAGLAMI_YOK';
    END IF;
    RETURN siparis_iptal(p_siparis_id, hs_kullanici_id());
END;
$$;

CREATE OR REPLACE FUNCTION hs_kurye_siparis_ustlen(p_siparis_id INT) RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
    IF hs_kullanici_id() IS NULL THEN
        RAISE EXCEPTION 'KULLANICI_BAGLAMI_YOK';
    END IF;
    RETURN kurye_siparis_ustlen(p_siparis_id, hs_kullanici_id());
END;
$$;

CREATE OR REPLACE FUNCTION hs_kurye_teslimata_basla(p_siparis_id INT) RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
    IF hs_kullanici_id() IS NULL THEN
        RAISE EXCEPTION 'KULLANICI_BAGLAMI_YOK';
    END IF;
    RETURN kurye_teslimata_basla(p_siparis_id, hs_kullanici_id());
END;
$$;

CREATE OR REPLACE FUNCTION hs_kurye_siparis_teslim_et(p_siparis_id INT) RETURNS VARCHAR
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
    IF hs_kullanici_id() IS NULL THEN
        RAISE EXCEPTION 'KULLANICI_BAGLAMI_YOK';
    END IF;
    RETURN kurye_siparis_teslim_et(p_siparis_id, hs_kullanici_id());
END;
$$;

-- Kurye havuzu (rapor 5.1, 5.3): atanmamış HAZIR siparişin yalnız işletmesi ve teslimat bölgesi.
-- Sahibinin haklarıyla çalışır; kurye siparişin ve adresin kendisini göremez, yalnız bu sütunları.
CREATE OR REPLACE VIEW v_kurye_hazir_siparis AS
SELECT s.siparis_id,
       i.ad AS isletme_adi,
       a.il,
       a.ilce,
       s.olusturma_zamani
FROM siparis s
JOIN isletme i ON i.isletme_id = s.isletme_id
JOIN adres   a ON a.adres_id = s.adres_id AND a.musteri_id = s.musteri_id
WHERE s.durum = 'HAZIR' AND s.kurye_id IS NULL;

REVOKE ALL ON FUNCTION hs_kullanici_id(),
                       hs_siparis_olustur(INT, INT, JSONB, VARCHAR, VARCHAR), hs_siparis_iptal(INT),
                       hs_kurye_siparis_ustlen(INT), hs_kurye_teslimata_basla(INT),
                       hs_kurye_siparis_teslim_et(INT) FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON FUNCTION hs_kullanici_id(),
                               hs_siparis_olustur(INT, INT, JSONB, VARCHAR, VARCHAR), hs_siparis_iptal(INT),
                               hs_kurye_siparis_ustlen(INT), hs_kurye_teslimata_basla(INT),
                               hs_kurye_siparis_teslim_et(INT) FROM anon;
        REVOKE ALL ON v_kurye_hazir_siparis FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON FUNCTION hs_kullanici_id(),
                               hs_siparis_olustur(INT, INT, JSONB, VARCHAR, VARCHAR), hs_siparis_iptal(INT),
                               hs_kurye_siparis_ustlen(INT), hs_kurye_teslimata_basla(INT),
                               hs_kurye_siparis_teslim_et(INT) FROM authenticated;
        REVOKE ALL ON v_kurye_hazir_siparis FROM authenticated;
    END IF;
END
$$;

-- Politikalar sorguyu çalıştıran rolle değerlendirilir; bağlam okuyucuyu çağırabilmeleri gerekir.
GRANT EXECUTE ON FUNCTION hs_kullanici_id() TO hs_admin, hs_musteri, hs_kurye;
GRANT EXECUTE ON FUNCTION hs_siparis_olustur(INT, INT, JSONB, VARCHAR, VARCHAR),
                          hs_siparis_iptal(INT) TO hs_musteri;
GRANT EXECUTE ON FUNCTION hs_kurye_siparis_ustlen(INT), hs_kurye_teslimata_basla(INT),
                          hs_kurye_siparis_teslim_et(INT) TO hs_kurye;
GRANT SELECT ON v_kurye_hazir_siparis TO hs_kurye;
GRANT SELECT ON v_kurye_hazir_siparis TO hs_admin;

-- Parola özeti admin dahil hiçbir rolün sorgusunda görünmez (rapor 5.4); giriş ve şifre
-- doğrulaması sunucunun kendi rolüyle yapılır. Admin hesap açarken özeti yazar (INSERT), okuyamaz.
-- Tablo düzeyindeki REVOKE sütun yetkilerini de kaldırır; ardından özet dışındaki sütunlar verilir.
REVOKE SELECT ON kullanici FROM hs_admin;
GRANT SELECT (kullanici_id, ad, soyad, email, telefon, rol, kayit_tarihi, aktif_mi) ON kullanici TO hs_admin;

-- Sunucunun (ve SQL Editor'ün) bağlandığı rol, işlem başına bu rollere geçebilmelidir: SET ROLE
-- üyelik ister. Süper kullanıcı için gerekmez; verilemezse kurulum durmaz, yalnız uyarı yazılır.
DO $$
DECLARE
    r TEXT;
BEGIN
    FOREACH r IN ARRAY ARRAY['hs_admin', 'hs_musteri', 'hs_kurye'] LOOP
        BEGIN
            EXECUTE format('GRANT %I TO %I', r, current_user);
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE '% rolü % kullanıcısına verilemedi: %', r, current_user, SQLERRM;
        END;
    END LOOP;
END
$$;

-- Her tablo için rol başına bir politika: pol_admin, pol_musteri, pol_kurye. Politikası olmayan
-- rol o tabloda hiçbir satır göremez. (SELECT hs_kullanici_id()) alt sorgusu sorgu başına bir kez
-- hesaplanır (satır başına değil).
DO $$
DECLARE
    t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY['kullanici', 'musteri', 'kurye', 'admin', 'adres', 'isletme', 'kategori',
                             'urun', 'kupon', 'siparis', 'siparis_kalemi', 'odeme', 'yorum',
                             'siparis_durum_log'] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
        EXECUTE format('DROP POLICY IF EXISTS pol_admin ON %I', t);
        EXECUTE format('CREATE POLICY pol_admin ON %I FOR ALL TO hs_admin USING (true) WITH CHECK (true)', t);
    END LOOP;
END
$$;

-- Müşteri: katalog herkese açık bilgidir; geri kalan her şey yalnız kendisinin.
CREATE POLICY pol_musteri ON kullanici FOR ALL TO hs_musteri
    USING (kullanici_id = (SELECT hs_kullanici_id()));
CREATE POLICY pol_musteri ON musteri FOR ALL TO hs_musteri
    USING (kullanici_id = (SELECT hs_kullanici_id()));
CREATE POLICY pol_musteri ON adres FOR ALL TO hs_musteri
    USING (musteri_id = (SELECT hs_kullanici_id()));
CREATE POLICY pol_musteri ON isletme  FOR SELECT TO hs_musteri USING (true);
CREATE POLICY pol_musteri ON kategori FOR SELECT TO hs_musteri USING (true);
CREATE POLICY pol_musteri ON urun     FOR SELECT TO hs_musteri USING (true);
-- Kupon kodları gizlidir: müşteri yalnız kendi siparişinde kullandığı kuponu görür.
CREATE POLICY pol_musteri ON kupon FOR SELECT TO hs_musteri
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.kupon_id = kupon.kupon_id AND s.musteri_id = (SELECT hs_kullanici_id())));
CREATE POLICY pol_musteri ON siparis FOR SELECT TO hs_musteri
    USING (musteri_id = (SELECT hs_kullanici_id()));
CREATE POLICY pol_musteri ON siparis_kalemi FOR SELECT TO hs_musteri
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = siparis_kalemi.siparis_id
                     AND s.musteri_id = (SELECT hs_kullanici_id())));
CREATE POLICY pol_musteri ON odeme FOR SELECT TO hs_musteri
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = odeme.siparis_id AND s.musteri_id = (SELECT hs_kullanici_id())));
CREATE POLICY pol_musteri ON siparis_durum_log FOR SELECT TO hs_musteri
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = siparis_durum_log.siparis_id
                     AND s.musteri_id = (SELECT hs_kullanici_id())));
-- Yorum: ekleme ve güncelleme de yalnız kendi siparişi için (teslim şartı trg_yorum_koru'da).
CREATE POLICY pol_musteri ON yorum FOR ALL TO hs_musteri
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = yorum.siparis_id AND s.musteri_id = (SELECT hs_kullanici_id())));

-- Kurye: yalnız kendi hesabı ve kendine atanmış siparişler.
CREATE POLICY pol_kurye ON kullanici FOR ALL TO hs_kurye
    USING (kullanici_id = (SELECT hs_kullanici_id()));
CREATE POLICY pol_kurye ON kurye FOR ALL TO hs_kurye
    USING (kullanici_id = (SELECT hs_kullanici_id()));
CREATE POLICY pol_kurye ON isletme FOR SELECT TO hs_kurye USING (true);
CREATE POLICY pol_kurye ON urun    FOR SELECT TO hs_kurye USING (true);
CREATE POLICY pol_kurye ON siparis FOR SELECT TO hs_kurye
    USING (kurye_id = (SELECT hs_kullanici_id()));
CREATE POLICY pol_kurye ON siparis_kalemi FOR SELECT TO hs_kurye
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = siparis_kalemi.siparis_id
                     AND s.kurye_id = (SELECT hs_kullanici_id())));
CREATE POLICY pol_kurye ON odeme FOR SELECT TO hs_kurye
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = odeme.siparis_id AND s.kurye_id = (SELECT hs_kullanici_id())));
CREATE POLICY pol_kurye ON siparis_durum_log FOR SELECT TO hs_kurye
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = siparis_durum_log.siparis_id
                     AND s.kurye_id = (SELECT hs_kullanici_id())));
-- Müşterinin adresi yalnız aktif teslimatta açılır; teslimattan sonra kurye göremez.
CREATE POLICY pol_kurye ON adres FOR SELECT TO hs_kurye
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.adres_id = adres.adres_id AND s.kurye_id = (SELECT hs_kullanici_id())
                     AND s.durum IN ('HAZIR', 'YOLDA')));
