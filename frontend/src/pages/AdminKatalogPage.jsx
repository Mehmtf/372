import { useSearchParams } from "react-router-dom";
import { Box, Heading, Tabs, Text } from "@chakra-ui/react";
import IsletmelerSekmesi from "./katalog/IsletmelerSekmesi.jsx";
import KategorilerSekmesi from "./katalog/KategorilerSekmesi.jsx";
import UrunlerSekmesi from "./katalog/UrunlerSekmesi.jsx";

// Admin: Katalog (rapor 5.3). İşletme, kategori ve ürün yönetimi üç sekmede.
// Seçili sekme ve işletme adreste tutulur (/admin/katalog?sekme=urunler&isletme=3):
// sayfa yenilenince kaybolmaz, İşletmeler sekmesindeki "Ürünler" düğmesi doğrudan oraya gider.

const SEKMELER = ["isletmeler", "kategoriler", "urunler"];

export default function AdminKatalogPage() {
  const [params, setParams] = useSearchParams();
  const sekme = SEKMELER.includes(params.get("sekme")) ? params.get("sekme") : "isletmeler";
  const isletmeParam = Number(params.get("isletme"));
  const isletmeId = Number.isInteger(isletmeParam) && isletmeParam > 0 ? isletmeParam : null;

  // Verilen anahtarları değiştirir (null: siler), diğerlerini korur. replace: sekme değişimleri
  // tarayıcı geçmişini doldurmasın.
  const paramGuncelle = (degisiklik) => {
    setParams((onceki) => {
      const yeni = new URLSearchParams(onceki);
      for (const [anahtar, deger] of Object.entries(degisiklik)) {
        if (deger == null) yeni.delete(anahtar);
        else yeni.set(anahtar, String(deger));
      }
      return yeni;
    }, { replace: true });
  };

  return (
    <Box colorPalette="brand">
      <Box mb={6}>
        <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">Katalog</Heading>
        <Text color="gray.600" fontSize="sm" mt={1}>
          İşletmeleri, kategorileri ve ürünleri yönet. Kayıtlar silinmez; pasife alınan kayıt müşterilere
          görünmez, geçmiş siparişlerde olduğu gibi kalır.
        </Text>
      </Box>

      {/* lazyMount + unmountOnExit: sekme her açılışta verisini yeniden yükler (ör. yeni eklenen
          işletme Ürünler sekmesindeki listede hemen görünür) */}
      <Tabs.Root
        value={sekme}
        onValueChange={(e) => paramGuncelle({ sekme: e.value })}
        lazyMount
        unmountOnExit
        variant="line"
      >
        <Tabs.List
          borderColor="gray.200"
          overflowX="auto"
          css={{ scrollbarWidth: "none", "&::-webkit-scrollbar": { display: "none" } }}
        >
          {[["isletmeler", "İşletmeler"], ["kategoriler", "Kategoriler"], ["urunler", "Ürünler"]].map(([deger, etiket]) => (
            <Tabs.Trigger
              key={deger}
              value={deger}
              id={`sekme-${deger}`}
              fontWeight={600}
              color="gray.600"
              _selected={{ color: "brand.900" }}
              whiteSpace="nowrap"
            >
              {etiket}
            </Tabs.Trigger>
          ))}
        </Tabs.List>

        <Tabs.Content value="isletmeler" pt={6}>
          <IsletmelerSekmesi onUrunler={(id) => paramGuncelle({ sekme: "urunler", isletme: id })} />
        </Tabs.Content>
        <Tabs.Content value="kategoriler" pt={6}>
          <KategorilerSekmesi />
        </Tabs.Content>
        <Tabs.Content value="urunler" pt={6}>
          <UrunlerSekmesi isletmeId={isletmeId} onIsletmeSec={(id) => paramGuncelle({ isletme: id })} />
        </Tabs.Content>
      </Tabs.Root>
    </Box>
  );
}
