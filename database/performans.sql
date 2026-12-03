-- =====================================================================
-- HızlıSepet - Rapor sorgularının indeksli/indekssiz performans karşılaştırması (rapor 7.1)
--
-- NEREDE: toplu veri yüklenmiş performans veritabanında (önce schema.sql, sonra
-- seed/toplu_veri.sql). Koruma: 100.000'den az sipariş varsa script durur.
--
-- Ne ölçülür: beş rapor sorgusu (backend/app/routers/admin_rapor.py ile birebir aynı metin;
-- :parametreler literal değerle doldurulur, uygulamadaki bağlı parametre gibi) iki dönemde:
--   genis = son 365 gün, dar = son 30 gün
-- dört senaryoda:
--   A_mevcut     : schema.sql'deki indeksler
--   B_indekssiz  : rapor 7.1 aday indekslerinin hepsi kaldırılmış (PK/UNIQUE kısıt indeksleri kalır)
--   C_durum_zaman: A + siparis (durum, olusturma_zamani)
--   D_kismi      : A + siparis (olusturma_zamani) WHERE durum = 'TESLIM_EDILDI'
-- Her ölçüm: 1 ısınma + 3 kez EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON); medyan ve en kısa süre.
--
-- B/C/D senaryoları alt transaction içinde çalışır ve sonunda geri alınır: script bitince
-- indeksler başladığı gibidir. Sonuçlar PL/pgSQL değişkeninde tutulduğu için geri almadan
-- etkilenmez. Süre: birkaç dakika (160 sorgu çalıştırması).
--
-- Sonuç: son SELECT, sorgu ve dönem başına dört senaryonun medyan süresini, kullanılan
-- indeksleri ve tam tarama (Seq Scan) yapılan tabloları gösterir. Tam planlar "plan" sütunundadır
-- (JSON). Rapor için metin planı gerekirse ilgili sorgu tek başına EXPLAIN (ANALYZE, BUFFERS) ile
-- çalıştırılır.
-- Not: Süreler makineye ve önbelleğe bağlıdır; karşılaştırma aynı oturumda, aynı veriyle yapılır.
-- =====================================================================

SET statement_timeout = 0;

DO $$
BEGIN
    IF (SELECT COUNT(*) FROM siparis) < 100000 THEN
        RAISE EXCEPTION 'PERFORMANS: en az 100.000 sipariş gerekli. Önce seed/toplu_veri.sql; ortak veritabanında çalıştırılmaz.';
    END IF;
END;
$$;

-- Aynı oturumda tekrar çalıştırılabilsin
DROP TABLE IF EXISTS pg_temp.perf_sorgu, pg_temp.performans_olcum;

