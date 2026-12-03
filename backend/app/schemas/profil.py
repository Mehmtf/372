from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.schemas.auth import Sifre
from app.utils.telefon import TelefonAlani

# Profilim (rapor 5.2): ad, soyad, telefon ve şifre güncellenir. Kimlik, rol ve e-posta değişmez.


class ProfilResponse(BaseModel):
    kullanici_id: int
    ad: str
    soyad: str
    email: str
    telefon: str | None
    rol: Literal["MUSTERI", "KURYE", "ADMIN"]
    kayit_tarihi: datetime
    sadakat_puani: int | None   # yalnız müşteride


class ProfilGuncelleRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    ad: str = Field(min_length=1, max_length=50)
    soyad: str = Field(min_length=1, max_length=50)
    telefon: TelefonAlani = None

    @field_validator("ad", "soyad", mode="before")
    @classmethod
    def bosluk_kirp(cls, v):
        return v.strip() if isinstance(v, str) else v


class ProfilGuncelleResponse(BaseModel):
    profil: ProfilResponse
    # Ad token'ın içinde taşınır; menüdeki ad güncellensin diye yeni token verilir
    access_token: str
    token_type: str = "bearer"


class SifreDegistirRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    mevcut_sifre: str = Field(min_length=1, max_length=200)
    yeni_sifre: Sifre
