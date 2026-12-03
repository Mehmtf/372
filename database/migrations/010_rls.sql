-- =====================================================================
-- 010: Satır düzeyi güvenlik (RLS) ve kullanıcı bağlamı (rapor 5.4)
--
-- Ortak Supabase'de SQL Editor'da bir kez çalıştırılır; tekrar çalıştırmak zararsızdır.
-- Uygulamayı etkilemez: sunucu tabloların sahibi olan rolle bağlanır ve tablo sahibi RLS'ten
-- muaftır (FORCE ROW LEVEL SECURITY kullanılmadı). Doğrulama: database/rls_test.sql
--
-- Tasarım:
--   * Kullanıcı bağlamı: sunucu bir işlemi bir kullanıcı adına çalıştırırken transaction başında
--         SET LOCAL ROLE hs_musteri;                          -- veya hs_kurye, hs_admin
--         SELECT set_config('hs.kullanici_id', '42', true);   -- true: yalnız bu transaction
--     yapar; politikalar kimliği hs_kullanici_id() ile okur. Veritabanı bağlantısı son kullanıcıya
--     açılmadığı için (rapor 5.4) bağlamı yalnız sunucu atayabilir.
--   * hs_admin her satırı görür. hs_musteri katalog ile yalnız kendi hesabını, adreslerini ve
--     siparişlerini (kalem, ödeme, log, yorum dahil) görür. hs_kurye katalog ile yalnız kendine
--     atanmış siparişleri görür; müşterinin adresi yalnız aktif teslimatta (HAZIR/YOLDA) açılır.
--     Parola özetini (sifre_hash) admin dahil hiçbir hs_* rolü okuyamaz.
--     Atanmamış HAZIR siparişler kuryeye yalnız v_kurye_hazir_siparis görünümüyle, işletme ve
--     il/ilçe olarak açılır; müşteri ve açık adres görünmez (rapor 5.1).
--   * Stok, kupon hakkı, ödeme, log ve sadakat puanı yalnız iş işlevleriyle değişir (rapor 5.4).
--     Rollerin çağırdığı hs_* sarmalayıcıları SECURITY DEFINER'dır ve kimliği parametreden değil
--     bağlamdan alır: müşteri başkası adına sipariş veremez, kurye başkası adına teslim edemez.
--     Kimliği parametreyle alan asıl işlevler yalnız sunucuya ve admin işlevlerine açıktır.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Bağlam ve sarmalayıcı işlevler
-- ---------------------------------------------------------------------

-- Bağlam yoksa NULL döner: politikalar hiçbir satırı eşleştirmez (kapalı varsayılan).
CREATE OR REPLACE FUNCTION hs_kullanici_id() RETURNS INT
LANGUAGE sql STABLE
AS $$ SELECT NULLIF(current_setting('hs.kullanici_id', true), '')::INT $$;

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

-- Kupon önizlemesi müşterinin göremediği kalan hakkı ve diğer kuponları okur: sahibinin haklarıyla
-- çalışır. Yalnız verilen kodun sonucunu döner, kupon listesi açılmaz.
ALTER FUNCTION kupon_dogrula(VARCHAR, NUMERIC) SECURITY DEFINER SET search_path = public, pg_temp;

-- ---------------------------------------------------------------------
-- 2. Görünümler
-- ---------------------------------------------------------------------

-- Sorgulayanın haklarıyla çalışır: müşteri bu görünümde de yalnız kendi siparişlerini görür.
ALTER VIEW v_siparis_ozet SET (security_invoker = true);
ALTER VIEW v_isletme_ciro SET (security_invoker = true);
-- v_isletme_puan bilinçli olarak sahibinin haklarıyla çalışır: müşteri başkalarının yorumlarını
-- göremez ama işletmenin ortalama puanını (toplu bilgi, rapor 5.2) görebilmelidir.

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

-- ---------------------------------------------------------------------
-- 3. Yetkiler
-- ---------------------------------------------------------------------

-- İşlevler varsayılan olarak herkese (PUBLIC) açıktır; kapatılır, yalnız ilgili role verilir.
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

