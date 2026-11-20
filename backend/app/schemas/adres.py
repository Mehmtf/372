from typing import Optional
from pydantic import BaseModel, ConfigDict, Field, field_validator


# Uzunluk sınırları adres tablosundaki VARCHAR boyutlarıyla aynıdır.
# musteri_id istekte yoktur: sahibi her zaman token'daki kullanıcıdır.
class AdresRequest(BaseModel):
    # Baştaki/sondaki boşluklar uzunluk kontrolünden önce silinir
    model_config = ConfigDict(str_strip_whitespace=True)

    baslik: Optional[str] = Field(default=None, max_length=30)
    il: str = Field(min_length=1, max_length=40)
    ilce: str = Field(min_length=1, max_length=40)
    mahalle: Optional[str] = Field(default=None, max_length=60)
    acik_adres: str = Field(min_length=1, max_length=255)

    @field_validator("baslik", "mahalle")
    @classmethod
    def bos_ise_null(cls, v: Optional[str]) -> Optional[str]:
        # İsteğe bağlı alan boş bırakıldıysa veritabanında '' yerine NULL saklanır
        return v or None


class AdresResponse(BaseModel):
    adres_id: int
    baslik: Optional[str]
    il: str
    ilce: str
    mahalle: Optional[str]
    acik_adres: str
    # Bir siparişte kullanıldıysa düzenleme yeni kayıt açar (rapor 3.5)
    kullanildi_mi: bool
