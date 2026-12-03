from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator, model_validator

from app.schemas.auth import Sifre
from app.schemas.kurye import AracTipi, CalismaDurumu, plaka_normalize
from app.utils.telefon import TelefonAlani

# Admin hesap yönetimi (rapor 5.3). Uzunluk sınırları kullanici/kurye/admin sütunlarıyla aynıdır.
# sifre_hash hiçbir yanıtta yoktur (rapor 5.4: parola özeti başka kullanıcıların sorgularında gösterilmez).

Rol = Literal["MUSTERI", "KURYE", "ADMIN"]


class HesapResponse(BaseModel):
    kullanici_id: int
    ad: str
    soyad: str
    email: str
    telefon: str | None
    rol: Rol
    kayit_tarihi: datetime
    aktif_mi: bool
    # Rolün alt tablosundan; başka rollerde null
    sadakat_puani: int | None
    arac_tipi: AracTipi | None
    plaka: str | None
    calisma_durumu: CalismaDurumu | None
    yetki_seviyesi: int | None


class HesapListesiResponse(BaseModel):
    hesaplar: list[HesapResponse]
    sonraki_offset: int | None


class HesapOlusturRequest(BaseModel):
    """Yalnız KURYE ve ADMIN açılır; müşteri kendi kaydolur (/auth/register)."""
    # str_strip_whitespace kullanılmaz: şifredeki boşluklar şifrenin parçasıdır, kırpılmamalı
    model_config = ConfigDict(extra="forbid")

    rol: Literal["KURYE", "ADMIN"]
    ad: str = Field(min_length=1, max_length=50)
    soyad: str = Field(min_length=1, max_length=50)
    email: EmailStr = Field(max_length=100)
    telefon: TelefonAlani = None
    sifre: Sifre
    # KURYE için
    arac_tipi: AracTipi | None = None
    plaka: str | None = Field(default=None, max_length=15)
    # ADMIN için (rapor 3.4: 1-5, varsayılan 1)
    yetki_seviyesi: int | None = Field(default=None, ge=1, le=5)

    @field_validator("ad", "soyad", "email", mode="before")
    @classmethod
    def bosluk_kirp(cls, v):
        # Uzunluk kontrolünden önce kırpılır: "   " boş sayılır
        return v.strip() if isinstance(v, str) else v

    @field_validator("plaka", mode="before")
    @classmethod
    def plaka_normalize_et(cls, plaka):
        return plaka_normalize(plaka)

    @model_validator(mode="after")
    def rol_alanlari(self):
        if self.rol == "KURYE":
            if self.arac_tipi is None:
                raise ValueError("Kurye için araç tipi zorunlu")
            if self.yetki_seviyesi is not None:
                raise ValueError("Yetki seviyesi yalnız admin içindir")
        else:
            if self.arac_tipi is not None or self.plaka is not None:
                raise ValueError("Araç bilgisi yalnız kurye içindir")
            if self.yetki_seviyesi is None:
                self.yetki_seviyesi = 1
        return self


class AktiflikRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    aktif_mi: bool