-- Ölçülecek sorgular. %1$L = dönem başı, %2$L = dönem sonu (ertesi gün 00:00), %3$L = başlangıç ayı
CREATE TEMP TABLE perf_sorgu (sira INT PRIMARY KEY, ad TEXT, sql TEXT) ON COMMIT PRESERVE ROWS;
INSERT INTO perf_sorgu (sira, ad, sql) VALUES
(1, 'isletme_ciro', $q$
SELECT i.isletme_id, i.ad AS isletme_adi, i.tur, i.il, i.ilce,
       COUNT(*)               AS siparis_sayisi,
       SUM(o.tutar)           AS ciro,
       ROUND(AVG(o.tutar), 2) AS ortalama_sepet,
       ROUND(SUM(o.tutar) - (
           SELECT AVG(t.isletme_cirosu)
           FROM (
               SELECT SUM(o2.tutar) AS isletme_cirosu
               FROM siparis s2
               JOIN odeme o2 ON o2.siparis_id = s2.siparis_id
               WHERE s2.durum = 'TESLIM_EDILDI' AND o2.durum = 'BASARILI'
                 AND s2.olusturma_zamani >= %1$L AND s2.olusturma_zamani < %2$L
               GROUP BY s2.isletme_id
           ) t
       ), 2) AS ortalamadan_fark
FROM isletme i
JOIN siparis s ON s.isletme_id = i.isletme_id
JOIN odeme o   ON o.siparis_id = s.siparis_id
WHERE s.durum = 'TESLIM_EDILDI' AND o.durum = 'BASARILI'
  AND s.olusturma_zamani >= %1$L AND s.olusturma_zamani < %2$L
GROUP BY i.isletme_id, i.ad, i.tur, i.il, i.ilce
HAVING COUNT(*) >= 1
ORDER BY ciro DESC, i.isletme_id
LIMIT 100
$q$),
(2, 'urun_siralama', $q$
SELECT r.il, r.ilce, r.sira, r.urun_id, r.urun_adi, r.isletme_adi, r.kategori,
       r.toplam_adet, r.toplam_tutar
FROM (
    SELECT t.*,
           DENSE_RANK() OVER (PARTITION BY t.il, t.ilce ORDER BY t.toplam_adet DESC) AS sira
    FROM (
        SELECT a.il, a.ilce, u.urun_id, u.ad AS urun_adi, i.ad AS isletme_adi, k.ad AS kategori,
               SUM(sk.adet)                  AS toplam_adet,
               SUM(sk.adet * sk.birim_fiyat) AS toplam_tutar
        FROM siparis s
        JOIN adres a           ON a.adres_id = s.adres_id AND a.musteri_id = s.musteri_id
        JOIN siparis_kalemi sk ON sk.siparis_id = s.siparis_id
        JOIN urun u            ON u.urun_id = sk.urun_id
        JOIN kategori k        ON k.kategori_id = u.kategori_id
        JOIN isletme i         ON i.isletme_id = u.isletme_id
        WHERE s.durum = 'TESLIM_EDILDI'
          AND s.olusturma_zamani >= %1$L AND s.olusturma_zamani < %2$L

        GROUP BY a.il, a.ilce, u.urun_id, u.ad, i.ad, k.ad
    ) t
) r
WHERE r.sira <= 3
ORDER BY r.il, r.ilce, r.sira, r.toplam_tutar DESC, r.urun_id
LIMIT 500
$q$),
(3, 'kurye_performans', $q$
SELECT kr.kullanici_id AS kurye_id, ku.ad || ' ' || ku.soyad AS kurye_adi, kr.arac_tipi,
       COUNT(*) AS teslimat_sayisi,
       ROUND(AVG(EXTRACT(EPOCH FROM (s.teslim_zamani - y.yolda_zamani)) / 60), 1) AS ortalama_sure_dk,
       ROUND(MIN(EXTRACT(EPOCH FROM (s.teslim_zamani - y.yolda_zamani)) / 60), 1) AS en_kisa_sure_dk,
       ROUND(MAX(EXTRACT(EPOCH FROM (s.teslim_zamani - y.yolda_zamani)) / 60), 1) AS en_uzun_sure_dk,
       SUM(s.toplam_tutar) AS tasinan_tutar
FROM siparis s
JOIN kurye kr     ON kr.kullanici_id = s.kurye_id
JOIN kullanici ku ON ku.kullanici_id = kr.kullanici_id
JOIN LATERAL (
    SELECT l.degisim_zamani AS yolda_zamani
    FROM siparis_durum_log l
    WHERE l.siparis_id = s.siparis_id AND l.yeni_durum = 'YOLDA'
    ORDER BY l.degisim_zamani DESC, l.log_id DESC
    LIMIT 1
) y ON TRUE
WHERE s.durum = 'TESLIM_EDILDI'
  AND s.olusturma_zamani >= %1$L AND s.olusturma_zamani < %2$L
GROUP BY kr.kullanici_id, ku.ad, ku.soyad, kr.arac_tipi
HAVING COUNT(*) >= 1
ORDER BY teslimat_sayisi DESC, ortalama_sure_dk ASC NULLS LAST, kr.kullanici_id
LIMIT 100
$q$),
(4, 'musteri_harcama', $q$
WITH aylik AS (
    SELECT s.musteri_id,
           CAST(date_trunc('month', s.olusturma_zamani) AS date) AS ay,
           COUNT(*)     AS siparis_sayisi,
           SUM(o.tutar) AS harcama
    FROM siparis s
    JOIN odeme o ON o.siparis_id = s.siparis_id
    WHERE s.durum = 'TESLIM_EDILDI' AND o.durum = 'BASARILI'
      AND s.olusturma_zamani >= %1$L AND s.olusturma_zamani < %2$L
    GROUP BY s.musteri_id, CAST(date_trunc('month', s.olusturma_zamani) AS date)
),
en_cok AS (
    SELECT musteri_id, SUM(harcama) AS donem_toplami
    FROM aylik
    GROUP BY musteri_id
    ORDER BY donem_toplami DESC, musteri_id
    LIMIT 10
)
SELECT m.kullanici_id AS musteri_id, ku.ad || ' ' || ku.soyad AS musteri_adi,
       e.donem_toplami, a.ay, a.siparis_sayisi, a.harcama,
       CASE
           WHEN LAG(a.ay) OVER w = CAST(a.ay - INTERVAL '1 month' AS date) THEN LAG(a.harcama) OVER w
           WHEN a.ay > %3$L THEN 0
       END AS onceki_ay_harcama
FROM aylik a
JOIN en_cok e     ON e.musteri_id = a.musteri_id
JOIN musteri m    ON m.kullanici_id = a.musteri_id
JOIN kullanici ku ON ku.kullanici_id = m.kullanici_id
WINDOW w AS (PARTITION BY a.musteri_id ORDER BY a.ay)
ORDER BY e.donem_toplami DESC, a.musteri_id, a.ay
$q$),
(5, 'kupon_etkinligi', $q$
SELECT k.kupon_id, k.kod, k.indirim_orani,
       COUNT(*)                     AS kullanim_sayisi,
       SUM(s.ara_toplam)            AS brut_tutar,
       SUM(s.indirim_tutari)        AS toplam_indirim,
       SUM(o.tutar)                 AS net_ciro,
       ROUND(AVG(s.ara_toplam), 2)  AS ortalama_sepet,
       (
           SELECT ROUND(AVG(s2.ara_toplam), 2)
           FROM siparis s2
           JOIN odeme o2 ON o2.siparis_id = s2.siparis_id
           WHERE s2.kupon_id IS NULL
             AND s2.durum = 'TESLIM_EDILDI' AND o2.durum = 'BASARILI'
             AND s2.olusturma_zamani >= %1$L AND s2.olusturma_zamani < %2$L
       ) AS kuponsuz_ortalama_sepet
FROM kupon k
JOIN siparis s ON s.kupon_id = k.kupon_id
JOIN odeme o   ON o.siparis_id = s.siparis_id
WHERE s.durum = 'TESLIM_EDILDI' AND o.durum = 'BASARILI'
  AND s.olusturma_zamani >= %1$L AND s.olusturma_zamani < %2$L
GROUP BY k.kupon_id, k.kod, k.indirim_orani
HAVING COUNT(*) >= 1
ORDER BY net_ciro DESC, k.kupon_id
$q$);

