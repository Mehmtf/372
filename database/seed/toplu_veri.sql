-- =====================================================================
-- HızlıSepet - Toplu sentetik veri (rapor 7.1)
--
-- Hedef: 250.000 sipariş, ~625.000 sipariş kalemi, ~950.000 durum logu; FK bütünlüğünü ve
-- farklı durumları destekleyen müşteri, kurye, işletme, ürün, kupon, ödeme ve yorum verisi.
--
-- NEREDE ÇALIŞTIRILIR: ortak veritabanında DEĞİL. Ayrı bir performans veritabanında
-- (ör. ikinci ücretsiz Supabase projesi), önce database/schema.sql, sonra bu dosya.
-- Koruma: siparis tablosu boş değilse script hiçbir şey yapmadan durur.
--
-- Yöntem: küme tabanlı INSERT ... SELECT generate_series (satır satır döngü yok). schema.sql
-- Not 2'deki gibi yükleme süresince kullanıcı tetikleyicileri kapatılır (FK'ler açık kalır);
-- tetikleyicilerin denetlediği kurallar yükleme sonunda toplu sorgularla doğrulanır.
-- Bir kural bozuksa tüm işlem geri alınır.
--
-- Sentetik kullanıcıların sifre_hash alanı bcrypt değildir: bu hesaplarla giriş yapılamaz
-- (amaç yalnız sorgu performansı). Uygulamaya giriş için örnek admin/müşteri hesapları kullanılır.
--
-- Süre: ücretsiz Supabase'de birkaç dakika. SQL Editor zaman aşımı verirse aynı dosya psql ile
-- çalıştırılır (bağlantı adresi: Supabase > Project Settings > Database).
-- =====================================================================

SET statement_timeout = 0;
SELECT setseed(0.372);   -- aynı veritabanında tekrar üretimde aynı dağılım

BEGIN;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM siparis) THEN
        RAISE EXCEPTION 'TOPLU_VERI: siparis tablosu boş olmalı. Bu script ortak veritabanında değil, ayrı bir performans veritabanında çalıştırılır.';
    END IF;
END;
$$;

ALTER TABLE kullanici      DISABLE TRIGGER USER;
ALTER TABLE musteri        DISABLE TRIGGER USER;
ALTER TABLE kurye          DISABLE TRIGGER USER;
ALTER TABLE admin          DISABLE TRIGGER USER;
ALTER TABLE adres          DISABLE TRIGGER USER;
ALTER TABLE urun           DISABLE TRIGGER USER;
ALTER TABLE siparis        DISABLE TRIGGER USER;
ALTER TABLE siparis_kalemi DISABLE TRIGGER USER;
ALTER TABLE odeme          DISABLE TRIGGER USER;
ALTER TABLE yorum          DISABLE TRIGGER USER;

-- ---------------------------------------------------------------------
-- 1. Sabit listeler: bölgeler (il_ilce.json yazımıyla) ve ürün şablonları
-- ---------------------------------------------------------------------
CREATE TEMP TABLE t_bolge (bolge_no INT PRIMARY KEY, il VARCHAR(40), ilce VARCHAR(40)) ON COMMIT DROP;
INSERT INTO t_bolge VALUES
    (1, 'İstanbul', 'Kadıköy'), (2, 'İstanbul', 'Beşiktaş'), (3, 'İstanbul', 'Üsküdar'),
    (4, 'İstanbul', 'Şişli'), (5, 'İstanbul', 'Ataşehir'), (6, 'İstanbul', 'Bakırköy'),
    (7, 'Ankara', 'Çankaya'), (8, 'Ankara', 'Keçiören'), (9, 'Ankara', 'Yenimahalle'),
    (10, 'Ankara', 'Etimesgut'), (11, 'Ankara', 'Mamak'),
    (12, 'İzmir', 'Konak'), (13, 'İzmir', 'Karşıyaka'), (14, 'İzmir', 'Bornova'), (15, 'İzmir', 'Buca'),
    (16, 'Bursa', 'Nilüfer'), (17, 'Bursa', 'Osmangazi'), (18, 'Bursa', 'Yıldırım'),
    (19, 'Antalya', 'Muratpaşa'), (20, 'Antalya', 'Konyaaltı'), (21, 'Antalya', 'Kepez');

