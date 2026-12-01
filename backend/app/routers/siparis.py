import json
from decimal import Decimal
from typing import Annotated
from fastapi import APIRouter, Depends, Query, status
from sqlalchemy import text
from sqlalchemy.exc import DBAPIError
from sqlalchemy.ext.asyncio import AsyncSession
from app.database import get_db
from app.dependencies import require_role
from app.schemas.siparis import KuponOnizleme, SiparisOlusturRequest, SiparisOlusturResponse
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
