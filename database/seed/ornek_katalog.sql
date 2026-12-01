-- Örnek katalog: elle deneme için birkaç işletme, kategori ve ürün.
-- Supabase SQL Editor'da çalıştırılır. Tekrar çalıştırmak zararsızdır: var olan kayıt
-- yeniden eklenmez (kategori ON CONFLICT, işletme ve ürün NOT EXISTS ile).
-- Final'deki büyük sentetik veri (rapor 7.1) bundan ayrı üretilecektir.
--
-- Bilinçli olarak eklenen durumlar:
--   * Farklı il/ilçe ve tür: filtre denemesi (il/ilçe yazımı app/data/il_ilce.json ile aynı)
--   * "Karşıyaka Dönercisi" pasif: müşteri listesinde ve aramada görünmemeli
--   * Stoğu 0 ürün ("Tükendi"), stoğu 5 ve altı ürün ("Son N adet"), pasif ürün (görünmemeli)
--   * Puan yok: sipariş/yorum eklenmez, tüm işletmeler "Henüz değerlendirme yok" gösterir

BEGIN;

-- Hedefsiz ON CONFLICT DO NOTHING: hem UNIQUE (ad) hem uq_kategori_ad_kucuk (lower(ad))
-- çakışmasında satırı atlar. "pizza" adlı bir kategori zaten varsa "Pizza" eklenmez.
INSERT INTO kategori (ad) VALUES
    ('Pizza'), ('Burger'), ('Kebap'), ('Tatlı'), ('İçecek'), ('Atıştırmalık'),
    ('Süt Ürünleri'), ('Meyve ve Sebze'), ('Temel Gıda'), ('Şarküteri')
ON CONFLICT DO NOTHING;

INSERT INTO isletme (ad, tur, telefon, il, ilce, min_sepet_tutari, aktif_mi)
SELECT v.ad, v.tur, v.telefon, v.il, v.ilce, v.min_sepet, v.aktif
FROM (VALUES
    ('Napoli Pizzacısı',     'RESTORAN', '03124261010'::varchar, 'Ankara',   'Çankaya',     150.00, TRUE),
    ('Burger Durağı',        'RESTORAN', '03124262020',          'Ankara',   'Çankaya',     120.00, TRUE),
    ('Ocakbaşı Hasan Usta',  'RESTORAN', '03123583030',          'Ankara',   'Keçiören',    200.00, TRUE),
    ('Mahalle Market',       'MARKET',   NULL,                   'Ankara',   'Çankaya',       0.00, TRUE),
    ('Yenimahalle Bakkalı',  'MARKET',   '03123974040',          'Ankara',   'Yenimahalle',  50.00, TRUE),
    ('Tatlıcı Safa',         'RESTORAN', '02163365050',          'İstanbul', 'Kadıköy',     100.00, TRUE),
    ('Kadıköy Şarküteri',    'MARKET',   '02163366060',          'İstanbul', 'Kadıköy',       0.00, TRUE),
    ('Karşıyaka Dönercisi',  'RESTORAN', '02323687070',          'İzmir',    'Karşıyaka',    80.00, FALSE)
) AS v(ad, tur, telefon, il, ilce, min_sepet, aktif)
WHERE NOT EXISTS (
    SELECT 1 FROM isletme i WHERE i.ad = v.ad AND i.il = v.il AND i.ilce = v.ilce
);

