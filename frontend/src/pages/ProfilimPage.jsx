import { useEffect, useState } from "react";
import { useLocation, useNavigate } from "react-router-dom";
import { Button, Field, Flex, Heading, Input, SimpleGrid, Spinner, Stack, Text } from "@chakra-ui/react";
import { profilAPI } from "../api/profil.js";
import { saveToken } from "../auth/session.js";
import Mesaj from "../components/Mesaj.jsx";
import { SiparisKarti, SiparisTarihi } from "../components/SiparisBilgileri.jsx";
import { formatTelefon } from "../utils/telefon.js";
import { AlanEtiketi, inputProps } from "./katalog/ortak.jsx";

// Profilim (rapor 5.2): ad, soyad, telefon ve şifre güncelleme. Kimlik, rol ve e-posta değişmez.
// Bütün roller kullanır; müşteride sadakat puanı da gösterilir.

const ROLLER = { MUSTERI: "Müşteri", KURYE: "Kurye", ADMIN: "Admin" };

function BilgiFormu({ profil, onKaydedildi }) {
  const [form, setForm] = useState({
    ad: profil.ad, soyad: profil.soyad, telefon: profil.telefon ? formatTelefon(profil.telefon) : "",
  });
  const [bildirim, setBildirim] = useState(null);
  const [kaydediliyor, setKaydediliyor] = useState(false);

  function degistir(e) {
    const { name, value } = e.target;
    setForm((f) => ({ ...f, [name]: name === "telefon" ? formatTelefon(value) : value }));
  }

  async function gonder(e) {
    e.preventDefault();
    const telefon = form.telefon.replace(/\D/g, "");
    if (telefon && telefon.length !== 11) return setBildirim({ hata: true, metin: "Telefon 11 haneli olmalı." });
    if (!form.ad.trim() || !form.soyad.trim()) return setBildirim({ hata: true, metin: "Ad ve soyad boş olamaz." });
    setBildirim(null);
    setKaydediliyor(true);
    try {
      const { data } = await profilAPI.guncelle({ ad: form.ad, soyad: form.soyad, telefon: telefon || null });
      onKaydedildi(data);
      setBildirim({ metin: "Bilgilerin kaydedildi." });
    } catch (error) {
      setBildirim({ hata: true, metin: error.response?.status === 422 ? "Bilgileri kontrol et." : "Bilgiler kaydedilemedi." });
    } finally {
      setKaydediliyor(false);
    }
  }

  return (
    <SiparisKarti as="form" onSubmit={gonder} aria-labelledby="profil-bilgi-baslik">
      <Stack gap={4}>
        <Heading as="h2" size="md" id="profil-bilgi-baslik">Kişisel bilgiler</Heading>
        <SimpleGrid columns={{ base: 1, md: 2 }} gap={3}>
          <Field.Root required>
            <AlanEtiketi>Ad</AlanEtiketi>
            <Input {...inputProps} name="ad" value={form.ad} onChange={degistir} maxLength={50} autoComplete="given-name" />
          </Field.Root>
          <Field.Root required>
            <AlanEtiketi>Soyad</AlanEtiketi>
            <Input {...inputProps} name="soyad" value={form.soyad} onChange={degistir} maxLength={50} autoComplete="family-name" />
          </Field.Root>
          <Field.Root>
            <AlanEtiketi istegeBagli>Telefon</AlanEtiketi>
            <Input {...inputProps} name="telefon" type="tel" inputMode="numeric" value={form.telefon} onChange={degistir}
              placeholder="0532 123 45 67" autoComplete="tel" />
          </Field.Root>
          <Field.Root disabled>
            <AlanEtiketi>E-posta</AlanEtiketi>
            <Input {...inputProps} value={profil.email} readOnly />
            <Field.HelperText>E-posta giriş kimliğidir, değiştirilemez.</Field.HelperText>
          </Field.Root>
        </SimpleGrid>
        {bildirim && <Mesaj tip={bildirim.hata ? "hata" : "basari"}>{bildirim.metin}</Mesaj>}
        <Flex justify="end"><Button type="submit" loading={kaydediliyor} fontWeight={700}>Kaydet</Button></Flex>
      </Stack>
    </SiparisKarti>
  );
}

const BOS_SIFRE = { mevcut: "", yeni: "", tekrar: "" };

