import { useEffect, useState } from "react";
import {
  Box, Button, Field, Flex, Heading, Input, NativeSelect, Spinner, Stack, Table, Text,
} from "@chakra-ui/react";
import Mesaj from "../../components/Mesaj.jsx";
import { isletmeAPI } from "../../api/katalog.js";
import { getIlIlce } from "../../api/konum.js";
import { formatTelefon } from "../../utils/telefon.js";
import { paraFormda, paraGecerliMi, paraGonder, paraGoster } from "../../utils/para.js";
import {
  AlanEtiketi, BosDurum, DurumRozeti, TUR_ETIKET, baslikHucresiProps, bulunamadiMi, hataMesaji, inputProps,
  mobildeGizle, tabloKabiProps,
} from "./ortak.jsx";

// Admin katalog > İşletmeler (rapor 5.3). Pasif işletmeler de listelenir; tekrar aktif yapılabilir.

const EMPTY_FORM = { ad: "", tur: "RESTORAN", telefon: "", il: "", ilce: "", min_sepet_tutari: "0" };

// Yeni işletme ve düzenleme için ortak form. isletme verilirse düzenleme modudur.
function IsletmeForm({ isletme, ilIlce, onSaved, onCancel }) {
  const duzenleme = Boolean(isletme);
  const [form, setForm] = useState(() => {
    if (!isletme) return EMPTY_FORM;
    // Listede olmayan eski serbest metin il/ilçe varsa yeniden seçtirilir
    const ilVar = ilIlce.some((x) => x.il === isletme.il);
    return {
      ad: isletme.ad,
      tur: isletme.tur,
      telefon: formatTelefon(isletme.telefon ?? ""),
      il: ilVar ? isletme.il : "",
      ilce: ilVar ? isletme.ilce : "",
      min_sepet_tutari: paraFormda(isletme.min_sepet_tutari),
    };
  });
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);

  const ilceler = ilIlce.find((x) => x.il === form.il)?.ilceler ?? [];

  const handleChange = (e) => {
    const { name, value } = e.target;
    setForm((prev) => {
      // İl değişince eski ilçe yeni ile ait olmayacağı için sıfırlanır
      if (name === "il") return { ...prev, il: value, ilce: "" };
      if (name === "telefon") return { ...prev, telefon: formatTelefon(value) };
      return { ...prev, [name]: value };
    });
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError("");

    // Aynı kurallar sunucuda da var; burada yalnız hızlı geri bildirim için
    const telefonRakam = form.telefon.replace(/\D/g, "");
    if (telefonRakam && telefonRakam.length !== 11) {
      setError("Telefon numarası 11 haneli olmalı.");
      return;
    }
    if (!paraGecerliMi(form.min_sepet_tutari)) {
      setError("Minimum sepet tutarı 0 veya daha büyük, en fazla 2 ondalıklı bir sayı olmalı (ör. 150 ya da 150,50).");
      return;
    }

    const veri = {
      ad: form.ad,
      tur: form.tur,
      telefon: telefonRakam || null,
      il: form.il,
      ilce: form.ilce,
      min_sepet_tutari: paraGonder(form.min_sepet_tutari),
    };

    setLoading(true);
    try {
      if (duzenleme) {
        await isletmeAPI.update(isletme.isletme_id, veri);
        onSaved(`"${veri.ad.trim()}" güncellendi.`);
      } else {
        await isletmeAPI.create(veri);
        onSaved(`"${veri.ad.trim()}" eklendi.`);
      }
    } catch (err) {
      setError(hataMesaji(err, "İşletme kaydedilemedi. Lütfen tekrar deneyin."));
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
        <Heading as="h2" fontSize="lg" fontWeight={700} color="gray.900">
          {duzenleme ? "İşletmeyi düzenle" : "Yeni işletme"}
        </Heading>

        {error && <Mesaj tip="hata">{error}</Mesaj>}

        {/* maxLength değerleri isletme tablosundaki VARCHAR boyutlarıyla aynı */}
        <Flex gap={4} direction={{ base: "column", md: "row" }}>
          <Field.Root flex="2" required>
            <AlanEtiketi>Ad</AlanEtiketi>
            <Input {...inputProps} id="isletme-ad" name="ad" maxLength={100} value={form.ad} onChange={handleChange} />
          </Field.Root>
          <Field.Root flex="1" required>
            <AlanEtiketi>Tür</AlanEtiketi>
            <NativeSelect.Root>
              <NativeSelect.Field {...inputProps} id="isletme-tur" name="tur" value={form.tur} onChange={handleChange}>
                <option value="RESTORAN">Restoran</option>
                <option value="MARKET">Market</option>
              </NativeSelect.Field>
              <NativeSelect.Indicator />
            </NativeSelect.Root>
          </Field.Root>
        </Flex>

        <Flex gap={4} direction={{ base: "column", md: "row" }}>
          <Field.Root flex="1" required>
            <AlanEtiketi>İl</AlanEtiketi>
            <NativeSelect.Root>
              <NativeSelect.Field
                {...inputProps}
                id="isletme-il"
                name="il"
                placeholder="İl seç"
                value={form.il}
                onChange={handleChange}
              >
                {ilIlce.map((x) => (
                  <option key={x.il} value={x.il}>{x.il}</option>
                ))}
              </NativeSelect.Field>
              <NativeSelect.Indicator />
            </NativeSelect.Root>
          </Field.Root>

          <Field.Root flex="1" required disabled={!form.il}>
            <AlanEtiketi>İlçe</AlanEtiketi>
            <NativeSelect.Root disabled={!form.il}>
              <NativeSelect.Field
                {...inputProps}
                id="isletme-ilce"
                name="ilce"
                placeholder={form.il ? "İlçe seç" : "Önce il seç"}
                value={form.ilce}
                onChange={handleChange}
              >
                {ilceler.map((ilce) => (
                  <option key={ilce} value={ilce}>{ilce}</option>
                ))}
              </NativeSelect.Field>
              <NativeSelect.Indicator />
            </NativeSelect.Root>
          </Field.Root>
        </Flex>

        <Flex gap={4} direction={{ base: "column", md: "row" }}>
          <Field.Root flex="1">
            <AlanEtiketi istegeBagli>Telefon</AlanEtiketi>
            <Input
              {...inputProps}
              id="isletme-telefon"
              name="telefon"
              type="tel"
              inputMode="numeric"
              placeholder="0312 xxx xx xx"
              maxLength={14}
              value={form.telefon}
              onChange={handleChange}
            />
          </Field.Root>
          <Field.Root flex="1" required>
            <AlanEtiketi>Minimum sepet tutarı (₺)</AlanEtiketi>
            <Input
              {...inputProps}
              id="isletme-min-sepet"
              name="min_sepet_tutari"
              inputMode="decimal"
              placeholder="0,00"
              value={form.min_sepet_tutari}
              onChange={handleChange}
            />
            <Field.HelperText color="gray.500">İndirim öncesi sepet toplamına uygulanır.</Field.HelperText>
          </Field.Root>
        </Flex>

        <Flex gap={3} justify="flex-end">
          <Button id="isletme-vazgec" variant="ghost" color="gray.700" onClick={onCancel} disabled={loading}>
            Vazgeç
          </Button>
          <Button id="isletme-kaydet" type="submit" loading={loading} fontWeight={700} _hover={{ bg: "brand.600" }}>
            {duzenleme ? "Kaydet" : "İşletmeyi ekle"}
          </Button>
        </Flex>
      </Stack>
    </Box>
  );
}

