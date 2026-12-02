import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import {
  Box, Button, Flex, Heading, Input, RadioCard, Separator, Spinner, Stack, Text,
} from "@chakra-ui/react";
import Mesaj from "../components/Mesaj.jsx";
import AdetSecici from "../components/AdetSecici.jsx";
import { adresAPI } from "../api/adres.js";
import { isletmelerAPI } from "../api/isletmeler.js";
import { kuponAPI, siparisAPI } from "../api/siparis.js";
import { adetAyarla, sepetiBosalt, sepetiGuncelle, useSepet } from "../sepet/sepet.js";
import { kurusa, kurusGoster, paraGoster } from "../utils/para.js";

// Müşteri: Sepetim ve Siparişi onayla (rapor 5.2, 6.1).
// Sepet tarayıcıda tutulur (src/sepet/sepet.js). Ekrandaki tutarlar bilgi içindir: siparişi
// veritabanındaki siparis_olustur fonksiyonu güncel fiyat, stok ve kupon kurallarıyla
// yeniden hesaplar. Sepette görülen fiyat değiştiyse sipariş reddedilir; sepet güncellenir
// ve müşteri yeni tutarı görüp tekrar onaylar.

const HATA = {
  FIYAT_DEGISTI: "Sepetindeki bazı ürünlerin fiyatı değişti. Sepetin güncellendi; kontrol edip tekrar onayla.",
  STOK_YETERSIZ: "Bir ürünün stoğu yetmiyor. Sepetin güncel stoğa göre düzenlendi; kontrol edip tekrar onayla.",
  URUN_GECERSIZ: "Sepetindeki bir ürün artık satışta değil; sepetinden çıkarıldı.",
  ISLETME_GECERSIZ: "Bu işletme şu an sipariş almıyor.",
  ADRES_GECERSIZ: "Seçtiğin adres artık kullanılamıyor. Adres listen yenilendi; başka bir adres seç.",
  KUPON_GECERSIZ: "Bu kupon kodu geçerli değil.",
  KUPON_SURESI_DOLMUS: "Bu kuponun süresi dolmuş.",
  KUPON_TUKENDI: "Bu kuponun kullanım hakkı kalmamış.",
  TUTAR_ASIMI: "Sipariş tutarı çok yüksek; sepetini küçült.",
  MUSTERI_GECERSIZ: "Hesabın şu an sipariş vermeye uygun değil.",
};

// API hatası -> Türkçe mesaj. İş kuralı hataları { detail: { kod, ... } } biçimindedir.
function hataMesaji(err, fallback) {
  const detay = err.response?.data?.detail;
  if (detay && typeof detay === "object" && !Array.isArray(detay)) {
    if (detay.kod === "KUPON_MIN_TUTAR") return `Bu kupon için sepet tutarı en az ${paraGoster(detay.min_tutar)} olmalı.`;
    if (detay.kod === "MIN_SEPET") return `Bu işletmede minimum sepet tutarı ${paraGoster(detay.min_sepet_tutari)}.`;
    return HATA[detay.kod] ?? fallback;
  }
  return fallback;
}

function Bilgi({ children }) {
  return (
    <Box bg="brand.50" border="1px solid" borderColor="brand.200" borderRadius="md" px={4} py={3}>
      <Box fontSize="sm" color="brand.900">{children}</Box>
    </Box>
  );
}

function Kart({ children, ...props }) {
  return (
    <Box bg="white" border="1px solid" borderColor="gray.200" borderRadius="xl" p={{ base: 4, md: 5 }} {...props}>
      {children}
    </Box>
  );
}

function TutarSatiri({ etiket, deger, kalin, renk }) {
  return (
    <Flex justify="space-between" fontWeight={kalin ? 800 : 500} fontSize={kalin ? "lg" : "sm"} color={renk ?? "gray.900"}>
      <Text>{etiket}</Text>
      <Text>{deger}</Text>
    </Flex>
  );
}

