from datetime import date
from decimal import Decimal

from pydantic import BaseModel, computed_field

# Admin raporlar (rapor 5.3, 7.1). Para alanları Decimal (JSON'da metin), süreler dakika.


class RaporDonemi(BaseModel):
    baslangic: date
    bitis: date


class IsletmeCiroSatiri(BaseModel):
    isletme_id: int
    isletme_adi: str
    tur: str
    il: str
    ilce: str
    siparis_sayisi: int
    ciro: Decimal
    ortalama_sepet: Decimal
    ortalamadan_fark: Decimal   # ciro - (dönemdeki işletme cirolarının ortalaması)


class UrunSiralamaSatiri(BaseModel):
    il: str
    ilce: str
    sira: int
    urun_id: int
    urun_adi: str
    isletme_adi: str
    kategori: str
    toplam_adet: int
    toplam_tutar: Decimal


class KuryePerformansSatiri(BaseModel):
    kurye_id: int
    kurye_adi: str
    arac_tipi: str
    teslimat_sayisi: int
    ortalama_sure_dk: Decimal | None
    en_kisa_sure_dk: Decimal | None
    en_uzun_sure_dk: Decimal | None
    tasinan_tutar: Decimal


class MusteriHarcamaSatiri(BaseModel):
    musteri_id: int
    musteri_adi: str
    donem_toplami: Decimal
    ay: date
    siparis_sayisi: int
    harcama: Decimal
    # Önceki takvim ayı: o ay harcama yoksa 0; dönemin ilk ayında bilinmediği için null
    onceki_ay_harcama: Decimal | None

    @computed_field
    @property
    def degisim(self) -> Decimal | None:
        return None if self.onceki_ay_harcama is None else self.harcama - self.onceki_ay_harcama


class KuponEtkinligiSatiri(BaseModel):
    kupon_id: int
    kod: str
    indirim_orani: Decimal
    kullanim_sayisi: int
    brut_tutar: Decimal
    toplam_indirim: Decimal
    net_ciro: Decimal
    ortalama_sepet: Decimal
    kuponsuz_ortalama_sepet: Decimal | None


class IsletmeCiroRaporu(RaporDonemi):
    satirlar: list[IsletmeCiroSatiri]


class UrunSiralamaRaporu(RaporDonemi):
    satirlar: list[UrunSiralamaSatiri]


class KuryePerformansRaporu(RaporDonemi):
    satirlar: list[KuryePerformansSatiri]


class MusteriHarcamaRaporu(RaporDonemi):
    satirlar: list[MusteriHarcamaSatiri]


class KuponEtkinligiRaporu(RaporDonemi):
    satirlar: list[KuponEtkinligiSatiri]
