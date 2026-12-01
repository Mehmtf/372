import { Badge, Text } from "@chakra-ui/react";

// Müşteri ekranlarında işletme türü ve puanı.

const TUR = { RESTORAN: "Restoran", MARKET: "Market" };

export function TurRozeti({ tur }) {
  return (
    <Badge bg={tur === "MARKET" ? "#E0F2FE" : "brand.100"} color={tur === "MARKET" ? "#075985" : "brand.900"} fontWeight={600}>
      {TUR[tur] ?? tur}
    </Badge>
  );
}

// Puan saklanmaz, yorumlardan hesaplanır (v_isletme_puan). Yorum yoksa ortalama NULL gelir:
// rapor 3.5'e göre "henüz değerlendirme yok" gösterilir, 0 puan gibi gösterilmez.
export function PuanBilgisi({ ortalama, sayi }) {
  if (ortalama == null) {
    return <Text fontSize="sm" color="gray.500">Henüz değerlendirme yok</Text>;
  }
  const puan = Number(ortalama).toLocaleString("tr-TR", { minimumFractionDigits: 1, maximumFractionDigits: 1 });
  return (
    <Text fontSize="sm" color="gray.700" aria-label={`Puan ${puan}, ${sayi} değerlendirme`}>
      <Text as="span" color="#D97706" aria-hidden="true">★</Text>{" "}
      <Text as="span" fontWeight={700} color="gray.900">{puan}</Text>
      <Text as="span" color="gray.500"> · {sayi} değerlendirme</Text>
    </Text>
  );
}
