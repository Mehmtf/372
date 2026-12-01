from decimal import Decimal
from typing import Annotated, Literal, Optional
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator
from app.utils.konum import il_ilce_gecerli_mi
from app.utils.telefon import TelefonAlani

# Admin katalog (rapor 5.3, 3.5, 3.6). Uzunluk ve sayı sınırları tablolardaki tiplerle aynıdır.
#
# Para alanları Decimal: float ikili sistemde 0.1'i tam tutamaz (0.1 + 0.2 = 0.30000000000000004).
# max_digits=8, decimal_places=2 -> numeric(8,2): en fazla 999999.99, en fazla 2 ondalık.
# JSON yanıtta Decimal "120.00" gibi metin olarak döner; hassasiyet kaybolmaz.

# SERIAL sütunları 32 bit (int4). Daha büyük sayı veritabanına giderse 500 hatası olurdu; 422 dönsün.
INT4_MAX = 2_147_483_647
Kimlik = Annotated[int, Field(ge=1, le=INT4_MAX)]


class _Istek(BaseModel):
    # Baştaki/sondaki boşluklar uzunluk kontrolünden önce silinir
    model_config = ConfigDict(str_strip_whitespace=True)


class AktiflikRequest(BaseModel):
    # Fiziksel silme yok: kayıt pasife alınır veya tekrar aktif yapılır
    aktif_mi: bool


# ---------------------------------------------------------------- İşletme

class IsletmeRequest(_Istek):
    ad: str = Field(min_length=1, max_length=100)
    tur: Literal["RESTORAN", "MARKET"]
    telefon: TelefonAlani = None
    il: str = Field(min_length=1, max_length=40)
    ilce: str = Field(min_length=1, max_length=40)
    # Rapor 3.5: indirim öncesi sepet ara toplamına uygulanır
    min_sepet_tutari: Decimal = Field(default=Decimal("0"), ge=0, max_digits=8, decimal_places=2)

    @model_validator(mode="after")
    def il_ilce_listede(self):
        # Adres ile aynı liste (app/data/il_ilce.json): kurye il/ilçe filtresi ikisini eşleştirir
        if not il_ilce_gecerli_mi(self.il, self.ilce):
            raise ValueError("Invalid il/ilce")
        return self


class IsletmeResponse(BaseModel):
    isletme_id: int
    ad: str
    tur: str
    telefon: Optional[str]
    il: str
    ilce: str
    min_sepet_tutari: Decimal
    aktif_mi: bool
    urun_sayisi: int


# ---------------------------------------------------------------- Kategori

class KategoriRequest(_Istek):
    ad: str = Field(min_length=1, max_length=50)


class KategoriResponse(BaseModel):
    kategori_id: int
    ad: str
    urun_sayisi: int


# ---------------------------------------------------------------- Ürün

class UrunGuncelleRequest(_Istek):
    # isletme_id yok: ürün başka işletmeye taşınamaz (trg_urun_koru).
    # stok yok: stok yalnız fark ile değişir (StokRequest).
    kategori_id: Kimlik
    ad: str = Field(min_length=1, max_length=100)
    fiyat: Decimal = Field(gt=0, max_digits=8, decimal_places=2)


class UrunEkleRequest(UrunGuncelleRequest):
    isletme_id: Kimlik
    stok: int = Field(default=0, ge=0, le=1_000_000)


class StokRequest(BaseModel):
    # Eklenecek (+) veya düşülecek (-) miktar. Mutlak değer alınmaz: admin ekranda 10 görürken
    # bir sipariş stoğu 8'e indirirse "50 yap" o satışı yok sayardı (kayıp güncelleme).
    fark: int = Field(ge=-1_000_000, le=1_000_000)

    @field_validator("fark")
    @classmethod
    def sifir_olamaz(cls, v: int) -> int:
        if v == 0:
            raise ValueError("fark 0 olamaz")
        return v


class UrunResponse(BaseModel):
    urun_id: int
    isletme_id: int
    kategori_id: int
    kategori_adi: str
    ad: str
    fiyat: Decimal
    stok: int
    aktif_mi: bool
