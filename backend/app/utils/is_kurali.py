"""Veritabanı fonksiyonlarının (siparis_olustur, siparis_iptal, kupon_dogrula, kurye_* ve admin_*) iş kuralı hatalarını HTTP'ye çevirir.

Fonksiyonlar kural ihlalinde RAISE EXCEPTION 'STOK_YETERSIZ' gibi sabit bir anahtar fırlatır
(SQLSTATE P0001); ayrıntı (hangi ürün, kalan stok...) DETAIL içinde JSON'dur. SQLAlchemy bu
hatayı DBAPIError olarak sarar: e.orig.sqlstate SQLSTATE kodunu, e.orig.__cause__ asyncpg'nin
kendi hatasını (message, detail) taşır.

API yanıtı: {"detail": {"kod": "STOK_YETERSIZ", "urun_id": 3, "stok": 1}}
"""
import json
from fastapi import HTTPException, status
from sqlalchemy.exc import DBAPIError

# 422: istek kendisi hatalı. 409: istek doğru ama veritabanının şu anki durumu izin vermiyor
# (stok bitti, fiyat değişti, kupon tükendi...): arayüz güncel bilgiyi alıp kullanıcıya gösterir.
_HTTP_KODU = {
    "ODEME_YONTEMI_GECERSIZ": status.HTTP_422_UNPROCESSABLE_ENTITY,
    "SEPET_BOS": status.HTTP_422_UNPROCESSABLE_ENTITY,
    "KALEM_GECERSIZ": status.HTTP_422_UNPROCESSABLE_ENTITY,
    "SIPARIS_BULUNAMADI": status.HTTP_404_NOT_FOUND,
    "HESAP_BULUNAMADI": status.HTTP_404_NOT_FOUND,
    "KURYE_HESAP_GECERSIZ": status.HTTP_401_UNAUTHORIZED,
}


def is_kurali_hatasi(e: DBAPIError) -> HTTPException | None:
    """Hata bir iş kuralı RAISE'i ise karşılık gelen HTTPException'ı döner, değilse None."""
    if getattr(e.orig, "sqlstate", None) != "P0001":
        return None
    asil = e.orig.__cause__
    kod = getattr(asil, "message", None) or str(e.orig)
    detay = {}
    if getattr(asil, "detail", None):
        try:
            # Ondalıklar metin kalsın ("185.00"): API'de para her yerde metin
            detay = json.loads(asil.detail, parse_float=str)
        except ValueError:
            pass
    http_kodu = _HTTP_KODU.get(kod, status.HTTP_409_CONFLICT)
    basliklar = {"WWW-Authenticate": "Bearer"} if http_kodu == status.HTTP_401_UNAUTHORIZED else None
    return HTTPException(status_code=http_kodu, detail={"kod": kod, **detay}, headers=basliklar)
