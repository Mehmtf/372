import { useEffect, useState } from "react";
import {
  Badge, Box, Button, Field, Flex, Heading, Input, NativeSelect, SimpleGrid, Spinner, Stack, Text, Textarea,
} from "@chakra-ui/react";
import { adresAPI } from "../api/adres.js";
import { getIlIlce } from "../api/konum.js";

// Müşteri: Adreslerim (rapor 5.2). Yalnız oturum sahibinin aktif adresleri gelir (backend filtreler).

const ERROR_MESSAGES = {
  "Address not found": "Adres bulunamadı. Liste yenilendi.",
  "Not authenticated": "Oturumun sona ermiş. Tekrar giriş yap.",
  "Invalid or expired token": "Oturumun sona ermiş. Tekrar giriş yap.",
  "Account is inactive": "Bu hesap pasif durumda.",
};

function hataMesaji(err, fallback) {
  const detail = err.response?.data?.detail;
  if (typeof detail === "string") return ERROR_MESSAGES[detail] ?? fallback;
  // 422: alan doğrulaması (uzunluk, listede olmayan il/ilçe); detail bir dizi gelir
  if (err.response?.status === 422) return "Bilgileri kontrol et: il ve ilçe listeden seçilmeli, zorunlu alanlar boş olmamalı.";
  return fallback;
}

const EMPTY_FORM = { baslik: "", il: "", ilce: "", mahalle: "", acik_adres: "" };

const inputProps = {
  bg: "white",
  borderColor: "gray.300",
  color: "gray.900",
  _placeholder: { color: "gray.400" },
  _hover: { borderColor: "gray.400" },
};

function Mesaj({ tip, children }) {
  const hata = tip === "hata";
  return (
    <Box
      role={hata ? "alert" : "status"}
      bg={hata ? "#FFF1F2" : "#ECFDF3"}
      borderLeft="4px solid"
      borderColor={hata ? "accent.red" : "#3DFA8C"}
      borderRadius="md"
      px={4}
      py={3}
    >
      <Text color={hata ? "#9F1239" : "#166534"} fontSize="sm" fontWeight={500}>{children}</Text>
    </Box>
  );
}

function OptionalLabel({ children }) {
  return (
    <Field.Label color="gray.700" fontWeight={600}>
      {children}{" "}
      <Text as="span" color="gray.500" fontWeight={400}>(isteğe bağlı)</Text>
    </Field.Label>
  );
}

