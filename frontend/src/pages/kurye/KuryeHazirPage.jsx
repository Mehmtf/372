import { useRef, useState } from "react";
import { Link, useNavigate, useSearchParams } from "react-router-dom";
import { Button, Field, Flex, Heading, NativeSelect, SimpleGrid, Stack, Text } from "@chakra-ui/react";
import { getIlIlce } from "../../api/konum.js";
import { kuryeAPI } from "../../api/kurye.js";
import Mesaj from "../../components/Mesaj.jsx";
import { SiparisKarti, SiparisTarihi } from "../../components/SiparisBilgileri.jsx";
import { KuryeBaslik, KuryeSayfalama, KuryeYuklemeHatasi, KuryeYukleniyor, useKuryeListesi, useKuryeVerisi } from "./ortak.jsx";

function BolgeSecimi({ ad, etiket, secenekler, value, placeholder, disabled, onChange }) {
  return (
    <Field.Root disabled={disabled}>
      <Field.Label>{etiket}</Field.Label>
      <NativeSelect.Root disabled={disabled}>
        <NativeSelect.Field name={ad} value={value} placeholder={placeholder} onChange={onChange} borderColor="gray.300">
          {secenekler.map((secenek) => <option value={secenek} key={secenek}>{secenek}</option>)}
        </NativeSelect.Field>
        <NativeSelect.Indicator />
      </NativeSelect.Root>
    </Field.Root>
  );
}

export default function KuryeHazirPage() {
  const [params, setParams] = useSearchParams();
  const il = params.get("il") ?? "";
  const ilce = il ? params.get("ilce") ?? "" : "";
  const navigate = useNavigate();
  const konum = useKuryeVerisi(getIlIlce);
  const profil = useKuryeVerisi(kuryeAPI.durum);
  const liste = useKuryeListesi("hazir", il, ilce);
  const [bildirim, setBildirim] = useState("");
  const [islemde, setIslemde] = useState(null);
  const islemSuruyor = useRef(false);

  const kurye = profil.veri;
  const ustlenebilir = kurye?.calisma_durumu === "MUSAIT" && !kurye.aktif_teslimat_var;
  const secenekIlceler = konum.veri?.find((konum) => konum.il === il)?.ilceler ?? [];
  const siparisler = liste.veri?.siparisler ?? [];

  function filtreDegistir(event) {
    const { name, value } = event.target;
    const next = new URLSearchParams(params);
    if (value) next.set(name, value);
    else next.delete(name);
    if (name === "il") next.delete("ilce");
    setParams(next);
    setBildirim("");
  }

  async function ustlen(id) {
    if (!ustlenebilir || islemSuruyor.current) return;
    islemSuruyor.current = true;
    setIslemde(id);
    setBildirim("");
    try {
      await kuryeAPI.ustlen(id);
      navigate("/kurye/aktif", { state: { ustlenilenSiparis: id } });
    } catch (error) {
      const durum = error.response?.status;
      setBildirim(durum === 409 || durum === 404
        ? "Sipariş üstlenilemedi. Hazır sipariş listesi ve çalışma durumu yenileniyor."
        : "Üstlenme sonucu doğrulanamadı. Hazır siparişleri ve aktif teslimatını kontrol et.");
      liste.yenile();
      profil.yenile();
    } finally {
      islemSuruyor.current = false;
      setIslemde(null);
    }
  }

  return (
    <Stack gap={5} colorPalette="brand">
      <KuryeBaslik>Hazır siparişler</KuryeBaslik>
      <SiparisKarti as="section" aria-label="Bölge filtreleri">
        <Stack gap={3}>
          <SimpleGrid columns={{ base: 1, md: 2 }} gap={3}>
            <BolgeSecimi ad="il" etiket="İl" value={il} onChange={filtreDegistir} placeholder="Tüm iller"
              secenekler={konum.veri?.map((kayit) => kayit.il) ?? []} disabled={!konum.veri} />
            <BolgeSecimi ad="ilce" etiket="İlçe" value={ilce} onChange={filtreDegistir}
              placeholder={secenekIlceler.length ? "Tüm ilçeler" : "Önce il seç"} secenekler={secenekIlceler}
              disabled={!secenekIlceler.length} />
          </SimpleGrid>
          {konum.hata && (
            <KuryeYuklemeHatasi onRetry={konum.yenile} tekrar="Bölge listesini yeniden yükle">İl ve ilçe listesi yüklenemedi.</KuryeYuklemeHatasi>
          )}
          {il && (
            <Flex justify="end"><Button size="sm" variant="outline" onClick={() => { setParams({}); setBildirim(""); }}>Filtreleri temizle</Button></Flex>
          )}
        </Stack>
      </SiparisKarti>
      {bildirim && <Mesaj tip="hata">{bildirim}</Mesaj>}
      {profil.hata ? (
        <KuryeYuklemeHatasi onRetry={profil.yenile} tekrar="Çalışma durumunu yeniden yükle">Çalışma durumu yüklenemedi.</KuryeYuklemeHatasi>
      ) : kurye && !ustlenebilir && (
        <SiparisKarti>
          <Flex gap={3} justify="space-between" align="center" wrap="wrap">
            <Text color="gray.700">
              {kurye.aktif_teslimat_var ? "Yeni sipariş üstlenmek için aktif teslimatını tamamla." : "Sipariş üstlenmek için çalışma durumunu Müsait yap."}
            </Text>
            <Button asChild size="sm" variant="outline">
              {kurye.aktif_teslimat_var
                ? <Link to="/kurye/aktif">Aktif teslimata git</Link>
                : <Link to="/kurye/durum">Çalışma durumuna git</Link>}
            </Button>
          </Flex>
        </SiparisKarti>
      )}
      {liste.yukleniyor ? (
        <KuryeYukleniyor>Hazır siparişler yükleniyor…</KuryeYukleniyor>
      ) : liste.hata ? (
        <KuryeYuklemeHatasi onRetry={liste.yenile}>Hazır siparişler yüklenemedi.</KuryeYuklemeHatasi>
      ) : siparisler.length === 0 ? (
        <SiparisKarti><Text textAlign="center" color="gray.600">{il ? "Bu bölgede hazır sipariş yok." : "Üstlenilebilecek hazır sipariş yok."}</Text></SiparisKarti>
      ) : (
        <SimpleGrid columns={{ base: 1, md: 2, lg: 3 }} gap={4}>
          {siparisler.map((siparis) => (
            <SiparisKarti key={siparis.siparis_id} as="article">
              <Stack gap={3} h="full">
                <Text fontSize="sm" color="gray.600">Sipariş #{siparis.siparis_id}</Text>
                <Heading as="h2" size="md" overflowWrap="anywhere">{siparis.isletme_adi}</Heading>
                <Text>{siparis.ilce} / {siparis.il}</Text>
                <SiparisTarihi zaman={siparis.olusturma_zamani} />
                <Flex justify="end" mt="auto">
                  <Button size="sm" aria-label={"Sipariş #" + siparis.siparis_id + " üstlen"} onClick={() => ustlen(siparis.siparis_id)}
                    disabled={!ustlenebilir || islemde != null} loading={islemde === siparis.siparis_id}>Üstlen</Button>
                </Flex>
              </Stack>
            </SiparisKarti>
          ))}
        </SimpleGrid>
      )}
      <KuryeSayfalama liste={liste} disabled={islemde != null} />
    </Stack>
  );
}
