import { Badge, Box, Field, Text } from "@chakra-ui/react";

// Admin katalog sekmelerinin ortak parçaları.

// Backend'in İngilizce hata detayları -> Türkçe mesaj.
// 401 burada ele alınmaz: client.js oturumu kapatıp login'e yönlendirir.
const ERROR_MESSAGES = {
  "Business not found": "İşletme bulunamadı. Liste yenilendi.",
  "Category not found": "Kategori bulunamadı. Liste yenilendi.",
  "Product not found": "Ürün bulunamadı. Liste yenilendi.",
  "Category already exists": "Bu adda bir kategori zaten var (büyük/küçük harf fark etmez).",
  "Stock cannot be negative": "Stok sıfırın altına düşemez. Güncel stok listede görünüyor.",
  "Insufficient permissions": "Bu işlem için yetkin yok.",
};

export function hataMesaji(err, fallback) {
  const detail = err.response?.data?.detail;
  if (typeof detail === "string") return ERROR_MESSAGES[detail] ?? fallback;
  // 422: alan doğrulaması; detail bir dizi gelir
  if (err.response?.status === 422) return "Bilgileri kontrol et: zorunlu alanlar dolu ve değerler geçerli olmalı.";
  return fallback;
}

// "... not found" (404, ya da gövdedeki kimlik için 422) gelirse elimizdeki liste eskimiştir:
// çağıran listeyi sunucudan yeniden yükler.
export function bulunamadiMi(err) {
  const detail = err.response?.data?.detail;
  return typeof detail === "string" && detail.endsWith("not found");
}

export const inputProps = {
  bg: "white",
  borderColor: "gray.300",
  color: "gray.900",
  _placeholder: { color: "gray.400" },
  _hover: { borderColor: "gray.400" },
};

export const TUR_ETIKET = { RESTORAN: "Restoran", MARKET: "Market" };

// ---- Para ---------------------------------------------------------------
// Sunucudan "135.50" gelir. Ekranda "₺135,50"; formda "135,50" (Türkçe ondalık virgül).
// Gönderirken "135.50" metni yollanır; Number'a çevrilmez ki kuruş kaybolmasın.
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

// ---- Küçük bileşenler -----------------------------------------------------

export function DurumRozeti({ aktif }) {
  return aktif
    ? <Badge colorPalette="green" variant="subtle">Aktif</Badge>
    : <Badge colorPalette="gray" variant="subtle">Pasif</Badge>;
}

export function AlanEtiketi({ children, istegeBagli }) {
  return (
    <Field.Label color="gray.700" fontWeight={600}>
      {children}
      {istegeBagli && <Text as="span" color="gray.500" fontWeight={400}> (isteğe bağlı)</Text>}
    </Field.Label>
  );
}

export function BosDurum({ children }) {
  return (
    <Box
      bg="white"
      border="1px dashed"
      borderColor="gray.300"
      borderRadius="xl"
      px={6}
      py={10}
      textAlign="center"
      color="gray.600"
    >
      {children}
    </Box>
  );
}

// Tablo kabı: dar ekranda yatay kaydırılır, sayfa genişlemez
export const tabloKabiProps = {
  bg: "white",
  border: "1px solid",
  borderColor: "gray.200",
  borderRadius: "xl",
};

// Dar ekranda gizlenen sütunlar (hem başlık hem hücre). Bilgileri o ekranda ad hücresinin
// altında kısaca gösterilir; böylece önemli sütunlar yana kaydırmadan görünür.
export const mobildeGizle = { display: { base: "none", md: "table-cell" } };
export const mobildeGoster = { display: { base: "block", md: "none" } };

export const baslikHucresiProps = {
  color: "gray.600",
  fontWeight: 700,
  fontSize: "xs",
  textTransform: "uppercase",
  letterSpacing: "wider",
  bg: "gray.50",
  whiteSpace: "nowrap",
};
