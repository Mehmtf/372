import { useEffect, useState } from "react";
import { Box, Button, Flex, Input, Spinner, Stack, Table, Text } from "@chakra-ui/react";
import Mesaj from "../../components/Mesaj.jsx";
import { kategoriAPI } from "../../api/katalog.js";
import { BosDurum, baslikHucresiProps, bulunamadiMi, hataMesaji, inputProps, tabloKabiProps } from "./ortak.jsx";

// Admin katalog > Kategoriler. Kategoriler bütün işletmelerde ortaktır (rapor 3.6).
// Tabloda aktif_mi olmadığı için kategori kaldırılmaz; eklenir ve yeniden adlandırılır.
// Ad, büyük/küçük harften bağımsız tekildir; kontrolü veritabanı yapar (uq_kategori_ad_kucuk).

function YeniKategori({ onSaved }) {
  const [ad, setAd] = useState("");
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError("");
    setLoading(true);
    try {
      const res = await kategoriAPI.create({ ad });
      setAd("");
      onSaved(`"${res.data.ad}" kategorisi eklendi.`);
    } catch (err) {
      setError(hataMesaji(err, "Kategori eklenemedi."));
    } finally {
      setLoading(false);
    }
  };

  return (
    <Stack gap={3} as="form" onSubmit={handleSubmit}>
      <Flex gap={3} direction={{ base: "column", sm: "row" }}>
        <Input
          {...inputProps}
          id="kategori-yeni-ad"
          placeholder="Yeni kategori adı (ör. Pizza, İçecek)"
          maxLength={50}
          required
          value={ad}
          onChange={(e) => setAd(e.target.value)}
        />
        <Button id="kategori-ekle" type="submit" loading={loading} fontWeight={700} _hover={{ bg: "brand.600" }} flexShrink={0}>
          Kategori ekle
        </Button>
      </Flex>
      {error && <Mesaj tip="hata">{error}</Mesaj>}
    </Stack>
  );
}

// Satır içi yeniden adlandırma
function AdDuzenle({ kategori, onSaved, onCancel, onHata }) {
  const [ad, setAd] = useState(kategori.ad);
  const [loading, setLoading] = useState(false);

  const handleSubmit = async (e) => {
    e.preventDefault();
    setLoading(true);
    try {
      const res = await kategoriAPI.update(kategori.kategori_id, { ad });
      onSaved(`Kategori "${res.data.ad}" olarak kaydedildi.`);
    } catch (err) {
      onHata(err);
      setLoading(false);
    }
  };

  return (
    <Flex as="form" onSubmit={handleSubmit} gap={2} align="center" minW="16rem">
      <Input {...inputProps} size="sm" id="kategori-duzenle-ad" maxLength={50} required autoFocus value={ad} onChange={(e) => setAd(e.target.value)} />
      <Button size="xs" type="submit" loading={loading} flexShrink={0}>Kaydet</Button>
      <Button size="xs" variant="ghost" color="gray.700" onClick={onCancel} disabled={loading} flexShrink={0}>Vazgeç</Button>
    </Flex>
  );
}

export default function KategorilerSekmesi() {
  const [kategoriler, setKategoriler] = useState(null); // null: yükleniyor
  const [error, setError] = useState("");
  const [basari, setBasari] = useState("");
  const [duzenlenenId, setDuzenlenenId] = useState(null);

  const yukle = async () => {
    try {
      const res = await kategoriAPI.list();
      setKategoriler(res.data);
    } catch (err) {
      setKategoriler((prev) => prev ?? []);
      setError(hataMesaji(err, "Kategoriler yüklenemedi. Sayfayı yenileyip tekrar dene."));
    }
  };

  useEffect(() => {
    yukle();
  }, []);

  const handleSaved = async (mesaj) => {
    setError("");
    setDuzenlenenId(null);
    setBasari(mesaj);
    await yukle(); // sıralama sunucudan (ORDER BY ad)
  };

  const handleHata = async (err) => {
    setBasari("");
    setError(hataMesaji(err, "Kategori kaydedilemedi."));
    if (bulunamadiMi(err)) {
      setDuzenlenenId(null);
      await yukle();
    }
  };

  return (
    <Stack gap={5}>
      <Text color="gray.600" fontSize="sm">
        Kategoriler bütün işletmelerde ortak kullanılır. Kaldırılamaz, yeniden adlandırılabilir; yeni ad
        o kategorideki bütün ürünlerde görünür.
      </Text>

      <YeniKategori onSaved={handleSaved} />

      {basari && <Mesaj tip="basari">{basari}</Mesaj>}
      {error && <Mesaj tip="hata">{error}</Mesaj>}

      {kategoriler === null ? (
        <Flex justify="center" py={12}><Spinner color="brand.500" size="lg" /></Flex>
      ) : kategoriler.length === 0 ? (
        <BosDurum>Henüz kategori yok. Ürün eklemeden önce en az bir kategori gerekir.</BosDurum>
      ) : (
        <Box maxW={{ md: "2xl" }}>
          <Table.ScrollArea {...tabloKabiProps}>
            <Table.Root size="sm" id="kategori-tablosu">
              <Table.Header>
                <Table.Row>
                  <Table.ColumnHeader {...baslikHucresiProps}>Kategori</Table.ColumnHeader>
                  <Table.ColumnHeader {...baslikHucresiProps} textAlign="end">Ürün</Table.ColumnHeader>
                  <Table.ColumnHeader {...baslikHucresiProps} />
                </Table.Row>
              </Table.Header>
              <Table.Body>
                {kategoriler.map((k) => (
                  <Table.Row key={k.kategori_id} data-kategori-id={k.kategori_id}>
                    {duzenlenenId === k.kategori_id ? (
                      <Table.Cell colSpan={3}>
                        <AdDuzenle
                          kategori={k}
                          onSaved={handleSaved}
                          onCancel={() => setDuzenlenenId(null)}
                          onHata={handleHata}
                        />
                      </Table.Cell>
                    ) : (
                      <>
                        <Table.Cell fontWeight={600} color="gray.900">{k.ad}</Table.Cell>
                        <Table.Cell color="gray.700" textAlign="end">{k.urun_sayisi}</Table.Cell>
                        <Table.Cell textAlign="end">
                          <Button
                            size="xs"
                            variant="outline"
                            onClick={() => {
                              setError("");
                              setBasari("");
                              setDuzenlenenId(k.kategori_id);
                            }}
                          >
                            Yeniden adlandır
                          </Button>
                        </Table.Cell>
                      </>
                    )}
                  </Table.Row>
                ))}
              </Table.Body>
            </Table.Root>
          </Table.ScrollArea>
        </Box>
      )}
    </Stack>
  );
}
