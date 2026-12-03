from datetime import datetime
from decimal import Decimal
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

AracTipi = Literal["MOTOSIKLET", "ARABA", "BISIKLET", "SCOOTER"]
CalismaDurumu = Literal["MUSAIT", "MESGUL", "PASIF"]


def plaka_normalize(plaka):
    """Plaka boşluksuz ve büyük harf saklanır ("34 abc 12" -> "34ABC12"); boşsa NULL.
    Kuryenin kendi formu ve admin hesap formu aynı kuralı kullanır."""
    if isinstance(plaka, str):
        return "".join(plaka.split()).upper() or None
    return plaka


class KuryeDurumRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    arac_tipi: AracTipi
    plaka: str | None = Field(default=None, max_length=15)
    calisma_durumu: CalismaDurumu

    @field_validator("plaka", mode="before")
    @classmethod
    def plaka_normalize_et(cls, plaka):
        return plaka_normalize(plaka)


class KuryeDurumResponse(BaseModel):
    arac_tipi: AracTipi
    plaka: str | None
    calisma_durumu: CalismaDurumu
    aktif_teslimat_var: bool


class HazirSiparisResponse(BaseModel):
    siparis_id: int
    isletme_adi: str
    il: str
    ilce: str
    olusturma_zamani: datetime


class HazirSiparisListesiResponse(BaseModel):
    siparisler: list[HazirSiparisResponse]
    sonraki_offset: int | None


class KuryeTeslimatAdresResponse(BaseModel):
    il: str
    ilce: str
    mahalle: str | None
    acik_adres: str


class KuryeTeslimatKalemResponse(BaseModel):
    urun_id: int
    ad: str
    adet: int


class AktifTeslimatResponse(BaseModel):
    siparis_id: int
    isletme_adi: str
    durum: Literal["HAZIR", "YOLDA"]
    olusturma_zamani: datetime
    toplam_tutar: Decimal
    adres: KuryeTeslimatAdresResponse
    kalemler: list[KuryeTeslimatKalemResponse]
    odeme_yontem: Literal["NAKIT", "KREDI_KARTI"]
    odeme_durumu: Literal["BEKLIYOR", "BASARILI", "BASARISIZ", "IADE"]


class TamamlananTeslimatResponse(BaseModel):
    siparis_id: int
    isletme_adi: str
    teslim_zamani: datetime
    teslimat_suresi_dakika: float | None


class KuryeGecmisResponse(BaseModel):
    siparisler: list[TamamlananTeslimatResponse]
    sonraki_offset: int | None


class KuryeIslemResponse(BaseModel):
    siparis_id: int
    durum: str
