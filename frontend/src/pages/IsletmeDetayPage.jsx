import { useEffect, useState } from "react";
import { Link, useLocation, useParams } from "react-router-dom";
import {
  Badge, Box, Button, Dialog, Flex, Heading, Portal, SimpleGrid, Spinner, Stack, Text,
} from "@chakra-ui/react";
import Mesaj from "../components/Mesaj.jsx";
import AdetSecici from "../components/AdetSecici.jsx";
import { PuanBilgisi, TurRozeti } from "../components/IsletmeRozetleri.jsx";
import { isletmelerAPI } from "../api/isletmeler.js";
import { adetAyarla, sepeteEkle, sepetiYenidenBaslat, useSepet } from "../sepet/sepet.js";
import { paraGoster } from "../utils/para.js";
import { formatTelefon } from "../utils/telefon.js";

// Müşteri: İşletme detayı ve ürünleri (rapor 5.2). Yalnız aktif ürünler gelir; stoğu biten
// ürün "Tükendi" olarak gösterilir. Ürünler sepete buradan eklenir (sepet tek işletmeli).

// Türkçe alfabe sırası. Veritabanındaki ORDER BY, sunucunun collation ayarına bağlıdır
// (ör. C sıralamasında "İçecek", "Pizza"dan sonra gelir); burada sunucudan bağımsız sıralanır.
const TR = new Intl.Collator("tr");
const AZ_STOK = 5;

function kategorilereAyir(urunler) {
  const gruplar = new Map();
  for (const urun of urunler) {
    if (!gruplar.has(urun.kategori_adi)) gruplar.set(urun.kategori_adi, []);
    gruplar.get(urun.kategori_adi).push(urun);
  }
  return [...gruplar.entries()]
    .sort(([a], [b]) => TR.compare(a, b))
    .map(([kategori, liste]) => [kategori, liste.sort((a, b) => TR.compare(a.ad, b.ad))]);
}

function UrunKarti({ urun, sepettekiAdet, onEkle }) {
  const tukendi = urun.stok === 0;
  return (
    <Flex
      data-urun-id={urun.urun_id}
      bg="white"
      border="1px solid"
      borderColor="gray.200"
      borderRadius="lg"
      px={4}
      py={3}
      justify="space-between"
      align="center"
      gap={3}
      opacity={tukendi ? 0.6 : 1}
    >
      <Box minW={0}>
        <Text fontWeight={600} color="gray.900">{urun.ad}</Text>
        {tukendi ? (
          <Badge mt={1} bg="gray.100" color="gray.700">Tükendi</Badge>
        ) : urun.stok <= AZ_STOK ? (
          <Text fontSize="xs" color="brand.700" fontWeight={600} mt={1}>Son {urun.stok} adet</Text>
        ) : null}
      </Box>
      <Flex align="center" gap={3} flexShrink={0}>
        <Text fontWeight={700} color="gray.900" whiteSpace="nowrap">{paraGoster(urun.fiyat)}</Text>
        {!tukendi && (sepettekiAdet > 0 ? (
          <AdetSecici
            adet={sepettekiAdet}
            max={urun.stok}
            ad={urun.ad}
            onChange={(adet) => adetAyarla(urun.urun_id, adet)}
          />
        ) : (
          <Button size="sm" borderRadius="full" fontWeight={700} _hover={{ bg: "brand.600" }} onClick={() => onEkle(urun)}>
            Ekle
          </Button>
        ))}
      </Flex>
    </Flex>
  );
}

// Sepette başka işletmenin ürünü varken ekleme yapılınca sorulur (bir siparişte tek işletme)
function SepetCatismasi({ catisma, onVazgec, onOnayla }) {
  return (
    <Dialog.Root
      open={Boolean(catisma)}
      onOpenChange={(e) => { if (!e.open) onVazgec(); }}
      role="alertdialog"
      placement="center"
    >
      <Portal>
        <Dialog.Backdrop />
        <Dialog.Positioner>
          <Dialog.Content mx={4} colorPalette="brand" bg="white" color="gray.900" id="sepet-catisma">
            <Dialog.Header>
              <Dialog.Title fontWeight={700}>Sepetin boşaltılsın mı?</Dialog.Title>
            </Dialog.Header>
            <Dialog.Body>
              <Text color="gray.700">
                Sepetinde <b>{catisma?.mevcutIsletme}</b> ürünleri var. Bir siparişte yalnız tek işletmeden
                ürün olabilir. Sepetini boşaltıp <b>{catisma?.urun.ad}</b> ekleyelim mi?
              </Text>
            </Dialog.Body>
            <Dialog.Footer>
              <Button variant="outline" onClick={onVazgec}>Vazgeç</Button>
              <Button id="sepet-catisma-onayla" fontWeight={700} _hover={{ bg: "brand.600" }} onClick={onOnayla}>
                Sepeti boşalt ve ekle
              </Button>
            </Dialog.Footer>
          </Dialog.Content>
        </Dialog.Positioner>
      </Portal>
    </Dialog.Root>
  );
}