CREATE TEMP TABLE t_sablon (
    tur VARCHAR(10), sira INT, ad VARCHAR(100), kategori VARCHAR(50), fiyat NUMERIC(8,2),
    PRIMARY KEY (tur, sira)
) ON COMMIT DROP;
INSERT INTO t_sablon VALUES
    ('RESTORAN', 0, 'Mercimek Çorbası', 'Çorba', 85), ('RESTORAN', 1, 'Ezogelin Çorbası', 'Çorba', 85),
    ('RESTORAN', 2, 'Adana Kebap', 'Kebap', 320), ('RESTORAN', 3, 'Urfa Kebap', 'Kebap', 320),
    ('RESTORAN', 4, 'İskender', 'Kebap', 380), ('RESTORAN', 5, 'Tavuk Şiş', 'Kebap', 260),
    ('RESTORAN', 6, 'Lahmacun', 'Pide ve Lahmacun', 90), ('RESTORAN', 7, 'Kıymalı Pide', 'Pide ve Lahmacun', 210),
    ('RESTORAN', 8, 'Kaşarlı Pide', 'Pide ve Lahmacun', 190), ('RESTORAN', 9, 'Karışık Pizza', 'Pizza', 290),
    ('RESTORAN', 10, 'Margarita Pizza', 'Pizza', 240), ('RESTORAN', 11, 'Cheeseburger', 'Burger', 260),
    ('RESTORAN', 12, 'Tavuk Burger', 'Burger', 220), ('RESTORAN', 13, 'Et Döner Dürüm', 'Döner', 210),
    ('RESTORAN', 14, 'Tavuk Döner Dürüm', 'Döner', 160), ('RESTORAN', 15, 'Mantı', 'Ev Yemekleri', 230),
    ('RESTORAN', 16, 'Kuru Fasulye', 'Ev Yemekleri', 170), ('RESTORAN', 17, 'Izgara Köfte', 'Izgara', 280),
    ('RESTORAN', 18, 'Çoban Salata', 'Salata', 110), ('RESTORAN', 19, 'Sezar Salata', 'Salata', 190),
    ('RESTORAN', 20, 'Künefe', 'Tatlı', 180), ('RESTORAN', 21, 'Sütlaç', 'Tatlı', 110),
    ('RESTORAN', 22, 'Baklava (4 dilim)', 'Tatlı', 220), ('RESTORAN', 23, 'Ayran', 'İçecek', 35),
    ('RESTORAN', 24, 'Kola 330 ml', 'İçecek', 50),
    ('MARKET', 0, 'Ekmek', 'Fırın', 15), ('MARKET', 1, 'Simit', 'Fırın', 20),
    ('MARKET', 2, 'Süt 1 L', 'Süt Ürünleri', 45), ('MARKET', 3, 'Yoğurt 1 kg', 'Süt Ürünleri', 70),
    ('MARKET', 4, 'Beyaz Peynir 500 g', 'Süt Ürünleri', 180), ('MARKET', 5, 'Kaşar Peyniri 400 g', 'Süt Ürünleri', 210),
    ('MARKET', 6, 'Yumurta 10''lu', 'Kahvaltılık', 95), ('MARKET', 7, 'Zeytin 500 g', 'Kahvaltılık', 140),
    ('MARKET', 8, 'Bal 450 g', 'Kahvaltılık', 260), ('MARKET', 9, 'Domates 1 kg', 'Meyve ve Sebze', 45),
    ('MARKET', 10, 'Salatalık 1 kg', 'Meyve ve Sebze', 40), ('MARKET', 11, 'Patates 2 kg', 'Meyve ve Sebze', 60),
    ('MARKET', 12, 'Elma 1 kg', 'Meyve ve Sebze', 55), ('MARKET', 13, 'Muz 1 kg', 'Meyve ve Sebze', 90),
    ('MARKET', 14, 'Makarna 500 g', 'Temel Gıda', 30), ('MARKET', 15, 'Pirinç 1 kg', 'Temel Gıda', 85),
    ('MARKET', 16, 'Mercimek 1 kg', 'Temel Gıda', 75), ('MARKET', 17, 'Ayçiçek Yağı 1 L', 'Temel Gıda', 110),
    ('MARKET', 18, 'Çay 1 kg', 'İçecek', 240), ('MARKET', 19, 'Su 5 L', 'İçecek', 30),
    ('MARKET', 20, 'Maden Suyu 6''lı', 'İçecek', 60), ('MARKET', 21, 'Bisküvi', 'Atıştırmalık', 25),
    ('MARKET', 22, 'Cips', 'Atıştırmalık', 45), ('MARKET', 23, 'Çamaşır Deterjanı 4 kg', 'Temizlik', 260),
    ('MARKET', 24, 'Bulaşık Deterjanı', 'Temizlik', 90);

-- Kategori adı harf duyarsız tekildir (uq_kategori_ad_kucuk); var olan ad tekrar eklenmez
INSERT INTO kategori (ad)
SELECT DISTINCT s.kategori FROM t_sablon s
WHERE NOT EXISTS (SELECT 1 FROM kategori k WHERE lower(k.ad) = lower(s.kategori));

