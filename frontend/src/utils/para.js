// Para alanları sunucudan metin olarak gelir ("135.50"; backend Decimal kullanır).
// Ekranda "₺135,50"; formda "135,50" (Türkçe ondalık virgül). Gönderirken "135.50" metni
// yollanır; Number'a çevrilmez ki kuruş kaybolmasın.
const TL = new Intl.NumberFormat("tr-TR", { style: "currency", currency: "TRY" });

export function paraGoster(deger) {
  return TL.format(Number(deger));
}

export function paraFormda(deger) {
  return String(deger).replace(".", ",");
}

// numeric(8,2): en fazla 6 tam basamak, en fazla 2 ondalık. Virgül veya nokta kabul edilir.
const PARA_RE = /^\d{1,6}([.,]\d{1,2})?$/;

export function paraGecerliMi(metin) {
  return PARA_RE.test(metin.trim());
}

export function paraGonder(metin) {
  return metin.trim().replace(",", ".");
}
