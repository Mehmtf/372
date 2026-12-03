import { useEffect, useRef, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { Button, Field, Flex, Heading, NativeSelect, SimpleGrid, Spinner, Stack, Text } from "@chakra-ui/react";
import { adminSiparisAPI } from "../api/adminSiparis.js";
import Mesaj from "../components/Mesaj.jsx";
import { DurumRozeti, OdemeBilgisi, SiparisKarti, SiparisTarihi } from "../components/SiparisBilgileri.jsx";
import { paraGoster } from "../utils/para.js";

// Admin sipariş yönetimi (rapor 5.3): HAZIRLANIYOR → HAZIR, uygun kurye atama ve izin verilen iptal.
// Butonlar yalnız kolaylık içindir; kuralları sunucu ve veritabanı yeniden denetler.

const FILTRELER = [
  ["AKTIF", "Aktif siparişler"],
  ["HAZIRLANIYOR", "Hazırlanıyor"],
  ["HAZIR", "Hazır"],
  ["YOLDA", "Yolda"],
  ["TESLIM_EDILDI", "Teslim edildi"],
  ["IPTAL", "İptal edildi"],
];

const ARAC_TIPLERI = { MOTOSIKLET: "Motosiklet", ARABA: "Araba", BISIKLET: "Bisiklet", SCOOTER: "Scooter" };

const HATALAR = {
  SIPARIS_BULUNAMADI: "Sipariş bulunamadı.",
  ADMIN_DURUM_GECERSIZ: "Sipariş artık Hazırlanıyor durumunda değil.",
  KURYE_SIPARIS_USTLENILEMEZ: "Sipariş kurye atamaya uygun değil: hazır değil ya da başka bir kurye atanmış.",
  KURYE_MUSAIT_DEGIL: "Seçilen kurye müsait değil.",
  KURYE_AKTIF_TESLIMAT_VAR: "Seçilen kuryenin tamamlanmamış bir teslimatı var.",
  ATANACAK_KURYE_GECERSIZ: "Seçilen kurye hesabı aktif değil.",
  SIPARIS_IPTAL_EDILEMEZ: "Sipariş güncel durumunda iptal edilemiyor.",
  SIPARIS_IPTAL_STOK_ASIMI: "Stok sınırı nedeniyle sipariş iptal edilemedi.",
  SIPARIS_IPTAL_KUPON_ASIMI: "Kupon kullanım sınırı nedeniyle sipariş iptal edilemedi.",
  SIPARIS_IPTAL_VERI_EKSIK: "Sipariş kayıtları eksik olduğu için iptal tamamlanamadı.",
};

function hataMetni(error) {
  const durum = error.response?.status;
  const kod = error.response?.data?.detail?.kod;
  if ((durum === 409 || durum === 404) && Object.hasOwn(HATALAR, kod)) return HATALAR[kod];
  if (durum === 409 || durum === 404) return "İşlem yapılamadı. Liste güncelleniyor.";
  return "İşlem sonucu doğrulanamadı. Liste güncelleniyor.";
}

function KuryeAtama({ siparis, kuryeler, islemde, onAta }) {
  const [kuryeId, setKuryeId] = useState("");
  const secimHala = kuryeler.veri?.some((k) => String(k.kullanici_id) === kuryeId);
  const secili = secimHala ? kuryeId : "";
  const bos = kuryeler.veri && kuryeler.veri.length === 0;

  return (
    <Stack gap={2}>
      <Field.Root disabled={!kuryeler.veri || bos || islemde}>
        <Field.Label fontSize="sm">Kurye ata</Field.Label>
        <NativeSelect.Root size="sm" disabled={!kuryeler.veri || bos || islemde}>
          <NativeSelect.Field
            value={secili}
            onChange={(e) => setKuryeId(e.target.value)}
            placeholder={kuryeler.hata ? "Kurye listesi yüklenemedi" : !kuryeler.veri ? "Yükleniyor…" : bos ? "Müsait kurye yok" : "Kurye seç"}
            aria-label={"Sipariş #" + siparis.siparis_id + " için kurye"}
            borderColor="gray.300"
          >
            {(kuryeler.veri ?? []).map((k) => (
              <option key={k.kullanici_id} value={k.kullanici_id}>
                {k.ad} {k.soyad} · {ARAC_TIPLERI[k.arac_tipi] ?? k.arac_tipi}
              </option>
            ))}
          </NativeSelect.Field>
          <NativeSelect.Indicator />
        </NativeSelect.Root>
      </Field.Root>
      <Flex justify="end">
        <Button size="sm" disabled={!secili || islemde} onClick={() => onAta(Number(secili))}>Ata</Button>
      </Flex>
    </Stack>
  );
}

function AdminSiparisKarti({ siparis, kuryeler, islemde, aktifIslem, onIslem }) {
  const [onay, setOnay] = useState(false);
  const kilitli = islemde != null;
  const buKart = islemde === siparis.siparis_id;

  return (
    <SiparisKarti as="article">
      <Stack gap={3} h="full">
        <Flex align="start" justify="space-between" gap={2} wrap="wrap">
          <Text color="gray.600" fontSize="sm">Sipariş #{siparis.siparis_id}</Text>
          <DurumRozeti durum={siparis.durum} />
        </Flex>
        <Heading as="h2" size="md" overflowWrap="anywhere">{siparis.isletme_adi}</Heading>
        <Stack gap={1} fontSize="sm" color="gray.700">
          <Text overflowWrap="anywhere">Müşteri: {siparis.musteri_adi}</Text>
          <Text>{siparis.ilce} / {siparis.il}</Text>
          {siparis.kurye_adi && <Text overflowWrap="anywhere">Kurye: {siparis.kurye_adi}</Text>}
        </Stack>
        <SiparisTarihi zaman={siparis.olusturma_zamani} />
        <Flex justify="space-between" align="center" gap={2} wrap="wrap">
          <OdemeBilgisi siparis={siparis} />
          <Text fontWeight={700}>{paraGoster(siparis.toplam_tutar)}</Text>
        </Flex>

        <Stack gap={3} mt="auto" pt={2} borderTopWidth="1px" borderColor="gray.200">
          {siparis.hazirlanabilir && (
            <Button size="sm" onClick={() => onIslem(siparis.siparis_id, "hazirla")} disabled={kilitli}
              loading={buKart && aktifIslem === "hazirla"}>
              Hazır olarak işaretle
            </Button>
          )}
          {siparis.kurye_atanabilir && (
            <KuryeAtama siparis={siparis} kuryeler={kuryeler} islemde={kilitli}
              onAta={(kuryeId) => onIslem(siparis.siparis_id, "kuryeAta", kuryeId)} />
          )}
          {siparis.iptal_edilebilir && (onay ? (
            <Stack gap={2} bg="red.50" borderRadius="md" p={3}>
              <Text fontSize="sm" fontWeight={600}>Sipariş #{siparis.siparis_id} iptal edilsin mi? Stok ve kupon hakkı geri verilir.</Text>
              <Flex gap={2} wrap="wrap" justify="end">
                <Button size="sm" variant="outline" onClick={() => setOnay(false)} disabled={kilitli}>Vazgeç</Button>
                <Button size="sm" colorPalette="red" disabled={kilitli && !buKart} loading={buKart && aktifIslem === "iptalEt"}
                  onClick={async () => { await onIslem(siparis.siparis_id, "iptalEt"); setOnay(false); }}>
                  İptali onayla
                </Button>
              </Flex>
            </Stack>
          ) : (
            <Button size="sm" variant="outline" colorPalette="red" onClick={() => setOnay(true)} disabled={kilitli}>
              Siparişi iptal et
            </Button>
          ))}
          {!siparis.hazirlanabilir && !siparis.kurye_atanabilir && !siparis.iptal_edilebilir && (
            <Text fontSize="sm" color="gray.600">
              {siparis.durum === "YOLDA" ? "Teslimat kuryede." : siparis.durum === "HAZIR" ? "Kurye atandı, teslimatın başlaması bekleniyor." : "Bu sipariş için işlem yok."}
            </Text>
          )}
        </Stack>
      </Stack>
    </SiparisKarti>
  );
}

export default function AdminSiparislerPage() {
  const [params, setParams] = useSearchParams();
  const istenen = params.get("durum");
  const durum = FILTRELER.some(([deger]) => deger === istenen) ? istenen : "AKTIF";

  const [istek, setIstek] = useState({ durum, offset: 0 });
  const [liste, setListe] = useState(null);
  const [kuryeDeneme, setKuryeDeneme] = useState(0);
  const [kuryeler, setKuryeler] = useState({});
  const [bildirim, setBildirim] = useState(null);
  const [islemde, setIslemde] = useState(null);
  const [aktifIslem, setAktifIslem] = useState(null);
  const islemSuruyor = useRef(false);

  // URL'deki filtre değişince listeyi baştan yükle
  if (istek.durum !== durum) setIstek({ durum, offset: 0 });

  useEffect(() => {
    const controller = new AbortController();
    adminSiparisAPI.listele(istek.durum, istek.offset, controller.signal).then(
      ({ data }) => {
        if (controller.signal.aborted) return;
        setListe((onceki) => {
          const kayitlar = new Map((istek.offset ? onceki?.kayitlar ?? [] : []).map((s) => [s.siparis_id, s]));
          for (const s of data.siparisler) kayitlar.set(s.siparis_id, s);
          return { istek, kayitlar: [...kayitlar.values()], sonrakiOffset: data.sonraki_offset };
        });
      },
      () => {
        if (!controller.signal.aborted) setListe((onceki) => ({ ...onceki, istek, hata: true }));
      },
    );
    return () => controller.abort();
  }, [istek]);

  useEffect(() => {
    const controller = new AbortController();
    adminSiparisAPI.musaitKuryeler(controller.signal).then(
      ({ data }) => { if (!controller.signal.aborted) setKuryeler({ veri: data }); },
      () => { if (!controller.signal.aborted) setKuryeler({ hata: true }); },
    );
    return () => controller.abort();
  }, [kuryeDeneme]);

  function yenile() {
    setIstek({ durum, offset: 0 });
    setKuryeDeneme((n) => n + 1);
  }

  async function islemYap(siparisId, islem, ...args) {
    if (islemSuruyor.current) return;
    islemSuruyor.current = true;
    setIslemde(siparisId);
    setAktifIslem(islem);
    setBildirim(null);
    try {
      const { data } = await adminSiparisAPI[islem](siparisId, ...args);
      setListe((onceki) => onceki && {
        ...onceki,
        kayitlar: onceki.kayitlar.map((s) => (s.siparis_id === data.siparis_id ? data : s)),
      });
      const metinler = { hazirla: "hazır olarak işaretlendi.", kuryeAta: "kuryeye atandı.", iptalEt: "iptal edildi." };
      setBildirim({ metin: "Sipariş #" + siparisId + " " + metinler[islem] });
      if (islem !== "hazirla") setKuryeDeneme((n) => n + 1);
    } catch (error) {
      setBildirim({ hata: true, metin: hataMetni(error) });
      yenile();
    } finally {
      islemSuruyor.current = false;
      setIslemde(null);
      setAktifIslem(null);
    }
  }

  function filtreDegistir(event) {
    const deger = event.target.value;
    setParams(deger === "AKTIF" ? {} : { durum: deger });
    setBildirim(null);
  }

  const kayitlar = liste?.kayitlar ?? [];

  return (
    <Stack gap={5} colorPalette="brand">
      <Flex justify="space-between" align={{ base: "stretch", md: "end" }} gap={3} direction={{ base: "column", md: "row" }}>
        <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">Sipariş yönetimi</Heading>
        <Flex gap={3} align="end" wrap="wrap">
          <Field.Root w={{ base: "full", md: "220px" }}>
            <Field.Label>Durum</Field.Label>
            <NativeSelect.Root>
              <NativeSelect.Field value={durum} onChange={filtreDegistir} borderColor="gray.300" bg="white">
                {FILTRELER.map(([deger, etiket]) => <option key={deger} value={deger}>{etiket}</option>)}
              </NativeSelect.Field>
              <NativeSelect.Indicator />
            </NativeSelect.Root>
          </Field.Root>
          <Button variant="outline" onClick={() => { setBildirim(null); yenile(); }} disabled={islemde != null}>Yenile</Button>
        </Flex>
      </Flex>

      {bildirim && <Mesaj tip={bildirim.hata ? "hata" : "basari"}>{bildirim.metin}</Mesaj>}

      {kayitlar.length > 0 && liste.istek.durum === durum && (
        <SimpleGrid columns={{ base: 1, md: 2, lg: 3 }} gap={4}>
          {kayitlar.map((s) => (
            <AdminSiparisKarti key={s.siparis_id} siparis={s} kuryeler={kuryeler}
              islemde={islemde} aktifIslem={aktifIslem} onIslem={islemYap} />
          ))}
        </SimpleGrid>
      )}
      {liste?.istek !== istek ? (
        <Flex role="status" justify="center" align="center" gap={3} py={6}>
          <Spinner color="brand.500" size="sm" /><Text color="gray.600">Siparişler yükleniyor…</Text>
        </Flex>
      ) : liste.hata ? (
        <Stack gap={3} align="start">
          <Mesaj tip="hata">Siparişler yüklenemedi. Lütfen tekrar dene.</Mesaj>
          <Button variant="outline" size="sm" onClick={() => setIstek({ ...istek })}>Tekrar dene</Button>
        </Stack>
      ) : kayitlar.length === 0 ? (
        <SiparisKarti p={8}>
          <Text textAlign="center" color="gray.600">
            {durum === "AKTIF" ? "Bekleyen aktif sipariş yok." : "Bu durumda sipariş yok."}
          </Text>
        </SiparisKarti>
      ) : liste.sonrakiOffset != null && (
        <Flex justify="center">
          <Button variant="outline" onClick={() => setIstek({ durum, offset: liste.sonrakiOffset })} disabled={islemde != null}>
            Daha fazla göster
          </Button>
        </Flex>
      )}
    </Stack>
  );
}
