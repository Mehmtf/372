from datetime import date, datetime, time, timedelta
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.dependencies import require_role
from app.schemas.admin_rapor import (
    IsletmeCiroRaporu, KuponEtkinligiRaporu, KuryePerformansRaporu, MusteriHarcamaRaporu, UrunSiralamaRaporu,
)
from app.utils.konum import il_gecerli_mi

# Admin raporlar (rapor 5.3, 7.1). Her sorgu en az üç tablo JOIN, bir alt sorgu ve
# GROUP BY/HAVING veya pencere fonksiyonu içerir. Yalnız okuma yapılır.
#
# Ortak tanımlar:
# - Dönem: siparis.olusturma_zamani >= :bas AND < :bit (bitiş gününün ertesi 00:00).
#   Parametreler hazır timestamp gelir; sütun üzerinde hesap yapılmadığı için
#   (isletme_id, olusturma_zamani) gibi indeksler kullanılabilir.
# - Satış/ciro: TESLIM_EDILDI sipariş + BASARILI ödeme (v_isletme_ciro ile aynı tanım).
router = APIRouter(dependencies=[Depends(require_role("ADMIN"))])

Veritabani = Annotated[AsyncSession, Depends(get_db)]
EnAz = Annotated[int, Query(ge=1, le=1_000_000)]


class Donem:
    """?baslangic=2026-01-01&bitis=2026-12-31 (varsayılan: son 1 yıl)."""

    def __init__(self, baslangic: date | None = None, bitis: date | None = None):
        self.bitis = bitis or date.today()
        self.baslangic = baslangic or (self.bitis - timedelta(days=365))
        if self.baslangic > self.bitis:
            raise HTTPException(status_code=422, detail={"kod": "DONEM_GECERSIZ"})
        if (self.bitis - self.baslangic).days > 366 * 5:
            raise HTTPException(status_code=422, detail={"kod": "DONEM_COK_UZUN"})

    def params(self) -> dict:
        return {
            "bas": datetime.combine(self.baslangic, time.min),
            "bit": datetime.combine(self.bitis + timedelta(days=1), time.min),
        }

    def yanit(self, satirlar) -> dict:
        return {"baslangic": self.baslangic, "bitis": self.bitis, "satirlar": satirlar}


DonemParam = Annotated[Donem, Depends()]


# 1) İşletme cirosu: isletme + siparis + odeme. GROUP BY/HAVING; genel ortalama için skaler alt
#    sorgu (bağımsız olduğu için bir kez hesaplanır, plan: InitPlan).
ISLETME_CIRO_SQL = """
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
                     AND s2.olusturma_zamani >= :bas AND s2.olusturma_zamani < :bit
                   GROUP BY s2.isletme_id
               ) t
           ), 2) AS ortalamadan_fark
    FROM isletme i
    JOIN siparis s ON s.isletme_id = i.isletme_id
    JOIN odeme o   ON o.siparis_id = s.siparis_id
    WHERE s.durum = 'TESLIM_EDILDI' AND o.durum = 'BASARILI'
      AND s.olusturma_zamani >= :bas AND s.olusturma_zamani < :bit
    GROUP BY i.isletme_id, i.ad, i.tur, i.il, i.ilce
    HAVING COUNT(*) >= :min_siparis
    ORDER BY ciro DESC, i.isletme_id
    LIMIT 100
"""


@router.get("/raporlar/isletme-ciro", response_model=IsletmeCiroRaporu)
async def isletme_ciro(db: Veritabani, donem: DonemParam, min_siparis: EnAz = 1):
    result = await db.execute(text(ISLETME_CIRO_SQL), {**donem.params(), "min_siparis": min_siparis})
    return donem.yanit(result.mappings().all())


# 2) İlçeye göre ürün sıralaması: adres + siparis + siparis_kalemi + urun + kategori (+ isletme
#    adı). İç türetilmiş tablo ilçe-ürün satış toplamlarını GROUP BY ile bulur; DENSE_RANK her
#    ilçede adede göre sıralar, dış sorgu ilk üçü alır (eşit adetli ürünler aynı sırayı paylaşır).
#    Teslim edilmiş siparişin adresi siparişe bağlı arşiv kaydıdır (trg_adres_koru).
URUN_SIRALAMA_SQL = """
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
              AND s.olusturma_zamani >= :bas AND s.olusturma_zamani < :bit
              {il_kosulu}
            GROUP BY a.il, a.ilce, u.urun_id, u.ad, i.ad, k.ad
        ) t
    ) r
    WHERE r.sira <= 3
    ORDER BY r.il, r.ilce, r.sira, r.toplam_tutar DESC, r.urun_id
    LIMIT 500
"""


@router.get("/raporlar/urun-siralama", response_model=UrunSiralamaRaporu)
async def urun_siralama(db: Veritabani, donem: DonemParam, il: Annotated[str | None, Query(max_length=40)] = None):
    il = (il or "").strip()
    if il and not il_gecerli_mi(il):
        raise HTTPException(status_code=422, detail={"kod": "IL_GECERSIZ"})
    params = donem.params()
    # Koşul SABİT metindir; il değeri her zaman :parametre olarak gider
    il_kosulu = ""
    if il:
        il_kosulu = "AND a.il = :il"
        params["il"] = il
    result = await db.execute(text(URUN_SIRALAMA_SQL.replace("{il_kosulu}", il_kosulu)), params)
    return donem.yanit(result.mappings().all())


