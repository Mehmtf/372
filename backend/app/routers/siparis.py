import json
from decimal import Decimal
from typing import Annotated
from fastapi import APIRouter, Depends, HTTPException, Path, Query, status
from sqlalchemy import text
from sqlalchemy.exc import DBAPIError
from sqlalchemy.ext.asyncio import AsyncSession
from app.database import get_db
from app.dependencies import require_role
from app.schemas.katalog import INT4_MAX
from app.schemas.siparis import (
    KuponOnizleme, SiparisDetayResponse, SiparisListesiResponse, SiparisOlusturRequest, SiparisOlusturResponse,
    YorumRequest,
)
from app.utils.is_kurali import is_kurali_hatasi

# Müşteri: Siparişi onayla (rapor 5.2, 6.1) ve sepet ekranı için kupon önizlemesi.
# Bütün iş kuralları veritabanı fonksiyonlarında (siparis_olustur, kupon_dogrula); burası
# yalnız girdiyi doğrular, fonksiyonu çağırır, COMMIT eder ve hatayı HTTP'ye çevirir.
siparis_router = APIRouter()
kupon_router = APIRouter()


@siparis_router.post("", response_model=SiparisOlusturResponse, status_code=status.HTTP_201_CREATED)
async def siparis_ver(
    payload: SiparisOlusturRequest,
    kullanici: dict = Depends(require_role("MUSTERI")),
    db: AsyncSession = Depends(get_db),
):
    # Kalemler fonksiyona tek JSON dizisi olarak gider. Fiyat metin olarak yazılır ("135.50"):
    # float'a çevrilmez ki kuruş kaybolmasın; SQL tarafında ::numeric okunur.
    kalemler = json.dumps([
        {"urun_id": k.urun_id, "adet": k.adet, "birim_fiyat": str(k.birim_fiyat)}
        for k in payload.kalemler
    ])
    try:
        # Fonksiyon bu transaction'ın içinde çalışır. COMMIT'te ertelenmiş chk_siparis
        # tetikleyicisi siparişi bir kez daha denetler; herhangi bir hata her şeyi geri alır.
        result = await db.execute(
            text("""
                SELECT siparis_olustur(:musteri_id, :adres_id, :isletme_id,
                                       CAST(:kalemler AS jsonb), :odeme_yontem, :kupon_kod)
            """),
            {
                "musteri_id": kullanici["kullanici_id"],  # istekten değil token'dan
                "adres_id": payload.adres_id,
                "isletme_id": payload.isletme_id,
                "kalemler": kalemler,
                "odeme_yontem": payload.odeme_yontem,
                "kupon_kod": payload.kupon_kod or None,
            },
        )
        siparis_id = result.scalar_one()
        await db.commit()
    except DBAPIError as e:
        await db.rollback()
        hata = is_kurali_hatasi(e)
        if hata is None:
            raise  # beklenmeyen veritabanı hatası: 500
        raise hata from e

    result = await db.execute(
        text("""
            SELECT s.siparis_id, s.ara_toplam, s.indirim_tutari, s.toplam_tutar,
                   o.yontem AS odeme_yontem, o.durum AS odeme_durumu
            FROM siparis s
            JOIN odeme o ON o.siparis_id = s.siparis_id
            WHERE s.siparis_id = :siparis_id AND s.musteri_id = :musteri_id
        """),
        {"siparis_id": siparis_id, "musteri_id": kullanici["kullanici_id"]},
    )
    return result.mappings().one()


SiparisKimligi = Annotated[int, Path(ge=1, le=INT4_MAX)]
MusteriOturumu = Annotated[dict, Depends(require_role("MUSTERI"))]
Veritabani = Annotated[AsyncSession, Depends(get_db)]


