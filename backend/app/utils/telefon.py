"""Telefon numarası kuralı (AGENTS.md): veritabanında boşluksuz, 0 ile başlayan 11 hane
rakam olarak saklanır ("05321234567"). Arayüz "0532 123 45 67" gösterir ve rakamlara
çevirip gönderir; burada sunucu tarafında tekrar doğrulanır.

Kullanıcı ve işletme telefonu aynı kuralı paylaşır; şemalarda TelefonAlani tipi kullanılır.
"""
import re
from typing import Annotated, Optional
from pydantic import AfterValidator

# \d yerine [0-9]: Python'da \d Unicode rakamlarını da (ör. Arapça "٠") kabul eder
_TELEFON_RE = re.compile(r"0[0-9]{10}")


def telefon_dogrula(v: Optional[str]) -> Optional[str]:
    # Telefon isteğe bağlıdır; boş gönderildiyse veritabanında '' yerine NULL saklanır
    if v is None or not v.strip():
        return None
    v = v.strip()
    if not _TELEFON_RE.fullmatch(v):
        raise ValueError("Telefon 0 ile başlayan 11 haneli rakam olmalı")
    return v


# Kullanım: telefon: TelefonAlani = None
TelefonAlani = Annotated[Optional[str], AfterValidator(telefon_dogrula)]
