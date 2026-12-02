import { useEffect, useRef, useState } from "react";
import { Link, useLocation } from "react-router-dom";
import { Button, Flex, Grid, Heading, Stack, Text } from "@chakra-ui/react";
import { kuryeAPI } from "../../api/kurye.js";
import Mesaj from "../../components/Mesaj.jsx";
import { DurumRozeti, OdemeBilgisi, SiparisKarti, SiparisTarihi } from "../../components/SiparisBilgileri.jsx";
import { paraGoster } from "../../utils/para.js";
import { KuryeBaslik, KuryeYuklemeHatasi, KuryeYukleniyor, useKuryeVerisi } from "./ortak.jsx";

const HATALAR = {
  KURYE_DURUM_GECERSIZ: "İşlem bu teslimatın güncel durumunda uygulanamadı.",
  KURYE_ODEME_GECERSIZ: "Ödeme durumu teslimatı tamamlamaya uygun değil.",
  KURYE_SADAKAT_PUANI_ASIMI: "Sadakat puanı sınırı nedeniyle teslimat tamamlanamadı.",
  KURYE_TESLIMAT_VERI_EKSIK: "Teslimat kaydı eksik olduğu için işlem tamamlanamadı.",
};

function TeslimatIcerigi({ siparis }) {
  const { adres } = siparis;
  return (
    <Grid templateColumns={{ base: "minmax(0, 1fr)", md: "repeat(2, minmax(0, 1fr))" }} gap={4} alignItems="start">
      <SiparisKarti as="section">
        <Stack gap={3}>
          <Heading as="h2" size="md">Teslimat adresi</Heading>
          <Text overflowWrap="anywhere">{[adres.mahalle, adres.acik_adres].filter(Boolean).join(", ")}</Text>
          <Text color="gray.700">{adres.ilce} / {adres.il}</Text>
        </Stack>
      </SiparisKarti>
      <SiparisKarti as="section">
        <Stack gap={3}>
          <Heading as="h2" size="md">Sipariş kalemleri</Heading>
          <Stack as="ul" p={0} m={0} listStyleType="none" gap={2}>
            {siparis.kalemler.map((kalem) => (
              <Flex as="li" key={kalem.urun_id} justify="space-between" gap={3}>
                <Text fontWeight={600} overflowWrap="anywhere">{kalem.ad}</Text>
                <Text color="gray.600" flexShrink={0}>{kalem.adet} adet</Text>
              </Flex>
            ))}
          </Stack>
        </Stack>
      </SiparisKarti>
    </Grid>
  );
}

function NakitOnayi({ tutar, yukleniyor, onCancel, onConfirm }) {
  const baslik = useRef(null);
  useEffect(() => { baslik.current?.focus(); }, []);

  return (
    <SiparisKarti as="section" bg="brand.50" borderColor="brand.200">
      <Stack gap={3}>
        <Heading as="h2" size="sm" ref={baslik} tabIndex={-1}>{paraGoster(tutar)} nakit ödeme alındı mı?</Heading>
        <Flex gap={3} wrap="wrap">
          <Button size="sm" variant="outline" disabled={yukleniyor} onClick={onCancel}>Vazgeç</Button>
          <Button size="sm" loading={yukleniyor} onClick={onConfirm}>Nakit alındı, teslimatı tamamla</Button>
        </Flex>
      </Stack>
    </SiparisKarti>
  );
}

