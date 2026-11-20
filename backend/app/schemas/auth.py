from typing import Optional
from pydantic import BaseModel, EmailStr, Field, field_validator


# Uzunluk sınırları kullanici tablosundaki VARCHAR boyutlarıyla aynıdır
class RegisterRequest(BaseModel):
    ad: str = Field(min_length=1, max_length=50)
    soyad: str = Field(min_length=1, max_length=50)
    email: EmailStr = Field(max_length=100)
    telefon: Optional[str] = Field(default=None, max_length=20)
    sifre: str = Field(min_length=8)

    @field_validator("sifre")
    @classmethod
    def sifre_bcrypt_siniri(cls, v: str) -> str:
        # bcrypt en fazla 72 bayt işler; Türkçe karakterler 2 bayt sayılır
        if len(v.encode("utf-8")) > 72:
            raise ValueError("Şifre çok uzun")
        return v


class LoginRequest(BaseModel):
    email: EmailStr
    sifre: str


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"


class UserResponse(BaseModel):
    kullanici_id: int
    ad: str
    soyad: str
    email: str
    rol: str


class CurrentUserResponse(BaseModel):
    kullanici_id: int
    ad: str
    rol: str