# 3) Kurye teslimat performansı: kurye + kullanici + siparis + siparis_durum_log. LATERAL alt
#    sorgu her siparişin son YOLDA log zamanını idx_log_siparis_zaman indeksiyle bulur; teslimat
#    süresi = teslim_zamani - YOLDA zamanı. GROUP BY/HAVING ve sıralama.
KURYE_PERFORMANS_SQL = """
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
      AND s.olusturma_zamani >= :bas AND s.olusturma_zamani < :bit
    GROUP BY kr.kullanici_id, ku.ad, ku.soyad, kr.arac_tipi
    HAVING COUNT(*) >= :min_teslimat
    ORDER BY teslimat_sayisi DESC, ortalama_sure_dk ASC NULLS LAST, kr.kullanici_id
    LIMIT 100
"""


@router.get("/raporlar/kurye-performans", response_model=KuryePerformansRaporu)
async def kurye_performans(db: Veritabani, donem: DonemParam, min_teslimat: EnAz = 1):
    result = await db.execute(text(KURYE_PERFORMANS_SQL), {**donem.params(), "min_teslimat": min_teslimat})
    return donem.yanit(result.mappings().all())


# 4) Aylık müşteri harcaması: musteri + kullanici + siparis + odeme. "aylik" alt sorgusu (CTE)
#    müşteri-ay toplamlarını GROUP BY ile bulur; dönemde en çok harcayan :musteri_limiti müşteri
#    seçilir. LAG önceki SATIRI verir; ara ayda harcama yoksa o satır önceki takvim ayı değildir.
#    Bu yüzden LAG(ay) bir önceki ay değilse önceki ay harcaması 0, dönemin ilk ayında NULL olur.
MUSTERI_HARCAMA_SQL = """
    WITH aylik AS (
        SELECT s.musteri_id,
               CAST(date_trunc('month', s.olusturma_zamani) AS date) AS ay,
               COUNT(*)     AS siparis_sayisi,
               SUM(o.tutar) AS harcama
        FROM siparis s
        JOIN odeme o ON o.siparis_id = s.siparis_id
        WHERE s.durum = 'TESLIM_EDILDI' AND o.durum = 'BASARILI'
          AND s.olusturma_zamani >= :bas AND s.olusturma_zamani < :bit
        GROUP BY s.musteri_id, CAST(date_trunc('month', s.olusturma_zamani) AS date)
    ),
    en_cok AS (
        SELECT musteri_id, SUM(harcama) AS donem_toplami
        FROM aylik
        GROUP BY musteri_id
        ORDER BY donem_toplami DESC, musteri_id
        LIMIT :musteri_limiti
    )
    SELECT m.kullanici_id AS musteri_id, ku.ad || ' ' || ku.soyad AS musteri_adi,
           e.donem_toplami, a.ay, a.siparis_sayisi, a.harcama,
           CASE
               WHEN LAG(a.ay) OVER w = CAST(a.ay - INTERVAL '1 month' AS date) THEN LAG(a.harcama) OVER w
               WHEN a.ay > :ilk_ay THEN 0
           END AS onceki_ay_harcama
    FROM aylik a
    JOIN en_cok e     ON e.musteri_id = a.musteri_id
    JOIN musteri m    ON m.kullanici_id = a.musteri_id
    JOIN kullanici ku ON ku.kullanici_id = m.kullanici_id
    WINDOW w AS (PARTITION BY a.musteri_id ORDER BY a.ay)
    ORDER BY e.donem_toplami DESC, a.musteri_id, a.ay
"""


@router.get("/raporlar/musteri-harcama", response_model=MusteriHarcamaRaporu)
async def musteri_harcama(
    db: Veritabani, donem: DonemParam, musteri_limiti: Annotated[int, Query(ge=1, le=100)] = 10,
):
    result = await db.execute(text(MUSTERI_HARCAMA_SQL), {
        **donem.params(), "musteri_limiti": musteri_limiti, "ilk_ay": donem.baslangic.replace(day=1),
    })
    return donem.yanit(result.mappings().all())


# 5) Kupon etkinliği: kupon + siparis + odeme. Kupon bazında kullanım, indirim ve net ciro;
#    GROUP BY/HAVING. Kuponsuz siparişlerin ortalama sepeti skaler alt sorguyla bulunur
#    (karşılaştırma: kupon sepeti büyütüyor mu?).
KUPON_ETKINLIGI_SQL = """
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
                 AND s2.olusturma_zamani >= :bas AND s2.olusturma_zamani < :bit
           ) AS kuponsuz_ortalama_sepet
    FROM kupon k
    JOIN siparis s ON s.kupon_id = k.kupon_id
    JOIN odeme o   ON o.siparis_id = s.siparis_id
    WHERE s.durum = 'TESLIM_EDILDI' AND o.durum = 'BASARILI'
      AND s.olusturma_zamani >= :bas AND s.olusturma_zamani < :bit
    GROUP BY k.kupon_id, k.kod, k.indirim_orani
    HAVING COUNT(*) >= :min_kullanim
    ORDER BY net_ciro DESC, k.kupon_id
"""


@router.get("/raporlar/kupon-etkinligi", response_model=KuponEtkinligiRaporu)
async def kupon_etkinligi(db: Veritabani, donem: DonemParam, min_kullanim: EnAz = 1):
    result = await db.execute(text(KUPON_ETKINLIGI_SQL), {**donem.params(), "min_kullanim": min_kullanim})
    return donem.yanit(result.mappings().all())