-- Müşteri ve kurye iş işlemlerini yalnız sarmalayıcılarla yapar.
GRANT EXECUTE ON FUNCTION hs_siparis_olustur(INT, INT, JSONB, VARCHAR, VARCHAR),
                          hs_siparis_iptal(INT) TO hs_musteri;
GRANT EXECUTE ON FUNCTION hs_kurye_siparis_ustlen(INT), hs_kurye_teslimata_basla(INT),
                          hs_kurye_siparis_teslim_et(INT) TO hs_kurye;
REVOKE EXECUTE ON FUNCTION siparis_olustur(INT, INT, INT, JSONB, VARCHAR, VARCHAR),
                           siparis_iptal(INT, INT) FROM hs_musteri;
REVOKE EXECUTE ON FUNCTION kurye_siparis_ustlen(INT, INT), kurye_teslimata_basla(INT, INT),
                           kurye_siparis_teslim_et(INT, INT) FROM hs_kurye;

-- Kurye ekranlarının okuduğu veriler: havuz, aktif teslimatta ödeme yöntemi, geçmişte YOLDA
-- zamanı; Profilim (bütün rollere açık) için kendi e-postası ve ad/telefon/şifre güncellemesi.
GRANT SELECT ON odeme, siparis_durum_log, v_kurye_hazir_siparis TO hs_kurye;
GRANT SELECT ON v_kurye_hazir_siparis TO hs_admin;
GRANT SELECT (email, kayit_tarihi) ON kullanici TO hs_kurye;
GRANT UPDATE (ad, soyad, telefon, sifre_hash) ON kullanici TO hs_kurye;

-- Parola özeti admin dahil hiçbir rolün sorgusunda görünmez (rapor 5.4); giriş ve şifre
-- doğrulaması sunucunun kendi rolüyle yapılır. Admin hesap açarken özeti yazar (INSERT), okuyamaz.
-- Tablo düzeyindeki REVOKE sütun yetkilerini de kaldırır; ardından özet dışındaki sütunlar verilir.
REVOKE SELECT ON kullanici FROM hs_admin;
GRANT SELECT (kullanici_id, ad, soyad, email, telefon, rol, kayit_tarihi, aktif_mi) ON kullanici TO hs_admin;

-- Sunucunun (ve SQL Editor'ün) bağlandığı rol, işlem başına bu rollere geçebilmelidir: SET ROLE
-- üyelik ister. Süper kullanıcı için gerekmez; verilemezse migration durmaz, yalnız uyarı yazılır.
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

-- ---------------------------------------------------------------------
-- 4. Satır düzeyi güvenlik (RLS)
-- Her tablo için rol başına bir politika: pol_admin, pol_musteri, pol_kurye. Politikası olmayan
-- rol o tabloda hiçbir satır göremez. (SELECT hs_kullanici_id()) alt sorgusu sorgu başına bir kez
-- hesaplanır (satır başına değil).
-- ---------------------------------------------------------------------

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
DROP POLICY IF EXISTS pol_musteri ON kullanici;
CREATE POLICY pol_musteri ON kullanici FOR ALL TO hs_musteri
    USING (kullanici_id = (SELECT hs_kullanici_id()));

DROP POLICY IF EXISTS pol_musteri ON musteri;
CREATE POLICY pol_musteri ON musteri FOR ALL TO hs_musteri
    USING (kullanici_id = (SELECT hs_kullanici_id()));

DROP POLICY IF EXISTS pol_musteri ON adres;
CREATE POLICY pol_musteri ON adres FOR ALL TO hs_musteri
    USING (musteri_id = (SELECT hs_kullanici_id()));

DROP POLICY IF EXISTS pol_musteri ON isletme;
CREATE POLICY pol_musteri ON isletme FOR SELECT TO hs_musteri USING (true);

DROP POLICY IF EXISTS pol_musteri ON kategori;
CREATE POLICY pol_musteri ON kategori FOR SELECT TO hs_musteri USING (true);

DROP POLICY IF EXISTS pol_musteri ON urun;
CREATE POLICY pol_musteri ON urun FOR SELECT TO hs_musteri USING (true);

-- Kupon kodları gizlidir: müşteri yalnız kendi siparişinde kullandığı kuponu görür.
DROP POLICY IF EXISTS pol_musteri ON kupon;
CREATE POLICY pol_musteri ON kupon FOR SELECT TO hs_musteri
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.kupon_id = kupon.kupon_id AND s.musteri_id = (SELECT hs_kullanici_id())));