@siparis_router.get("", response_model=SiparisListesiResponse)
async def siparisleri_listele(
    kullanici: MusteriOturumu,
    db: Veritabani,
    limit: Annotated[int, Query(ge=1, le=100)] = 20,
    offset: Annotated[int, Query(ge=0, le=9_223_372_036_854_775_807)] = 0,
):
    result = await db.execute(text("""
        SELECT s.siparis_id, s.isletme_id, i.ad AS isletme_adi, s.durum,
               s.olusturma_zamani, s.teslim_zamani, s.ara_toplam, s.indirim_tutari, s.toplam_tutar,
               o.yontem AS odeme_yontem, o.durum AS odeme_durumu
        FROM siparis s
        JOIN isletme i ON i.isletme_id = s.isletme_id
        JOIN odeme o ON o.siparis_id = s.siparis_id
        WHERE s.musteri_id = :musteri_id
        ORDER BY s.olusturma_zamani DESC, s.siparis_id DESC
        LIMIT :satir_siniri OFFSET :offset
    """), {"musteri_id": kullanici["kullanici_id"], "satir_siniri": limit + 1, "offset": offset})
    siparisler = result.mappings().all()
    return {
        "siparisler": siparisler[:limit],
        "sonraki_offset": offset + limit if len(siparisler) > limit else None,
    }


async def _siparis_detayini_oku(db: AsyncSession, siparis_id: int, musteri_id: int) -> SiparisDetayResponse:
    # Sipariş, ödeme ve geçmiş aynı sorgu anından gelir. Siparişteki adres ve fiyat arşiv değerleridir.
    result = await db.execute(text("""
        SELECT s.siparis_id, s.isletme_id, i.ad AS isletme_adi, s.durum,
               s.olusturma_zamani, s.teslim_zamani, s.ara_toplam, s.indirim_tutari, s.toplam_tutar,
               o.yontem AS odeme_yontem, o.durum AS odeme_durumu, o.odeme_zamani,
               jsonb_build_object(
                   'adres_id', a.adres_id, 'baslik', a.baslik, 'il', a.il, 'ilce', a.ilce,
                   'mahalle', a.mahalle, 'acik_adres', a.acik_adres
               ) AS adres,
               COALESCE((
                   SELECT jsonb_agg(jsonb_build_object(
                       'urun_id', sk.urun_id, 'ad', u.ad, 'adet', sk.adet,
                       'birim_fiyat', CAST(sk.birim_fiyat AS text),
                       'ara_toplam', CAST(sk.adet * sk.birim_fiyat AS text)
                   ) ORDER BY sk.urun_id)
                   FROM siparis_kalemi sk
                   JOIN urun u ON u.urun_id = sk.urun_id
                   WHERE sk.siparis_id = s.siparis_id
               ), CAST('[]' AS jsonb)) AS kalemler,
               COALESCE((
                   SELECT jsonb_agg(jsonb_build_object(
                       'log_id', l.log_id, 'eski_durum', l.eski_durum, 'yeni_durum', l.yeni_durum,
                       'degisim_zamani', l.degisim_zamani
                   ) ORDER BY l.log_id)
                   FROM siparis_durum_log l
                   WHERE l.siparis_id = s.siparis_id
               ), CAST('[]' AS jsonb)) AS durum_gecmisi,
               (
                   SELECT jsonb_build_object('puan', y.puan, 'metin', y.metin, 'tarih', y.tarih)
                   FROM yorum y
                   WHERE y.siparis_id = s.siparis_id
               ) AS yorum
        FROM siparis s
        JOIN isletme i ON i.isletme_id = s.isletme_id
        JOIN odeme o ON o.siparis_id = s.siparis_id
        JOIN adres a ON a.adres_id = s.adres_id AND a.musteri_id = s.musteri_id
        WHERE s.siparis_id = :siparis_id AND s.musteri_id = :musteri_id
    """), {"siparis_id": siparis_id, "musteri_id": musteri_id})
    siparis = result.mappings().one_or_none()
    if siparis is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail={"kod": "SIPARIS_BULUNAMADI"})
    return SiparisDetayResponse.model_validate(siparis)


@siparis_router.get("/{siparis_id}", response_model=SiparisDetayResponse)
async def siparis_detayi(siparis_id: SiparisKimligi, kullanici: MusteriOturumu, db: Veritabani):
    return await _siparis_detayini_oku(db, siparis_id, kullanici["kullanici_id"])


