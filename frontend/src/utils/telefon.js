// Telefon veritabanında boşluksuz 11 hane ("05321234567") saklanır, arayüzde "0532 123 45 67"
// gösterilir. Kullanıcı ve işletme telefonu aynı kuralı paylaşır (backend: app/utils/telefon.py).

// "05321234567" -> "0532 123 45 67". Başta 0 yoksa eklenir, en fazla 11 hane alınır.
// Yazarken her tuşta çağrılır; kayıtlı numarayı göstermek için de kullanılır.
export function formatTelefon(value) {
  let digits = value.replace(/\D/g, "");
  if (digits && digits[0] !== "0") digits = "0" + digits;
  digits = digits.slice(0, 11);
  return [digits.slice(0, 4), digits.slice(4, 7), digits.slice(7, 9), digits.slice(9, 11)]
    .filter(Boolean)
    .join(" ");
}