function SiparisAlindi({ sonuc }) {
  const kart = sonuc.odeme_yontem === "KREDI_KARTI";
  return (
    <Kart maxW="lg" mx="auto" textAlign="center" p={{ base: 6, md: 8 }} id="siparis-alindi">
      <Stack gap={4}>
        <Text fontSize="4xl" aria-hidden="true">✓</Text>
        <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">Siparişin alındı</Heading>
        <Text color="gray.600">
          Sipariş no <b>#{sonuc.siparis_id}</b> · {sonuc.isletme_ad}. İşletme siparişini hazırlamaya başlayacak.
        </Text>
        <Stack gap={1} textAlign="left" bg="gray.50" borderRadius="lg" p={4}>
          <TutarSatiri etiket="Ara toplam" deger={paraGoster(sonuc.ara_toplam)} />
          {Number(sonuc.indirim_tutari) > 0 && (
            <TutarSatiri etiket="Kupon indirimi" deger={`−${paraGoster(sonuc.indirim_tutari)}`} renk="green.700" />
          )}
          <TutarSatiri etiket="Toplam" deger={paraGoster(sonuc.toplam_tutar)} kalin />
          <Text fontSize="sm" color="gray.600" mt={1}>
            {kart ? "Kredi kartıyla ödendi." : "Kapıda nakit: teslimatta kuryeye ödeyeceksin."}
          </Text>
        </Stack>
        <Flex gap={3} justify="center" wrap="wrap">
          <Button asChild variant="outline"><Link to={"/siparislerim/" + sonuc.siparis_id}>Sipariş ayrıntıları</Link></Button>
          <Button asChild variant="outline"><Link to="/siparislerim">Siparişlerim</Link></Button>
          <Button asChild fontWeight={700} _hover={{ bg: "brand.600" }}><Link to="/isletmeler">Alışverişe devam</Link></Button>
        </Flex>
      </Stack>
    </Kart>
  );
}

