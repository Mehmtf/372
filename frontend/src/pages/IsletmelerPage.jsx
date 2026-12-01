import { useEffect, useState } from "react";
import { Link, useLocation, useSearchParams } from "react-router-dom";
import {
  Box, Button, Field, Flex, Heading, Input, NativeSelect, SimpleGrid, Spinner, Stack, Text,
} from "@chakra-ui/react";
import Mesaj from "../components/Mesaj.jsx";
import { PuanBilgisi, TurRozeti } from "../components/IsletmeRozetleri.jsx";
import { isletmelerAPI } from "../api/isletmeler.js";
import { adresAPI } from "../api/adres.js";
import { getIlIlce } from "../api/konum.js";
import { paraGoster } from "../utils/para.js";

// Müşteri: İşletmeler (rapor 5.2). İl, ilçe, tür filtresi ve işletme/ürün araması.
// Filtreler adres çubuğunda tutulur (?il=Ankara&ilce=Çankaya&tur=MARKET&arama=pizza): işletme
// detayından geri dönünce filtreler kaybolmaz. "il" anahtarı hiç yoksa kullanıcı henüz filtre
// seçmemiştir; o zaman ilk adresinin il/ilçesi varsayılan olur. "il=" (boş) ise "tüm iller".

const inputProps = {
  bg: "white",
  borderColor: "gray.300",
  color: "gray.900",
  _placeholder: { color: "gray.400" },
  _hover: { borderColor: "gray.400" },
};

const TURLER = [["", "Tümü"], ["RESTORAN", "Restoran"], ["MARKET", "Market"]];

function IsletmeKarti({ isletme, geri }) {
  const minSepet = Number(isletme.min_sepet_tutari);
  return (
    <Box
      asChild
      display="block"
      bg="white"
      border="1px solid"
      borderColor="gray.200"
      borderRadius="xl"
      p={5}
      transition="border-color 0.15s, box-shadow 0.15s"
      _hover={{ borderColor: "brand.300", boxShadow: "sm" }}
      _focusVisible={{ outline: "2px solid", outlineColor: "brand.500", outlineOffset: "2px" }}
    >
      {/* state.geri: detay sayfasındaki "geri" bağlantısı aynı filtrelere dönsün */}
      <Link to={`/isletmeler/${isletme.isletme_id}`} state={{ geri }} data-isletme-id={isletme.isletme_id}>
        <Stack gap={2}>
          <Flex justify="space-between" align="flex-start" gap={3}>
            <Heading as="h2" fontSize="md" fontWeight={700} color="gray.900">{isletme.ad}</Heading>
            <TurRozeti tur={isletme.tur} />
          </Flex>
          <Text fontSize="sm" color="gray.600">{isletme.ilce} / {isletme.il}</Text>
          <PuanBilgisi ortalama={isletme.ortalama_puan} sayi={isletme.yorum_sayisi} />
          <Text fontSize="xs" color="gray.500">
            {minSepet > 0 ? `Minimum sepet ${paraGoster(isletme.min_sepet_tutari)}` : "Minimum sepet tutarı yok"}
          </Text>
        </Stack>
      </Link>
    </Box>
  );
}