export default function KuryeAktifPage() {
  const { state } = useLocation();
  const teslimat = useKuryeVerisi(kuryeAPI.aktif);
  const [islemde, setIslemde] = useState("");
  const [bildirim, setBildirim] = useState(null);
  const [nakitOnayi, setNakitOnayi] = useState(false);
  const islemSuruyor = useRef(false);
  const teslimButonu = useRef(null);
  const siparis = teslimat.veri;
  const ustlenildi = !bildirim && siparis && state?.ustlenilenSiparis === siparis.siparis_id;
  const nakitBekliyor = siparis?.odeme_yontem === "NAKIT" && siparis.odeme_durumu === "BEKLIYOR";
  const teslimEdilebilir = siparis?.durum === "YOLDA" && (nakitBekliyor || siparis.odeme_durumu === "BASARILI");

  async function ilerlet(islem) {
    if (!siparis || islemSuruyor.current) return;
    islemSuruyor.current = true;
    setIslemde(islem);
    setBildirim(null);
    try {
      await kuryeAPI.teslimatiIlerlet(siparis.siparis_id, islem);
      setBildirim({ mesaj: islem === "yola-cik" ? "Teslimat başladı." : "Teslimat tamamlandı." });
    } catch (error) {
      const durum = error.response?.status;
      const kod = error.response?.data?.detail?.kod;
      const mesaj = Object.hasOwn(HATALAR, kod) ? HATALAR[kod] : durum === 409 || durum === 404
        ? "İşlem uygulanamadı. Güncel teslimat durumunu kontrol et."
        : "İşlemin sonucu doğrulanamadı. Güncel teslimat durumunu kontrol et.";
      setBildirim({ hata: true, mesaj });
    } finally {
      setNakitOnayi(false);
      teslimat.yenile();
      setIslemde("");
      islemSuruyor.current = false;
    }
  }

  function teslimEt() {
    if (nakitBekliyor) setNakitOnayi(true);
    else ilerlet("teslim-et");
  }

  return (
    <Stack gap={5} colorPalette="brand">
      <KuryeBaslik>Aktif teslimat</KuryeBaslik>
      {(bildirim || ustlenildi) && <Mesaj tip={bildirim?.hata ? "hata" : "basari"}>{bildirim?.mesaj ?? "Sipariş üstlenildi."}</Mesaj>}
      {teslimat.yukleniyor ? (
        <KuryeYukleniyor>Teslimat yükleniyor…</KuryeYukleniyor>
      ) : teslimat.hata ? (
        <KuryeYuklemeHatasi onRetry={teslimat.yenile}>Teslimat bilgisi yüklenemedi.</KuryeYuklemeHatasi>
      ) : !siparis ? (
        <SiparisKarti>
          <Stack gap={4}>
            <Text color="gray.700">Aktif teslimatın yok.</Text>
            <Flex gap={2} wrap="wrap">
              <Button asChild><Link to="/kurye/hazir">Hazır siparişlere git</Link></Button>
              <Button asChild variant="outline"><Link to="/kurye/gecmis">Teslimat geçmişine git</Link></Button>
            </Flex>
          </Stack>
        </SiparisKarti>
      ) : (
        <>
          <SiparisKarti>
            <Flex justify="space-between" align="start" gap={3} wrap="wrap">
              <Stack gap={2}>
                <Heading as="h2" size="md">Sipariş #{siparis.siparis_id}</Heading>
                <Text fontWeight={600} overflowWrap="anywhere">{siparis.isletme_adi}</Text>
                <SiparisTarihi zaman={siparis.olusturma_zamani} />
              </Stack>
              <DurumRozeti durum={siparis.durum} />
            </Flex>
          </SiparisKarti>
          <TeslimatIcerigi siparis={siparis} />
          <SiparisKarti as="section">
            <Stack gap={3} align="start">
              <Heading as="h2" size="md">Ödeme ve teslimat</Heading>
              <OdemeBilgisi siparis={siparis} />
              <Text fontWeight={700}>{paraGoster(siparis.toplam_tutar)}</Text>
              {siparis.durum === "HAZIR" && (
                <Button onClick={() => ilerlet("yola-cik")} disabled={Boolean(islemde)} loading={islemde === "yola-cik"}>Yola çık</Button>
              )}
              {teslimEdilebilir && !nakitOnayi && (
                <Button ref={teslimButonu} onClick={teslimEt} disabled={Boolean(islemde)} loading={islemde === "teslim-et"}>Teslim et</Button>
              )}
              {siparis.durum === "YOLDA" && !teslimEdilebilir && <Mesaj tip="hata">Ödeme durumu teslimatı tamamlamaya uygun değil.</Mesaj>}
            </Stack>
          </SiparisKarti>
          {nakitOnayi && (
            <NakitOnayi tutar={siparis.toplam_tutar} yukleniyor={islemde === "teslim-et"}
              onCancel={() => {
                setNakitOnayi(false);
                requestAnimationFrame(() => teslimButonu.current?.focus());
              }} onConfirm={() => ilerlet("teslim-et")} />
          )}
        </>
      )}
    </Stack>
  );
}