export default function IsletmelerSekmesi({ onUrunler }) {
  const [isletmeler, setIsletmeler] = useState(null); // null: yükleniyor
  const [ilIlce, setIlIlce] = useState(null);
  const [arama, setArama] = useState("");
  const [error, setError] = useState("");
  const [basari, setBasari] = useState("");
  // null: form kapalı, "yeni": ekleme, işletme nesnesi: o işletmeyi düzenleme
  const [formIsletme, setFormIsletme] = useState(null);
  const [islemdekiId, setIslemdekiId] = useState(null); // aktif/pasif isteği süren satır

  const yukle = async () => {
    try {
      const [res, konum] = await Promise.all([isletmeAPI.list(), getIlIlce()]);
      setIsletmeler(res.data);
      setIlIlce(konum);
    } catch (err) {
      setIsletmeler((prev) => prev ?? []);
      setError(hataMesaji(err, "İşletmeler yüklenemedi. Sayfayı yenileyip tekrar dene."));
    }
  };

  useEffect(() => {
    yukle();
  }, []);

  const mesajlariTemizle = () => {
    setError("");
    setBasari("");
  };

  const formuAc = (isletme) => {
    mesajlariTemizle();
    setFormIsletme(isletme);
    // Form listenin üstünde açılır; uzun listede aşağıdaysak görünür olsun
    window.scrollTo({ top: 0, behavior: "smooth" });
  };

  const handleSaved = async (mesaj) => {
    setFormIsletme(null);
    setBasari(mesaj);
    await yukle();
  };

  const aktiflikDegistir = async (isletme) => {
    mesajlariTemizle();
    setIslemdekiId(isletme.isletme_id);
    try {
      const res = await isletmeAPI.setAktif(isletme.isletme_id, !isletme.aktif_mi);
      // Satır sunucunun döndürdüğü son haliyle değiştirilir
      setIsletmeler((prev) => prev.map((x) => (x.isletme_id === res.data.isletme_id ? res.data : x)));
      setBasari(res.data.aktif_mi
        ? `"${res.data.ad}" tekrar aktif. Müşteriler yeniden görebilir.`
        : `"${res.data.ad}" pasife alındı. Müşteriler artık göremez ve sipariş veremez; geçmiş siparişler korunur.`);
    } catch (err) {
      setError(hataMesaji(err, "İşletmenin durumu değiştirilemedi."));
      if (bulunamadiMi(err)) await yukle();
    } finally {
      setIslemdekiId(null);
    }
  };

  // Arama arayüzde yapılır: liste zaten tamamen elimizde (işletme sayısı küçük)
  const aranan = arama.trim().toLocaleLowerCase("tr");
  const gorunen = (isletmeler ?? []).filter((x) =>
    !aranan || [x.ad, x.il, x.ilce].some((alan) => alan.toLocaleLowerCase("tr").includes(aranan))
  );

  const yukleniyor = isletmeler === null;
  const formAcik = formIsletme !== null && ilIlce;

  return (
    <Stack gap={5}>
      <Flex gap={3} align="center" justify="space-between" wrap="wrap">
        <Input
          {...inputProps}
          id="isletme-ara"
          placeholder="Ad, il veya ilçe ara"
          maxW={{ base: "full", md: "xs" }}
          value={arama}
          onChange={(e) => setArama(e.target.value)}
        />
        {!formAcik && ilIlce && (
          <Button id="isletme-yeni" fontWeight={700} _hover={{ bg: "brand.600" }} onClick={() => formuAc("yeni")}>
            Yeni işletme
          </Button>
        )}
      </Flex>

      {basari && <Mesaj tip="basari">{basari}</Mesaj>}
      {error && <Mesaj tip="hata">{error}</Mesaj>}

      {formAcik && (
        <IsletmeForm
          // key: başka bir işletme düzenlenmeye başlanınca form sıfırdan kurulur
          key={formIsletme === "yeni" ? "yeni" : formIsletme.isletme_id}
          isletme={formIsletme === "yeni" ? null : formIsletme}
          ilIlce={ilIlce}
          onSaved={handleSaved}
          onCancel={() => setFormIsletme(null)}
        />
      )}

      {yukleniyor ? (
        <Flex justify="center" py={12}><Spinner color="brand.500" size="lg" /></Flex>
      ) : isletmeler.length === 0 ? (
        !formAcik && <BosDurum>Henüz işletme yok. Sağ üstten ilk işletmeyi ekle.</BosDurum>
      ) : gorunen.length === 0 ? (
        <BosDurum>"{arama}" ile eşleşen işletme yok.</BosDurum>
      ) : (
        <Table.ScrollArea {...tabloKabiProps}>
          <Table.Root size="sm" id="isletme-tablosu">
            <Table.Header>
              <Table.Row>
                <Table.ColumnHeader {...baslikHucresiProps}>İşletme</Table.ColumnHeader>
                <Table.ColumnHeader {...baslikHucresiProps} {...mobildeGizle}>Konum</Table.ColumnHeader>
                <Table.ColumnHeader {...baslikHucresiProps} {...mobildeGizle}>Telefon</Table.ColumnHeader>
                <Table.ColumnHeader {...baslikHucresiProps} {...mobildeGizle} textAlign="end">Min. sepet</Table.ColumnHeader>
                <Table.ColumnHeader {...baslikHucresiProps} {...mobildeGizle} textAlign="end">Ürün</Table.ColumnHeader>
                <Table.ColumnHeader {...baslikHucresiProps}>Durum</Table.ColumnHeader>
                <Table.ColumnHeader {...baslikHucresiProps} {...mobildeGizle} />
              </Table.Row>
            </Table.Header>
            <Table.Body>
              {gorunen.map((x) => {
                const islemler = (
                  <>
                    <Button size="xs" variant="outline" onClick={() => onUrunler(x.isletme_id)}>Ürünler</Button>
                    <Button size="xs" variant="outline" onClick={() => formuAc(x)}>Düzenle</Button>
                    <Button
                      size="xs"
                      variant="ghost"
                      color={x.aktif_mi ? "red.600" : "green.700"}
                      _hover={{ bg: x.aktif_mi ? "red.50" : "green.50" }}
                      loading={islemdekiId === x.isletme_id}
                      onClick={() => aktiflikDegistir(x)}
                      minW="5.5rem"
                    >
                      {x.aktif_mi ? "Pasife al" : "Aktif yap"}
                    </Button>
                  </>
                );
                return (
                  <Table.Row key={x.isletme_id} data-isletme-id={x.isletme_id} opacity={x.aktif_mi ? 1 : 0.7}>
                    <Table.Cell>
                      <Text fontWeight={700} color="gray.900">{x.ad}</Text>
                      <Text fontSize="xs" color="gray.500">
                        {TUR_ETIKET[x.tur]}
                        {/* Dar ekranda gizlenen Konum sütununun yerine */}
                        <Box as="span" display={{ base: "inline", md: "none" }}> · {x.ilce} / {x.il}</Box>
                      </Text>
                      {/* Dar ekranda işlem düğmeleri adın altında: son sütun yana kaydırmadan görünmez */}
                      <Flex display={{ base: "flex", md: "none" }} gap={1} mt={2}>{islemler}</Flex>
                    </Table.Cell>
                    <Table.Cell {...mobildeGizle} color="gray.700" whiteSpace="nowrap">{x.ilce} / {x.il}</Table.Cell>
                    <Table.Cell {...mobildeGizle} color="gray.700" whiteSpace="nowrap">
                      {x.telefon ? formatTelefon(x.telefon) : <Text as="span" color="gray.400">—</Text>}
                    </Table.Cell>
                    <Table.Cell {...mobildeGizle} color="gray.700" textAlign="end" whiteSpace="nowrap">{paraGoster(x.min_sepet_tutari)}</Table.Cell>
                    <Table.Cell {...mobildeGizle} color="gray.700" textAlign="end">{x.urun_sayisi}</Table.Cell>
                    <Table.Cell><DurumRozeti aktif={x.aktif_mi} /></Table.Cell>
                    <Table.Cell {...mobildeGizle}>
                      <Flex gap={1} justify="flex-end">{islemler}</Flex>
                    </Table.Cell>
                  </Table.Row>
                );
              })}
            </Table.Body>
          </Table.Root>
        </Table.ScrollArea>
      )}
    </Stack>
  );
}