export default function IsletmelerPage() {
  const [params, setParams] = useSearchParams();
  const location = useLocation();
  const [ilIlce, setIlIlce] = useState([]);
  const [isletmeler, setIsletmeler] = useState(null); // null: yükleniyor
  const [error, setError] = useState("");
  const [adrestenBilgi, setAdrestenBilgi] = useState("");

  const filtreSecildi = params.has("il");
  const il = params.get("il") ?? "";
  const ilce = params.get("ilce") ?? "";
  const tur = params.get("tur") ?? "";
  const arama = params.get("arama") ?? "";
  const [aramaGirdi, setAramaGirdi] = useState(arama);

  const ilceler = ilIlce.find((x) => x.il === il)?.ilceler ?? [];

  // Verilen filtreleri adres çubuğuna yazar. "il" her zaman yazılır (boş olsa da): kullanıcı
  // seçim yaptı demektir, varsayılan adres bir daha uygulanmaz. Diğer boş filtreler silinir.
  const filtreGuncelle = (degisiklik) => {
    setAdrestenBilgi("");
    setParams((onceki) => {
      const yeni = new URLSearchParams(onceki);
      for (const [anahtar, deger] of Object.entries(degisiklik)) {
        if (deger || anahtar === "il") yeni.set(anahtar, deger);
        else yeni.delete(anahtar);
      }
      if (!yeni.has("il")) yeni.set("il", "");
      return yeni;
    }, { replace: true });
  };

  // İlk açılış: il/ilçe listesi; filtre seçilmemişse ilk adresin il/ilçesi varsayılan olur
  useEffect(() => {
    getIlIlce().then(setIlIlce).catch(() => setError("İl/ilçe listesi yüklenemedi."));
    if (filtreSecildi) return;
    adresAPI.list()
      .then((res) => {
        const adres = res.data[0];
        if (adres) {
          setParams({ il: adres.il, ilce: adres.ilce }, { replace: true });
          setAdrestenBilgi(`"${adres.baslik || "Adres"}" adresine göre ${adres.ilce} / ${adres.il} gösteriliyor.`);
        } else {
          setParams({ il: "" }, { replace: true });
        }
      })
      .catch(() => setParams({ il: "" }, { replace: true }));
  }, []);

  // Filtre değişince liste yeniden yüklenir. "iptal": arama yazılırken birden çok istek
  // gidebilir ve yanıtlar sırasız dönebilir; yalnız son isteğin sonucu ekrana yazılır.
  useEffect(() => {
    if (!filtreSecildi) return undefined;
    let iptal = false;
    setIsletmeler(null);
    setError("");
    isletmelerAPI.list({ il, ilce, tur, arama })
      .then((res) => { if (!iptal) setIsletmeler(res.data); })
      .catch((err) => {
        if (iptal) return;
        setIsletmeler([]);
        setError(err.response?.status === 422
          ? "Filtre geçersiz. İl ve ilçeyi listeden yeniden seç."
          : "İşletmeler yüklenemedi. Sayfayı yenileyip tekrar dene.");
      });
    return () => { iptal = true; };
  }, [filtreSecildi, il, ilce, tur, arama]);

  // Arama her tuşta değil, yazmaya 300 ms ara verilince uygulanır (gereksiz istek olmasın)
  useEffect(() => {
    const zamanlayici = setTimeout(() => {
      if (aramaGirdi.trim() !== arama) filtreGuncelle({ arama: aramaGirdi.trim() });
    }, 300);
    return () => clearTimeout(zamanlayici);
  }, [aramaGirdi]);

  const filtreVar = il || tur || arama;

  return (
    <Box colorPalette="brand">
      <Box mb={6}>
        <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">İşletmeler</Heading>
        <Text color="gray.600" fontSize="sm" mt={1}>Bölgendeki restoran ve marketler. Ürün adıyla da arayabilirsin.</Text>
      </Box>

      <Stack gap={4} mb={6}>
        <Flex gap={3} direction={{ base: "column", md: "row" }}>
          <Field.Root flex="2">
            <Field.Label srOnly>Ara</Field.Label>
            <Input
              {...inputProps}
              id="isletme-arama"
              type="search"
              placeholder="İşletme veya ürün ara (ör. pizza, ayran)"
              maxLength={100}
              value={aramaGirdi}
              onChange={(e) => setAramaGirdi(e.target.value)}
            />
          </Field.Root>
          <Field.Root flex="1">
            <Field.Label srOnly>İl</Field.Label>
            <NativeSelect.Root>
              <NativeSelect.Field
                {...inputProps}
                id="filtre-il"
                value={il}
                onChange={(e) => filtreGuncelle({ il: e.target.value, ilce: "" })}
              >
                <option value="">Tüm iller</option>
                {ilIlce.map((x) => <option key={x.il} value={x.il}>{x.il}</option>)}
              </NativeSelect.Field>
              <NativeSelect.Indicator />
            </NativeSelect.Root>
          </Field.Root>
          <Field.Root flex="1" disabled={!il}>
            <Field.Label srOnly>İlçe</Field.Label>
            <NativeSelect.Root disabled={!il}>
              <NativeSelect.Field
                {...inputProps}
                id="filtre-ilce"
                value={ilce}
                onChange={(e) => filtreGuncelle({ ilce: e.target.value })}
              >
                <option value="">{il ? "Tüm ilçeler" : "Önce il seç"}</option>
                {ilceler.map((x) => <option key={x} value={x}>{x}</option>)}
              </NativeSelect.Field>
              <NativeSelect.Indicator />
            </NativeSelect.Root>
          </Field.Root>
        </Flex>

        <Flex gap={2} align="center" wrap="wrap">
          {TURLER.map(([deger, etiket]) => (
            <Button
              key={deger || "tumu"}
              id={`filtre-tur-${deger || "tumu"}`}
              size="sm"
              borderRadius="full"
              variant={tur === deger ? "solid" : "outline"}
              fontWeight={600}
              aria-pressed={tur === deger}
              onClick={() => filtreGuncelle({ tur: deger })}
            >
              {etiket}
            </Button>
          ))}
          {adrestenBilgi && <Text fontSize="sm" color="gray.500" ml={{ md: 2 }}>{adrestenBilgi}</Text>}
        </Flex>
      </Stack>

      {error && <Box mb={4}><Mesaj tip="hata">{error}</Mesaj></Box>}

      {isletmeler === null ? (
        <Flex justify="center" py={12}><Spinner color="brand.500" size="lg" /></Flex>
      ) : isletmeler.length === 0 ? (
        !error && (
          <Box bg="white" border="1px dashed" borderColor="gray.300" borderRadius="xl" px={6} py={12} textAlign="center">
            <Text color="gray.600" mb={filtreVar ? 4 : 0}>
              {filtreVar ? "Bu filtrelerle açık işletme bulunamadı." : "Şu an açık işletme yok."}
            </Text>
            {filtreVar && (
              <Button
                id="filtre-temizle"
                variant="outline"
                onClick={() => {
                  setAramaGirdi("");
                  filtreGuncelle({ il: "", ilce: "", tur: "", arama: "" });
                }}
              >
                Filtreleri temizle
              </Button>
            )}
          </Box>
        )
      ) : (
        <>
          <Text fontSize="sm" color="gray.500" mb={3}>{isletmeler.length} işletme</Text>
          <SimpleGrid columns={{ base: 1, sm: 2, lg: 3 }} gap={4}>
            {isletmeler.map((x) => <IsletmeKarti key={x.isletme_id} isletme={x} geri={location.search} />)}
          </SimpleGrid>
        </>
      )}
    </Box>
  );
}
