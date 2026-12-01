from decimal import Decimal
from typing import Optional
from pydantic import BaseModel

# Müşteri: İşletmeler ve ürünler (rapor 5.2). Yalnız aktif işletme ve ürünler döner.
# Para ve puan Decimal: JSON'da metin olarak gelir ("135.50", "4.50").


class IsletmeKarti(BaseModel):
    isletme_id: int
    ad: str
    tur: str
    il: str
    ilce: str
    min_sepet_tutari: Decimal
    # v_isletme_puan: teslim edilmiş siparişlerin yorumlarından AVG(puan); yorum yoksa NULL (rapor 3.5)
    ortalama_puan: Optional[Decimal]
    yorum_sayisi: int


class UrunKarti(BaseModel):
    urun_id: int
    kategori_id: int
    kategori_adi: str
    ad: str
    fiyat: Decimal
    stok: int


class IsletmeDetay(IsletmeKarti):
    telefon: Optional[str]
    urunler: list[UrunKarti]
