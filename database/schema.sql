-- =====================================================================
-- HızlıSepet - Yemek / Market Siparişi Veritabanı  (Ara Rapor sürümü)
-- BIL372 Veritabanı Sistemleri Projesi
-- VTYS: PostgreSQL 14+ (PostgreSQL 16'da test edildi)
-- Çalıştırma: psql -U postgres -d hizlisepet -f schema.sql
--
-- Not 1: Bütün yabancı anahtarlarda ON DELETE RESTRICT, ON UPDATE NO ACTION
--        kullanılır. Kayıtlar fiziksel silinmez, aktif_mi ile pasife alınır.
-- Not 2: Bölüm 5'teki ertelenmiş kısıt tetikleyicileri (ISA ve sipariş
--        bütünlüğü) COMMIT anında çalışır. Toplu veri yüklemesinde (COPY)
--        yükleme süresince şu komutla devre dışı bırakılmalıdır:
--          ALTER TABLE siparis DISABLE TRIGGER USER;  (ve ilgili tablolar)
--        Yükleme sonrası ENABLE TRIGGER USER ile açılır.
-- Not 3: Satır düzeyi güvenlik (RLS), durum geçişi tetikleyicisi ve sipariş
--        oluşturma/iptal/teslim işlevleri uyarlama aşamasında eklenecektir.
-- =====================================================================

DROP VIEW  IF EXISTS v_siparis_ozet, v_isletme_ciro, v_isletme_puan CASCADE;
DROP TABLE IF EXISTS siparis_durum_log, yorum, odeme, siparis_kalemi, siparis,
                     kupon, urun, kategori, isletme, adres,
                     admin, kurye, musteri, kullanici CASCADE;
DROP FUNCTION IF EXISTS trg_isa_kontrol(), trg_siparis_butunluk(), chk_isa(INT), chk_siparis(INT),
                        trg_adres_koru(), trg_urun_koru() CASCADE;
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
    CONSTRAINT ck_kupon_limit CHECK (kullanim_limiti >= 0)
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

-- =====================================================================
-- 3. GÖRÜNÜMLER (VIEW)
-- =====================================================================

CREATE VIEW v_siparis_ozet AS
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
CREATE VIEW v_isletme_ciro AS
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

-- İşletme puanı saklanmaz, yorumlardan hesaplanır (yorumu yoksa NULL)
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
-- Stok/kupon iadesi, ödeme ve sadakat puanı işlemleri uyarlama aşamasındaki
-- iptal ve teslim işlevlerinde yapılacaktır.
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

-- =====================================================================
-- 5. TABLOLAR ARASI KURALLAR: TETİKLEYİCİLER
--    5.1-5.2 ertelenmiş kısıt tetikleyicileri (COMMIT anında), 5.3-5.4 anlık BEFORE tetikleyiciler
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

-- =====================================================================
-- 6. ROL BAZLI ERİŞİM (GRANT / REVOKE) - en az yetki ilkesi
-- Müşteri ve kurye; stok, kupon sayacı, ödeme sonucu, log ve sadakat puanını
-- doğrudan güncelleyemez. Bu değişiklikler uyarlama aşamasında yazılacak
-- SECURITY DEFINER iş işlevleri üzerinden yapılacaktır.
-- Satır sahipliği (yalnız kendi kayıtları) için RLS politikaları planlanmıştır.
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

-- ADMIN: uygulama yöneticisi, süper kullanıcı değildir
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO hs_admin;   -- DELETE yok: pasife alma
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO hs_admin;
GRANT EXECUTE ON PROCEDURE siparis_durum_guncelle(INT, VARCHAR) TO hs_admin;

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

-- KURYE: katalog ve sipariş içeriğini okuma, kendi çalışma durumunu güncelleme
GRANT SELECT ON siparis, siparis_kalemi, urun, isletme, adres TO hs_kurye;
GRANT SELECT, UPDATE (calisma_durumu, arac_tipi, plaka) ON kurye TO hs_kurye;
GRANT SELECT (kullanici_id, ad, soyad, telefon, rol, aktif_mi) ON kullanici TO hs_kurye;  -- sifre_hash hariç

-- Örnek (demo): SET ROLE hs_musteri;  UPDATE urun SET stok = 0;   -- permission denied
--               RESET ROLE;
