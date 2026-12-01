"""Türkiye il ve ilçe listesi (81 il, 973 ilçe).

Kaynak: github.com/hsndmr/turkiye-city-county-district-neighborhood (data.json, posta kodu
verisi). Mahalle düzeyi alınmadı; adlar Türkçe büyük/küçük harf kuralıyla "Çankaya"
biçimine çevrildi ve Türk alfabesine göre sıralandı. Veritabanında il/ilçe bu yazımla
saklanır; böylece "Ankara" ile "ankara" ayrı il sayılmaz (kurye filtresi, ilçe raporları).
"""
import json
from pathlib import Path

_DOSYA = Path(__file__).resolve().parent.parent / "data" / "il_ilce.json"

# { "Adana": ["Aladağ", "Ceyhan", ...], ... }  (sıra dosyadaki gibidir)
IL_ILCE: dict[str, list[str]] = json.loads(_DOSYA.read_text(encoding="utf-8"))
_ILCE_KUMESI = {il: set(ilceler) for il, ilceler in IL_ILCE.items()}


def il_gecerli_mi(il: str) -> bool:
    return il in _ILCE_KUMESI


def il_ilce_gecerli_mi(il: str, ilce: str) -> bool:
    return ilce in _ILCE_KUMESI.get(il, ())
