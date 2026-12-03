from typing import Annotated
from pydantic import AfterValidator, BaseModel, EmailStr, Field
from app.utils.telefon import TelefonAlani


def sifre_bcrypt_siniri(v: str) -> str:
    # bcrypt en fazla 72 bayt işler; Türkçe karakterler 2 bayt sayılır
    if len(v.encode("utf-8")) > 72:
        raise ValueError("Şifre çok uzun")
    return v


# Yeni şifre kuralı tek yerde: kayıt, admin hesap açma ve Profilim aynı tipi kullanır
Sifre = Annotated[str, Field(min_length=8), AfterValidator(sifre_bcrypt_siniri)]


# Uzunluk sınırları kullanici tablosundaki VARCHAR boyutlarıyla aynıdır
class RegisterRequest(BaseModel):
    ad: str = Field(min_length=1, max_length=50)
    soyad: str = Field(min_length=1, max_length=50)
    email: EmailStr = Field(max_length=100)
    # 0 ile başlayan 11 hane rakam veya boş (NULL); hatalıysa 422
    telefon: TelefonAlani = None
    sifre: Sifre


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