// Yeni adres ve düzenleme için ortak form. adres verilirse düzenleme modudur.
function AdresForm({ adres, ilIlce, onSaved, onCancel }) {
  const duzenleme = Boolean(adres);
  const [form, setForm] = useState(() => {
    if (!adres) return EMPTY_FORM;
    // Listede olmayan eski serbest metin il/ilçe varsa yeniden seçtirilir
    const ilVar = ilIlce.some((x) => x.il === adres.il);
    return {
      baslik: adres.baslik ?? "",
      il: ilVar ? adres.il : "",
      ilce: ilVar ? adres.ilce : "",
      mahalle: adres.mahalle ?? "",
      acik_adres: adres.acik_adres,
    };
  });
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);

  const ilceler = ilIlce.find((x) => x.il === form.il)?.ilceler ?? [];

  const handleChange = (e) => {
    const { name, value } = e.target;
    // İl değişince eski ilçe yeni ile ait olmayacağı için sıfırlanır
    setForm((prev) => (name === "il" ? { ...prev, il: value, ilce: "" } : { ...prev, [name]: value }));
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError("");
    setLoading(true);
    try {
      if (duzenleme) {
        const res = await adresAPI.update(adres.adres_id, form);
        // adres_id değiştiyse backend yeni kayıt açmış, eskisini pasife almıştır
        onSaved(res.data.adres_id !== adres.adres_id
          ? "Adres güncellendi. Eski hali geçmiş siparişlerinde olduğu gibi korunuyor."
          : "Adres güncellendi.");
      } else {
        await adresAPI.create(form);
        onSaved("Adres eklendi.");
      }
    } catch (err) {
      setError(hataMesaji(err, "Adres kaydedilemedi. Lütfen tekrar deneyin."));
    } finally {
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
          {duzenleme ? "Adresi düzenle" : "Yeni adres"}
        </Heading>

        {duzenleme && adres.kullanildi_mi && (
          <Box bg="brand.50" border="1px solid" borderColor="brand.200" borderRadius="md" px={4} py={3}>
            <Text fontSize="sm" color="brand.900">
              Bu adres bir siparişte kullanıldı. Kaydettiğinde yeni bir adres oluşturulur; eski hali
              geçmiş siparişlerinde değişmeden kalır.
            </Text>
          </Box>
        )}

        {error && <Mesaj tip="hata">{error}</Mesaj>}

        {/* maxLength değerleri adres tablosundaki VARCHAR boyutlarıyla aynı */}
        <Field.Root>
          <OptionalLabel>Başlık</OptionalLabel>
          <Input
            {...inputProps}
            id="adres-baslik"
            name="baslik"
            placeholder="Ev, İş..."
            maxLength={30}
            value={form.baslik}
            onChange={handleChange}
          />
        </Field.Root>

        <Flex gap={4} direction={{ base: "column", md: "row" }}>
          <Field.Root flex="1" required>
            <Field.Label color="gray.700" fontWeight={600}>İl</Field.Label>
            <NativeSelect.Root>
              <NativeSelect.Field
                {...inputProps}
                id="adres-il"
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
            <Field.Label color="gray.700" fontWeight={600}>İlçe</Field.Label>
            <NativeSelect.Root disabled={!form.il}>
              <NativeSelect.Field
                {...inputProps}
                id="adres-ilce"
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

        <Field.Root>
          <OptionalLabel>Mahalle</OptionalLabel>
          <Input
            {...inputProps}
            id="adres-mahalle"
            name="mahalle"
            maxLength={60}
            value={form.mahalle}
            onChange={handleChange}
          />
        </Field.Root>

        <Field.Root required>
          <Field.Label color="gray.700" fontWeight={600}>Açık adres</Field.Label>
          <Textarea
            {...inputProps}
            id="adres-acik"
            name="acik_adres"
            placeholder="Cadde, sokak, bina ve daire numarası"
            rows={3}
            maxLength={255}
            value={form.acik_adres}
            onChange={handleChange}
          />
          <Field.HelperText color="gray.500">{form.acik_adres.length}/255</Field.HelperText>
        </Field.Root>

        <Flex gap={3} justify="flex-end">
          <Button id="adres-vazgec" variant="ghost" color="gray.700" onClick={onCancel} disabled={loading}>
            Vazgeç
          </Button>
          <Button id="adres-kaydet" type="submit" loading={loading} fontWeight={700} _hover={{ bg: "brand.600" }}>
            {duzenleme ? "Kaydet" : "Adresi ekle"}
          </Button>
        </Flex>
      </Stack>
    </Box>
  );
}

function AdresKarti({ adres, onEdit, onDeactivate }) {
  // Pasife almadan önce kart içinde onay istenir
  const [onay, setOnay] = useState(false);
  const [loading, setLoading] = useState(false);

  const handleDeactivate = async () => {
    setLoading(true);
    await onDeactivate(adres);
    setLoading(false);
  };

  return (
    <Box
      data-adres-id={adres.adres_id}
      bg="white"
      border="1px solid"
      borderColor="gray.200"
      borderRadius="xl"
      p={5}
    >
      <Stack gap={3} h="full">
        <Flex align="center" gap={2} wrap="wrap">
          <Text fontWeight={700} color="gray.900">{adres.baslik || "Adres"}</Text>
          {adres.kullanildi_mi && (
            <Badge bg="brand.100" color="brand.900" fontWeight={600}>Siparişte kullanıldı</Badge>
          )}
        </Flex>

        <Box color="gray.700" fontSize="sm" flex="1">
          <Text>{adres.acik_adres}</Text>
          <Text color="gray.500" mt={1}>
            {[adres.mahalle, `${adres.ilce} / ${adres.il}`].filter(Boolean).join(", ")}
          </Text>
        </Box>

        {onay ? (
          <Flex align="center" gap={2} wrap="wrap">
            <Text fontSize="sm" color="gray.700" flex="1" minW="max-content">Bu adres kaldırılsın mı?</Text>
            <Button size="sm" variant="ghost" color="gray.700" onClick={() => setOnay(false)} disabled={loading}>
              Vazgeç
            </Button>
            <Button size="sm" colorPalette="red" onClick={handleDeactivate} loading={loading}>
              Kaldır
            </Button>
          </Flex>
        ) : (
          <Flex gap={2} justify="flex-end">
            <Button size="sm" variant="outline" onClick={() => onEdit(adres)}>Düzenle</Button>
            <Button size="sm" variant="ghost" color="red.600" _hover={{ bg: "red.50" }} onClick={() => setOnay(true)}>
              Kaldır
            </Button>
          </Flex>
        )}
      </Stack>
    </Box>
  );
}

