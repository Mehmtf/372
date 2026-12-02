import { Badge, Box, Text } from "@chakra-ui/react";

const DURUMLAR = {
  HAZIRLANIYOR: ["Hazırlanıyor", "brand"],
  HAZIR: ["Hazır", "brand"],
  YOLDA: ["Yolda", "blue"],
  TESLIM_EDILDI: ["Teslim edildi", "green"],
  IPTAL: ["İptal edildi", "red"],
};

const ODEME_DURUMLARI = {
  BEKLIYOR: "Beklemede", BASARILI: "Başarılı", BASARISIZ: "Başarısız", IADE: "İade edildi",
};

const ODEME_YONTEMLERI = { KREDI_KARTI: "Kredi kartı", NAKIT: "Nakit" };
const TARIH_FORMATI = new Intl.DateTimeFormat("tr-TR", { dateStyle: "medium", timeStyle: "short", timeZone: "Europe/Istanbul" });

export function durumEtiketi(durum) {
  return DURUMLAR[durum]?.[0] ?? "Durum bilinmiyor";
}

export function DurumRozeti({ durum }) {
  return <Badge colorPalette={DURUMLAR[durum]?.[1] ?? "gray"}>{durumEtiketi(durum)}</Badge>;
}

export function OdemeBilgisi({ siparis }) {
  return <Text fontSize="sm" color="gray.700">{ODEME_YONTEMLERI[siparis.odeme_yontem] ?? "Yöntem bilinmiyor"} · {ODEME_DURUMLARI[siparis.odeme_durumu] ?? "Durum bilinmiyor"}</Text>;
}

export function SiparisTarihi({ zaman }) {
  if (!zaman) return null;
  // TIMESTAMP alanlarının kaydedilen saatini koru. Saat dilimi olan değerleri İstanbul saatinde göster.
  const yerel = /^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}:\d{2})(?::\d{2}(?:\.\d+)?)?$/.exec(zaman);
  const tarih = new Date(zaman);
  const gorunen = yerel
    ? [yerel[3], yerel[2], yerel[1]].join(".") + " " + yerel[4]
    : Number.isNaN(tarih.getTime()) ? "Tarih bilinmiyor" : TARIH_FORMATI.format(tarih);
  return <Text as="time" dateTime={zaman} color="gray.600" fontSize="sm">{gorunen}</Text>;
}

export function SiparisKarti({ children, ...props }) {
  return (
    <Box bg="white" borderWidth="1px" borderColor="gray.200" borderRadius="xl" p={{ base: 4, md: 5 }} minW={0} {...props}>
      {children}
    </Box>
  );
}
