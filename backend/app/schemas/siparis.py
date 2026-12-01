from decimal import Decimal
from typing import Literal, Optional
from pydantic import BaseModel, ConfigDict, Field
from app.schemas.katalog import Kimlik

# Müşteri: Siparişi onayla (rapor 5.2, 6.1). musteri_id istekte yoktur: token'dan gelir.
# Tutarlar istekte yoktur: sunucu (siparis_olustur) güncel fiyatlarla hesaplar.


class SiparisKalemiRequest(BaseModel):
    urun_id: Kimlik
    adet: int = Field(ge=1, le=1000)
    # Müşterinin sepette GÖRDÜĞÜ fiyat. Kaydedilmez; güncel fiyattan farklıysa sipariş
    # reddedilir (FIYAT_DEGISTI) ki müşteri görmediği tutarı ödemesin.
    birim_fiyat: Decimal = Field(gt=0, max_digits=8, decimal_places=2)


class SiparisOlusturRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    adres_id: Kimlik
    isletme_id: Kimlik
    odeme_yontem: Literal["KREDI_KARTI", "NAKIT"]
    kupon_kod: Optional[str] = Field(default=None, max_length=20)
    kalemler: list[SiparisKalemiRequest] = Field(min_length=1, max_length=50)


class SiparisOlusturResponse(BaseModel):
    siparis_id: int
    ara_toplam: Decimal
    indirim_tutari: Decimal
    toplam_tutar: Decimal
    odeme_yontem: str
    odeme_durumu: str


class KuponOnizleme(BaseModel):
    kod: str
    indirim_orani: Decimal
    indirim_tutari: Decimal