export default function AdreslerimPage() {
  const [adresler, setAdresler] = useState(null); // null: yükleniyor
  const [ilIlce, setIlIlce] = useState(null);
  const [error, setError] = useState("");
  const [basari, setBasari] = useState("");
  // null: form kapalı, "yeni": ekleme, adres nesnesi: o adresi düzenleme
  const [formAdres, setFormAdres] = useState(null);

  const yukle = async () => {
    try {
      const [res, konum] = await Promise.all([adresAPI.list(), getIlIlce()]);
      setAdresler(res.data);
      setIlIlce(konum);
    } catch (err) {
      setAdresler([]);
      setError(hataMesaji(err, "Adresler yüklenemedi. Sayfayı yenileyip tekrar dene."));
    }
  };

  useEffect(() => {
    yukle();
  }, []);

  const formuAc = (adres) => {
    setError("");
    setBasari("");
    setFormAdres(adres);
  };

  const handleSaved = async (mesaj) => {
    setFormAdres(null);
    setBasari(mesaj);
    await yukle(); // adres_id değişmiş olabilir; listeyi sunucudan tekrar alırız
  };

  const handleDeactivate = async (adres) => {
    setError("");
    setBasari("");
    try {
      await adresAPI.deactivate(adres.adres_id);
      setBasari("Adres kaldırıldı.");
      if (formAdres?.adres_id === adres.adres_id) setFormAdres(null);
    } catch (err) {
      setError(hataMesaji(err, "Adres kaldırılamadı."));
    }
    await yukle();
  };

  const yukleniyor = adresler === null;
  const formAcik = formAdres !== null && ilIlce;

  return (
    <Box colorPalette="brand">
      <Flex align="center" justify="space-between" gap={4} mb={6} wrap="wrap">
        <Box>
          <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">Adreslerim</Heading>
          <Text color="gray.600" fontSize="sm" mt={1}>Siparişlerinde teslimat için bu adreslerden birini seçersin.</Text>
        </Box>
        {!formAcik && !yukleniyor && ilIlce && (
          <Button id="adres-yeni" fontWeight={700} _hover={{ bg: "brand.600" }} onClick={() => formuAc("yeni")}>
            Yeni adres
          </Button>
        )}
      </Flex>

      <Stack gap={6}>
        {basari && <Mesaj tip="basari">{basari}</Mesaj>}
        {error && <Mesaj tip="hata">{error}</Mesaj>}

        {formAcik && (
          <AdresForm
            // key: başka bir adres düzenlenmeye başlanınca form sıfırdan kurulur
            key={formAdres === "yeni" ? "yeni" : formAdres.adres_id}
            adres={formAdres === "yeni" ? null : formAdres}
            ilIlce={ilIlce}
            onSaved={handleSaved}
            onCancel={() => setFormAdres(null)}
          />
        )}

        {yukleniyor ? (
          <Flex justify="center" py={12}>
            <Spinner color="brand.500" size="lg" />
          </Flex>
        ) : adresler.length === 0 ? (
          !formAcik && ilIlce && (
            <Box
              bg="white"
              border="1px dashed"
              borderColor="gray.300"
              borderRadius="xl"
              px={6}
              py={12}
              textAlign="center"
            >
              <Text color="gray.600" mb={4}>Henüz kayıtlı adresin yok.</Text>
              <Button fontWeight={700} _hover={{ bg: "brand.600" }} onClick={() => formuAc("yeni")}>
                İlk adresini ekle
              </Button>
            </Box>
          )
        ) : (
          <SimpleGrid columns={{ base: 1, md: 2 }} gap={4}>
            {adresler.map((adres) => (
              <AdresKarti key={adres.adres_id} adres={adres} onEdit={formuAc} onDeactivate={handleDeactivate} />
            ))}
          </SimpleGrid>
        )}
      </Stack>
    </Box>
  );
}
