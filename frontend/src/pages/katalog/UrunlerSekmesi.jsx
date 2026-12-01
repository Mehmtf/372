import { useEffect, useState } from "react";
import {
  Box, Button, Field, Flex, Heading, Input, NativeSelect, Spinner, Stack, Table, Text,
} from "@chakra-ui/react";
import Mesaj from "../../components/Mesaj.jsx";
import { isletmeAPI, kategoriAPI, urunAPI } from "../../api/katalog.js";
import { paraFormda, paraGecerliMi, paraGonder, paraGoster } from "../../utils/para.js";
import {
  AlanEtiketi, BosDurum, DurumRozeti, TUR_ETIKET, baslikHucresiProps, bulunamadiMi, hataMesaji, inputProps,
  mobildeGizle, mobildeGoster, tabloKabiProps,
} from "./ortak.jsx";

// Admin katalog > Ürünler. Ürünler her zaman bir işletme içinde listelenir.
// - İşletme ürün açıldıktan sonra değişmez (trg_urun_koru); formda yalnız eklerken bellidir.
// - Stok mutlak değerle değil farkla değişir (+ ekle / - düş): "stok = stok + fark" sunucuda tek
//   komutta hesaplanır, aynı anda verilen siparişin düşürdüğü stok kaybolmaz.

const MAKS_STOK_FARKI = 1_000_000;

function UrunForm({ urun, isletme, kategoriler, onSaved, onCancel }) {
  const duzenleme = Boolean(urun);
  const [form, setForm] = useState(() => (urun
    ? { ad: urun.ad, kategori_id: String(urun.kategori_id), fiyat: paraFormda(urun.fiyat) }
    : { ad: "", kategori_id: "", fiyat: "", stok: "0" }));
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);

  const handleChange = (e) => setForm((prev) => ({ ...prev, [e.target.name]: e.target.value }));

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError("");

    if (!paraGecerliMi(form.fiyat) || Number(paraGonder(form.fiyat)) <= 0) {
      setError("Fiyat 0'dan büyük, en fazla 2 ondalıklı bir sayı olmalı (ör. 135 ya da 135,50).");
      return;
    }
    const veri = { ad: form.ad, kategori_id: Number(form.kategori_id), fiyat: paraGonder(form.fiyat) };

    if (!duzenleme) {
      const stok = Number(form.stok);
      if (!Number.isInteger(stok) || stok < 0 || stok > MAKS_STOK_FARKI) {
        setError("Başlangıç stoğu 0 ile 1.000.000 arasında bir tam sayı olmalı.");
        return;
      }
      veri.isletme_id = isletme.isletme_id;
      veri.stok = stok;
    }

    setLoading(true);
    try {
      if (duzenleme) {
        await urunAPI.update(urun.urun_id, veri);
        onSaved(`"${veri.ad.trim()}" güncellendi.`);
      } else {
        await urunAPI.create(veri);
        onSaved(`"${veri.ad.trim()}" eklendi.`);
      }
    } catch (err) {
      setError(hataMesaji(err, "Ürün kaydedilemedi. Lütfen tekrar deneyin."));
      setLoading(false);
    }
  };

  return (
    <Box
      as="form"
      onSubmit={handleSubmit}
      bg="white"
      border="1px solid"
      borderColor="gray.200"
      borderRadius="xl"
      p={{ base: 4, md: 6 }}
    >
      <Stack gap={5}>
        <Box>
          <Heading as="h2" fontSize="lg" fontWeight={700} color="gray.900">
            {duzenleme ? "Ürünü düzenle" : "Yeni ürün"}
          </Heading>
          <Text fontSize="sm" color="gray.600" mt={1}>
            {isletme.ad}
            {duzenleme && " · Ürün başka işletmeye taşınamaz; stok tablodaki Stok düğmesiyle değişir."}
          </Text>
        </Box>

        {duzenleme && (
          <Box bg="brand.50" border="1px solid" borderColor="brand.200" borderRadius="md" px={4} py={3}>
            <Text fontSize="sm" color="brand.900">
              Fiyat değişikliği yalnız yeni siparişlere uygulanır; geçmiş siparişler verildikleri andaki
              fiyatı korur.
            </Text>
          </Box>
        )}

        {error && <Mesaj tip="hata">{error}</Mesaj>}

        <Flex gap={4} direction={{ base: "column", md: "row" }}>
          <Field.Root flex="2" required>
            <AlanEtiketi>Ad</AlanEtiketi>
            <Input {...inputProps} id="urun-ad" name="ad" maxLength={100} value={form.ad} onChange={handleChange} />
          </Field.Root>
          <Field.Root flex="1" required>
            <AlanEtiketi>Kategori</AlanEtiketi>
            <NativeSelect.Root>
              <NativeSelect.Field
                {...inputProps}
                id="urun-kategori"
                name="kategori_id"
                placeholder="Kategori seç"
                value={form.kategori_id}
                onChange={handleChange}
              >
                {kategoriler.map((k) => (
                  <option key={k.kategori_id} value={k.kategori_id}>{k.ad}</option>
                ))}
              </NativeSelect.Field>
              <NativeSelect.Indicator />
            </NativeSelect.Root>
          </Field.Root>
        </Flex>

        <Flex gap={4} direction={{ base: "column", md: "row" }}>
          <Field.Root flex="1" required>
            <AlanEtiketi>Fiyat (₺)</AlanEtiketi>
            <Input
              {...inputProps}
              id="urun-fiyat"
              name="fiyat"
              inputMode="decimal"
              placeholder="0,00"
              value={form.fiyat}
              onChange={handleChange}
            />
          </Field.Root>
          {!duzenleme && (
            <Field.Root flex="1" required>
              <AlanEtiketi>Başlangıç stoğu</AlanEtiketi>
              <Input
                {...inputProps}
                id="urun-stok"
                name="stok"
                type="number"
                inputMode="numeric"
                min={0}
                max={MAKS_STOK_FARKI}
                step={1}
                value={form.stok}
                onChange={handleChange}
              />
            </Field.Root>
          )}
        </Flex>

        <Flex gap={3} justify="flex-end">
          <Button id="urun-vazgec" variant="ghost" color="gray.700" onClick={onCancel} disabled={loading}>
            Vazgeç
          </Button>
          <Button id="urun-kaydet" type="submit" loading={loading} fontWeight={700} _hover={{ bg: "brand.600" }}>
            {duzenleme ? "Kaydet" : "Ürünü ekle"}
          </Button>
        </Flex>
      </Stack>
    </Box>
  );
}

