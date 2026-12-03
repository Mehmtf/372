import { useEffect, useRef, useState } from "react";
import { Badge, Button, Field, Flex, Heading, Input, SimpleGrid, Spinner, Stack, Text } from "@chakra-ui/react";
import { adminKuponAPI } from "../api/adminKupon.js";
import Mesaj from "../components/Mesaj.jsx";
import { SiparisKarti } from "../components/SiparisBilgileri.jsx";
import { paraFormda, paraGecerliMi, paraGonder, paraGoster } from "../utils/para.js";
import { AlanEtiketi, DurumRozeti, inputProps } from "./katalog/ortak.jsx";

// Admin kupon yönetimi (rapor 3.6, 5.3): oluşturma, güncelleme, pasife alma. Silme yok.
// Kod yalnız oluştururken girilir. Kurallar sunucuda (pydantic) ve veritabanında (CHECK) tekrar denetlenir.

const HATALAR = {
  KUPON_KOD_KULLANIMDA: "Bu kodla bir kupon zaten var (büyük/küçük harf fark etmez).",
  KUPON_BULUNAMADI: "Kupon bulunamadı. Liste yenilendi.",
};

function hataMetni(error, varsayilan) {
  const kod = error.response?.data?.detail?.kod;
  if (Object.hasOwn(HATALAR, kod)) return HATALAR[kod];
  if (error.response?.status === 422) return "Bilgileri kontrol et: değerler geçerli aralıkta olmalı.";
  return varsayilan;
}

// "2027-12-31" -> "31.12.2027" (DATE alanı; saat dilimi dönüşümü yapılmaz)
function tarihGoster(tarih) {
  const [yil, ay, gun] = tarih.split("-");
  return `${gun}.${ay}.${yil}`;
}

// numeric(5,2), 0 < oran <= 100
const ORAN_RE = /^\d{1,3}([.,]\d{1,2})?$/;
const KOD_RE = /^[A-Z0-9_-]{3,20}$/;

function bosForm() {
  return { kod: "", indirim_orani: "", min_tutar: "0", son_kullanma_tarihi: "", kullanim_limiti: "1" };
}

function kupondanForm(k) {
  return {
    kod: k.kod,
    indirim_orani: paraFormda(k.indirim_orani),
    min_tutar: paraFormda(k.min_tutar),
    son_kullanma_tarihi: k.son_kullanma_tarihi,
    kullanim_limiti: String(k.kullanim_limiti),
  };
}

// Hata metni döner; geçerliyse "" döner
function formDenetle(form, yeni) {
  const kod = form.kod.replace(/\s/g, "").toUpperCase();
  if (yeni && !KOD_RE.test(kod)) return "Kod 3-20 karakter olmalı: A-Z harfler, rakamlar, _ ve - (Türkçe harf yok).";
  const oran = form.indirim_orani.trim();
  if (!ORAN_RE.test(oran) || Number(paraGonder(oran)) <= 0 || Number(paraGonder(oran)) > 100) return "İndirim oranı 0'dan büyük, en fazla 100 olmalı.";
  if (!paraGecerliMi(form.min_tutar)) return "Alt tutar geçerli bir tutar olmalı (ör. 150 veya 150,50).";
  if (!form.son_kullanma_tarihi) return "Son kullanma tarihi seç.";
  if (!/^\d{1,10}$/.test(form.kullanim_limiti.trim()) || Number(form.kullanim_limiti) > 2147483647) return "Kalan hak 0 veya pozitif tam sayı olmalı.";
  return "";
}

function gonderilecek(form) {
  return {
    indirim_orani: paraGonder(form.indirim_orani),
    min_tutar: paraGonder(form.min_tutar),
    son_kullanma_tarihi: form.son_kullanma_tarihi,
    kullanim_limiti: Number(form.kullanim_limiti),
  };
}

