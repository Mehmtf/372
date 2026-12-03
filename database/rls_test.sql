-- =====================================================================
-- RLS ve kullanıcı bağlamı testi (rapor 5.4). Migration 010 (veya güncel schema.sql) sonrası.
--
-- Kendi deneme verisini (2 müşteri, 2 kurye, 1 admin, işletme, ürün, kupon) oluşturur,
-- kontrolleri her rolün gözünden yapar ve sonunda bütün deneme verisini geri alır:
-- veritabanında kayıt bırakmaz. (Yalnız id sayaçları birkaç numara ilerler; PostgreSQL'de
-- sayaçlar geri alınmaz, bu normaldir.)
-- Supabase SQL Editor'da tek seferde çalıştırılır; sonuç tablosu ekrana gelir.
--
-- Rol geçişi sunucunun her istekte yapacağı işle aynıdır: SET LOCAL ROLE + hs.kullanici_id.
-- =====================================================================

DROP TABLE IF EXISTS pg_temp.rls_sonuc;
CREATE TEMP TABLE rls_sonuc (no INT, rol TEXT, kontrol TEXT, beklenen TEXT, gerceklesen TEXT);

-- Bu transaction için rolü ve kullanıcı bağlamını ayarlar ('none': sunucunun kendi rolü)
CREATE OR REPLACE FUNCTION pg_temp.rol_gec(p_rol TEXT, p_kullanici_id INT) RETURNS VOID
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('role', 'none', true);
    PERFORM set_config('hs.kullanici_id', COALESCE(p_kullanici_id::text, ''), true);
    PERFORM set_config('role', p_rol, true);
END;
$$;

-- Bir komutu o anki rolle çalıştırır ve sonucu metin olarak döner: SELECT ise ilk sütun,
-- değilse etkilenen satır sayısı; yetki hatası "izin yok", iş kuralı hatası hata anahtarı.
CREATE OR REPLACE FUNCTION pg_temp.dene(p_sql TEXT, p1 INT DEFAULT NULL, p2 INT DEFAULT NULL)
RETURNS TEXT
LANGUAGE plpgsql AS $$
DECLARE
    v TEXT;
    n BIGINT;
BEGIN
    IF p_sql ~* '^\s*SELECT' THEN
        EXECUTE p_sql INTO v USING p1, p2;
        RETURN COALESCE(v, 'NULL');
    END IF;
    EXECUTE p_sql USING p1, p2;
    GET DIAGNOSTICS n = ROW_COUNT;
    RETURN n || ' satır';
EXCEPTION
    WHEN insufficient_privilege THEN RETURN 'izin yok';
    WHEN raise_exception THEN RETURN SQLERRM;
END;
$$;

DO $$
DECLARE
    r JSONB := '[]';
    v_a INT; v_b INT; v_k INT; v_k2 INT; v_adm INT;
    v_adres_a INT; v_adres_b INT;
    v_isletme INT; v_kategori INT; v_urun INT;
    v_sip_a INT; v_sip_b INT;
