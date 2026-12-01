-- Örnek kuponlar: sepet ve sipariş onayında kupon kurallarını elle denemek için.
-- Supabase SQL Editor'da çalıştırılır. Tekrar çalıştırmak zararsızdır (ON CONFLICT (kod)).
-- Not: kullanim_limiti KALAN hak sayısıdır; denemelerde azalır. Yeniden doldurmak için:
--   UPDATE kupon SET kullanim_limiti = 1000 WHERE kod = 'HOSGELDIN10';
-- Admin kupon ekranı ileride bu kayıtları yönetecek.

INSERT INTO kupon (kod, indirim_orani, min_tutar, son_kullanma_tarihi, kullanim_limiti, aktif_mi) VALUES
    ('HOSGELDIN10', 10.00, 100.00, DATE '2027-12-31', 1000, TRUE),   -- geçerli, %10, min 100 TL
    ('YUZDE25',     25.00, 300.00, DATE '2027-12-31',    3, TRUE),   -- geçerli, min 300 TL, 3 hak
    ('BEDAVA',     100.00,   0.00, DATE '2027-12-31',    1, TRUE),   -- %100 (rapor: 100.00 desteklenir), tek hak
    ('BITTI',       15.00,   0.00, DATE '2027-12-31',    0, TRUE),   -- hakkı kalmamış -> KUPON_TUKENDI
    ('ESKIKUPON',   20.00,   0.00, DATE '2026-01-31',  100, TRUE),   -- süresi dolmuş -> KUPON_SURESI_DOLMUS
    ('KAPALI',      30.00,   0.00, DATE '2027-12-31',  100, FALSE)   -- pasif -> KUPON_GECERSIZ
ON CONFLICT (kod) DO NOTHING;

SELECT kod, indirim_orani, min_tutar, son_kullanma_tarihi, kullanim_limiti, aktif_mi
FROM kupon ORDER BY kod;
