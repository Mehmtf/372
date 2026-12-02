import { useCallback, useEffect, useState } from "react";
import { Button, Flex, Heading, Spinner, Stack, Text } from "@chakra-ui/react";
import { kuryeAPI, SAYFA_BOYUTU } from "../../api/kurye.js";
import Mesaj from "../../components/Mesaj.jsx";

export function useKuryeVerisi(oku) {
  const [surum, setSurum] = useState(0);
  const [sonuc, setSonuc] = useState(null);
  useEffect(() => {
    const controller = new AbortController();
    oku(controller.signal).then(
      (veri) => { if (!controller.signal.aborted) setSonuc({ oku, surum, veri }); },
      () => { if (!controller.signal.aborted) setSonuc({ oku, surum, hata: true }); },
    );
    return () => controller.abort();
  }, [oku, surum]);

  const guncel = sonuc?.oku === oku && sonuc.surum === surum ? sonuc : null;
  return {
    veri: guncel?.veri, hata: guncel?.hata, yukleniyor: !guncel,
    yenile: () => setSurum((onceki) => onceki + 1),
  };
}

export function useKuryeListesi(tur, il = "", ilce = "") {
  const [sayfa, setSayfa] = useState({ il, ilce, offset: 0 });
  const offset = sayfa.il === il && sayfa.ilce === ilce ? sayfa.offset : 0;
  const oku = useCallback((signal) => kuryeAPI.listele(tur, offset, il, ilce, signal), [tur, offset, il, ilce]);
  const kaynak = useKuryeVerisi(oku);
  const sonraki = kaynak.veri?.sonraki_offset;
  return {
    ...kaynak, offset, sonraki,
    oncekiSayfa: () => setSayfa({ il, ilce, offset: Math.max(0, offset - SAYFA_BOYUTU) }),
    sonrakiSayfa: () => { if (sonraki != null) setSayfa({ il, ilce, offset: sonraki }); },
  };
}

export function KuryeBaslik({ children }) {
  return <Heading as="h1" fontSize="2xl" color="gray.900" fontWeight={800}>{children}</Heading>;
}

export function KuryeYukleniyor({ children }) {
  return (
    <Flex role="status" justify="center" align="center" gap={3} py={6}>
      <Spinner size="sm" color="brand.500" /><Text color="gray.600">{children}</Text>
    </Flex>
  );
}

export function KuryeYuklemeHatasi({ children, onRetry, tekrar = "Tekrar dene" }) {
  return (
    <Stack align="start" gap={3}>
      <Mesaj tip="hata">{children}</Mesaj>
      <Button size="sm" variant="outline" onClick={onRetry}>{tekrar}</Button>
    </Stack>
  );
}

export function KuryeSayfalama({ liste, disabled }) {
  if (liste.offset === 0 && liste.sonraki == null) return null;
  return (
    <Flex justify="center" gap={2} wrap="wrap">
      <Button size="sm" variant="outline" onClick={liste.oncekiSayfa} disabled={disabled || liste.yukleniyor || liste.offset === 0}>
        Önceki sayfa
      </Button>
      <Button size="sm" variant="outline" onClick={liste.sonrakiSayfa} disabled={disabled || liste.sonraki == null}>
        Sonraki sayfa
      </Button>
    </Flex>
  );
}
