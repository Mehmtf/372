import { useEffect, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { Box, Button, Field, Flex, Heading, Input, NativeSelect, Spinner, Stack, Table, Tabs, Text } from "@chakra-ui/react";
import { adminRaporAPI } from "../api/adminRapor.js";
import { getIlIlce } from "../api/konum.js";
import Mesaj from "../components/Mesaj.jsx";
import { paraFormda, paraGoster } from "../utils/para.js";
import { AlanEtiketi, BosDurum, baslikHucresiProps, inputProps, tabloKabiProps } from "./katalog/ortak.jsx";

// Admin raporlar (rapor 5.3, 7.1): beş analitik sorgu. Sorgular backend/app/routers/admin_rapor.py
// içindedir; her biri en az üç tablo JOIN, alt sorgu ve GROUP BY/HAVING veya pencere fonksiyonu içerir.
// Seçili sekme ve dönem adreste tutulur (/admin/raporlar?sekme=kupon-etkinligi&baslangic=...).

const ARAC_TIPLERI = { MOTOSIKLET: "Motosiklet", ARABA: "Araba", BISIKLET: "Bisiklet", SCOOTER: "Scooter" };
const TURLER = { RESTORAN: "Restoran", MARKET: "Market" };
const AY_FORMATI = new Intl.DateTimeFormat("tr-TR", { month: "long", year: "numeric", timeZone: "UTC" });

const dakika = (d) => (d == null ? "—" : paraFormda(d) + " dk");
const ay = (tarih) => AY_FORMATI.format(new Date(tarih + "T00:00:00Z"));
function degisim(tutar) {
  if (tutar == null) return "—";
  const n = Number(tutar);
  return (n > 0 ? "+" : "") + paraGoster(tutar);
}

// sutunlar: [baslik, satir => deger, sayisal?]
const RAPORLAR = [
  {
    tur: "isletme-ciro",
    ad: "İşletme cirosu",
    aciklama: "Teslim edilmiş ve ödemesi başarılı siparişler. Fark, dönemdeki işletme cirolarının ortalamasına göredir.",
    anahtar: (s) => s.isletme_id,
    sutunlar: [
      ["İşletme", (s) => s.isletme_adi],
      ["Tür", (s) => TURLER[s.tur] ?? s.tur],
      ["Bölge", (s) => `${s.ilce} / ${s.il}`],
      ["Sipariş", (s) => s.siparis_sayisi, true],
      ["Ciro", (s) => paraGoster(s.ciro), true],
      ["Ort. sepet", (s) => paraGoster(s.ortalama_sepet), true],
      ["Ortalamadan fark", (s) => degisim(s.ortalamadan_fark), true],
    ],
  },
  {
    tur: "urun-siralama",
    ad: "İlçede en çok satanlar",
    aciklama: "Her ilçede satış adedine göre ilk üç ürün (DENSE_RANK; eşit adetli ürünler aynı sırayı paylaşır).",
    ilFiltresi: true,
    anahtar: (s) => `${s.il}|${s.ilce}|${s.urun_id}`,
    sutunlar: [
      ["Bölge", (s) => `${s.ilce} / ${s.il}`],
      ["Sıra", (s) => s.sira, true],
      ["Ürün", (s) => s.urun_adi],
      ["İşletme", (s) => s.isletme_adi],
      ["Kategori", (s) => s.kategori],
      ["Adet", (s) => s.toplam_adet, true],
      ["Tutar", (s) => paraGoster(s.toplam_tutar), true],
    ],
  },
  {
    tur: "kurye-performans",
    ad: "Kurye performansı",
    aciklama: "Teslimat süresi: siparişin yola çıktığı (YOLDA) andan teslim anına kadar.",
    anahtar: (s) => s.kurye_id,
    sutunlar: [
      ["Kurye", (s) => s.kurye_adi],
      ["Araç", (s) => ARAC_TIPLERI[s.arac_tipi] ?? s.arac_tipi],
      ["Teslimat", (s) => s.teslimat_sayisi, true],
      ["Ort. süre", (s) => dakika(s.ortalama_sure_dk), true],
      ["En kısa", (s) => dakika(s.en_kisa_sure_dk), true],
      ["En uzun", (s) => dakika(s.en_uzun_sure_dk), true],
      ["Taşınan tutar", (s) => paraGoster(s.tasinan_tutar), true],
    ],
  },
  {
    tur: "musteri-harcama",
    ad: "Aylık müşteri harcaması",
    aciklama: "Dönemde en çok harcayan 10 müşterinin aylık harcaması ve önceki aya göre değişim (LAG). Dönemin ilk ayında önceki ay bilinmez.",
    anahtar: (s) => `${s.musteri_id}|${s.ay}`,
    sutunlar: [
      ["Müşteri", (s) => s.musteri_adi],
      ["Dönem toplamı", (s) => paraGoster(s.donem_toplami), true],
      ["Ay", (s) => ay(s.ay)],
      ["Sipariş", (s) => s.siparis_sayisi, true],
      ["Harcama", (s) => paraGoster(s.harcama), true],
      ["Önceki ay", (s) => (s.onceki_ay_harcama == null ? "—" : paraGoster(s.onceki_ay_harcama)), true],
      ["Değişim", (s) => degisim(s.degisim), true],
    ],
  },
  {
    tur: "kupon-etkinligi",
    ad: "Kupon etkinliği",
    aciklama: "Kupon bazında kullanım, indirim ve net ciro. Son sütun, aynı dönemde kuponsuz siparişlerin ortalama sepetidir.",
    anahtar: (s) => s.kupon_id,
    sutunlar: [
      ["Kod", (s) => s.kod],
      ["Oran", (s) => "%" + paraFormda(s.indirim_orani), true],
      ["Kullanım", (s) => s.kullanim_sayisi, true],
      ["Brüt", (s) => paraGoster(s.brut_tutar), true],
      ["İndirim", (s) => paraGoster(s.toplam_indirim), true],
      ["Net ciro", (s) => paraGoster(s.net_ciro), true],
      ["Ort. sepet", (s) => paraGoster(s.ortalama_sepet), true],
      ["Kuponsuz ort. sepet", (s) => (s.kuponsuz_ortalama_sepet == null ? "—" : paraGoster(s.kuponsuz_ortalama_sepet)), true],
    ],
  },
];

const TARIH_RE = /^\d{4}-\d{2}-\d{2}$/;

// Yerel tarih "YYYY-MM-DD" (toISOString UTC verir; gece yarısına yakın saatlerde gün kayar)
function yerelTarih(d) {
  return [d.getFullYear(), String(d.getMonth() + 1).padStart(2, "0"), String(d.getDate()).padStart(2, "0")].join("-");
}

function varsayilanDonem() {
  const bugun = new Date();
  const once = new Date(bugun);
  once.setFullYear(bugun.getFullYear() - 1);
  return { baslangic: yerelTarih(once), bitis: yerelTarih(bugun) };
}

function RaporTablosu({ rapor, satirlar }) {
  if (satirlar.length === 0) return <BosDurum>Bu dönemde rapora girecek kayıt yok.</BosDurum>;
  return (
    <Table.ScrollArea {...tabloKabiProps}>
      <Table.Root size="sm">
        <Table.Header>
          <Table.Row>
            {rapor.sutunlar.map(([baslik, , sayisal]) => (
              <Table.ColumnHeader key={baslik} {...baslikHucresiProps} textAlign={sayisal ? "end" : "start"}>{baslik}</Table.ColumnHeader>
            ))}
          </Table.Row>
        </Table.Header>
        <Table.Body>
          {satirlar.map((s) => (
            <Table.Row key={rapor.anahtar(s)}>
              {rapor.sutunlar.map(([baslik, deger, sayisal]) => (
                <Table.Cell key={baslik} textAlign={sayisal ? "end" : "start"} whiteSpace="nowrap" color="gray.800">{deger(s)}</Table.Cell>
              ))}
            </Table.Row>
          ))}
        </Table.Body>
      </Table.Root>
    </Table.ScrollArea>
  );
}

// istekAnahtari metindir: üst bileşen her çizildiğinde (ör. formda yazarken) rapor yeniden istenmez,
// yalnız uygulanan dönem/il değişince istenir.
function RaporIcerigi({ rapor, istekAnahtari }) {
  const anahtar = rapor.tur + "|" + istekAnahtari;
  const [sonuc, setSonuc] = useState(null);

  useEffect(() => {
    const controller = new AbortController();
    const istek = JSON.parse(istekAnahtari);
    const params = { baslangic: istek.baslangic, bitis: istek.bitis };
    if (rapor.ilFiltresi && istek.il) params.il = istek.il;
    adminRaporAPI.getir(rapor.tur, params, controller.signal).then(
      ({ data }) => { if (!controller.signal.aborted) setSonuc({ anahtar, satirlar: data.satirlar }); },
      () => { if (!controller.signal.aborted) setSonuc({ anahtar, hata: true }); },
    );
    return () => controller.abort();
  }, [anahtar, rapor, istekAnahtari]);

  return (
    <Stack gap={4}>
      <Text color="gray.600" fontSize="sm">{rapor.aciklama}</Text>
      {sonuc?.anahtar !== anahtar ? (
        <Flex role="status" justify="center" align="center" gap={3} py={6}>
          <Spinner color="brand.500" size="sm" /><Text color="gray.600">Rapor hazırlanıyor…</Text>
        </Flex>
      ) : sonuc.hata ? (
        <Mesaj tip="hata">Rapor yüklenemedi. Dönemi kontrol edip tekrar dene.</Mesaj>
      ) : (
        <RaporTablosu rapor={rapor} satirlar={sonuc.satirlar} />
      )}
    </Stack>
  );
}

export default function AdminRaporlarPage() {
  const [params, setParams] = useSearchParams();
  const varsayilan = varsayilanDonem();
  const sekme = RAPORLAR.some((r) => r.tur === params.get("sekme")) ? params.get("sekme") : RAPORLAR[0].tur;
  const istek = {
    baslangic: TARIH_RE.test(params.get("baslangic") ?? "") ? params.get("baslangic") : varsayilan.baslangic,
    bitis: TARIH_RE.test(params.get("bitis") ?? "") ? params.get("bitis") : varsayilan.bitis,
    il: params.get("il") ?? "",
  };
  const istekAnahtari = JSON.stringify(istek);

  const [form, setForm] = useState(istek);
  const [hata, setHata] = useState("");
  const [iller, setIller] = useState(null);

  useEffect(() => {
    let iptal = false;
    getIlIlce().then((liste) => { if (!iptal) setIller(liste.map((k) => k.il)); }, () => { if (!iptal) setIller([]); });
    return () => { iptal = true; };
  }, []);

  function paramGuncelle(degisiklik) {
    setParams((onceki) => {
      const yeni = new URLSearchParams(onceki);
      for (const [ad, deger] of Object.entries(degisiklik)) {
        if (deger) yeni.set(ad, deger);
        else yeni.delete(ad);
      }
      return yeni;
    }, { replace: true });
  }

  function uygula(e) {
    e.preventDefault();
    if (!form.baslangic || !form.bitis) return setHata("Başlangıç ve bitiş tarihi seç.");
    if (form.baslangic > form.bitis) return setHata("Başlangıç tarihi bitişten sonra olamaz.");
    setHata("");
    paramGuncelle({ baslangic: form.baslangic, bitis: form.bitis, il: form.il });
  }

  const aktifRapor = RAPORLAR.find((r) => r.tur === sekme);

  return (
    <Box colorPalette="brand">
      <Stack gap={1} mb={5}>
        <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">Raporlar</Heading>
        <Text color="gray.600" fontSize="sm">Dönem, siparişin oluşturulma tarihine göre uygulanır.</Text>
      </Stack>

      <Flex as="form" onSubmit={uygula} gap={3} align="end" wrap="wrap" mb={2}>
        <Field.Root w={{ base: "full", sm: "auto" }}>
          <AlanEtiketi>Başlangıç</AlanEtiketi>
          <Input {...inputProps} type="date" value={form.baslangic} onChange={(e) => setForm((f) => ({ ...f, baslangic: e.target.value }))} />
        </Field.Root>
        <Field.Root w={{ base: "full", sm: "auto" }}>
          <AlanEtiketi>Bitiş</AlanEtiketi>
          <Input {...inputProps} type="date" value={form.bitis} onChange={(e) => setForm((f) => ({ ...f, bitis: e.target.value }))} />
        </Field.Root>
        {aktifRapor.ilFiltresi && (
          <Field.Root w={{ base: "full", sm: "220px" }}>
            <AlanEtiketi>İl</AlanEtiketi>
            <NativeSelect.Root disabled={!iller}>
              <NativeSelect.Field value={form.il} onChange={(e) => setForm((f) => ({ ...f, il: e.target.value }))}
                placeholder="Tüm iller" {...inputProps}>
                {(iller ?? []).map((il) => <option key={il} value={il}>{il}</option>)}
              </NativeSelect.Field>
              <NativeSelect.Indicator />
            </NativeSelect.Root>
          </Field.Root>
        )}
        <Button type="submit" fontWeight={700} w={{ base: "full", sm: "auto" }}>Uygula</Button>
      </Flex>
      {hata && <Box mb={2}><Mesaj tip="hata">{hata}</Mesaj></Box>}

      <Tabs.Root value={sekme} onValueChange={(e) => paramGuncelle({ sekme: e.value })} lazyMount unmountOnExit variant="line" mt={4}>
        <Tabs.List borderColor="gray.200" overflowX="auto" css={{ scrollbarWidth: "none", "&::-webkit-scrollbar": { display: "none" } }}>
          {RAPORLAR.map((r) => (
            <Tabs.Trigger key={r.tur} value={r.tur} fontWeight={600} color="gray.600" _selected={{ color: "brand.900" }} whiteSpace="nowrap">
              {r.ad}
            </Tabs.Trigger>
          ))}
        </Tabs.List>
        {RAPORLAR.map((r) => (
          <Tabs.Content key={r.tur} value={r.tur} pt={5}>
            <RaporIcerigi rapor={r} istekAnahtari={istekAnahtari} />
          </Tabs.Content>
        ))}
      </Tabs.Root>
    </Box>
  );
}