BEGIN
    BEGIN
        -- ---- Deneme verisi (sunucunun rolüyle, tablo sahibi olarak) ----
        INSERT INTO kullanici (ad, soyad, email, sifre_hash, rol)
        VALUES ('Ayşe', 'Deneme', 'rls.a@hizlisepet.invalid', 'x', 'MUSTERI') RETURNING kullanici_id INTO v_a;
        INSERT INTO musteri (kullanici_id) VALUES (v_a);
        INSERT INTO kullanici (ad, soyad, email, sifre_hash, rol)
        VALUES ('Berk', 'Deneme', 'rls.b@hizlisepet.invalid', 'x', 'MUSTERI') RETURNING kullanici_id INTO v_b;
        INSERT INTO musteri (kullanici_id) VALUES (v_b);
        INSERT INTO kullanici (ad, soyad, email, sifre_hash, rol)
        VALUES ('Kaan', 'Kurye', 'rls.k@hizlisepet.invalid', 'x', 'KURYE') RETURNING kullanici_id INTO v_k;
        INSERT INTO kurye (kullanici_id, arac_tipi, calisma_durumu) VALUES (v_k, 'MOTOSIKLET', 'MUSAIT');
        INSERT INTO kullanici (ad, soyad, email, sifre_hash, rol)
        VALUES ('Kerem', 'Kurye', 'rls.k2@hizlisepet.invalid', 'x', 'KURYE') RETURNING kullanici_id INTO v_k2;
        INSERT INTO kurye (kullanici_id, arac_tipi, calisma_durumu) VALUES (v_k2, 'BISIKLET', 'PASIF');
        INSERT INTO kullanici (ad, soyad, email, sifre_hash, rol)
        VALUES ('Ada', 'Admin', 'rls.admin@hizlisepet.invalid', 'x', 'ADMIN') RETURNING kullanici_id INTO v_adm;
        INSERT INTO admin (kullanici_id) VALUES (v_adm);

        INSERT INTO adres (musteri_id, baslik, il, ilce, mahalle, acik_adres)
        VALUES (v_a, 'Ev', 'Ankara', 'Çankaya', 'Kızılay', 'Deneme Sk. 1') RETURNING adres_id INTO v_adres_a;
        INSERT INTO adres (musteri_id, baslik, il, ilce, acik_adres)
        VALUES (v_b, 'Ev', 'Ankara', 'Keçiören', 'Deneme Sk. 2') RETURNING adres_id INTO v_adres_b;
        INSERT INTO isletme (ad, tur, il, ilce)
        VALUES ('RLS Deneme Lokantası', 'RESTORAN', 'Ankara', 'Çankaya') RETURNING isletme_id INTO v_isletme;
        INSERT INTO kategori (ad) VALUES ('RLS Deneme Kategorisi') RETURNING kategori_id INTO v_kategori;
        INSERT INTO urun (isletme_id, kategori_id, ad, fiyat, stok)
        VALUES (v_isletme, v_kategori, 'Deneme Dürüm', 50, 10) RETURNING urun_id INTO v_urun;
        INSERT INTO kupon (kod, indirim_orani, son_kullanma_tarihi, kullanim_limiti)
        VALUES ('RLSDENEME10', 10, current_date + 30, 5);

        -- Berk'in siparişi sunucu yolundan (kimlik parametreyle): 1 x 50 TL, nakit
        v_sip_b := siparis_olustur(v_b, v_adres_b, v_isletme,
                                   jsonb_build_array(jsonb_build_object('urun_id', v_urun, 'adet', 1)), 'NAKIT');

        -- ---- Müşteri Ayşe ----
        PERFORM pg_temp.rol_gec('hs_musteri', v_a);
        v_sip_a := hs_siparis_olustur(v_adres_a, v_isletme,
                                      jsonb_build_array(jsonb_build_object('urun_id', v_urun, 'adet', 2)),
                                      'KREDI_KARTI');
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Sipariş verir (hs_siparis_olustur; kimlik bağlamdan)',
                 'beklenen', 'oluştu', 'gerceklesen', CASE WHEN v_sip_a IS NULL THEN 'yok' ELSE 'oluştu' END);
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Sipariş tablosunda yalnız kendi siparişini görür',
                 'beklenen', '1', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM siparis'));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Özet görünümünde de yalnız kendi siparişi (security_invoker)',
                 'beklenen', '1', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM v_siparis_ozet'));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Adres tablosunda yalnız kendi adresini görür',
                 'beklenen', '1', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM adres'));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Başka müşteri adına adres ekleyemez',
                 'beklenen', 'izin yok', 'gerceklesen', pg_temp.dene(
                 'INSERT INTO adres (musteri_id, il, ilce, acik_adres) VALUES ($1, ''Ankara'', ''Çankaya'', ''x'')', v_b));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Kullanıcılardan yalnız kendi hesabını görür',
                 'beklenen', '1', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM kullanici'));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Parola özetlerini okuyamaz',
                 'beklenen', 'izin yok', 'gerceklesen', pg_temp.dene('SELECT sifre_hash FROM kullanici LIMIT 1'));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Stoğu doğrudan değiştiremez',
                 'beklenen', 'izin yok', 'gerceklesen', pg_temp.dene('UPDATE urun SET stok = 0 WHERE urun_id = $1', v_urun));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Stok yalnız sipariş işlemleriyle düştü (10 - 1 - 2)',
                 'beklenen', '7', 'gerceklesen', pg_temp.dene('SELECT stok FROM urun WHERE urun_id = $1', v_urun));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Sipariş durumunu doğrudan değiştiremez',
                 'beklenen', 'izin yok', 'gerceklesen', pg_temp.dene(
                 'UPDATE siparis SET durum = ''TESLIM_EDILDI'' WHERE siparis_id = $1', v_sip_a));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Kupon listesini göremez (kodlar gizli)',
                 'beklenen', '0', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM kupon'));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Bildiği kodu doğrulatabilir (kupon_dogrula, 100 TL)',
                 'beklenen', '10.00', 'gerceklesen', pg_temp.dene(
                 'SELECT indirim_tutari::text FROM kupon_dogrula(''rlsdeneme10'', 100)'));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'İşletme puanını görür (toplu bilgi görünümü)',
                 'beklenen', '1', 'gerceklesen', pg_temp.dene(
                 'SELECT count(*) FROM v_isletme_puan WHERE isletme_id = $1', v_isletme));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Başka müşterinin siparişini iptal edemez',
                 'beklenen', 'SIPARIS_BULUNAMADI', 'gerceklesen', pg_temp.dene('SELECT hs_siparis_iptal($1)', v_sip_b));

        -- ---- Admin ----
        PERFORM pg_temp.rol_gec('hs_admin', v_adm);
        r := r || jsonb_build_object('rol', 'Admin', 'kontrol', 'Bütün siparişleri görür',
                 'beklenen', '2', 'gerceklesen', pg_temp.dene(
                 'SELECT count(*) FROM siparis WHERE siparis_id IN ($1, $2)', v_sip_a, v_sip_b));
        r := r || jsonb_build_object('rol', 'Admin', 'kontrol', 'Siparişi hazırlar (admin_siparis_hazirla)',
                 'beklenen', 'HAZIR', 'gerceklesen', pg_temp.dene('SELECT admin_siparis_hazirla($1)', v_sip_a));
        r := r || jsonb_build_object('rol', 'Admin', 'kontrol', 'Kayıt fiziksel silinemez (DELETE yetkisi yok)',
                 'beklenen', 'izin yok', 'gerceklesen', pg_temp.dene('DELETE FROM siparis WHERE siparis_id = $1', v_sip_b));
        r := r || jsonb_build_object('rol', 'Admin', 'kontrol', 'Bütün kullanıcıları görür',
                 'beklenen', '2', 'gerceklesen', pg_temp.dene(
                 'SELECT count(*) FROM kullanici WHERE kullanici_id IN ($1, $2)', v_a, v_b));
        r := r || jsonb_build_object('rol', 'Admin', 'kontrol', 'Parola özetlerini admin de okuyamaz',
                 'beklenen', 'izin yok', 'gerceklesen', pg_temp.dene('SELECT sifre_hash FROM kullanici LIMIT 1'));
        r := r || jsonb_build_object('rol', 'Admin', 'kontrol', 'Kurye hesabını pasife alır (admin_hesap_aktiflik)',
                 'beklenen', 'false', 'gerceklesen', pg_temp.dene(
                 'SELECT admin_hesap_aktiflik($1, $2, false)', v_adm, v_k2));

        -- ---- Kurye Kaan ----
        PERFORM pg_temp.rol_gec('hs_kurye', v_k);
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Atanmamış HAZIR siparişi havuzda görür (v_kurye_hazir_siparis)',
                 'beklenen', '1', 'gerceklesen', pg_temp.dene(
                 'SELECT count(*) FROM v_kurye_hazir_siparis WHERE siparis_id = $1', v_sip_a));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Havuzda yalnız işletme ve il/ilçe var (müşteri, açık adres yok)',
                 'beklenen', 'siparis_id, isletme_adi, il, ilce, olusturma_zamani', 'gerceklesen', pg_temp.dene(
                 'SELECT string_agg(column_name::text, '', '' ORDER BY ordinal_position) FROM information_schema.columns
                   WHERE table_schema = ''public'' AND table_name = ''v_kurye_hazir_siparis'''));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Üstlenmeden siparişin adresini göremez',
                 'beklenen', '0', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM adres WHERE adres_id = $1', v_adres_a));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Siparişi üstlenir (hs_kurye_siparis_ustlen)',
                 'beklenen', 'HAZIR', 'gerceklesen', pg_temp.dene('SELECT hs_kurye_siparis_ustlen($1)', v_sip_a));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Üstlenince adres açılır (aktif teslimat)',
                 'beklenen', '1', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM adres WHERE adres_id = $1', v_adres_a));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Aktif teslimat ekranı: sipariş + adres + kalem + ödeme',
                 'beklenen', 'KREDI_KARTI', 'gerceklesen', pg_temp.dene(
                 'SELECT o.yontem FROM siparis s
                    JOIN adres a ON a.adres_id = s.adres_id AND a.musteri_id = s.musteri_id
                    JOIN siparis_kalemi sk ON sk.siparis_id = s.siparis_id
                    JOIN odeme o ON o.siparis_id = s.siparis_id
                   WHERE s.siparis_id = $1', v_sip_a));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Başka müşterinin hazırlanan siparişini göremez',
                 'beklenen', '0', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM siparis WHERE siparis_id = $1', v_sip_b));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Sipariş atamasını doğrudan değiştiremez',
                 'beklenen', 'izin yok', 'gerceklesen', pg_temp.dene(
                 'UPDATE siparis SET kurye_id = NULL WHERE siparis_id = $1', v_sip_a));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Başka kuryenin durumunu değiştiremez',
                 'beklenen', '0 satır', 'gerceklesen', pg_temp.dene(
                 'UPDATE kurye SET calisma_durumu = ''MUSAIT'' WHERE kullanici_id = $1', v_k2));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Teslimata başlar (hs_kurye_teslimata_basla)',
                 'beklenen', 'YOLDA', 'gerceklesen', pg_temp.dene('SELECT hs_kurye_teslimata_basla($1)', v_sip_a));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Teslim eder (hs_kurye_siparis_teslim_et)',
                 'beklenen', 'TESLIM_EDILDI', 'gerceklesen', pg_temp.dene('SELECT hs_kurye_siparis_teslim_et($1)', v_sip_a));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Teslimattan sonra müşterinin adresi yine kapanır',
                 'beklenen', '0', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM adres WHERE adres_id = $1', v_adres_a));
        r := r || jsonb_build_object('rol', 'Kurye Kaan', 'kontrol', 'Geçmiş: teslim süresi için durum loglarını okur',
                 'beklenen', '4', 'gerceklesen', pg_temp.dene(
                 'SELECT count(*) FROM siparis_durum_log WHERE siparis_id = $1', v_sip_a));

        -- ---- Kurye Kerem ----
        PERFORM pg_temp.rol_gec('hs_kurye', v_k2);
        r := r || jsonb_build_object('rol', 'Kurye Kerem', 'kontrol', 'Başka kuryenin teslimatını göremez',
                 'beklenen', '0', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM siparis WHERE siparis_id = $1', v_sip_a));

        -- ---- Müşteri Ayşe (teslimattan sonra) ----
        PERFORM pg_temp.rol_gec('hs_musteri', v_a);
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Teslim edilen siparişine yorum yazar',
                 'beklenen', '1 satır', 'gerceklesen', pg_temp.dene(
                 'INSERT INTO yorum (siparis_id, puan, metin) VALUES ($1, 5, ''Sıcak geldi'')', v_sip_a));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Sadakat puanı teslimat işlemiyle arttı (100 TL / 20)',
                 'beklenen', '5', 'gerceklesen', pg_temp.dene('SELECT sadakat_puani FROM musteri'));
        r := r || jsonb_build_object('rol', 'Müşteri Ayşe', 'kontrol', 'Sadakat puanını doğrudan değiştiremez',
                 'beklenen', 'izin yok', 'gerceklesen', pg_temp.dene('UPDATE musteri SET sadakat_puani = 999'));

        -- ---- Müşteri Berk ----
        PERFORM pg_temp.rol_gec('hs_musteri', v_b);
        r := r || jsonb_build_object('rol', 'Müşteri Berk', 'kontrol', 'Başkasının yorumunu değiştiremez',
                 'beklenen', '0 satır', 'gerceklesen', pg_temp.dene(
                 'UPDATE yorum SET puan = 1 WHERE siparis_id = $1', v_sip_a));
        r := r || jsonb_build_object('rol', 'Müşteri Berk', 'kontrol', 'Kendi siparişini iptal eder (hs_siparis_iptal)',
                 'beklenen', v_sip_b::text, 'gerceklesen', pg_temp.dene('SELECT hs_siparis_iptal($1)', v_sip_b));

        -- ---- Bağlamsız istek ----
        PERFORM pg_temp.rol_gec('hs_musteri', NULL);
        r := r || jsonb_build_object('rol', 'Müşteri (bağlam yok)', 'kontrol', 'Kullanıcı bağlamı yoksa hiçbir sipariş görünmez',
                 'beklenen', '0', 'gerceklesen', pg_temp.dene('SELECT count(*) FROM siparis'));
        r := r || jsonb_build_object('rol', 'Müşteri (bağlam yok)', 'kontrol', 'Kullanıcı bağlamı yoksa işlem yapılamaz',
                 'beklenen', 'KULLANICI_BAGLAMI_YOK', 'gerceklesen', pg_temp.dene('SELECT hs_siparis_iptal($1)', v_sip_a));

        -- Bütün deneme verisini geri al (rol ayarları da bu blokla birlikte geri döner)
        RAISE EXCEPTION 'RLS_TEST_GERI_AL';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'RLS_TEST_GERI_AL' THEN
            RAISE;
        END IF;
    END;

    INSERT INTO rls_sonuc (no, rol, kontrol, beklenen, gerceklesen)
    SELECT e.no, e.x ->> 'rol', e.x ->> 'kontrol', e.x ->> 'beklenen', e.x ->> 'gerceklesen'
    FROM jsonb_array_elements(r) WITH ORDINALITY AS e(x, no);
END
$$;

SELECT no, rol, kontrol, beklenen, gerceklesen,
       CASE WHEN beklenen = gerceklesen THEN 'GEÇTİ' ELSE 'KALDI' END AS sonuc
FROM rls_sonuc
ORDER BY no;
