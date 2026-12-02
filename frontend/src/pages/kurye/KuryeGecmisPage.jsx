import { Heading, SimpleGrid, Stack, Text } from "@chakra-ui/react";
import { SiparisKarti, SiparisTarihi } from "../../components/SiparisBilgileri.jsx";
import { KuryeBaslik, KuryeSayfalama, KuryeYuklemeHatasi, KuryeYukleniyor, useKuryeListesi } from "./ortak.jsx";

const SURE = new Intl.NumberFormat("tr-TR", { maximumFractionDigits: 1 });

export default function KuryeGecmisPage() {
  const liste = useKuryeListesi("gecmis");
  const siparisler = liste.veri?.siparisler ?? [];

  return (
    <Stack gap={5} colorPalette="brand">
      <KuryeBaslik>Teslimat geçmişi</KuryeBaslik>
      {liste.yukleniyor ? (
        <KuryeYukleniyor>Teslimat geçmişi yükleniyor…</KuryeYukleniyor>
      ) : liste.hata ? (
        <KuryeYuklemeHatasi onRetry={liste.yenile}>Teslimat geçmişi yüklenemedi.</KuryeYuklemeHatasi>
      ) : siparisler.length === 0 ? (
        <SiparisKarti><Text textAlign="center" color="gray.600">Tamamlanmış teslimatın yok.</Text></SiparisKarti>
      ) : (
        <SimpleGrid columns={{ base: 1, md: 2, lg: 3 }} gap={4}>
          {siparisler.map((siparis) => (
            <SiparisKarti as="article" key={siparis.siparis_id}>
              <Stack gap={3}>
                <Text fontSize="sm" color="gray.600">Sipariş #{siparis.siparis_id}</Text>
                <Heading as="h2" size="md" overflowWrap="anywhere">{siparis.isletme_adi}</Heading>
                <SiparisTarihi zaman={siparis.teslim_zamani} />
                <Text fontSize="sm" color="gray.700">
                  {siparis.teslimat_suresi_dakika == null ? "Teslimat süresi ölçülmedi." : "Teslimat süresi " + SURE.format(siparis.teslimat_suresi_dakika) + " dk"}
                </Text>
              </Stack>
            </SiparisKarti>
          ))}
        </SimpleGrid>
      )}
      <KuryeSayfalama liste={liste} />
    </Stack>
  );
}