function KuponFormu({ baslangic, yeni, baslik, onKaydet, onVazgec }) {
  const [form, setForm] = useState(baslangic);
  const [hata, setHata] = useState("");
  const [kaydediliyor, setKaydediliyor] = useState(false);

  function degistir(e) {
    const { name, value } = e.target;
    setForm((f) => ({ ...f, [name]: name === "kod" ? value.toUpperCase() : value }));
  }

  async function gonder(e) {
    e.preventDefault();
    const sorun = formDenetle(form, yeni);
    if (sorun) return setHata(sorun);
    setHata("");
    setKaydediliyor(true);
    try {
      await onKaydet(yeni ? { kod: form.kod.replace(/\s/g, ""), ...gonderilecek(form) } : gonderilecek(form));
    } catch (error) {
      setHata(hataMetni(error, "Kupon kaydedilemedi."));
      setKaydediliyor(false);
    }
  }

  const alan = (name, etiket, input = {}) => (
    <Field.Root required>
      <AlanEtiketi>{etiket}</AlanEtiketi>
      <Input {...inputProps} name={name} value={form[name]} onChange={degistir} {...input} />
    </Field.Root>
  );

  return (
    <Stack as="form" gap={4} onSubmit={gonder} noValidate>
      {baslik && <Heading as="h2" size="md">{baslik}</Heading>}
      <SimpleGrid columns={{ base: 1, md: yeni ? 3 : 2 }} gap={3}>
        {yeni && alan("kod", "Kupon kodu", { maxLength: 20, placeholder: "HOSGELDIN10", autoComplete: "off" })}
        {alan("indirim_orani", "İndirim oranı (%)", { inputMode: "decimal", placeholder: "10" })}
        {alan("min_tutar", "Alt sepet tutarı (₺)", { inputMode: "decimal", placeholder: "0" })}
        {alan("son_kullanma_tarihi", "Son kullanma tarihi", { type: "date" })}
        {alan("kullanim_limiti", "Kalan kullanım hakkı", { inputMode: "numeric" })}
      </SimpleGrid>
      {hata && <Mesaj tip="hata">{hata}</Mesaj>}
      <Flex gap={3} justify="end" wrap="wrap">
        <Button variant="outline" onClick={onVazgec} disabled={kaydediliyor}>Vazgeç</Button>
        <Button type="submit" loading={kaydediliyor} fontWeight={700}>{yeni ? "Kuponu oluştur" : "Kaydet"}</Button>
      </Flex>
    </Stack>
  );
}

function KuponKarti({ kupon, duzenleniyor, islemde, onDuzenle, onVazgec, onKaydet, onAktiflik }) {
  return (
    <SiparisKarti as="article">
      {duzenleniyor ? (
        <Stack gap={3}>
          <Text fontWeight={800} fontSize="lg" fontFamily="mono" overflowWrap="anywhere">{kupon.kod}</Text>
          <KuponFormu baslangic={kupondanForm(kupon)} onKaydet={onKaydet} onVazgec={onVazgec} />
        </Stack>
      ) : (
        <Stack gap={3} h="full">
          <Flex justify="space-between" align="start" gap={2} wrap="wrap">
            <Text fontWeight={800} fontSize="lg" fontFamily="mono" overflowWrap="anywhere">{kupon.kod}</Text>
            <Flex gap={2} wrap="wrap">
              <DurumRozeti aktif={kupon.aktif_mi} />
              {kupon.suresi_doldu && <Badge colorPalette="red" variant="subtle">Süresi doldu</Badge>}
              {kupon.kullanim_limiti === 0 && <Badge colorPalette="red" variant="subtle">Hakkı bitti</Badge>}
            </Flex>
          </Flex>
          <Text fontSize="2xl" fontWeight={800} color="brand.700">%{paraFormda(kupon.indirim_orani)}</Text>
          <Stack gap={1} fontSize="sm" color="gray.700">
            <Text>Alt sepet tutarı: {paraGoster(kupon.min_tutar)}</Text>
            <Text>Son kullanma: {tarihGoster(kupon.son_kullanma_tarihi)}</Text>
            <Text>Kalan hak: {kupon.kullanim_limiti} · Kullanıldığı sipariş: {kupon.kullanim_sayisi}</Text>
          </Stack>
          <Flex justify="end" gap={2} mt="auto" wrap="wrap">
            <Button size="sm" variant="outline" onClick={onDuzenle} disabled={islemde != null}>Düzenle</Button>
            {kupon.aktif_mi ? (
              <Button size="sm" variant="outline" colorPalette="red" onClick={() => onAktiflik(false)}
                disabled={islemde != null} loading={islemde === kupon.kupon_id}>Pasife al</Button>
            ) : (
              <Button size="sm" variant="outline" onClick={() => onAktiflik(true)}
                disabled={islemde != null} loading={islemde === kupon.kupon_id}>Aktifleştir</Button>
            )}
          </Flex>
        </Stack>
      )}
    </SiparisKarti>
  );
}