export default function IsletmeDetayPage() {
  const { isletmeId } = useParams();
  const location = useLocation();
  const geri = `/isletmeler${location.state?.geri ?? ""}`;
  const [isletme, setIsletme] = useState(null);
  const [error, setError] = useState("");
  const sepet = useSepet();
  const [catisma, setCatisma] = useState(null); // { urun, mevcutIsletme }

  // Yalnız bu işletmenin sepeti için adet gösterilir
  const sepettekiAdet = (urunId) => (sepet?.isletme_id === isletme?.isletme_id
    ? sepet.kalemler.find((k) => k.urun_id === urunId)?.adet ?? 0
    : 0);

  const ekle = (urun) => {
    const sonuc = sepeteEkle(isletme, urun);
    if (sonuc.catisma) setCatisma({ urun, mevcutIsletme: sonuc.mevcutIsletme });
  };

  useEffect(() => {
    setIsletme(null);
    setError("");
    if (!/^\d+$/.test(isletmeId)) {
      setError("Bu işletme bulunamadı veya şu an hizmet vermiyor.");
      return;
    }
    isletmelerAPI.detay(isletmeId)
      .then((res) => setIsletme(res.data))
      .catch((err) => setError([404, 422].includes(err.response?.status)
        ? "Bu işletme bulunamadı veya şu an hizmet vermiyor."
        : "İşletme yüklenemedi. Sayfayı yenileyip tekrar dene."));
  }, [isletmeId]);

  const minSepet = Number(isletme?.min_sepet_tutari ?? 0);

  return (
    <Box colorPalette="brand">
      <Box asChild display="inline-block" mb={4} fontSize="sm" fontWeight={600} color="brand.700" _hover={{ textDecoration: "underline" }}>
        <Link to={geri} id="geri-isletmeler">← İşletmeler</Link>
      </Box>

      {error ? (
        <Mesaj tip="hata">{error}</Mesaj>
      ) : !isletme ? (
        <Flex justify="center" py={12}><Spinner color="brand.500" size="lg" /></Flex>
      ) : (
        <Stack gap={8}>
          <Box bg="white" border="1px solid" borderColor="gray.200" borderRadius="xl" p={{ base: 4, md: 6 }}>
            <Flex justify="space-between" align="flex-start" gap={3} wrap="wrap">
              <Box>
                <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">{isletme.ad}</Heading>
                <Text color="gray.600" fontSize="sm" mt={1}>
                  {isletme.ilce} / {isletme.il}
                  {isletme.telefon && ` · ${formatTelefon(isletme.telefon)}`}
                </Text>
              </Box>
              <TurRozeti tur={isletme.tur} />
            </Flex>
            <Flex mt={4} gap={{ base: 2, md: 6 }} direction={{ base: "column", md: "row" }}>
              <PuanBilgisi ortalama={isletme.ortalama_puan} sayi={isletme.yorum_sayisi} />
              <Text fontSize="sm" color="gray.600">
                {minSepet > 0
                  ? `Minimum sepet tutarı ${paraGoster(isletme.min_sepet_tutari)}`
                  : "Minimum sepet tutarı yok"}
              </Text>
            </Flex>
          </Box>

          {isletme.urunler.length === 0 ? (
            <Box bg="white" border="1px dashed" borderColor="gray.300" borderRadius="xl" px={6} py={12} textAlign="center">
              <Text color="gray.600">Bu işletmenin şu an satışta ürünü yok.</Text>
            </Box>
          ) : (
            kategorilereAyir(isletme.urunler).map(([kategori, urunler]) => (
              <Box as="section" key={kategori} aria-label={kategori}>
                <Heading as="h2" fontSize="lg" fontWeight={700} color="gray.900" mb={3}>{kategori}</Heading>
                <SimpleGrid columns={{ base: 1, md: 2 }} gap={3}>
                  {urunler.map((u) => (
                    <UrunKarti key={u.urun_id} urun={u} sepettekiAdet={sepettekiAdet(u.urun_id)} onEkle={ekle} />
                  ))}
                </SimpleGrid>
              </Box>
            ))
          )}
        </Stack>
      )}

      <SepetCatismasi
        catisma={catisma}
        onVazgec={() => setCatisma(null)}
        onOnayla={() => {
          sepetiYenidenBaslat(isletme, catisma.urun);
          setCatisma(null);
        }}
      />
    </Box>
  );
}