-- ---------------------------------------------------------------------
-- 2. Kullanıcılar (ISA: kullanici + alt tablo aynı transaction'da)
--    Üretilen kimlikler e-postadan geri okunur (seri numarası sırasına güvenilmez).
-- ---------------------------------------------------------------------
CREATE TEMP TABLE t_musteri (n INT PRIMARY KEY, kullanici_id INT, bolge_no INT, adres_sayisi INT) ON COMMIT DROP;
WITH yeni AS (
    INSERT INTO kullanici (ad, soyad, email, telefon, sifre_hash, rol, kayit_tarihi)
    SELECT (ARRAY['Ahmet','Mehmet','Ayşe','Fatma','Mustafa','Zeynep','Emre','Elif','Can','Merve',
                  'Burak','Selin','Murat','Esra','Oğuz','Deniz','Kerem','Ece','Serkan','Gizem'])[1 + g % 20],
           (ARRAY['Yılmaz','Kaya','Demir','Şahin','Çelik','Yıldız','Yıldırım','Öztürk','Aydın','Özdemir',
                  'Arslan','Doğan','Kılıç','Aslan','Çetin','Kara','Koç','Kurt','Özkan','Şimşek'])[1 + (g / 20) % 20],
           'toplu.musteri.' || g || '@hizlisepet.test',
           CASE WHEN g % 3 = 0 THEN NULL ELSE '05' || (300000000 + g)::text END,
           '!toplu-veri-giris-yok', 'MUSTERI',
           now() - INTERVAL '760 days' - (g % 60) * INTERVAL '1 day'
    FROM generate_series(1, 20000) g
    RETURNING kullanici_id, email
)
INSERT INTO t_musteri (n, kullanici_id, bolge_no, adres_sayisi)
SELECT x.n, x.kullanici_id, 1 + floor(random() * 21)::int, CASE WHEN x.n % 10 < 3 THEN 2 ELSE 1 END
FROM (SELECT split_part(split_part(email, '.', 3), '@', 1)::int AS n, kullanici_id FROM yeni) x;

INSERT INTO musteri (kullanici_id) SELECT kullanici_id FROM t_musteri;   -- sadakat_puani sonda hesaplanır

CREATE TEMP TABLE t_kurye (n INT PRIMARY KEY, kullanici_id INT) ON COMMIT DROP;
WITH yeni AS (
    INSERT INTO kullanici (ad, soyad, email, telefon, sifre_hash, rol, kayit_tarihi)
    SELECT (ARRAY['Ali','Hasan','Hüseyin','İbrahim','Yusuf','Ömer','Kemal','Recep','Cem','Tolga'])[1 + g % 10],
           (ARRAY['Polat','Erdem','Güneş','Bulut','Ateş','Tekin','Uçar','Sarı','Bozkurt','Avcı'])[1 + (g / 10) % 10],
           'toplu.kurye.' || g || '@hizlisepet.test',
           '05' || (400000000 + g)::text,
           '!toplu-veri-giris-yok', 'KURYE',
           now() - INTERVAL '760 days'
    FROM generate_series(1, 300) g
    RETURNING kullanici_id, email
)
INSERT INTO t_kurye (n, kullanici_id)
SELECT split_part(split_part(email, '.', 3), '@', 1)::int, kullanici_id FROM yeni;

INSERT INTO kurye (kullanici_id, arac_tipi, plaka, calisma_durumu)
SELECT t.kullanici_id, a.arac,
       CASE WHEN a.arac = 'BISIKLET' THEN NULL ELSE 'TV' || lpad(t.n::text, 5, '0') END,
       'PASIF'   -- son adımda güncellenir
FROM t_kurye t
CROSS JOIN LATERAL (
    SELECT (ARRAY['MOTOSIKLET','MOTOSIKLET','SCOOTER','ARABA','BISIKLET'])[1 + t.n % 5] AS arac
) a;

-- ---------------------------------------------------------------------
-- 3. Adresler: müşterinin kendi bölgesinde 1 veya 2 adres
-- ---------------------------------------------------------------------
CREATE TEMP TABLE t_adres (musteri_n INT, sira INT, adres_id INT, bolge_no INT, PRIMARY KEY (musteri_n, sira)) ON COMMIT DROP;
WITH yeni AS (
    INSERT INTO adres (musteri_id, baslik, il, ilce, mahalle, acik_adres)
    SELECT m.kullanici_id, CASE s.sira WHEN 1 THEN 'Ev' ELSE 'İş' END, b.il, b.ilce, 'Merkez Mah.',
           'Toplu Veri Sk. No: ' || m.n || '/' || s.sira
    FROM t_musteri m
    CROSS JOIN LATERAL generate_series(1, m.adres_sayisi) s(sira)
    JOIN t_bolge b ON b.bolge_no = m.bolge_no
    RETURNING adres_id, musteri_id, baslik
)
INSERT INTO t_adres (musteri_n, sira, adres_id, bolge_no)
SELECT m.n, CASE y.baslik WHEN 'Ev' THEN 1 ELSE 2 END, y.adres_id, m.bolge_no
FROM yeni y JOIN t_musteri m ON m.kullanici_id = y.musteri_id;

-- ---------------------------------------------------------------------
-- 4. İşletmeler (her bölgede ~19; dörtte biri market) ve ürünleri (işletme başına 25)
--    Kimlik telefondan geri okunur: telefon = '0' || (2120000000 + n).
-- ---------------------------------------------------------------------
CREATE TEMP TABLE t_isletme (n INT PRIMARY KEY, isletme_id INT, tur VARCHAR(10), il VARCHAR(40), il_sira INT) ON COMMIT DROP;
WITH yeni AS (
    INSERT INTO isletme (ad, tur, telefon, il, ilce, min_sepet_tutari)
    SELECT CASE WHEN g % 4 = 0
                THEN (ARRAY['Bereket','Doğal','Mahalle','Ekonomik','Taze'])[1 + g % 5] || ' Market ' || b.ilce || ' ' || g
                ELSE (ARRAY['Lezzet','Anadolu','Köşe','Şef','Mavi','Usta','Sofra','Keyif','Bereket','Gurme'])[1 + g % 10]
                     || ' ' || (ARRAY['Kebap','Pide','Burger','Döner','Mantı','Izgara','Pizza','Ev Yemekleri'])[1 + (g / 10) % 8]
                     || ' ' || b.ilce || ' ' || g
           END,
           CASE WHEN g % 4 = 0 THEN 'MARKET' ELSE 'RESTORAN' END,
           '0' || (2120000000 + g)::text,
           b.il, b.ilce,
           0   -- sentetik siparişler minimum sepet kuralıyla üretilmez; tutarsızlık olmasın
    FROM generate_series(1, 400) g
    JOIN t_bolge b ON b.bolge_no = 1 + g % 21
    RETURNING isletme_id, tur, il, telefon
)
INSERT INTO t_isletme (n, isletme_id, tur, il, il_sira)
SELECT telefon::bigint - 2120000000, isletme_id, tur, il,
       ROW_NUMBER() OVER (PARTITION BY il ORDER BY isletme_id)
FROM yeni;

CREATE TEMP TABLE t_il (il VARCHAR(40) PRIMARY KEY, say INT) ON COMMIT DROP;
INSERT INTO t_il SELECT il, COUNT(*) FROM t_isletme GROUP BY il;

CREATE TEMP TABLE t_urun (isletme_id INT, sira INT, urun_id INT, fiyat NUMERIC(8,2), PRIMARY KEY (isletme_id, sira)) ON COMMIT DROP;
WITH yeni AS (
    INSERT INTO urun (isletme_id, kategori_id, ad, fiyat, stok)
    SELECT i.isletme_id, k.kategori_id, s.ad,
           GREATEST(ROUND(s.fiyat * (0.85 + random() * 0.4) * 2) / 2, 5),   -- yarım liraya yuvarlı
           20 + floor(random() * 480)::int
    FROM t_isletme i
    JOIN t_sablon s ON s.tur = i.tur
    JOIN kategori k ON lower(k.ad) = lower(s.kategori)
    RETURNING urun_id, isletme_id, ad, fiyat
)
INSERT INTO t_urun (isletme_id, sira, urun_id, fiyat)
SELECT y.isletme_id, s.sira, y.urun_id, y.fiyat
FROM yeni y
JOIN t_isletme i ON i.isletme_id = y.isletme_id
JOIN t_sablon s ON s.tur = i.tur AND s.ad = y.ad;

-- ---------------------------------------------------------------------
-- 5. Kuponlar (ck_kupon_kod: büyük harf ve rakam)
-- ---------------------------------------------------------------------
CREATE TEMP TABLE t_kupon (n INT PRIMARY KEY, kupon_id INT, oran NUMERIC(5,2), min_tutar NUMERIC(8,2)) ON COMMIT DROP;
WITH yeni AS (
    INSERT INTO kupon (kod, indirim_orani, min_tutar, son_kullanma_tarihi, kullanim_limiti)
    SELECT 'TOPLU' || lpad(g::text, 2, '0'),
           (ARRAY[5, 10, 15, 20, 25, 30])[1 + g % 6],
           (ARRAY[0, 50, 100, 150])[1 + g % 4],
           DATE '2027-12-31',
           0   -- kalan hak sonda kullanım sayısına göre ayarlanır
    FROM generate_series(1, 40) g
    RETURNING kupon_id, kod, indirim_orani, min_tutar
)
INSERT INTO t_kupon SELECT substr(kod, 6)::int, kupon_id, indirim_orani, min_tutar FROM yeni;

-- ---------------------------------------------------------------------
-- 6. Siparişlerin iskeleti (henüz tabloya yazılmaz; önce kalemler ve tutarlar hesaplanır)
--    Son 300 sipariş aktif (son 1-3 saat): 100 HAZIRLANIYOR, 100 HAZIR, 100 YOLDA (her biri
--    farklı kuryede: kurye başına tek aktif teslimat). Diğerleri son 2 yıla yayılır:
--    %90 TESLIM_EDILDI, %10 IPTAL (%60'ı HAZIRLANIYOR'dan, %40'ı HAZIR'dan).
--    Zaman çizelgesi: hazır +5-25 dk, yola çıkış +1-10 dk, teslim +8-45 dk.
-- ---------------------------------------------------------------------
CREATE TEMP TABLE t_sip (
    siparis_id INT PRIMARY KEY, musteri_id INT, adres_id INT, isletme_id INT, kurye_id INT, kupon_n INT,
    durum VARCHAR(15), iptal_onceki VARCHAR(15), olusturma TIMESTAMP, hazir_t TIMESTAMP, yolda_t TIMESTAMP,
    teslim_t TIMESTAMP, iptal_t TIMESTAMP, yontem VARCHAR(15), n_kalem INT, urun_bas INT
) ON COMMIT DROP;

INSERT INTO t_sip
SELECT z.g, z.musteri_id, z.adres_id, z.isletme_id,
       CASE WHEN z.durum = 'TESLIM_EDILDI' THEN kd.kullanici_id
            WHEN z.durum = 'YOLDA' THEN ka.kullanici_id END,
       z.kupon_n, z.durum,
       CASE WHEN z.durum = 'IPTAL' THEN CASE WHEN z.r4 < 0.6 THEN 'HAZIRLANIYOR' ELSE 'HAZIR' END END,
       z.olusturma, z.hazir_t, z.yolda_t, z.yolda_t + (8 + z.r3 * 37) * INTERVAL '1 minute',
       CASE WHEN z.durum = 'IPTAL' THEN
            CASE WHEN z.r4 < 0.6 THEN z.olusturma + (1 + z.r2 * 4) * INTERVAL '1 minute'
                 ELSE z.hazir_t + (1 + z.r3 * 4) * INTERVAL '1 minute' END
       END,
       z.yontem, z.n_kalem, z.urun_bas
FROM (
    SELECT y.*,
           y.olusturma + (5 + y.r1 * 20) * INTERVAL '1 minute' AS hazir_t,
           y.olusturma + (5 + y.r1 * 20) * INTERVAL '1 minute' + (1 + y.r2 * 9) * INTERVAL '1 minute' AS yolda_t
    FROM (
        SELECT x.g, m.kullanici_id AS musteri_id, a.adres_id, i.isletme_id,
               CASE WHEN x.g > 249900 THEN 'YOLDA'
                    WHEN x.g > 249800 THEN 'HAZIR'
                    WHEN x.g > 249700 THEN 'HAZIRLANIYOR'
                    WHEN x.r_durum < 0.9 THEN 'TESLIM_EDILDI'
                    ELSE 'IPTAL' END AS durum,
               CASE WHEN x.g > 249700 THEN now() - INTERVAL '1 hour' - x.r_zaman * INTERVAL '2 hours'
                    ELSE now() - INTERVAL '2 days' - x.r_zaman * INTERVAL '728 days' END AS olusturma,
               CASE WHEN x.r_kupon < 0.15 THEN 1 + floor(x.r_kupon / 0.15 * 40)::int END AS kupon_n,
               CASE WHEN x.r_yontem < 0.6 THEN 'KREDI_KARTI' ELSE 'NAKIT' END AS yontem,
               x.r_kurye, x.r1, x.r2, x.r3, x.r4, x.n_kalem, x.urun_bas
        FROM (
            -- random() seçim listesinde: her satır için ayrı değer üretilir
            SELECT g, 1 + floor(random() * 20000)::int AS musteri_n,
                   CASE WHEN random() < 0.3 THEN 2 ELSE 1 END AS adres_sira,
                   random() AS r_isletme, random() AS r_zaman, random() AS r_durum, random() AS r_kurye,
                   random() AS r_kupon, random() AS r_yontem,
                   random() AS r1, random() AS r2, random() AS r3, random() AS r4,
                   1 + floor(random() * 4)::int AS n_kalem, floor(random() * 25)::int AS urun_bas
            FROM generate_series(1, 250000) g
        ) x
        JOIN t_musteri m ON m.n = x.musteri_n
        JOIN t_adres a   ON a.musteri_n = m.n AND a.sira = LEAST(x.adres_sira, m.adres_sayisi)
        JOIN t_bolge b   ON b.bolge_no = a.bolge_no
        JOIN t_il il     ON il.il = b.il
        JOIN t_isletme i ON i.il = b.il AND i.il_sira = 1 + floor(x.r_isletme * il.say)::int   -- aynı ildeki işletme
    ) y
) z
LEFT JOIN t_kurye kd ON kd.n = 1 + floor(z.r_kurye * 300)::int
LEFT JOIN t_kurye ka ON ka.n = z.g - 249900;

-- Kalemler: işletmenin 25 ürününden farklı olanlar ((baş + 7k) mod 25; 7 ile 25 aralarında asal)
CREATE TEMP TABLE t_kalem (siparis_id INT, urun_id INT, adet INT, birim_fiyat NUMERIC(8,2)) ON COMMIT DROP;
INSERT INTO t_kalem
SELECT s.siparis_id, u.urun_id, 1 + floor(random() * 3)::int, u.fiyat
FROM t_sip s
CROSS JOIN LATERAL generate_series(0, s.n_kalem - 1) k
JOIN t_urun u ON u.isletme_id = s.isletme_id AND u.sira = (s.urun_bas + k * 7) % 25;

CREATE TEMP TABLE t_toplam ON COMMIT DROP AS
SELECT siparis_id, SUM(adet * birim_fiyat) AS ara_toplam FROM t_kalem GROUP BY siparis_id;

-- ---------------------------------------------------------------------
-- 7. Asıl tablolar: sipariş, kalem, ödeme, durum logu, yorum
-- ---------------------------------------------------------------------
-- Kupon yalnız alt tutar sağlanıyorsa uygulanır; indirim rapor 3.7 formülüyle hesaplanır
INSERT INTO siparis (siparis_id, musteri_id, adres_id, isletme_id, kurye_id, kupon_id, durum,
                     ara_toplam, indirim_tutari, toplam_tutar, olusturma_zamani, teslim_zamani)
SELECT s.siparis_id, s.musteri_id, s.adres_id, s.isletme_id, s.kurye_id, k.kupon_id, s.durum,
       t.ara_toplam, d.indirim, t.ara_toplam - d.indirim, s.olusturma,
       CASE WHEN s.durum = 'TESLIM_EDILDI' THEN s.teslim_t END
FROM t_sip s
JOIN t_toplam t ON t.siparis_id = s.siparis_id
LEFT JOIN t_kupon k ON k.n = s.kupon_n AND t.ara_toplam >= k.min_tutar
CROSS JOIN LATERAL (SELECT COALESCE(ROUND(t.ara_toplam * k.oran / 100, 2), 0) AS indirim) d
ORDER BY s.siparis_id;

-- Kimlikler açıkça verildi; seri sayacı uygulamanın sonraki siparişi için ilerletilir
SELECT setval('siparis_siparis_id_seq', (SELECT MAX(siparis_id) FROM siparis));

INSERT INTO siparis_kalemi (siparis_id, urun_id, adet, birim_fiyat)
SELECT siparis_id, urun_id, adet, birim_fiyat FROM t_kalem ORDER BY siparis_id, urun_id;

-- Ödeme (rapor 3.8, 6.2): kart sipariş anında BASARILI (iptalde IADE, ilk zaman korunur);
-- nakit teslimde BASARILI, iptalde BASARISIZ, aktif siparişte BEKLIYOR.
INSERT INTO odeme (siparis_id, yontem, tutar, durum, odeme_zamani)
SELECT s.siparis_id, ts.yontem, s.toplam_tutar,
       CASE WHEN ts.yontem = 'KREDI_KARTI' THEN CASE WHEN s.durum = 'IPTAL' THEN 'IADE' ELSE 'BASARILI' END
            WHEN s.durum = 'TESLIM_EDILDI' THEN 'BASARILI'
            WHEN s.durum = 'IPTAL' THEN 'BASARISIZ'
            ELSE 'BEKLIYOR' END,
       CASE WHEN ts.yontem = 'KREDI_KARTI' THEN s.olusturma_zamani
            WHEN s.durum = 'TESLIM_EDILDI' THEN s.teslim_zamani END
FROM siparis s
JOIN t_sip ts ON ts.siparis_id = s.siparis_id
ORDER BY s.siparis_id;

-- Durum logu: siparişin gerçekten geçtiği her adım; log_id zaman sırasıyla artar
INSERT INTO siparis_durum_log (siparis_id, eski_durum, yeni_durum, degisim_zamani)
SELECT l.siparis_id, l.eski, l.yeni, l.zaman
FROM (
    SELECT siparis_id, CAST(NULL AS VARCHAR(15)) AS eski, 'HAZIRLANIYOR' AS yeni, olusturma AS zaman, 1 AS adim
    FROM t_sip
    UNION ALL
    SELECT siparis_id, 'HAZIRLANIYOR', 'HAZIR', hazir_t, 2 FROM t_sip
    WHERE durum IN ('HAZIR', 'YOLDA', 'TESLIM_EDILDI') OR (durum = 'IPTAL' AND iptal_onceki = 'HAZIR')
    UNION ALL
    SELECT siparis_id, 'HAZIR', 'YOLDA', yolda_t, 3 FROM t_sip WHERE durum IN ('YOLDA', 'TESLIM_EDILDI')
    UNION ALL
    SELECT siparis_id, 'YOLDA', 'TESLIM_EDILDI', teslim_t, 4 FROM t_sip WHERE durum = 'TESLIM_EDILDI'
    UNION ALL
    SELECT siparis_id, iptal_onceki, 'IPTAL', iptal_t, 5 FROM t_sip WHERE durum = 'IPTAL'
) l
ORDER BY l.siparis_id, l.adim;

-- Teslim edilen siparişlerin ~%30'una yorum (puan dağılımı 4-5 ağırlıklı)
INSERT INTO yorum (siparis_id, puan, metin, tarih)
SELECT x.siparis_id, x.puan,
       CASE WHEN x.r_metin < 0.5 THEN NULL
            ELSE (ARRAY['Çok kötüydü, soğuk geldi.', 'Geç geldi, lezzet idare eder.', 'Fena değil.',
                        'Lezzetliydi, teşekkürler.', 'Harika, sıcak ve hızlı geldi!'])[x.puan] END,
       x.teslim_zamani + (1 + x.r_zaman * 40) * INTERVAL '1 hour'
FROM (
    SELECT p.*,
           CASE WHEN p.r_puan < 0.05 THEN 1 WHEN p.r_puan < 0.12 THEN 2 WHEN p.r_puan < 0.30 THEN 3
                WHEN p.r_puan < 0.65 THEN 4 ELSE 5 END AS puan
    FROM (
        SELECT s.siparis_id, s.teslim_zamani,
               random() AS r_puan, random() AS r_metin, random() AS r_zaman, random() AS r_sec
        FROM siparis s
        WHERE s.durum = 'TESLIM_EDILDI'
    ) p
) x
WHERE x.r_sec < 0.3
ORDER BY x.siparis_id;

-- Planlayıcı istatistikleri burada, transaction'ın İÇİNDE toplanır. Toplanmazsa tablolar hâlâ
-- "neredeyse boş" sanılır ve aşağıdaki güncelleme/doğrulama sorguları 250 bin satırlık tabloları
-- iç içe döngüyle birleştiren planlar seçer (yerel denemede doğrulama bloğu 12 dakikada bitmedi).
-- ANALYZE, VACUUM'dan farklı olarak transaction bloğunda çalışabilir.
ANALYZE kullanici, musteri, kurye, adres, isletme, urun, kupon, siparis, siparis_kalemi, odeme,
        siparis_durum_log, yorum;

-- ---------------------------------------------------------------------
-- 8. Türetilen alanlar: sadakat puanı (rapor 6.2), kurye çalışma durumu, kupon kalan hakkı
-- ---------------------------------------------------------------------
UPDATE musteri m
SET sadakat_puani = x.puan
FROM (
    SELECT musteri_id, SUM(floor(toplam_tutar / 20))::int AS puan
    FROM siparis WHERE durum = 'TESLIM_EDILDI' GROUP BY musteri_id
) x
WHERE m.kullanici_id = x.musteri_id;

UPDATE kurye k
SET calisma_durumu = CASE
        WHEN EXISTS (SELECT 1 FROM siparis s WHERE s.kurye_id = k.kullanici_id AND s.durum IN ('HAZIR', 'YOLDA')) THEN 'MESGUL'
        WHEN t.n % 2 = 0 THEN 'MUSAIT'
        ELSE 'PASIF' END
FROM t_kurye t
WHERE t.kullanici_id = k.kullanici_id;

-- kullanim_limiti KALAN haktır: başlangıç 1500 kabul edilip iptal edilmemiş kullanımlar düşülür
UPDATE kupon k
SET kullanim_limiti = GREATEST(0, 1500 - COALESCE(
        (SELECT COUNT(*) FROM siparis s WHERE s.kupon_id = k.kupon_id AND s.durum <> 'IPTAL'), 0))
FROM t_kupon t
WHERE t.kupon_id = k.kupon_id;

ALTER TABLE kullanici      ENABLE TRIGGER USER;
ALTER TABLE musteri        ENABLE TRIGGER USER;
ALTER TABLE kurye          ENABLE TRIGGER USER;
ALTER TABLE admin          ENABLE TRIGGER USER;
ALTER TABLE adres          ENABLE TRIGGER USER;
ALTER TABLE urun           ENABLE TRIGGER USER;
ALTER TABLE siparis        ENABLE TRIGGER USER;
ALTER TABLE siparis_kalemi ENABLE TRIGGER USER;
ALTER TABLE odeme          ENABLE TRIGGER USER;
ALTER TABLE yorum          ENABLE TRIGGER USER;

-- ---------------------------------------------------------------------
-- 9. Doğrulama: kapalı tetikleyicilerin kuralları toplu sorgularla (bozuksa her şey geri alınır)
-- ---------------------------------------------------------------------
DO $$
DECLARE
    v BIGINT;
BEGIN
    -- 5.1 ISA: her kullanıcının rolüne uyan tam bir alt sınıf satırı
    SELECT COUNT(*) INTO v
    FROM kullanici k
    LEFT JOIN musteri m ON m.kullanici_id = k.kullanici_id
    LEFT JOIN kurye c   ON c.kullanici_id = k.kullanici_id
    LEFT JOIN admin a   ON a.kullanici_id = k.kullanici_id
    WHERE (m.kullanici_id IS NOT NULL)::int + (c.kullanici_id IS NOT NULL)::int + (a.kullanici_id IS NOT NULL)::int <> 1
       OR (k.rol = 'MUSTERI' AND m.kullanici_id IS NULL)
       OR (k.rol = 'KURYE' AND c.kullanici_id IS NULL)
       OR (k.rol = 'ADMIN' AND a.kullanici_id IS NULL);
    IF v > 0 THEN RAISE EXCEPTION 'DOGRULAMA ISA: % kullanıcı', v; END IF;

    -- 5.2 Sipariş bütünlüğü (chk_siparis): ≥1 kalem, ara_toplam = kalem toplamı, ürünler aynı
    -- işletmeden, tam bir ödeme ve tutarı toplam_tutar, ≥1 log
    WITH kalem AS (
        SELECT k.siparis_id, COUNT(*) AS n, SUM(k.adet * k.birim_fiyat) AS toplam,
               BOOL_OR(u.isletme_id <> s.isletme_id) AS yabanci
        FROM siparis_kalemi k
        JOIN urun u    ON u.urun_id = k.urun_id
        JOIN siparis s ON s.siparis_id = k.siparis_id
        GROUP BY k.siparis_id
    ), od AS (
        SELECT siparis_id, COUNT(*) AS n, MAX(tutar) AS tutar FROM odeme GROUP BY siparis_id
    ), lg AS (
        SELECT siparis_id, COUNT(*) AS n FROM siparis_durum_log GROUP BY siparis_id
    )
    SELECT COUNT(*) INTO v
    FROM siparis s
    LEFT JOIN kalem ON kalem.siparis_id = s.siparis_id
    LEFT JOIN od    ON od.siparis_id = s.siparis_id
    LEFT JOIN lg    ON lg.siparis_id = s.siparis_id
    WHERE kalem.n IS NULL OR kalem.toplam <> s.ara_toplam OR kalem.yabanci
       OR od.n IS DISTINCT FROM 1 OR od.tutar <> s.toplam_tutar OR lg.n IS NULL;
    IF v > 0 THEN RAISE EXCEPTION 'DOGRULAMA SIPARIS: % sipariş', v; END IF;

    -- Log zinciri (rapor 3.9): ilk log NULL'dan, sonrakiler önceki yeni_durum'dan; zaman geri gitmez
    SELECT COUNT(*) INTO v
    FROM (
        SELECT l.eski_durum, l.degisim_zamani,
               ROW_NUMBER()               OVER w AS rn,
               LAG(l.yeni_durum)          OVER w AS onceki_durum,
               LAG(l.degisim_zamani)      OVER w AS onceki_zaman
        FROM siparis_durum_log l
        WINDOW w AS (PARTITION BY l.siparis_id ORDER BY l.log_id)
    ) x
    WHERE (x.rn = 1 AND x.eski_durum IS NOT NULL)
       OR (x.rn > 1 AND x.eski_durum IS DISTINCT FROM x.onceki_durum)
       OR x.degisim_zamani < x.onceki_zaman;
    IF v > 0 THEN RAISE EXCEPTION 'DOGRULAMA LOG ZINCIRI: % log', v; END IF;

    -- Son log siparişin durumuyla aynı
    SELECT COUNT(*) INTO v
    FROM siparis s
    JOIN LATERAL (
        SELECT l.yeni_durum FROM siparis_durum_log l
        WHERE l.siparis_id = s.siparis_id ORDER BY l.log_id DESC LIMIT 1
    ) son ON TRUE
    WHERE son.yeni_durum <> s.durum;
    IF v > 0 THEN RAISE EXCEPTION 'DOGRULAMA SON LOG: % sipariş', v; END IF;

    -- trg_yorum_koru: yorum yalnız teslim edilmiş siparişte
    SELECT COUNT(*) INTO v FROM yorum y JOIN siparis s ON s.siparis_id = y.siparis_id WHERE s.durum <> 'TESLIM_EDILDI';
    IF v > 0 THEN RAISE EXCEPTION 'DOGRULAMA YORUM: % yorum', v; END IF;

    -- Kurye başına en fazla bir aktif teslimat (rapor 5.3); aktif teslimatı olan kurye MESGUL
    SELECT COUNT(*) INTO v FROM (
        SELECT kurye_id FROM siparis WHERE durum IN ('HAZIR', 'YOLDA') AND kurye_id IS NOT NULL
        GROUP BY kurye_id HAVING COUNT(*) > 1
    ) x;
    IF v > 0 THEN RAISE EXCEPTION 'DOGRULAMA KURYE: % kurye birden fazla aktif teslimatta', v; END IF;
END;
$$;

COMMIT;

-- Planlayıcı istatistikleri (EXPLAIN karşılaştırmaları doğru tahminlerle yapılsın)
ANALYZE;

-- Özet: SQL Editor yalnız son sorgunun sonucunu gösterir
SELECT t.tablo, t.satir, pg_size_pretty(pg_total_relation_size(t.tablo::regclass)) AS boyut_indeksler_dahil
FROM (VALUES
    ('kullanici', (SELECT COUNT(*) FROM kullanici)),
    ('adres', (SELECT COUNT(*) FROM adres)),
    ('isletme', (SELECT COUNT(*) FROM isletme)),
    ('urun', (SELECT COUNT(*) FROM urun)),
    ('kupon', (SELECT COUNT(*) FROM kupon)),
    ('siparis', (SELECT COUNT(*) FROM siparis)),
    ('siparis_kalemi', (SELECT COUNT(*) FROM siparis_kalemi)),
    ('odeme', (SELECT COUNT(*) FROM odeme)),
    ('siparis_durum_log', (SELECT COUNT(*) FROM siparis_durum_log)),
    ('yorum', (SELECT COUNT(*) FROM yorum))
) AS t(tablo, satir)
UNION ALL
SELECT 'TOPLAM (veritabanı)', NULL, pg_size_pretty(pg_database_size(current_database()));
