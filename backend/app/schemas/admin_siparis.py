from datetime import datetime
from decimal import Decimal
from typing import Literal

from pydantic import BaseModel, ConfigDict, computed_field

from app.schemas.katalog import Kimlik

# Admin sipariş yönetimi (rapor 5.3). Aksiyon bayrakları arayüz içindir; asıl kontrol
# veritabanı işlevlerindedir (admin_siparis_hazirla, admin_kurye_ata, admin_siparis_iptal).

SiparisDurumu = Literal["HAZIRLANIYOR", "HAZIR", "YOLDA", "TESLIM_EDILDI", "IPTAL"]
# AKTIF: henüz son duruma ulaşmamış siparişler (operasyon kuyruğu)
DurumFiltresi = Literal["AKTIF", "HAZIRLANIYOR", "HAZIR", "YOLDA", "TESLIM_EDILDI", "IPTAL"]


class AdminSiparisResponse(BaseModel):
    siparis_id: int
    durum: SiparisDurumu
    olusturma_zamani: datetime
    teslim_zamani: datetime | None
    isletme_id: int
    isletme_adi: str
    musteri_id: int
    musteri_adi: str
    il: str
    ilce: str
    toplam_tutar: Decimal
    odeme_yontem: str
    odeme_durumu: str
    kurye_id: int | None
    kurye_adi: str | None

    @computed_field
    @property
    def hazirlanabilir(self) -> bool:
        return self.durum == "HAZIRLANIYOR"

    @computed_field
    @property
    def kurye_atanabilir(self) -> bool:
        return self.durum == "HAZIR" and self.kurye_id is None

    @computed_field
    @property
    def iptal_edilebilir(self) -> bool:
        return self.durum in ("HAZIRLANIYOR", "HAZIR")


class AdminSiparisListesiResponse(BaseModel):
    siparisler: list[AdminSiparisResponse]
    sonraki_offset: int | None


class KuryeAtaRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    kurye_id: Kimlik


class MusaitKuryeResponse(BaseModel):
    kullanici_id: int
    ad: str
    soyad: str
    arac_tipi: str
