import { useRef, useState } from "react";
import { Link } from "react-router-dom";
import { Badge, Box, Button, Field, Flex, Input, NativeSelect, SimpleGrid, Stack, Text } from "@chakra-ui/react";
import { kuryeAPI } from "../../api/kurye.js";
import Mesaj from "../../components/Mesaj.jsx";
import { SiparisKarti } from "../../components/SiparisBilgileri.jsx";
import { KuryeBaslik, KuryeYuklemeHatasi, KuryeYukleniyor, useKuryeVerisi } from "./ortak.jsx";

const ARACLAR = { MOTOSIKLET: "Motosiklet", ARABA: "Araba", BISIKLET: "Bisiklet", SCOOTER: "Scooter" };
const DURUMLAR = { MUSAIT: "Müsait", MESGUL: "Meşgul", PASIF: "Pasif" };

function DurumSecimi({ ad, etiket, secenekler, value, disabled, onChange }) {
  return (
    <Field.Root disabled={disabled}>
      <Field.Label>{etiket}</Field.Label>
      <NativeSelect.Root disabled={disabled}>
        <NativeSelect.Field name={ad} value={value} onChange={onChange} borderColor="gray.300">
          {Object.entries(secenekler).map(([kod, ad]) => <option value={kod} key={kod}>{ad}</option>)}
        </NativeSelect.Field>
        <NativeSelect.Indicator />
      </NativeSelect.Root>
    </Field.Root>
  );
}

export default function KuryeDurumPage() {
  const profil = useKuryeVerisi(kuryeAPI.durum);
  const [taslak, setTaslak] = useState(null);
  const [gonderiliyor, setGonderiliyor] = useState(false);
  const [bildirim, setBildirim] = useState(null);
  const istekSuruyor = useRef(false);
  const veri = profil.veri;
  const form = taslak ?? veri;

  function degistir(event) {
    const { name, value } = event.target;
    setTaslak({ ...form, [name]: value });
    setBildirim(null);
  }

  async function kaydet(event) {
    event.preventDefault();
    if (!veri || istekSuruyor.current) return;
    istekSuruyor.current = true;
    setGonderiliyor(true);
    setBildirim(null);
    try {
      await kuryeAPI.durumKaydet({
        arac_tipi: form.arac_tipi,
        plaka: form.plaka?.trim() || null,
        calisma_durumu: veri.aktif_teslimat_var ? "MESGUL" : form.calisma_durumu,
      });
      setTaslak(null);
      setBildirim({ mesaj: "Çalışma durumu ve araç bilgileri kaydedildi." });
      profil.yenile();
    } catch (error) {
      const kod = error.response?.data?.detail?.kod;
      if (kod === "KURYE_AKTIF_TESLIMAT_VAR") {
        setBildirim({ hata: true, mesaj: "Aktif teslimat sırasında çalışma durumun Meşgul kalır." });
        profil.yenile();
      } else {
        setBildirim({
          hata: true,
          mesaj: kod === "KURYE_PLAKA_KULLANIMDA" ? "Bu plaka başka bir kuryede kayıtlı." : "Çalışma durumu kaydedilemedi. Bilgilerini kontrol edip tekrar dene.",
        });
      }
    } finally {
      istekSuruyor.current = false;
      setGonderiliyor(false);
    }
  }

  return (
    <Stack colorPalette="brand" gap={5}>
      <KuryeBaslik>Çalışma durumu</KuryeBaslik>
      {bildirim && <Mesaj tip={bildirim.hata ? "hata" : "basari"}>{bildirim.mesaj}</Mesaj>}
      {profil.yukleniyor ? (
        <KuryeYukleniyor>Çalışma durumu yükleniyor…</KuryeYukleniyor>
      ) : profil.hata ? (
        <KuryeYuklemeHatasi onRetry={profil.yenile}>Çalışma durumu yüklenemedi.</KuryeYuklemeHatasi>
      ) : (
        <SiparisKarti as="form" onSubmit={kaydet}>
          <Stack gap={4}>
            <Flex gap={3} wrap="wrap" align="center">
              <Text fontSize="sm" color="gray.600">Geçerli durum</Text>
              <Badge colorPalette={veri.calisma_durumu === "MUSAIT" ? "green" : "gray"}>{DURUMLAR[veri.calisma_durumu]}</Badge>
            </Flex>
            {veri.aktif_teslimat_var && (
              <Flex gap={3} wrap="wrap" align="center">
                <Text color="gray.700">Aktif teslimat sırasında çalışma durumun Meşgul kalır.</Text>
                <Button asChild variant="outline" size="sm"><Link to="/kurye/aktif">Aktif teslimata git</Link></Button>
              </Flex>
            )}
            <Box as="fieldset" disabled={gonderiliyor} minW={0}>
              <SimpleGrid columns={{ base: 1, md: 3 }} gap={3}>
                <DurumSecimi ad="arac_tipi" etiket="Araç tipi" secenekler={ARACLAR} value={form.arac_tipi} onChange={degistir} />
                <Field.Root>
                  <Field.Label>Plaka (isteğe bağlı)</Field.Label>
                  <Input name="plaka" value={form.plaka ?? ""} maxLength={15} onChange={degistir} borderColor="gray.300" autoComplete="off" />
                </Field.Root>
                <DurumSecimi ad="calisma_durumu" etiket="Durum" secenekler={DURUMLAR} onChange={degistir}
                  value={veri.aktif_teslimat_var ? "MESGUL" : form.calisma_durumu} disabled={veri.aktif_teslimat_var} />
              </SimpleGrid>
            </Box>
            <Flex justify="end"><Button type="submit" loading={gonderiliyor}>Kaydet</Button></Flex>
          </Stack>
        </SiparisKarti>
      )}
    </Stack>
  );
}