export default function AdminKuponlarPage() {
  const [deneme, setDeneme] = useState(0);
  const [sonuc, setSonuc] = useState(null);
  const [formAcik, setFormAcik] = useState(false);
  const [duzenlenen, setDuzenlenen] = useState(null);
  const [bildirim, setBildirim] = useState(null);
  const [islemde, setIslemde] = useState(null);
  const islemSuruyor = useRef(false);

  useEffect(() => {
    const controller = new AbortController();
    adminKuponAPI.listele(controller.signal).then(
      ({ data }) => { if (!controller.signal.aborted) setSonuc({ deneme, kuponlar: data }); },
      () => { if (!controller.signal.aborted) setSonuc({ deneme, hata: true }); },
    );
    return () => controller.abort();
  }, [deneme]);

  const yukleniyor = sonuc?.deneme !== deneme;
  const kuponlar = sonuc?.kuponlar ?? [];
  const yenile = () => setDeneme((n) => n + 1);

  function kuponuDegistir(kupon) {
    setSonuc((s) => s && { ...s, kuponlar: s.kuponlar.map((k) => (k.kupon_id === kupon.kupon_id ? kupon : k)) });
  }

  async function olustur(veri) {
    const { data } = await adminKuponAPI.olustur(veri);
    setFormAcik(false);
    setBildirim({ metin: `${data.kod} kuponu oluşturuldu.` });
    yenile();
  }

  async function guncelle(kupon, veri) {
    try {
      const { data } = await adminKuponAPI.guncelle(kupon.kupon_id, veri);
      kuponuDegistir(data);
      setDuzenlenen(null);
      setBildirim({ metin: `${data.kod} kuponu kaydedildi.` });
    } catch (error) {
      if (error.response?.status === 404) { setDuzenlenen(null); yenile(); }
      throw error;
    }
  }

  async function aktiflik(kupon, aktifMi) {
    if (islemSuruyor.current) return;
    islemSuruyor.current = true;
    setIslemde(kupon.kupon_id);
    setBildirim(null);
    try {
      const { data } = await adminKuponAPI.aktiflik(kupon.kupon_id, aktifMi);
      kuponuDegistir(data);
      setBildirim({ metin: `${data.kod} ${data.aktif_mi ? "aktifleştirildi" : "pasife alındı"}.` });
    } catch (error) {
      setBildirim({ hata: true, metin: hataMetni(error, "İşlem sonucu doğrulanamadı. Liste yenilendi.") });
      yenile();
    } finally {
      islemSuruyor.current = false;
      setIslemde(null);
    }
  }

  return (
    <Stack gap={5} colorPalette="brand">
      <Flex justify="space-between" align="center" gap={3} wrap="wrap">
        <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">Kuponlar</Heading>
        {!formAcik && <Button fontWeight={700} onClick={() => { setBildirim(null); setFormAcik(true); }}>Yeni kupon</Button>}
      </Flex>
      <Text color="gray.600" fontSize="sm">
        Kalan hak her siparişte bir azalır, iptal edilen siparişte geri verilir. Oran veya tarih değişikliği
        geçmiş siparişlerin indirimini değiştirmez. Kupon kodu sonradan değiştirilemez.
      </Text>

      {formAcik && (
        <SiparisKarti>
          <KuponFormu baslangic={bosForm()} yeni baslik="Yeni kupon" onKaydet={olustur} onVazgec={() => setFormAcik(false)} />
        </SiparisKarti>
      )}

      {bildirim && <Mesaj tip={bildirim.hata ? "hata" : "basari"}>{bildirim.metin}</Mesaj>}

      {yukleniyor && !sonuc ? (
        <Flex role="status" justify="center" align="center" gap={3} py={6}>
          <Spinner color="brand.500" size="sm" /><Text color="gray.600">Kuponlar yükleniyor…</Text>
        </Flex>
      ) : sonuc?.hata ? (
        <Stack gap={3} align="start">
          <Mesaj tip="hata">Kuponlar yüklenemedi. Lütfen tekrar dene.</Mesaj>
          <Button variant="outline" size="sm" onClick={yenile} loading={yukleniyor}>Tekrar dene</Button>
        </Stack>
      ) : kuponlar.length === 0 ? (
        <SiparisKarti p={8}><Text textAlign="center" color="gray.600">Henüz kupon yok.</Text></SiparisKarti>
      ) : (
        <SimpleGrid columns={{ base: 1, md: 2, lg: 3 }} gap={4}>
          {kuponlar.map((k) => (
            <KuponKarti key={k.kupon_id} kupon={k} islemde={islemde} duzenleniyor={duzenlenen === k.kupon_id}
              onDuzenle={() => { setBildirim(null); setDuzenlenen(k.kupon_id); }}
              onVazgec={() => setDuzenlenen(null)}
              onKaydet={(veri) => guncelle(k, veri)}
              onAktiflik={(aktifMi) => aktiflik(k, aktifMi)} />
          ))}
        </SimpleGrid>
      )}
    </Stack>
  );
}