function SifreFormu() {
  const [form, setForm] = useState(BOS_SIFRE);
  const [bildirim, setBildirim] = useState(null);
  const [kaydediliyor, setKaydediliyor] = useState(false);

  const degistir = (e) => setForm((f) => ({ ...f, [e.target.name]: e.target.value }));

  async function gonder(e) {
    e.preventDefault();
    if (form.yeni.length < 8) return setBildirim({ hata: true, metin: "Yeni şifre en az 8 karakter olmalı." });
    if (new TextEncoder().encode(form.yeni).length > 72) return setBildirim({ hata: true, metin: "Yeni şifre çok uzun." });
    if (form.yeni !== form.tekrar) return setBildirim({ hata: true, metin: "Yeni şifreler eşleşmiyor." });
    setBildirim(null);
    setKaydediliyor(true);
    try {
      await profilAPI.sifreDegistir({ mevcut_sifre: form.mevcut, yeni_sifre: form.yeni });
      setForm(BOS_SIFRE);
      setBildirim({ metin: "Şifren değiştirildi." });
    } catch (error) {
      const kod = error.response?.data?.detail?.kod;
      setBildirim({ hata: true, metin: kod === "MEVCUT_SIFRE_YANLIS" ? "Mevcut şifre yanlış." : "Şifre değiştirilemedi." });
    } finally {
      setKaydediliyor(false);
    }
  }

  const alan = (name, etiket, autoComplete) => (
    <Field.Root required>
      <AlanEtiketi>{etiket}</AlanEtiketi>
      <Input {...inputProps} type="password" name={name} value={form[name]} onChange={degistir} autoComplete={autoComplete} />
    </Field.Root>
  );

  return (
    <SiparisKarti as="form" onSubmit={gonder} aria-labelledby="profil-sifre-baslik">
      <Stack gap={4}>
        <Heading as="h2" size="md" id="profil-sifre-baslik">Şifre değiştir</Heading>
        <SimpleGrid columns={{ base: 1, md: 3 }} gap={3}>
          {alan("mevcut", "Mevcut şifre", "current-password")}
          {alan("yeni", "Yeni şifre", "new-password")}
          {alan("tekrar", "Yeni şifre (tekrar)", "new-password")}
        </SimpleGrid>
        {bildirim && <Mesaj tip={bildirim.hata ? "hata" : "basari"}>{bildirim.metin}</Mesaj>}
        <Flex justify="end"><Button type="submit" loading={kaydediliyor} fontWeight={700}>Şifreyi değiştir</Button></Flex>
      </Stack>
    </SiparisKarti>
  );
}

export default function ProfilimPage() {
  const navigate = useNavigate();
  const location = useLocation();
  const [deneme, setDeneme] = useState(0);
  const [sonuc, setSonuc] = useState(null);

  useEffect(() => {
    const controller = new AbortController();
    profilAPI.getir(controller.signal).then(
      ({ data }) => { if (!controller.signal.aborted) setSonuc({ deneme, profil: data }); },
      () => { if (!controller.signal.aborted) setSonuc({ deneme, hata: true }); },
    );
    return () => controller.abort();
  }, [deneme]);

  function bilgilerKaydedildi(data) {
    saveToken(data.access_token);
    setSonuc({ deneme, profil: data.profil });
    // Üst menü adı token'dan okur; aynı adrese replace ile gidilerek düzen yeniden çizilir
    navigate(location.pathname, { replace: true });
  }

  const profil = sonuc?.deneme === deneme ? sonuc.profil : null;

  return (
    <Stack gap={5} colorPalette="brand">
      <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">Profilim</Heading>
      {sonuc?.deneme !== deneme ? (
        <Flex role="status" justify="center" align="center" gap={3} py={6}>
          <Spinner color="brand.500" size="sm" /><Text color="gray.600">Profil yükleniyor…</Text>
        </Flex>
      ) : !profil ? (
        <Stack gap={3} align="start">
          <Mesaj tip="hata">Profil yüklenemedi. Lütfen tekrar dene.</Mesaj>
          <Button variant="outline" size="sm" onClick={() => setDeneme((n) => n + 1)}>Tekrar dene</Button>
        </Stack>
      ) : (
        <>
          <SiparisKarti>
            <Flex gap={{ base: 2, md: 6 }} wrap="wrap" fontSize="sm" color="gray.700" align="center">
              <Text>Rol: <Text as="span" fontWeight={700}>{ROLLER[profil.rol]}</Text></Text>
              <Flex gap={1} align="center"><Text>Kayıt:</Text><SiparisTarihi zaman={profil.kayit_tarihi} /></Flex>
              {profil.rol === "MUSTERI" && (
                <Text>Sadakat puanı: <Text as="span" fontWeight={700} color="brand.700">{profil.sadakat_puani}</Text></Text>
              )}
            </Flex>
          </SiparisKarti>
          <BilgiFormu profil={profil} onKaydedildi={bilgilerKaydedildi} />
          <SifreFormu />
        </>
      )}
    </Stack>
  );
}
