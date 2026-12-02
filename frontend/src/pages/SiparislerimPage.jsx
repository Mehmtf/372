import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { Button, Flex, Heading, SimpleGrid, Spinner, Stack, Text } from "@chakra-ui/react";
import { siparisAPI } from "../api/siparis.js";
import Mesaj from "../components/Mesaj.jsx";
import { DurumRozeti, OdemeBilgisi, SiparisKarti, SiparisTarihi } from "../components/SiparisBilgileri.jsx";
import { paraGoster } from "../utils/para.js";

function SiparisOzeti({ siparis }) {
  return (
    <SiparisKarti as="article">
      <Stack gap={3} h="full">
        <Flex align="start" justify="space-between" gap={2} wrap="wrap">
          <Text color="gray.600" fontSize="sm">Sipariş #{siparis.siparis_id}</Text>
          <DurumRozeti durum={siparis.durum} />
        </Flex>
        <Heading as="h2" size="md" overflowWrap="anywhere">{siparis.isletme_adi}</Heading>
        <SiparisTarihi zaman={siparis.olusturma_zamani} />
        <OdemeBilgisi siparis={siparis} />
        <Flex mt="auto" align="center" justify="space-between" wrap="wrap" gap={3}>
          <Text fontWeight={700}>{paraGoster(siparis.toplam_tutar)}</Text>
          <Button asChild size="sm" variant="outline">
            <Link to={"/siparislerim/" + siparis.siparis_id} aria-label={"Sipariş #" + siparis.siparis_id + " ayrıntıları"}>
              Ayrıntıları gör
            </Link>
          </Button>
        </Flex>
      </Stack>
    </SiparisKarti>
  );
}

export default function SiparislerimPage() {
  const [istek, setIstek] = useState({ offset: 0 });
  const [liste, setListe] = useState(null);

  useEffect(() => {
    const controller = new AbortController();
    siparisAPI.listele(istek.offset, controller.signal).then(
      ({ data }) => {
        if (controller.signal.aborted) return;
        setListe((onceki) => {
          const kayitlar = new Map((istek.offset ? onceki?.kayitlar ?? [] : []).map((siparis) => [siparis.siparis_id, siparis]));
          for (const siparis of data.siparisler) kayitlar.set(siparis.siparis_id, siparis);
          return { istek, kayitlar: [...kayitlar.values()], sonrakiOffset: data.sonraki_offset };
        });
      },
      () => {
        if (!controller.signal.aborted) setListe((onceki) => ({ ...onceki, istek, hata: true }));
      },
    );
    return () => controller.abort();
  }, [istek]);

  const kayitlar = liste?.kayitlar ?? [];

  return (
    <Stack gap={5} colorPalette="brand">
      <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">Siparişlerim</Heading>
      {kayitlar.length > 0 && (
        <SimpleGrid columns={{ base: 1, md: 2, lg: 3 }} gap={4}>
          {kayitlar.map((siparis) => <SiparisOzeti key={siparis.siparis_id} siparis={siparis} />)}
        </SimpleGrid>
      )}
      {liste?.istek !== istek ? (
        <Flex role="status" justify="center" align="center" gap={3} py={6}>
          <Spinner color="brand.500" size="sm" /><Text color="gray.600">Siparişler yükleniyor…</Text>
        </Flex>
      ) : liste.hata ? (
        <Stack gap={3} align="start">
          <Mesaj tip="hata">Siparişler yüklenemedi. Lütfen tekrar dene.</Mesaj>
          <Button variant="outline" size="sm" onClick={() => setIstek({ offset: istek.offset })}>Tekrar dene</Button>
        </Stack>
      ) : kayitlar.length === 0 ? (
        <SiparisKarti p={8}>
          <Stack align="center" gap={4}>
            <Text color="gray.600">Henüz siparişin yok.</Text>
            <Button asChild><Link to="/isletmeler">İşletmelere git</Link></Button>
          </Stack>
        </SiparisKarti>
      ) : liste.sonrakiOffset != null && (
        <Flex justify="center">
          <Button onClick={() => setIstek({ offset: liste.sonrakiOffset })} variant="outline">Daha fazla göster</Button>
        </Flex>
      )}
    </Stack>
  );
}
