import re
from datetime import date
from decimal import Decimal
from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.schemas.katalog import INT4_MAX

# Admin kupon yönetimi (rapor 3.6, 5.3). Sınırlar kupon tablosunun kısıtlarıyla aynıdır.
# Kod yalnız oluştururken verilir; sonradan değişmez (müşteriye verilmiş kodun anlamı değişmesin).

# [0-9] ve A-Z: Python'da \w Unicode harfleri de kabul eder; veritabanındaki ck_kupon_kod ile aynı kural
_KOD_RE = re.compile(r"[A-Z0-9_-]{3,20}")

IndirimOrani = Annotated[Decimal, Field(gt=0, le=100, max_digits=5, decimal_places=2)]
MinTutar = Annotated[Decimal, Field(ge=0, max_digits=8, decimal_places=2)]
KalanHak = Annotated[int, Field(ge=0, le=INT4_MAX)]


class KuponGuncelleRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    indirim_orani: IndirimOrani
    min_tutar: MinTutar = Decimal("0")
    son_kullanma_tarihi: date
    kullanim_limiti: KalanHak = 1


class KuponEkleRequest(KuponGuncelleRequest):
    kod: str

    @field_validator("kod", mode="before")
    @classmethod
    def kod_normalize(cls, kod):
        # Boşluklar silinir, büyük harfe çevrilir: " hosgeldin 10 " -> "HOSGELDIN10"
        if isinstance(kod, str):
            kod = "".join(kod.split()).upper()
            if not _KOD_RE.fullmatch(kod):
                raise ValueError("Kod 3-20 karakter olmalı: A-Z harfler, rakamlar, _ ve -")
        return kod


class KuponResponse(BaseModel):
    kupon_id: int
    kod: str
    indirim_orani: Decimal
    min_tutar: Decimal
    son_kullanma_tarihi: date
    kullanim_limiti: int
    aktif_mi: bool
    suresi_doldu: bool      # Türkiye tarihine göre (kupon_dogrula ile aynı)
    kullanim_sayisi: int    # iptal edilmemiş siparişlerde kullanım
