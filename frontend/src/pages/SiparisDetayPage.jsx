import { useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router-dom";
import { Box, Button, Flex, Grid, Heading, Spinner, Stack, Text } from "@chakra-ui/react";
import { siparisAPI } from "../api/siparis.js";
import Mesaj from "../components/Mesaj.jsx";
import { DurumRozeti, OdemeBilgisi, SiparisKarti, SiparisTarihi, durumEtiketi } from "../components/SiparisBilgileri.jsx";
import { paraGoster } from "../utils/para.js";

const IPTAL_HATALARI = {
  SIPARIS_IPTAL_EDILEMEZ: "Sipariş güncel durumunda iptal edilemiyor.",
  SIPARIS_IPTAL_STOK_ASIMI: "Stok sınırı nedeniyle sipariş iptal edilemedi.",
  SIPARIS_IPTAL_KUPON_ASIMI: "Kupon kullanım sınırı nedeniyle sipariş iptal edilemedi.",
  SIPARIS_IPTAL_VERI_EKSIK: "Sipariş kayıtları eksik olduğu için iptal tamamlanamadı.",
};

function Bolum({ baslik, children }) {
  return (
    <SiparisKarti as="section">
      <Stack gap={3}>
        <Heading as="h2" size="md">{baslik}</Heading>
        {children}
      </Stack>
    </SiparisKarti>
  );
}

function SiparisIcerigi({ siparis }) {
  const { adres } = siparis;
  return (
    <Grid templateColumns={{ base: "minmax(0, 1fr)", lg: "minmax(0, 1.5fr) minmax(0, 1fr)" }} gap={4} alignItems="start">
      <Stack gap={4} minW={0}>
        <Bolum baslik="Sipariş kalemleri">
          <Stack as="ul" p={0} m={0} listStyleType="none" gap={0}>
            {siparis.kalemler.map((kalem) => (
              <Flex as="li" key={kalem.urun_id} align="start" justify="space-between" gap={3} py={3} borderBottomWidth="1px" borderColor="gray.200">
                <Box minW={0}>
                  <Text fontWeight={600} overflowWrap="anywhere">{kalem.ad}</Text>
                  <Text fontSize="sm" color="gray.600">{kalem.adet} × {paraGoster(kalem.birim_fiyat)}</Text>
                </Box>
                <Text fontWeight={600}>{paraGoster(kalem.ara_toplam)}</Text>
              </Flex>
            ))}
          </Stack>
          <Stack as="dl" gap={2}>
            {[["Ara toplam", siparis.ara_toplam], ["İndirim", siparis.indirim_tutari], ["Toplam", siparis.toplam_tutar]].map(([etiket, tutar]) => (
              <Flex justify="space-between" gap={2} wrap="wrap" key={etiket} fontWeight={etiket === "Toplam" ? 700 : 400}>
                <Text as="dt">{etiket}</Text><Text as="dd">{paraGoster(tutar)}</Text>
              </Flex>
            ))}
          </Stack>
        </Bolum>
        <Bolum baslik="Durum geçmişi">
          <Stack as="ol" p={0} m={0} listStyleType="none" gap={3}>
            {siparis.durum_gecmisi.map((log) => (
              <Flex as="li" key={log.log_id} justify="space-between" align="center" gap={2} wrap="wrap">
                <Flex gap={2} align="center" wrap="wrap">
                  {log.eski_durum && <Text color="gray.600" fontSize="sm">{durumEtiketi(log.eski_durum)} →</Text>}
                  <DurumRozeti durum={log.yeni_durum} />
                </Flex>
                <SiparisTarihi zaman={log.degisim_zamani} />
              </Flex>
            ))}
          </Stack>
        </Bolum>
      </Stack>
      <Stack gap={4} minW={0}>
        <Bolum baslik="Teslimat adresi">
          {adres.baslik && <Text fontWeight={600} overflowWrap="anywhere">{adres.baslik}</Text>}
          <Text color="gray.700" overflowWrap="anywhere">{[adres.mahalle, adres.acik_adres].filter(Boolean).join(", ")}</Text>
          <Text color="gray.700">{adres.ilce} / {adres.il}</Text>
          {siparis.teslim_zamani && (
            <Flex gap={2} wrap="wrap"><Text fontSize="sm">Teslim zamanı</Text><SiparisTarihi zaman={siparis.teslim_zamani} /></Flex>
          )}
        </Bolum>
        <Bolum baslik="Ödeme">
          <OdemeBilgisi siparis={siparis} />
          <SiparisTarihi zaman={siparis.odeme_zamani} />
        </Bolum>
      </Stack>
    </Grid>
  );
}

function IptalOnayi({ siparisId, islemde, onCancel, onConfirm }) {
  const baslik = useRef(null);
  useEffect(() => { baslik.current?.focus(); }, []);

  return (
    <SiparisKarti as="section" aria-labelledby="siparis-iptal-baslik" borderColor="red.200" bg="red.50">
      <Stack gap={3}>
        <Heading as="h2" size="sm" id="siparis-iptal-baslik" ref={baslik} tabIndex={-1}>Sipariş #{siparisId} iptal edilsin mi?</Heading>
        <Flex gap={3} wrap="wrap">
          <Button size="sm" variant="outline" onClick={onCancel} disabled={islemde}>Vazgeç</Button>
          <Button size="sm" colorPalette="red" onClick={onConfirm} loading={islemde}>İptali onayla</Button>
        </Flex>
      </Stack>
    </SiparisKarti>
  );
}

function SiparisDetayi({ siparisId }) {
  const [deneme, setDeneme] = useState(0);
  const [sonuc, setSonuc] = useState(null);
  const [bildirim, setBildirim] = useState(null);
  const [onay, setOnay] = useState(false);
  const [iptalEdiliyor, setIptalEdiliyor] = useState(false);
  const iptalSuruyor = useRef(false);
  const iptalButonu = useRef(null);

  useEffect(() => {
    const controller = new AbortController();
    siparisAPI.detay(siparisId, controller.signal).then(
      ({ data }) => { if (!controller.signal.aborted) setSonuc({ deneme, siparis: data }); },
      (error) => {
        if (!controller.signal.aborted) setSonuc({ deneme, bulunamadi: [404, 422].includes(error.response?.status) });
      },
    );
    return () => controller.abort();
  }, [siparisId, deneme]);

  const guncel = sonuc?.deneme === deneme ? sonuc : null;
  const siparis = guncel?.siparis;
  const iptalBasarili = bildirim?.belirsiz && siparis?.durum === "IPTAL";
  const guncelBildirim = iptalBasarili ? { metin: "Sipariş iptal edildi." } : bildirim;

  async function iptalEt() {
    if (iptalSuruyor.current || !siparis?.iptal_edilebilir) return;
    iptalSuruyor.current = true;
    setIptalEdiliyor(true);
    try {
      const { data } = await siparisAPI.iptalEt(siparisId);
      setSonuc({ deneme, siparis: data });
      setBildirim({ metin: "Sipariş iptal edildi." });
    } catch (error) {
      const durum = error.response?.status;
      if (durum === 409) {
        const kod = error.response?.data?.detail?.kod;
        const metin = Object.hasOwn(IPTAL_HATALARI, kod) ? IPTAL_HATALARI[kod] : "Sipariş iptal edilemedi. Güncel durumunu kontrol et.";
        setBildirim({ hata: true, metin });
      } else if (durum === 404) {
        setBildirim(null);
      } else {
        setBildirim({ hata: true, belirsiz: true, metin: "İptal sonucu doğrulanamadı. Güncel sipariş durumunu kontrol et." });
      }
      setDeneme((onceki) => onceki + 1);
    } finally {
      setOnay(false);
      setIptalEdiliyor(false);
      iptalSuruyor.current = false;
    }
  }

  function iptaldenVazgec() {
    setOnay(false);
    requestAnimationFrame(() => iptalButonu.current?.focus());
  }

  return (
    <Stack gap={5} colorPalette="brand">
      <Flex justify="space-between" align="center" gap={3} wrap="wrap">
        <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">{siparis ? "Sipariş #" + siparis.siparis_id : "Sipariş ayrıntısı"}</Heading>
        <Button asChild size="sm" variant="outline"><Link to="/siparislerim">Siparişlerime dön</Link></Button>
      </Flex>
      {guncelBildirim && <Mesaj tip={guncelBildirim.hata ? "hata" : "basari"}>{guncelBildirim.metin}</Mesaj>}
      {!guncel ? (
        <Flex justify="center" align="center" gap={3} py={6} role="status">
          <Spinner size="sm" color="brand.500" /><Text color="gray.600">Sipariş yükleniyor…</Text>
        </Flex>
      ) : !siparis ? (
        <Stack gap={3} align="start">
          <Mesaj tip="hata">{guncel.bulunamadi ? "Sipariş bulunamadı." : "Sipariş ayrıntısı yüklenemedi."}</Mesaj>
          {!guncel.bulunamadi && <Button size="sm" variant="outline" onClick={() => setDeneme((onceki) => onceki + 1)}>Tekrar dene</Button>}
        </Stack>
      ) : (
        <>
          <SiparisKarti>
            <Flex justify="space-between" align="center" gap={3} wrap="wrap">
              <Stack gap={2}>
                <Text fontSize="lg" fontWeight={700} overflowWrap="anywhere">{siparis.isletme_adi}</Text>
                <SiparisTarihi zaman={siparis.olusturma_zamani} />
              </Stack>
              <Flex align="center" gap={3} wrap="wrap">
                <DurumRozeti durum={siparis.durum} />
                {siparis.iptal_edilebilir && !onay && (
                  <Button ref={iptalButonu} size="sm" variant="outline" colorPalette="red" onClick={() => { setBildirim(null); setOnay(true); }}>
                    Siparişi iptal et
                  </Button>
                )}
              </Flex>
            </Flex>
          </SiparisKarti>
          {onay && <IptalOnayi siparisId={siparis.siparis_id} islemde={iptalEdiliyor} onCancel={iptaldenVazgec} onConfirm={iptalEt} />}
          <SiparisIcerigi siparis={siparis} />
        </>
      )}
    </Stack>
  );
}

export default function SiparisDetayPage() {
  const { siparisId } = useParams();
  return <SiparisDetayi key={siparisId} siparisId={siparisId} />;
}