-- Bir sorguyu ölçer: 1 ısınma + 3 ölçüm. Planın son halinden indeks ve tam tarama bilgisi çıkarılır.
--
-- Önce sorgu yalnız PLANLANIR (EXPLAIN, çalıştırmadan). Tahmini maliyet sınırı aşarsa EXPLAIN
-- ANALYZE atlanır ve sonuç "ATLANDI" olarak kaydedilir. Neden: indekssiz senaryoda kurye
-- performans sorgusu her teslim edilmiş sipariş için 960 bin satırlık log tablosunu baştan
-- tarar (Nested Loop + Seq Scan; tahmini maliyet ~170 milyon): ölçüm saatler sürer, script
-- takılır. statement_timeout burada işe yaramaz: sayaç istemciden gelen komut başına (bu DO
-- bloğunun tamamına) bir kez başlar, içerideki EXECUTE'lara ayrı ayrı uygulanmaz.
-- Sınır 10 milyon: aynı veride indeksli planların maliyeti bunun çok altındadır.
CREATE OR REPLACE FUNCTION pg_temp.perf_olc(p_senaryo TEXT, p_donem TEXT, p_sorgu TEXT, p_sql TEXT)
RETURNS JSONB LANGUAGE plpgsql AS $f$
DECLARE
    tahmin JSONB;
    maliyet NUMERIC;
    p JSONB;
    sureler NUMERIC[] := '{}';
    atlandi BOOLEAN;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT JSON) ' || p_sql INTO tahmin;
    maliyet := (tahmin -> 0 -> 'Plan' ->> 'Total Cost')::NUMERIC;
    atlandi := maliyet > 10000000;

    IF atlandi THEN
        p := tahmin;   -- yalnız tahmini plan (gerçek süre ve blok sayısı yok)
    ELSE
        EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ' || p_sql INTO p;
        FOR i IN 1..3 LOOP
            EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ' || p_sql INTO p;
            sureler := sureler || (p -> 0 ->> 'Execution Time')::NUMERIC;
        END LOOP;
    END IF;

    RETURN jsonb_build_object(
        'senaryo', p_senaryo, 'donem', p_donem, 'sorgu', p_sorgu,
        'calisma_ms', (SELECT percentile_disc(0.5) WITHIN GROUP (ORDER BY x) FROM unnest(sureler) x),
        'en_kisa_ms', (SELECT MIN(x) FROM unnest(sureler) x),
        'planlama_ms', (p -> 0 ->> 'Planning Time')::NUMERIC,
        'tahmini_maliyet', ROUND(maliyet),
        'not', CASE WHEN atlandi
                    THEN 'ATLANDI: tahmini maliyet ' || ROUND(maliyet) || ' > 10000000 (EXPLAIN ANALYZE saatler sürerdi)'
               END,
        'diskten_blok', (p -> 0 -> 'Plan' ->> 'Shared Read Blocks')::BIGINT,
        'bellekten_blok', (p -> 0 -> 'Plan' ->> 'Shared Hit Blocks')::BIGINT,
        'indeksler', (SELECT string_agg(DISTINCT v #>> '{}', ', ')
                      FROM jsonb_path_query(p, '$.**."Index Name"') v),
        'seq_scan', (SELECT string_agg(DISTINCT v #>> '{}', ', ')
                     FROM jsonb_path_query(p, '$.** ? (@."Node Type" == "Seq Scan")."Relation Name"') v),
        'plan', p -> 0
    );
END;
$f$;

-- Bir senaryoda bütün dönem x sorgu çiftlerini ölçer
CREATE OR REPLACE FUNCTION pg_temp.perf_senaryo(p_senaryo TEXT)
RETURNS JSONB LANGUAGE plpgsql AS $f$
DECLARE
    sonuc JSONB := '[]';
    bugun TIMESTAMP := date_trunc('day', CAST(now() AS TIMESTAMP));
    d RECORD;
    q RECORD;
BEGIN
    FOR d IN
        SELECT * FROM (VALUES ('genis', 365), ('dar', 30)) AS t(ad, gun)
    LOOP
        FOR q IN SELECT * FROM perf_sorgu ORDER BY sira LOOP
            sonuc := sonuc || jsonb_build_array(pg_temp.perf_olc(
                p_senaryo, d.ad, q.ad,
                format(q.sql,
                       bugun - d.gun * INTERVAL '1 day',
                       bugun + INTERVAL '1 day',
                       CAST(date_trunc('month', bugun - d.gun * INTERVAL '1 day') AS DATE))));
        END LOOP;
    END LOOP;
    RETURN sonuc;
END;
$f$;

CREATE TEMP TABLE performans_olcum (
    senaryo TEXT, donem TEXT, sorgu TEXT, calisma_ms NUMERIC, en_kisa_ms NUMERIC, planlama_ms NUMERIC,
    tahmini_maliyet NUMERIC, "not" TEXT,
    diskten_blok BIGINT, bellekten_blok BIGINT, indeksler TEXT, seq_scan TEXT, plan JSONB
) ON COMMIT PRESERVE ROWS;

DO $$
DECLARE
    sonuc JSONB := '[]';
    -- rapor 7.1 başlangıç indeks adayları (schema.sql bölüm 2)
    aday_indeksler TEXT[] := ARRAY[
        'idx_siparis_musteri_zaman', 'idx_siparis_isletme_zaman', 'idx_siparis_kurye_durum',
        'idx_siparis_durum', 'idx_kalem_urun', 'idx_log_siparis_zaman', 'idx_urun_isletme_aktif',
        'idx_adres_musteri', 'idx_isletme_il_ilce_tur'];
    ad TEXT;
BEGIN
    sonuc := sonuc || pg_temp.perf_senaryo('A_mevcut');

    BEGIN
        FOREACH ad IN ARRAY aday_indeksler LOOP
            EXECUTE format('DROP INDEX IF EXISTS %I', ad);
        END LOOP;
        sonuc := sonuc || pg_temp.perf_senaryo('B_indekssiz');
        RAISE EXCEPTION 'PERF_GERI_AL';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'PERF_GERI_AL' THEN RAISE; END IF;
    END;

    BEGIN
        CREATE INDEX perf_aday_durum_zaman ON siparis (durum, olusturma_zamani);
        sonuc := sonuc || pg_temp.perf_senaryo('C_durum_zaman');
        RAISE EXCEPTION 'PERF_GERI_AL';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'PERF_GERI_AL' THEN RAISE; END IF;
    END;

    BEGIN
        CREATE INDEX perf_aday_teslim_zaman ON siparis (olusturma_zamani) WHERE durum = 'TESLIM_EDILDI';
        sonuc := sonuc || pg_temp.perf_senaryo('D_kismi');
        RAISE EXCEPTION 'PERF_GERI_AL';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'PERF_GERI_AL' THEN RAISE; END IF;
    END;

    INSERT INTO performans_olcum
    SELECT e ->> 'senaryo', e ->> 'donem', e ->> 'sorgu', (e ->> 'calisma_ms')::NUMERIC,
           (e ->> 'en_kisa_ms')::NUMERIC, (e ->> 'planlama_ms')::NUMERIC,
           (e ->> 'tahmini_maliyet')::NUMERIC, e ->> 'not',
           (e ->> 'diskten_blok')::BIGINT, (e ->> 'bellekten_blok')::BIGINT,
           e ->> 'indeksler', e ->> 'seq_scan', e -> 'plan'
    FROM jsonb_array_elements(sonuc) e;
END;
$$;

-- Özet: sorgu ve dönem başına senaryoların medyan çalışma süresi (ms)
SELECT o.sorgu, o.donem,
       MAX(o.calisma_ms) FILTER (WHERE o.senaryo = 'A_mevcut')      AS a_mevcut_ms,
       MAX(o.calisma_ms) FILTER (WHERE o.senaryo = 'B_indekssiz')   AS b_indekssiz_ms,
       MAX(o.calisma_ms) FILTER (WHERE o.senaryo = 'C_durum_zaman') AS c_durum_zaman_ms,
       MAX(o.calisma_ms) FILTER (WHERE o.senaryo = 'D_kismi')       AS d_kismi_ms,
       MAX(o.tahmini_maliyet) FILTER (WHERE o.senaryo = 'A_mevcut')    AS a_tahmini_maliyet,
       MAX(o.tahmini_maliyet) FILTER (WHERE o.senaryo = 'B_indekssiz') AS b_tahmini_maliyet,
       string_agg(o.senaryo || ': ' || o."not", '; ') FILTER (WHERE o."not" IS NOT NULL) AS notlar,
       MAX(o.indeksler)  FILTER (WHERE o.senaryo = 'A_mevcut')      AS a_kullanilan_indeksler,
       MAX(o.seq_scan)   FILTER (WHERE o.senaryo = 'A_mevcut')      AS a_tam_tarama,
       MAX(o.indeksler)  FILTER (WHERE o.senaryo = 'C_durum_zaman') AS c_kullanilan_indeksler,
       MAX(o.indeksler)  FILTER (WHERE o.senaryo = 'D_kismi')       AS d_kullanilan_indeksler,
       jsonb_object_agg(o.senaryo, o.plan)                          AS planlar
FROM performans_olcum o
JOIN perf_sorgu q ON q.ad = o.sorgu
GROUP BY o.sorgu, o.donem, q.sira
ORDER BY q.sira, o.donem DESC;