// Tablonun altına açılan stok ayarı: adet girilir, "Ekle" (+) veya "Düş" (-) seçilir
function StokAyari({ urun, onDone, onCancel, onHata }) {
  const [miktar, setMiktar] = useState("");
  const [yukleniyor, setYukleniyor] = useState(null); // "+" | "-" | null
  const [error, setError] = useState("");

  const gonder = async (yon) => {
    const n = Number(miktar);
    if (!miktar || !Number.isInteger(n) || n < 1 || n > MAKS_STOK_FARKI) {
      setError("1 ile 1.000.000 arasında bir tam sayı gir.");
      return;
    }
    setError("");
    setYukleniyor(yon);
    try {
      const res = await urunAPI.stok(urun.urun_id, yon === "+" ? n : -n);
      // Yeni stok ekrandaki değerden hesaplanmaz, sunucunun döndürdüğü değer kullanılır
      onDone(res.data, yon === "+" ? `${n} adet eklendi` : `${n} adet düşüldü`);
    } catch (err) {
      setYukleniyor(null);
      // Hata kutunun içinde gösterilir (kullanıcının baktığı yer); üst sayfa listeyi yeniler
      setError(hataMesaji(err, "Stok güncellenemedi."));
      onHata(err);
    }
  };

  return (
    <Stack gap={2} py={1}>
      <Flex gap={2} align="center" wrap="wrap">
        <Text fontSize="sm" color="gray.700" fontWeight={600} minW="max-content">
          {urun.ad}: şu an {urun.stok} adet.
        </Text>
        <Input
          {...inputProps}
          size="sm"
          id="stok-miktar"
          type="number"
          inputMode="numeric"
          min={1}
          max={MAKS_STOK_FARKI}
          step={1}
          placeholder="Adet"
          autoFocus
          w="7rem"
          value={miktar}
          onChange={(e) => setMiktar(e.target.value)}
        />
        <Button id="stok-ekle" size="xs" loading={yukleniyor === "+"} disabled={yukleniyor !== null} onClick={() => gonder("+")}>
          + Ekle
        </Button>
        <Button
          id="stok-dus"
          size="xs"
          variant="outline"
          loading={yukleniyor === "-"}
          disabled={yukleniyor !== null}
          onClick={() => gonder("-")}
        >
          − Düş
        </Button>
        <Button size="xs" variant="ghost" color="gray.700" onClick={onCancel} disabled={yukleniyor !== null}>
          Vazgeç
        </Button>
      </Flex>
      {error && <Text fontSize="sm" color="#9F1239">{error}</Text>}
    </Stack>
  );
}