DROP POLICY IF EXISTS pol_musteri ON siparis;
CREATE POLICY pol_musteri ON siparis FOR SELECT TO hs_musteri
    USING (musteri_id = (SELECT hs_kullanici_id()));

DROP POLICY IF EXISTS pol_musteri ON siparis_kalemi;
CREATE POLICY pol_musteri ON siparis_kalemi FOR SELECT TO hs_musteri
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = siparis_kalemi.siparis_id
                     AND s.musteri_id = (SELECT hs_kullanici_id())));

DROP POLICY IF EXISTS pol_musteri ON odeme;
CREATE POLICY pol_musteri ON odeme FOR SELECT TO hs_musteri
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = odeme.siparis_id AND s.musteri_id = (SELECT hs_kullanici_id())));

DROP POLICY IF EXISTS pol_musteri ON siparis_durum_log;
CREATE POLICY pol_musteri ON siparis_durum_log FOR SELECT TO hs_musteri
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = siparis_durum_log.siparis_id
                     AND s.musteri_id = (SELECT hs_kullanici_id())));

-- Yorum: ekleme ve güncelleme de yalnız kendi siparişi için (teslim şartı trg_yorum_koru'da).
DROP POLICY IF EXISTS pol_musteri ON yorum;
CREATE POLICY pol_musteri ON yorum FOR ALL TO hs_musteri
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = yorum.siparis_id AND s.musteri_id = (SELECT hs_kullanici_id())));

-- Kurye: yalnız kendi hesabı ve kendine atanmış siparişler.
DROP POLICY IF EXISTS pol_kurye ON kullanici;
CREATE POLICY pol_kurye ON kullanici FOR ALL TO hs_kurye
    USING (kullanici_id = (SELECT hs_kullanici_id()));

DROP POLICY IF EXISTS pol_kurye ON kurye;
CREATE POLICY pol_kurye ON kurye FOR ALL TO hs_kurye
    USING (kullanici_id = (SELECT hs_kullanici_id()));

DROP POLICY IF EXISTS pol_kurye ON isletme;
CREATE POLICY pol_kurye ON isletme FOR SELECT TO hs_kurye USING (true);

DROP POLICY IF EXISTS pol_kurye ON urun;
CREATE POLICY pol_kurye ON urun FOR SELECT TO hs_kurye USING (true);

DROP POLICY IF EXISTS pol_kurye ON siparis;
CREATE POLICY pol_kurye ON siparis FOR SELECT TO hs_kurye
    USING (kurye_id = (SELECT hs_kullanici_id()));

DROP POLICY IF EXISTS pol_kurye ON siparis_kalemi;
CREATE POLICY pol_kurye ON siparis_kalemi FOR SELECT TO hs_kurye
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = siparis_kalemi.siparis_id
                     AND s.kurye_id = (SELECT hs_kullanici_id())));

DROP POLICY IF EXISTS pol_kurye ON odeme;
CREATE POLICY pol_kurye ON odeme FOR SELECT TO hs_kurye
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = odeme.siparis_id AND s.kurye_id = (SELECT hs_kullanici_id())));

DROP POLICY IF EXISTS pol_kurye ON siparis_durum_log;
CREATE POLICY pol_kurye ON siparis_durum_log FOR SELECT TO hs_kurye
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.siparis_id = siparis_durum_log.siparis_id
                     AND s.kurye_id = (SELECT hs_kullanici_id())));

-- Müşterinin adresi yalnız aktif teslimatta açılır; teslimattan sonra kurye göremez.
DROP POLICY IF EXISTS pol_kurye ON adres;
CREATE POLICY pol_kurye ON adres FOR SELECT TO hs_kurye
    USING (EXISTS (SELECT 1 FROM siparis s
                   WHERE s.adres_id = adres.adres_id AND s.kurye_id = (SELECT hs_kullanici_id())
                     AND s.durum IN ('HAZIR', 'YOLDA')));