-- Ürünler işletme ve kategori ADIYLA bağlanır (kimlikler veritabanına göre değişir).
-- Kategori karşılaştırması lower() ile: elle "pizza" diye açılmış kategoriye de bağlanır.
INSERT INTO urun (isletme_id, kategori_id, ad, fiyat, stok, aktif_mi)
SELECT i.isletme_id, k.kategori_id, v.urun, v.fiyat, v.stok, v.aktif
FROM (VALUES
    ('Napoli Pizzacısı',    'Pizza',          'Margarita',              185.00,  30, TRUE),
    ('Napoli Pizzacısı',    'Pizza',          'Karışık Pizza',          235.00,  25, TRUE),
    ('Napoli Pizzacısı',    'Pizza',          'Sucuklu Pizza',          215.00,   0, TRUE),   -- Tükendi
    ('Napoli Pizzacısı',    'İçecek',         'Ayran 300 ml',            30.00,  50, TRUE),
    ('Napoli Pizzacısı',    'İçecek',         'Kola 330 ml',             45.00,   4, TRUE),   -- Son 4 adet
    ('Napoli Pizzacısı',    'Pizza',          'Eski Menü Pizza',        150.00,  10, FALSE),  -- pasif
    ('Burger Durağı',       'Burger',         'Klasik Burger',          210.00,  40, TRUE),
    ('Burger Durağı',       'Burger',         'Cheeseburger',           230.00,  35, TRUE),
    ('Burger Durağı',       'Atıştırmalık',   'Patates Kızartması',      75.50,  60, TRUE),
    ('Burger Durağı',       'İçecek',         'Limonata',                55.00,  20, TRUE),
    ('Ocakbaşı Hasan Usta', 'Kebap',          'Adana Kebap',            320.00,  20, TRUE),
    ('Ocakbaşı Hasan Usta', 'Kebap',          'Urfa Kebap',             320.00,  20, TRUE),
    ('Ocakbaşı Hasan Usta', 'Kebap',          'Beyti',                  360.00,   3, TRUE),   -- Son 3 adet
    ('Ocakbaşı Hasan Usta', 'Tatlı',          'Künefe',                 140.00,  15, TRUE),
    ('Ocakbaşı Hasan Usta', 'İçecek',         'Şalgam 300 ml',           35.00,  30, TRUE),
    ('Mahalle Market',      'Süt Ürünleri',   'Süt 1 L',                 42.50, 100, TRUE),
    ('Mahalle Market',      'Süt Ürünleri',   'Beyaz Peynir 500 g',     165.00,  25, TRUE),
    ('Mahalle Market',      'Temel Gıda',     'Ekmek',                   15.00, 200, TRUE),
    ('Mahalle Market',      'Temel Gıda',     'Pirinç 1 kg',             89.90,  40, TRUE),
    ('Mahalle Market',      'Meyve ve Sebze', 'Domates 1 kg',            39.90,  60, TRUE),
    ('Mahalle Market',      'Atıştırmalık',   'Cips Büyük Boy',          59.90,   0, TRUE),   -- Tükendi
    ('Mahalle Market',      'İçecek',         'Su 5 L',                  45.00,  80, TRUE),
    ('Yenimahalle Bakkalı', 'Temel Gıda',     'Ekmek',                   15.00, 100, TRUE),
    ('Yenimahalle Bakkalı', 'Süt Ürünleri',   'Yoğurt 1 kg',             75.00,  20, TRUE),
    ('Yenimahalle Bakkalı', 'İçecek',         'Ayran 1 L',               40.00,  30, TRUE),
    ('Tatlıcı Safa',        'Tatlı',          'Fıstıklı Baklava (porsiyon)', 260.00, 30, TRUE),
    ('Tatlıcı Safa',        'Tatlı',          'Sütlaç',                  95.00,  25, TRUE),
    ('Tatlıcı Safa',        'İçecek',         'Türk Kahvesi',            70.00,  50, TRUE),
    ('Kadıköy Şarküteri',   'Şarküteri',      'Kaşar Peyniri 250 g',    145.00,  30, TRUE),
    ('Kadıköy Şarküteri',   'Şarküteri',      'Pastırma 100 g',         210.00,   5, TRUE),   -- Son 5 adet
    ('Kadıköy Şarküteri',   'Süt Ürünleri',   'Tereyağı 250 g',         155.00,  20, TRUE),
    ('Karşıyaka Dönercisi', 'Kebap',          'Tavuk Döner Dürüm',      140.00,  50, TRUE)    -- işletme pasif
) AS v(isletme, kategori, urun, fiyat, stok, aktif)
JOIN isletme  i ON i.ad = v.isletme
JOIN kategori k ON lower(k.ad) = lower(v.kategori)
WHERE NOT EXISTS (
    SELECT 1 FROM urun u WHERE u.isletme_id = i.isletme_id AND u.ad = v.urun
);

COMMIT;

-- Kontrol: işletme başına aktif ürün sayısı
SELECT i.ad, i.il, i.ilce, i.tur, i.aktif_mi, COUNT(u.urun_id) FILTER (WHERE u.aktif_mi) AS aktif_urun
FROM isletme i
LEFT JOIN urun u ON u.isletme_id = i.isletme_id
GROUP BY i.isletme_id
ORDER BY i.il, i.ilce, i.ad;