export default function UrunlerSekmesi({ isletmeId, onIsletmeSec }) {
  const [isletmeler, setIsletmeler] = useState(null);
  const [kategoriler, setKategoriler] = useState(null);
  const [urunler, setUrunler] = useState(null); // null: yükleniyor / işletme seçilmedi
  const [error, setError] = useState("");
  const [basari, setBasari] = useState("");
  const [formUrun, setFormUrun] = useState(null); // null | "yeni" | ürün nesnesi
  const [stokUrunId, setStokUrunId] = useState(null);
  const [islemdekiId, setIslemdekiId] = useState(null);

  const isletme = isletmeler?.find((x) => x.isletme_id === isletmeId) ?? null;

  const mesajlariTemizle = () => {
    setError("");
    setBasari("");
  };

  // İşletme ve kategori listeleri (seçim kutusu ve form için)
  useEffect(() => {
    Promise.all([isletmeAPI.list(), kategoriAPI.list()])
      .then(([i, k]) => {
        setIsletmeler(i.data);
        setKategoriler(k.data);
      })
      .catch((err) => {
        setIsletmeler([]);
        setKategoriler([]);
        setError(hataMesaji(err, "İşletme ve kategori listesi yüklenemedi. Sayfayı yenileyip tekrar dene."));
      });
  }, []);

  const urunleriYukle = async (id) => {
    try {
      const res = await urunAPI.list(id);
      setUrunler(res.data);
    } catch (err) {
      setUrunler([]);
      setError(hataMesaji(err, "Ürünler yüklenemedi."));
    }
  };

  // Seçili işletme değişince (açılır listeden ya da İşletmeler sekmesindeki "Ürünler" düğmesinden)
  useEffect(() => {
    setFormUrun(null);
    setStokUrunId(null);
    mesajlariTemizle();
    setUrunler(null);
    if (isletmeId) urunleriYukle(isletmeId);
  }, [isletmeId]);

  const satiriGuncelle = (yeni) => {
    setUrunler((prev) => prev.map((u) => (u.urun_id === yeni.urun_id ? yeni : u)));
  };

  const handleHata = async (err, fallback) => {
    setBasari("");
    setError(hataMesaji(err, fallback));
    if (bulunamadiMi(err)) {
      setStokUrunId(null);
      await urunleriYukle(isletmeId);
    }
  };

  // Stok reddedildiyse (ör. sıfırın altına inecekti) ekrandaki stok eskimiş olabilir: liste
  // yenilenir, açık stok kutusu güncel değeri gösterir. Ürün yoksa kutu kapanır.
  const stokHatasi = async (err) => {
    if (bulunamadiMi(err)) {
      await handleHata(err, "Stok güncellenemedi.");
      return;
    }
    await urunleriYukle(isletmeId);
  };

  const formuAc = (urun) => {
    mesajlariTemizle();
    setStokUrunId(null);
    setFormUrun(urun);
    window.scrollTo({ top: 0, behavior: "smooth" });
  };

  const handleSaved = async (mesaj) => {
    setFormUrun(null);
    setBasari(mesaj);
    await urunleriYukle(isletmeId);
  };

  const aktiflikDegistir = async (urun) => {
    mesajlariTemizle();
    setIslemdekiId(urun.urun_id);
    try {
      const res = await urunAPI.setAktif(urun.urun_id, !urun.aktif_mi);
      satiriGuncelle(res.data);
      setBasari(res.data.aktif_mi
        ? `"${res.data.ad}" tekrar satışta.`
        : `"${res.data.ad}" pasife alındı. Müşteriler artık göremez; geçmiş siparişler korunur.`);
    } catch (err) {
      await handleHata(err, "Ürünün durumu değiştirilemedi.");
    } finally {
      setIslemdekiId(null);
    }
  };

  if (isletmeler === null) {
    return <Flex justify="center" py={12}><Spinner color="brand.500" size="lg" /></Flex>;
  }

  const formAcik = formUrun !== null && isletme;

  return (
    <Stack gap={5}>
      <Flex gap={3} align={{ base: "stretch", md: "flex-end" }} justify="space-between" direction={{ base: "column", md: "row" }}>
        <Field.Root maxW={{ md: "sm" }}>
          <AlanEtiketi>İşletme</AlanEtiketi>
          <NativeSelect.Root>
            <NativeSelect.Field
              {...inputProps}
              id="urun-isletme-sec"
              placeholder="İşletme seç"
              value={isletmeId ?? ""}
              onChange={(e) => onIsletmeSec(e.target.value ? Number(e.target.value) : null)}
            >
              {isletmeler.map((x) => (
                <option key={x.isletme_id} value={x.isletme_id}>
                  {x.ad} ({TUR_ETIKET[x.tur]}, {x.ilce}){x.aktif_mi ? "" : " - pasif"}
                </option>
              ))}
            </NativeSelect.Field>
            <NativeSelect.Indicator />
          </NativeSelect.Root>
        </Field.Root>

        {isletme && !formAcik && kategoriler.length > 0 && (
          <Button id="urun-yeni" fontWeight={700} _hover={{ bg: "brand.600" }} onClick={() => formuAc("yeni")}>
            Yeni ürün
          </Button>
        )}
      </Flex>

      {isletme && !isletme.aktif_mi && (
        <Mesaj tip="hata">
          Bu işletme pasif: ürünleri müşterilere görünmez. İşletmeler sekmesinden tekrar aktif yapabilirsin.
        </Mesaj>
      )}
      {basari && <Mesaj tip="basari">{basari}</Mesaj>}
      {error && <Mesaj tip="hata">{error}</Mesaj>}

      {isletmeler.length === 0 ? (
        <BosDurum>Henüz işletme yok. Önce İşletmeler sekmesinden bir işletme ekle.</BosDurum>
      ) : !isletmeId ? (
        <BosDurum>Ürünlerini görmek için bir işletme seç.</BosDurum>
      ) : !isletme ? (
        <BosDurum>Seçilen işletme bulunamadı. Listeden başka bir işletme seç.</BosDurum>
      ) : (
        <>
          {kategoriler.length === 0 && (
            <Mesaj tip="hata">Ürün eklemek için önce Kategoriler sekmesinden en az bir kategori ekle.</Mesaj>
          )}

          {formAcik && (
            <UrunForm
              key={formUrun === "yeni" ? "yeni" : formUrun.urun_id}
              urun={formUrun === "yeni" ? null : formUrun}
              isletme={isletme}
              kategoriler={kategoriler}
              onSaved={handleSaved}
              onCancel={() => setFormUrun(null)}
            />
          )}

          {urunler === null ? (
            <Flex justify="center" py={12}><Spinner color="brand.500" size="lg" /></Flex>
          ) : urunler.length === 0 ? (
            !formAcik && <BosDurum>{isletme.ad} için henüz ürün yok.</BosDurum>
          ) : (
            <Table.ScrollArea {...tabloKabiProps}>
              <Table.Root size="sm" id="urun-tablosu">
                <Table.Header>
                  <Table.Row>
                    <Table.ColumnHeader {...baslikHucresiProps}>Ürün</Table.ColumnHeader>
                    <Table.ColumnHeader {...baslikHucresiProps} {...mobildeGizle}>Kategori</Table.ColumnHeader>
                    <Table.ColumnHeader {...baslikHucresiProps} {...mobildeGizle} textAlign="end">Fiyat</Table.ColumnHeader>
                    <Table.ColumnHeader {...baslikHucresiProps} textAlign="end">Stok</Table.ColumnHeader>
                    <Table.ColumnHeader {...baslikHucresiProps}>Durum</Table.ColumnHeader>
                    <Table.ColumnHeader {...baslikHucresiProps} {...mobildeGizle} />
                  </Table.Row>
                </Table.Header>
                <Table.Body>
                  {urunler.map((u) => {
                    const islemler = (
                      <>
                        <Button
                          size="xs"
                          variant="outline"
                          onClick={() => {
                            mesajlariTemizle();
                            setStokUrunId(stokUrunId === u.urun_id ? null : u.urun_id);
                          }}
                        >
                          Stok
                        </Button>
                        <Button size="xs" variant="outline" onClick={() => formuAc(u)}>Düzenle</Button>
                        <Button
                          size="xs"
                          variant="ghost"
                          color={u.aktif_mi ? "red.600" : "green.700"}
                          _hover={{ bg: u.aktif_mi ? "red.50" : "green.50" }}
                          loading={islemdekiId === u.urun_id}
                          onClick={() => aktiflikDegistir(u)}
                          minW="5.5rem"
                        >
                          {u.aktif_mi ? "Pasife al" : "Aktif yap"}
                        </Button>
                      </>
                    );
                    // Ürün satırı ve (açıksa) altındaki stok ayarı satırı
                    return [
                      <Table.Row key={u.urun_id} data-urun-id={u.urun_id} opacity={u.aktif_mi ? 1 : 0.7}>
                        <Table.Cell fontWeight={700} color="gray.900">
                          {u.ad}
                          {/* Dar ekranda gizlenen sütunların özeti ve işlem düğmeleri adın altında */}
                          <Text {...mobildeGoster} fontSize="xs" fontWeight={400} color="gray.600">
                            {u.kategori_adi} · {paraGoster(u.fiyat)}
                          </Text>
                          <Flex display={{ base: "flex", md: "none" }} gap={1} mt={2}>{islemler}</Flex>
                        </Table.Cell>
                        <Table.Cell {...mobildeGizle} color="gray.700">{u.kategori_adi}</Table.Cell>
                        <Table.Cell {...mobildeGizle} color="gray.700" textAlign="end" whiteSpace="nowrap">{paraGoster(u.fiyat)}</Table.Cell>
                        <Table.Cell textAlign="end" fontWeight={600} color={u.stok === 0 ? "red.600" : "gray.900"}>
                          {u.stok}
                        </Table.Cell>
                        <Table.Cell><DurumRozeti aktif={u.aktif_mi} /></Table.Cell>
                        <Table.Cell {...mobildeGizle}>
                          <Flex gap={1} justify="flex-end">{islemler}</Flex>
                        </Table.Cell>
                      </Table.Row>,
                      stokUrunId === u.urun_id && (
                        <Table.Row key={`${u.urun_id}-stok`} bg="brand.50">
                          <Table.Cell colSpan={6}>
                            <StokAyari
                              urun={u}
                              onCancel={() => setStokUrunId(null)}
                              onDone={(yeni, ozet) => {
                                satiriGuncelle(yeni);
                                setStokUrunId(null);
                                setBasari(`${yeni.ad}: ${ozet}, yeni stok ${yeni.stok}.`);
                              }}
                              onHata={stokHatasi}
                            />
                          </Table.Cell>
                        </Table.Row>
                      ),
                    ];
                  })}
                </Table.Body>
              </Table.Root>
            </Table.ScrollArea>
          )}
        </>
      )}
    </Stack>
  );
}
