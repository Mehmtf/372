import { useEffect, useRef, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { Badge, Button, Field, Flex, Heading, Input, NativeSelect, SimpleGrid, Spinner, Stack, Text } from "@chakra-ui/react";
import { adminHesapAPI } from "../api/adminHesap.js";
import { getSession } from "../auth/session.js";
import Mesaj from "../components/Mesaj.jsx";
import { SiparisKarti, SiparisTarihi } from "../components/SiparisBilgileri.jsx";
import { formatTelefon } from "../utils/telefon.js";
import { AlanEtiketi, DurumRozeti, inputProps } from "./katalog/ortak.jsx";

// Admin hesap yönetimi (rapor 5.3): müşteri, kurye ve admin listeleme; yetkili kurye/admin kaydı;
// aktif/pasif. Müşteri hesabı burada açılmaz: müşteri kendi kaydolur. Kurallar sunucuda ve
// veritabanında (admin_hesap_aktiflik) yeniden denetlenir.

const ROLLER = { MUSTERI: "Müşteri", KURYE: "Kurye", ADMIN: "Admin" };
const ARAC_TIPLERI = { MOTOSIKLET: "Motosiklet", ARABA: "Araba", BISIKLET: "Bisiklet", SCOOTER: "Scooter" };
const CALISMA = { MUSAIT: "Müsait", MESGUL: "Meşgul", PASIF: "Çalışmıyor" };

const HATALAR = {
  EMAIL_KULLANIMDA: "Bu e-posta adresiyle kayıtlı bir hesap var.",
  PLAKA_KULLANIMDA: "Bu plaka başka bir kuryeye kayıtlı.",
  HESAP_BULUNAMADI: "Hesap bulunamadı. Liste yenilendi.",
  KENDI_HESABI_PASIFE_ALINAMAZ: "Kendi hesabını pasife alamazsın.",
  KURYE_AKTIF_TESLIMAT_VAR: "Kuryenin tamamlanmamış teslimatı var; teslimat bitmeden pasife alınamaz.",
};

function hataMetni(error, varsayilan) {
  const kod = error.response?.data?.detail?.kod;
  if (Object.hasOwn(HATALAR, kod)) return HATALAR[kod];
  if (error.response?.status === 422) return "Bilgileri kontrol et: zorunlu alanlar dolu ve değerler geçerli olmalı.";
  return varsayilan;
}

function Secim({ etiket, value, onChange, secenekler, placeholder, ...props }) {
  return (
    <Field.Root {...props}>
      <AlanEtiketi>{etiket}</AlanEtiketi>
      <NativeSelect.Root>
        <NativeSelect.Field value={value} onChange={onChange} placeholder={placeholder} {...inputProps}>
          {secenekler.map(([deger, ad]) => <option key={deger} value={deger}>{ad}</option>)}
        </NativeSelect.Field>
        <NativeSelect.Indicator />
      </NativeSelect.Root>
    </Field.Root>
  );
}

const BOS_FORM = { rol: "KURYE", ad: "", soyad: "", email: "", telefon: "", sifre: "", arac_tipi: "MOTOSIKLET", plaka: "", yetki_seviyesi: "1" };

function YeniHesapFormu({ onKaydedildi, onVazgec }) {
  const [form, setForm] = useState(BOS_FORM);
  const [hata, setHata] = useState("");
  const [kaydediliyor, setKaydediliyor] = useState(false);

  function degistir(e) {
    const { name, value } = e.target;
    setForm((f) => ({ ...f, [name]: name === "telefon" ? formatTelefon(value) : value }));
  }

  async function gonder(e) {
    e.preventDefault();
    const telefon = form.telefon.replace(/\D/g, "");
    if (telefon && telefon.length !== 11) return setHata("Telefon 11 haneli olmalı.");
    if (new TextEncoder().encode(form.sifre).length > 72) return setHata("Şifre çok uzun.");
    setHata("");
    setKaydediliyor(true);
    const kurye = form.rol === "KURYE";
    try {
      const { data } = await adminHesapAPI.olustur({
        rol: form.rol,
        ad: form.ad,
        soyad: form.soyad,
        email: form.email,
        telefon: telefon || null,
        sifre: form.sifre,
        ...(kurye
          ? { arac_tipi: form.arac_tipi, plaka: form.plaka || null }
          : { yetki_seviyesi: Number(form.yetki_seviyesi) }),
      });
      onKaydedildi(data);
    } catch (error) {
      setHata(hataMetni(error, "Hesap oluşturulamadı."));
      setKaydediliyor(false);
    }
  }

  const alan = (name, etiket, props = {}) => (
    <Field.Root required={!props.istegeBagli}>
      <AlanEtiketi istegeBagli={props.istegeBagli}>{etiket}</AlanEtiketi>
      <Input {...inputProps} name={name} value={form[name]} onChange={degistir} {...props.input} />
    </Field.Root>
  );

  return (
    <SiparisKarti as="form" onSubmit={gonder} aria-labelledby="yeni-hesap-baslik">
      <Stack gap={4}>
        <Heading as="h2" size="md" id="yeni-hesap-baslik">Yeni kurye veya admin hesabı</Heading>
        <SimpleGrid columns={{ base: 1, md: 2 }} gap={3}>
          <Secim etiket="Rol" value={form.rol} onChange={(e) => setForm((f) => ({ ...f, rol: e.target.value }))}
            secenekler={[["KURYE", "Kurye"], ["ADMIN", "Admin"]]} />
          {form.rol === "KURYE" ? (
            <Secim etiket="Araç tipi" value={form.arac_tipi} onChange={(e) => setForm((f) => ({ ...f, arac_tipi: e.target.value }))}
              secenekler={Object.entries(ARAC_TIPLERI)} />
          ) : (
            <Secim etiket="Yetki seviyesi" value={form.yetki_seviyesi} onChange={(e) => setForm((f) => ({ ...f, yetki_seviyesi: e.target.value }))}
              secenekler={[1, 2, 3, 4, 5].map((n) => [String(n), String(n)])} />
          )}
          {alan("ad", "Ad", { input: { maxLength: 50 } })}
          {alan("soyad", "Soyad", { input: { maxLength: 50 } })}
          {alan("email", "E-posta", { input: { type: "email", maxLength: 100, autoComplete: "off" } })}
          {alan("telefon", "Telefon", { istegeBagli: true, input: { type: "tel", inputMode: "numeric", placeholder: "0532 123 45 67" } })}
          {alan("sifre", "İlk şifre", { input: { type: "password", minLength: 8, autoComplete: "new-password", placeholder: "En az 8 karakter" } })}
          {form.rol === "KURYE" && alan("plaka", "Plaka", { istegeBagli: true, input: { maxLength: 15, placeholder: "34 ABC 123" } })}
        </SimpleGrid>
        {hata && <Mesaj tip="hata">{hata}</Mesaj>}
        <Flex gap={3} justify="end" wrap="wrap">
          <Button variant="outline" onClick={onVazgec} disabled={kaydediliyor}>Vazgeç</Button>
          <Button type="submit" loading={kaydediliyor} fontWeight={700}>Hesabı oluştur</Button>
        </Flex>
      </Stack>
    </SiparisKarti>
  );
}

function HesapKarti({ hesap, kendisi, islemde, onAktiflik }) {
  return (
    <SiparisKarti as="article">
      <Stack gap={3} h="full">
        <Flex justify="space-between" align="start" gap={2} wrap="wrap">
          <Badge colorPalette={hesap.rol === "ADMIN" ? "blue" : "brand"} variant="subtle">{ROLLER[hesap.rol]}</Badge>
          <DurumRozeti aktif={hesap.aktif_mi} />
        </Flex>
        <Heading as="h2" size="md" overflowWrap="anywhere">
          {hesap.ad} {hesap.soyad}{kendisi && <Text as="span" color="gray.500" fontWeight={400} fontSize="sm"> (sen)</Text>}
        </Heading>
        <Stack gap={1} fontSize="sm" color="gray.700">
          <Text overflowWrap="anywhere">{hesap.email}</Text>
          {hesap.telefon && <Text>{formatTelefon(hesap.telefon)}</Text>}
          {hesap.rol === "MUSTERI" && <Text>Sadakat puanı: {hesap.sadakat_puani}</Text>}
          {hesap.rol === "KURYE" && (
            <Text>{ARAC_TIPLERI[hesap.arac_tipi] ?? hesap.arac_tipi}{hesap.plaka ? " · " + hesap.plaka : ""} · {CALISMA[hesap.calisma_durumu] ?? hesap.calisma_durumu}</Text>
          )}
          {hesap.rol === "ADMIN" && <Text>Yetki seviyesi: {hesap.yetki_seviyesi}</Text>}
        </Stack>
        <Flex gap={2} align="center" wrap="wrap" fontSize="sm" color="gray.600">
          <Text>Kayıt:</Text><SiparisTarihi zaman={hesap.kayit_tarihi} />
        </Flex>
        <Flex justify="end" mt="auto">
          {hesap.aktif_mi ? (
            <Button size="sm" variant="outline" colorPalette="red" disabled={kendisi || islemde != null}
              loading={islemde === hesap.kullanici_id} onClick={() => onAktiflik(hesap, false)}
              title={kendisi ? "Kendi hesabını pasife alamazsın" : undefined}>
              Pasife al
            </Button>
          ) : (
            <Button size="sm" variant="outline" disabled={islemde != null}
              loading={islemde === hesap.kullanici_id} onClick={() => onAktiflik(hesap, true)}>
              Aktifleştir
            </Button>
          )}
        </Flex>
      </Stack>
    </SiparisKarti>
  );
}

export default function AdminHesaplarPage() {
  const benimId = getSession()?.kullanici_id;
  const [params, setParams] = useSearchParams();
  const rol = Object.hasOwn(ROLLER, params.get("rol")) ? params.get("rol") : "";
  const durum = ["aktif", "pasif"].includes(params.get("durum")) ? params.get("durum") : "";
  const arama = params.get("arama") ?? "";
  const filtreAnahtari = [rol, durum, arama].join("|");

  const [aramaMetni, setAramaMetni] = useState(arama);
  const [istek, setIstek] = useState({ filtreAnahtari, offset: 0 });
  const [liste, setListe] = useState(null);
  const [formAcik, setFormAcik] = useState(false);
  const [bildirim, setBildirim] = useState(null);
  const [islemde, setIslemde] = useState(null);
  const islemSuruyor = useRef(false);

  if (istek.filtreAnahtari !== filtreAnahtari) setIstek({ filtreAnahtari, offset: 0 });

  useEffect(() => {
    const controller = new AbortController();
    const filtre = {};
    if (rol) filtre.rol = rol;
    if (durum) filtre.aktif_mi = durum === "aktif";
    if (arama) filtre.arama = arama;
    adminHesapAPI.listele(filtre, istek.offset, controller.signal).then(
      ({ data }) => {
        if (controller.signal.aborted) return;
        setListe((onceki) => {
          const kayitlar = new Map((istek.offset ? onceki?.kayitlar ?? [] : []).map((h) => [h.kullanici_id, h]));
          for (const h of data.hesaplar) kayitlar.set(h.kullanici_id, h);
          return { istek, kayitlar: [...kayitlar.values()], sonrakiOffset: data.sonraki_offset };
        });
      },
      () => { if (!controller.signal.aborted) setListe((onceki) => ({ ...onceki, istek, hata: true })); },
    );
    return () => controller.abort();
    // Yalnız istek değişince yüklenir; filtre değerleri istek.filtreAnahtari ile ona bağlıdır
  }, [istek]);

  function filtreAyarla(degisiklik) {
    const next = new URLSearchParams(params);
    for (const [ad, deger] of Object.entries(degisiklik)) {
      if (deger) next.set(ad, deger);
      else next.delete(ad);
    }
    setParams(next, { replace: true });
    setBildirim(null);
  }

  async function aktiflikDegistir(hesap, aktifMi) {
    if (islemSuruyor.current) return;
    islemSuruyor.current = true;
    setIslemde(hesap.kullanici_id);
    setBildirim(null);
    try {
      const { data } = await adminHesapAPI.aktiflik(hesap.kullanici_id, aktifMi);
      setListe((onceki) => onceki && { ...onceki, kayitlar: onceki.kayitlar.map((h) => (h.kullanici_id === data.kullanici_id ? data : h)) });
      setBildirim({ metin: `${data.ad} ${data.soyad} ${data.aktif_mi ? "aktifleştirildi" : "pasife alındı"}.` });
    } catch (error) {
      setBildirim({ hata: true, metin: hataMetni(error, "İşlem sonucu doğrulanamadı. Liste yenilendi.") });
      setIstek({ filtreAnahtari, offset: 0 });
    } finally {
      islemSuruyor.current = false;
      setIslemde(null);
    }
  }

  function hesapEklendi(hesap) {
    setFormAcik(false);
    setBildirim({ metin: `${ROLLER[hesap.rol]} hesabı oluşturuldu: ${hesap.ad} ${hesap.soyad}.` });
    setIstek({ filtreAnahtari, offset: 0 });
  }

  const kayitlar = liste?.kayitlar ?? [];

  return (
    <Stack gap={5} colorPalette="brand">
      <Flex justify="space-between" align="center" gap={3} wrap="wrap">
        <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">Hesap yönetimi</Heading>
        {!formAcik && <Button onClick={() => { setBildirim(null); setFormAcik(true); }} fontWeight={700}>Yeni hesap</Button>}
      </Flex>

      {formAcik && <YeniHesapFormu onKaydedildi={hesapEklendi} onVazgec={() => setFormAcik(false)} />}

      <SiparisKarti as="section" aria-label="Hesap filtreleri">
        <SimpleGrid columns={{ base: 1, md: 3 }} gap={3} alignItems="end">
          <Secim etiket="Rol" value={rol} placeholder="Tüm roller" onChange={(e) => filtreAyarla({ rol: e.target.value })}
            secenekler={Object.entries(ROLLER)} />
          <Secim etiket="Durum" value={durum} placeholder="Aktif ve pasif" onChange={(e) => filtreAyarla({ durum: e.target.value })}
            secenekler={[["aktif", "Aktif"], ["pasif", "Pasif"]]} />
          <Flex as="form" gap={2} align="end" onSubmit={(e) => { e.preventDefault(); filtreAyarla({ arama: aramaMetni.trim() }); }}>
            <Field.Root>
              <AlanEtiketi>Ara</AlanEtiketi>
              <Input {...inputProps} type="search" value={aramaMetni} maxLength={100} placeholder="Ad, soyad veya e-posta"
                onChange={(e) => setAramaMetni(e.target.value)} />
            </Field.Root>
            <Button type="submit" variant="outline" flexShrink={0}>Ara</Button>
          </Flex>
        </SimpleGrid>
      </SiparisKarti>

      {bildirim && <Mesaj tip={bildirim.hata ? "hata" : "basari"}>{bildirim.metin}</Mesaj>}

      {kayitlar.length > 0 && liste.istek.filtreAnahtari === filtreAnahtari && (
        <SimpleGrid columns={{ base: 1, md: 2, lg: 3 }} gap={4}>
          {kayitlar.map((h) => (
            <HesapKarti key={h.kullanici_id} hesap={h} kendisi={h.kullanici_id === benimId}
              islemde={islemde} onAktiflik={aktiflikDegistir} />
          ))}
        </SimpleGrid>
      )}
      {liste?.istek !== istek ? (
        <Flex role="status" justify="center" align="center" gap={3} py={6}>
          <Spinner color="brand.500" size="sm" /><Text color="gray.600">Hesaplar yükleniyor…</Text>
        </Flex>
      ) : liste.hata ? (
        <Stack gap={3} align="start">
          <Mesaj tip="hata">Hesaplar yüklenemedi. Lütfen tekrar dene.</Mesaj>
          <Button variant="outline" size="sm" onClick={() => setIstek({ ...istek })}>Tekrar dene</Button>
        </Stack>
      ) : kayitlar.length === 0 ? (
        <SiparisKarti p={8}><Text textAlign="center" color="gray.600">Bu filtrelere uyan hesap yok.</Text></SiparisKarti>
      ) : liste.sonrakiOffset != null && (
        <Flex justify="center">
          <Button variant="outline" onClick={() => setIstek({ filtreAnahtari, offset: liste.sonrakiOffset })} disabled={islemde != null}>
            Daha fazla göster
          </Button>
        </Flex>
      )}
    </Stack>
  );
}
