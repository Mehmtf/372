from typing import Optional
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator
from app.utils.konum import il_ilce_gecerli_mi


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

    @model_validator(mode="after")
    def il_ilce_listede(self):
        # İl ve ilçe serbest metin değil: app/data/il_ilce.json'daki yazımla birebir olmalı
        # ve ilçe o ile ait olmalı. Hatalıysa 422 döner.
        if not il_ilce_gecerli_mi(self.il, self.ilce):
            raise ValueError("Invalid il/ilce")
        return self


class AdresResponse(BaseModel):
    adres_id: int
    baslik: Optional[str]
    il: str
    ilce: str
    mahalle: Optional[str]
    acik_adres: str
    # Bir siparişte kullanıldıysa düzenleme yeni kayıt açar (rapor 3.5)
    kullanildi_mi: bool