export default function SepetPage() {
  const sepet = useSepet();
  const [isletmeAcik, setIsletmeAcik] = useState(null); // null: kontrol ediliyor
  const [notlar, setNotlar] = useState([]);
  const [adresler, setAdresler] = useState(null);
  const [adresId, setAdresId] = useState("");
  const [odeme, setOdeme] = useState("KREDI_KARTI");
  const [kuponGirdi, setKuponGirdi] = useState("");
  const [kupon, setKupon] = useState(null); // { kod, indirim_orani, indirim_tutari }
  const [kuponMesaj, setKuponMesaj] = useState("");
  const [kuponYukleniyor, setKuponYukleniyor] = useState(false);
  const [gonderiliyor, setGonderiliyor] = useState(false);
  const [hata, setHata] = useState("");
  const [sonuc, setSonuc] = useState(null);

  const isletmeId = sepet?.isletme_id;
  const kalemler = sepet?.kalemler ?? [];
  const araKurus = kalemler.reduce((t, k) => t + kurusa(k.birim_fiyat) * k.adet, 0);
  const araToplam = (araKurus / 100).toFixed(2);
  const indirimKurus = kupon ? kurusa(kupon.indirim_tutari) : 0;
  const minKurus = kurusa(sepet?.min_sepet_tutari ?? 0);
  const minEksik = araKurus < minKurus;

  // Sepeti sunucudaki güncel fiyat/stok/aktiflikle eşitler; değişenleri kullanıcıya yazar.
  // iptalMi: yanıt geldiğinde bu istek artık geçersizse (sayfa kapandı, efekt yeniden çalıştı)
  // sonuç UYGULANMAZ. Aksi halde iki eşitleme üst üste biner: ikincisi zaten eşitlenmiş sepeti
  // görür ve boş not listesiyle birincinin "fiyat değişti" notunu siler. (React geliştirme
  // modunda StrictMode efektleri bilerek iki kez çalıştırır; bu hatayı test öyle buldu.)
  const isletmeyiYenile = async (iptalMi = () => false) => {
    if (!isletmeId) return;
    try {
      const res = await isletmelerAPI.detay(isletmeId);
      if (iptalMi()) return;
      setNotlar(sepetiGuncelle(res.data));
      setIsletmeAcik(true);
    } catch (err) {
      if (iptalMi()) return;
      if (err.response?.status === 404) setIsletmeAcik(false);
      else setHata("İşletme bilgisi alınamadı. Sayfayı yenileyip tekrar dene.");
    }
  };

  const adresleriYukle = async () => {
    try {
      const res = await adresAPI.list();
      setAdresler(res.data);
      setAdresId((onceki) => (res.data.some((a) => String(a.adres_id) === onceki)
        ? onceki
        : res.data[0] ? String(res.data[0].adres_id) : ""));
    } catch {
      setAdresler([]);
      setHata("Adreslerin yüklenemedi. Sayfayı yenileyip tekrar dene.");
    }
  };

  // Sayfa açılınca (ve sepet başka işletmeye geçerse) bir kez eşitlenir
  useEffect(() => {
    if (!isletmeId) return undefined;
    let iptal = false;
    setIsletmeAcik(null);
    isletmeyiYenile(() => iptal);
    adresleriYukle();
    return () => { iptal = true; };
  }, [isletmeId]);

  // Kupon uygulanmışken sepet tutarı değişirse kupon yeniden doğrulanır (minimum tutar,
  // indirim miktarı). Geçersiz olduysa kaldırılır ve nedeni yazılır.
  useEffect(() => {
    if (!kupon || araKurus === 0) return undefined;
    let iptal = false;
    kuponAPI.dogrula(kupon.kod, araToplam)
      .then((res) => { if (!iptal) setKupon(res.data); })
      .catch((err) => {
        if (iptal) return;
        setKupon(null);
        setKuponMesaj(`${kupon.kod} kaldırıldı: ${hataMesaji(err, "kupon artık geçerli değil.")}`);
      });
    return () => { iptal = true; };
  }, [araKurus]);

  const kuponUygula = async (e) => {
    e.preventDefault();
    const kod = kuponGirdi.trim();
    if (!kod) return;
    setKuponMesaj("");
    setKuponYukleniyor(true);
    try {
      const res = await kuponAPI.dogrula(kod, araToplam);
      setKupon(res.data);
      setKuponGirdi("");
    } catch (err) {
      setKuponMesaj(hataMesaji(err, "Kupon kontrol edilemedi."));
    } finally {
      setKuponYukleniyor(false);
    }
  };

  const onayla = async () => {
    setHata("");
    setGonderiliyor(true);
    try {
      const res = await siparisAPI.olustur({
        adres_id: Number(adresId),
        isletme_id: isletmeId,
        odeme_yontem: odeme,
        kupon_kod: kupon?.kod ?? null,
        // Görülen fiyat da gider: sunucudaki güncel fiyattan farklıysa sipariş oluşmaz
        kalemler: kalemler.map((k) => ({ urun_id: k.urun_id, adet: k.adet, birim_fiyat: k.birim_fiyat })),
      });
      setSonuc({ ...res.data, isletme_ad: sepet.isletme_ad });
      sepetiBosalt();
      window.scrollTo({ top: 0 });
    } catch (err) {
      const kod = err.response?.data?.detail?.kod;
      setHata(hataMesaji(err, "Sipariş oluşturulamadı. Lütfen tekrar dene."));
      if (["FIYAT_DEGISTI", "STOK_YETERSIZ", "URUN_GECERSIZ", "MIN_SEPET", "ISLETME_GECERSIZ"].includes(kod)) {
        await isletmeyiYenile();
      }
      if (kod?.startsWith("KUPON_")) setKupon(null);
      if (kod === "ADRES_GECERSIZ") await adresleriYukle();
    } finally {
      setGonderiliyor(false);
    }
  };

  if (sonuc) return <Box colorPalette="brand"><SiparisAlindi sonuc={sonuc} /></Box>;

  if (!sepet) {
    return (
      <Box colorPalette="brand">
        <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900" mb={6}>Sepetim</Heading>
        <Box bg="white" border="1px dashed" borderColor="gray.300" borderRadius="xl" px={6} py={12} textAlign="center">
          <Text color="gray.600" mb={4}>Sepetin boş.</Text>
          <Button asChild fontWeight={700} _hover={{ bg: "brand.600" }}><Link to="/isletmeler">İşletmelere göz at</Link></Button>
        </Box>
      </Box>
    );
  }

  const onaylanamaz = gonderiliyor || !adresId || minEksik || isletmeAcik !== true || kalemler.length === 0;

  return (
    <Box colorPalette="brand">
      <Flex align="flex-end" justify="space-between" gap={4} mb={6} wrap="wrap">
        <Box>
          <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900">Sepetim</Heading>
          <Text color="gray.600" fontSize="sm" mt={1}>
            <Box asChild color="brand.700" fontWeight={600} _hover={{ textDecoration: "underline" }}>
              <Link to={`/isletmeler/${isletmeId}`}>{sepet.isletme_ad}</Link>
            </Box>
            {" "}· ürün eklemek için işletmeye dön
          </Text>
        </Box>
        <Button id="sepet-bosalt" size="sm" variant="ghost" color="red.600" _hover={{ bg: "red.50" }} onClick={sepetiBosalt}>
          Sepeti boşalt
        </Button>
      </Flex>

      <Stack gap={4} mb={4}>
        {notlar.length > 0 && (
          <Bilgi>
            <Text fontWeight={700} mb={1}>Sepetin güncellendi</Text>
            {notlar.map((n) => <Text key={n}>{n}</Text>)}
          </Bilgi>
        )}
        {isletmeAcik === false && (
          <Mesaj tip="hata">Bu işletme şu an sipariş almıyor. Sepetini boşaltıp başka bir işletmeden sipariş verebilirsin.</Mesaj>
        )}
        {hata && <Mesaj tip="hata">{hata}</Mesaj>}
      </Stack>

      <Flex gap={6} direction={{ base: "column", lg: "row" }} align="flex-start">
        {/* Kalemler */}
        <Kart flex="3" w="full" p={0}>
          {kalemler.map((k, i) => (
            <Box key={k.urun_id} data-sepet-urun={k.urun_id}>
              {i > 0 && <Separator borderColor="gray.100" />}
              <Flex px={{ base: 4, md: 5 }} py={4} gap={3} align="center" wrap={{ base: "wrap", sm: "nowrap" }}>
                <Box flex="1" minW="10rem">
                  <Text fontWeight={600} color="gray.900">{k.ad}</Text>
                  <Text fontSize="sm" color="gray.500">{paraGoster(k.birim_fiyat)}</Text>
                </Box>
                <AdetSecici adet={k.adet} max={k.stok} ad={k.ad} onChange={(adet) => adetAyarla(k.urun_id, adet)} />
                {/* Dar ekranda alt satıra iner; ml="auto" ile sağa yaslanır */}
                <Text fontWeight={700} color="gray.900" minW="6rem" textAlign="right" ml={{ base: "auto", sm: 0 }}>
                  {kurusGoster(kurusa(k.birim_fiyat) * k.adet)}
                </Text>
                <Button size="xs" variant="ghost" color="gray.500" _hover={{ color: "red.600", bg: "red.50" }}
                  onClick={() => adetAyarla(k.urun_id, 0)} aria-label={`${k.ad} sepetten çıkar`}>
                  Kaldır
                </Button>
              </Flex>
            </Box>
          ))}
        </Kart>

        {/* Özet ve onay */}
        <Stack flex="2" w="full" gap={4} position={{ lg: "sticky" }} top={{ lg: 4 }}>
          <Kart>
            <Stack gap={3}>
              <Heading as="h2" fontSize="md" fontWeight={700} color="gray.900">Kupon</Heading>
              {kupon ? (
                <Flex justify="space-between" align="center" bg="green.50" borderRadius="md" px={3} py={2}>
                  <Text fontSize="sm" color="green.800" id="kupon-uygulandi">
                    <b>{kupon.kod}</b> uygulandı (%{Number(kupon.indirim_orani).toLocaleString("tr-TR")})
                  </Text>
                  <Button size="xs" variant="ghost" color="gray.600" onClick={() => { setKupon(null); setKuponMesaj(""); }}>
                    Kaldır
                  </Button>
                </Flex>
              ) : (
                <Flex as="form" onSubmit={kuponUygula} gap={2}>
                  <Input
                    id="kupon-kod"
                    size="sm"
                    bg="white"
                    borderColor="gray.300"
                    color="gray.900"
                    placeholder="Kupon kodu"
                    maxLength={20}
                    value={kuponGirdi}
                    onChange={(e) => setKuponGirdi(e.target.value)}
                  />
                  <Button id="kupon-uygula" type="submit" size="sm" variant="outline" loading={kuponYukleniyor} flexShrink={0}>
                    Uygula
                  </Button>
                </Flex>
              )}
              {kuponMesaj && <Text fontSize="sm" color="#9F1239" id="kupon-mesaj">{kuponMesaj}</Text>}
            </Stack>
          </Kart>

          <Kart>
            <Stack gap={4}>
              <Heading as="h2" fontSize="md" fontWeight={700} color="gray.900">Teslimat adresi</Heading>
              {adresler === null ? (
                <Spinner color="brand.500" size="sm" />
              ) : adresler.length === 0 ? (
                <Text fontSize="sm" color="gray.700">
                  Kayıtlı adresin yok.{" "}
                  <Box asChild color="brand.700" fontWeight={600}><Link to="/adreslerim">Adres ekle</Link></Box>
                </Text>
              ) : (
                <RadioCard.Root value={adresId} onValueChange={(e) => setAdresId(e.value)} size="sm" id="adres-secimi">
                  <Stack gap={2}>
                    {adresler.map((a) => (
                      <RadioCard.Item key={a.adres_id} value={String(a.adres_id)} bg="white">
                        <RadioCard.ItemHiddenInput />
                        <RadioCard.ItemControl>
                          <RadioCard.ItemContent>
                            <RadioCard.ItemText color="gray.900">{a.baslik || "Adres"}</RadioCard.ItemText>
                            <RadioCard.ItemDescription color="gray.600">
                              {a.acik_adres}, {a.ilce} / {a.il}
                            </RadioCard.ItemDescription>
                          </RadioCard.ItemContent>
                          <RadioCard.ItemIndicator />
                        </RadioCard.ItemControl>
                      </RadioCard.Item>
                    ))}
                  </Stack>
                </RadioCard.Root>
              )}

              <Heading as="h2" fontSize="md" fontWeight={700} color="gray.900">Ödeme yöntemi</Heading>
              <RadioCard.Root value={odeme} onValueChange={(e) => setOdeme(e.value)} size="sm" id="odeme-secimi">
                <Stack gap={2}>
                  {[
                    ["KREDI_KARTI", "Kredi kartı", "Ders demosu: ödeme simüle edilir, kart bilgisi istenmez."],
                    ["NAKIT", "Kapıda nakit", "Teslimatta kuryeye ödersin."],
                  ].map(([deger, etiket, aciklama]) => (
                    <RadioCard.Item key={deger} value={deger} bg="white">
                      <RadioCard.ItemHiddenInput />
                      <RadioCard.ItemControl>
                        <RadioCard.ItemContent>
                          <RadioCard.ItemText color="gray.900">{etiket}</RadioCard.ItemText>
                          <RadioCard.ItemDescription color="gray.600">{aciklama}</RadioCard.ItemDescription>
                        </RadioCard.ItemContent>
                        <RadioCard.ItemIndicator />
                      </RadioCard.ItemControl>
                    </RadioCard.Item>
                  ))}
                </Stack>
              </RadioCard.Root>

              <Separator borderColor="gray.200" />

              <Stack gap={1} id="sepet-tutarlar">
                <TutarSatiri etiket="Ara toplam" deger={kurusGoster(araKurus)} />
                {kupon && <TutarSatiri etiket={`Kupon (${kupon.kod})`} deger={`−${kurusGoster(indirimKurus)}`} renk="green.700" />}
                <TutarSatiri etiket="Toplam" deger={kurusGoster(araKurus - indirimKurus)} kalin />
              </Stack>

              {minEksik && (
                <Bilgi>
                  Bu işletmede minimum sepet tutarı {kurusGoster(minKurus)}. {kurusGoster(minKurus - araKurus)} daha ekle.
                </Bilgi>
              )}

              <Button
                id="siparis-onayla"
                size="lg"
                fontWeight={700}
                _hover={{ bg: "brand.600" }}
                loading={gonderiliyor}
                disabled={onaylanamaz}
                onClick={onayla}
              >
                Siparişi onayla · {kurusGoster(araKurus - indirimKurus)}
              </Button>
            </Stack>
          </Kart>
        </Stack>
      </Flex>
    </Box>
  );
}
