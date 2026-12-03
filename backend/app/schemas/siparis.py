from datetime import datetime
from decimal import Decimal
from typing import Literal, Optional
from pydantic import BaseModel, ConfigDict, Field, computed_field, field_validator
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


class SiparisOzetResponse(SiparisOlusturResponse):
    isletme_id: int
    isletme_adi: str
    durum: str
    olusturma_zamani: datetime
    teslim_zamani: datetime | None

    @computed_field
    @property
    def iptal_edilebilir(self) -> bool:
        return self.durum in ("HAZIRLANIYOR", "HAZIR")


class SiparisListesiResponse(BaseModel):
    siparisler: list[SiparisOzetResponse]
    sonraki_offset: int | None


class SiparisAdresResponse(BaseModel):
    adres_id: int
    baslik: str | None
    il: str
    ilce: str
    mahalle: str | None
    acik_adres: str


class SiparisKalemiResponse(BaseModel):
    urun_id: int
    ad: str
    adet: int
    birim_fiyat: Decimal
    ara_toplam: Decimal


class SiparisDurumLogResponse(BaseModel):
    log_id: int
    eski_durum: str | None
    yeni_durum: str
    degisim_zamani: datetime


class SiparisYorumResponse(BaseModel):
    puan: int
    metin: str | None
    tarih: datetime


class SiparisDetayResponse(SiparisOzetResponse):
    adres: SiparisAdresResponse
    kalemler: list[SiparisKalemiResponse]
    durum_gecmisi: list[SiparisDurumLogResponse]
    odeme_zamani: datetime | None
    yorum: SiparisYorumResponse | None

    # Değerlendirme (rapor 5.2): yalnız teslim edilmiş siparişe; yorum varsa güncellenir
    @computed_field
    @property
    def degerlendirilebilir(self) -> bool:
        return self.durum == "TESLIM_EDILDI"


class YorumRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    puan: int = Field(ge=1, le=5)
    metin: str | None = Field(default=None, max_length=1000)

    @field_validator("metin")
    @classmethod
    def bos_metin_null(cls, metin):
        # Boş metin '' yerine NULL saklanır (metin isteğe bağlıdır)
        if metin is None:
            return None
        return metin.strip() or None