@siparis_router.post("/{siparis_id}/iptal", response_model=SiparisDetayResponse)
async def siparisi_iptal_et(siparis_id: SiparisKimligi, kullanici: MusteriOturumu, db: Veritabani):
    musteri_id = kullanici["kullanici_id"]
    try:
        await db.execute(
            text("SELECT siparis_iptal(:siparis_id, :musteri_id)"),
            {"siparis_id": siparis_id, "musteri_id": musteri_id},
        )
        yanit = await _siparis_detayini_oku(db, siparis_id, musteri_id)
        await db.commit()
        return yanit
    except DBAPIError as e:
        await db.rollback()
        hata = is_kurali_hatasi(e)
        if hata is None:
            raise
        raise hata from e
    except Exception:
        await db.rollback()
        raise


@kupon_router.get("/dogrula", response_model=KuponOnizleme)
async def kupon_onizle(
    kod: Annotated[str, Query(min_length=1, max_length=20)],
    ara_toplam: Annotated[Decimal, Query(ge=0, max_digits=10, decimal_places=2)],
    kullanici: dict = Depends(require_role("MUSTERI")),
    db: AsyncSession = Depends(get_db),
):
    """Sepet ekranında "Uygula" için: kupon bu ara toplamla geçerli mi, indirim ne kadar?

    Yalnız bilgi amaçlıdır; kupon hakkı burada düşülmez ve kilitlenmez. Sipariş onayında
    siparis_olustur aynı kuralları (kupon_dogrula) kilit altında yeniden denetler.
    """
    try:
        result = await db.execute(
            text("SELECT kod, indirim_orani, indirim_tutari FROM kupon_dogrula(:kod, :ara_toplam)"),
            {"kod": kod, "ara_toplam": ara_toplam},
        )
        return result.mappings().one()
    except DBAPIError as e:
        await db.rollback()
        hata = is_kurali_hatasi(e)
        if hata is None:
            raise
        raise hata from e


@siparis_router.put("/{siparis_id}/yorum", response_model=SiparisDetayResponse)
async def siparisi_degerlendir(
    siparis_id: SiparisKimligi, payload: YorumRequest, kullanici: MusteriOturumu, db: Veritabani,
):
    # Değerlendirme (rapor 3.8, 5.2): siparişe bir yorum; varsa güncellenir. Tek komut:
    # UNIQUE (siparis_id) sayesinde eşzamanlı iki istek de ikinci yorum açamaz.
    # Sahiplik burada (SELECT ... WHERE musteri_id), "yalnız TESLIM_EDILDI" kuralı trg_yorum_koru'da.
    # Güncellemede tarih değişmez: ilk değerlendirme zamanı korunur.
    # INSERT ... SELECT'te parametre tipi bağlamdan çıkmaz; CAST ile açıkça verilir.
    musteri_id = kullanici["kullanici_id"]
    try:
        result = await db.execute(text("""
            INSERT INTO yorum (siparis_id, puan, metin)
            SELECT s.siparis_id, CAST(:puan AS int), CAST(:metin AS text)
            FROM siparis s
            WHERE s.siparis_id = :siparis_id AND s.musteri_id = :musteri_id
            ON CONFLICT (siparis_id) DO UPDATE SET puan = EXCLUDED.puan, metin = EXCLUDED.metin
            RETURNING yorum_id
        """), {"siparis_id": siparis_id, "musteri_id": musteri_id, "puan": payload.puan, "metin": payload.metin})
        if result.scalar_one_or_none() is None:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail={"kod": "SIPARIS_BULUNAMADI"})
        yanit = await _siparis_detayini_oku(db, siparis_id, musteri_id)
        await db.commit()
        return yanit
    except DBAPIError as e:
        await db.rollback()
        hata = is_kurali_hatasi(e)
        if hata is None:
            raise
        raise hata from e
    except Exception:
        await db.rollback()
        raise
