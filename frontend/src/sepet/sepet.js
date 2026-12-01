import { useSyncExternalStore } from "react";
import { getSession } from "../auth/session.js";
import { paraGoster } from "../utils/para.js";

// Sepet (rapor 1.3, 5.2): kalıcı sepet tablosu yoktur; sepet uygulama oturumunda, tarayıcıda
// kullanıcıya özel anahtarla (sepet_<kullanici_id>) tutulur. Sayfa yenilenince kaybolmaz; aynı
// tarayıcıda başka hesapla girilince o hesabın sepeti görünür. Sepete başka yerden dokunulmaz,
// bu dosyadaki fonksiyonlar kullanılır (oturumdaki session.js gibi).
//
// Biçim: { isletme_id, isletme_ad, min_sepet_tutari,
//          kalemler: [{ urun_id, ad, birim_fiyat: "135.50", adet, stok }] }
// Tek işletmeli: bütün kalemler isletme_id'nin ürünleridir. birim_fiyat ve stok, ürün
// eklendiği/sepet son yenilendiği andaki değerlerdir; sipariş onayında sunucu güncel değerle
// karşılaştırır.

const dinleyiciler = new Set();
let onbellek = { anahtar: null, ham: null, deger: null };

function anahtar() {
  const oturum = getSession();
  return oturum ? `sepet_${oturum.kullanici_id}` : null;
}

// useSyncExternalStore aynı veri için aynı nesneyi bekler; ham metin değişmedikçe önbellek döner
export function getSepet() {
  const k = anahtar();
  if (!k) return null;
  const ham = localStorage.getItem(k);
  if (onbellek.anahtar === k && onbellek.ham === ham) return onbellek.deger;
  let deger = null;
  try {
    deger = ham ? JSON.parse(ham) : null;
  } catch {
    deger = null; // bozuk kayıt: boş sepet
  }
  onbellek = { anahtar: k, ham, deger };
  return deger;
}

function yaz(sepet) {
  const k = anahtar();
  if (!k) return;
  if (!sepet || sepet.kalemler.length === 0) localStorage.removeItem(k);
  else localStorage.setItem(k, JSON.stringify(sepet));
  dinleyiciler.forEach((f) => f());
}

function abone(f) {
  dinleyiciler.add(f);
  // Aynı hesap başka sekmede sepeti değiştirirse bu sekme de güncellensin
  const depolama = (e) => { if (e.key === anahtar()) f(); };
  window.addEventListener("storage", depolama);
  return () => {
    dinleyiciler.delete(f);
    window.removeEventListener("storage", depolama);
  };
}

// Bileşenlerde: const sepet = useSepet();  (boşsa null). Sepet değişince bileşen yeniden çizilir.
export function useSepet() {
  return useSyncExternalStore(abone, getSepet);
}

export function sepetAdedi(sepet) {
  return sepet?.kalemler.reduce((toplam, k) => toplam + k.adet, 0) ?? 0;
}

function kalemYap(urun, adet) {
  return { urun_id: urun.urun_id, ad: urun.ad, birim_fiyat: urun.fiyat, adet, stok: urun.stok };
}

function isletmeBilgisi(isletme) {
  return { isletme_id: isletme.isletme_id, isletme_ad: isletme.ad, min_sepet_tutari: isletme.min_sepet_tutari };
}

// Sepete bir adet ekler (stoktan fazlası eklenmez). Sepette başka işletmenin ürünü varsa
// hiçbir şey yapmaz ve { catisma: true, mevcutIsletme } döner: çağıran kullanıcıya sorar.
export function sepeteEkle(isletme, urun) {
  const sepet = getSepet();
  if (sepet && sepet.isletme_id !== isletme.isletme_id) {
    return { catisma: true, mevcutIsletme: sepet.isletme_ad };
  }
  const kalemler = [...(sepet?.kalemler ?? [])];
  const i = kalemler.findIndex((k) => k.urun_id === urun.urun_id);
  if (i === -1) kalemler.push(kalemYap(urun, 1));
  else kalemler[i] = { ...kalemYap(urun, Math.min(kalemler[i].adet + 1, urun.stok)) };
  yaz({ ...isletmeBilgisi(isletme), kalemler });
  return { catisma: false };
}

// Kullanıcı onayladıktan sonra: eski sepet boşaltılır, yeni işletmenin ürünüyle başlar
export function sepetiYenidenBaslat(isletme, urun) {
  yaz({ ...isletmeBilgisi(isletme), kalemler: [kalemYap(urun, 1)] });
}

// Adet 0 veya altına inerse ürün sepetten çıkar; stoktan fazlasına çıkmaz
export function adetAyarla(urunId, adet) {
  const sepet = getSepet();
  if (!sepet) return;
  const kalemler = sepet.kalemler
    .map((k) => (k.urun_id === urunId ? { ...k, adet: Math.min(adet, k.stok) } : k))
    .filter((k) => k.adet > 0);
  yaz({ ...sepet, kalemler });
}

export function sepetiBosalt() {
  yaz(null);
}

// Sepeti sunucudaki güncel işletme bilgisiyle (GET /isletmeler/{id}) eşitler. Satıştan kalkan
// veya tükenen ürün çıkar, adet stoğa indirilir, fiyat güncellenir. Kullanıcıya gösterilecek
// açıklamaları döner (değişiklik yoksa boş dizi).
export function sepetiGuncelle(isletme) {
  const sepet = getSepet();
  if (!sepet) return [];
  const guncel = new Map(isletme.urunler.map((u) => [u.urun_id, u]));
  const notlar = [];
  const kalemler = [];
  for (const k of sepet.kalemler) {
    const u = guncel.get(k.urun_id);
    if (!u) {
      notlar.push(`${k.ad} artık satışta değil; sepetinden çıkarıldı.`);
      continue;
    }
    if (u.stok === 0) {
      notlar.push(`${u.ad} tükendi; sepetinden çıkarıldı.`);
      continue;
    }
    let adet = k.adet;
    if (adet > u.stok) {
      adet = u.stok;
      notlar.push(`${u.ad}: stokta ${u.stok} adet kaldı; adet ${u.stok} yapıldı.`);
    }
    if (u.fiyat !== k.birim_fiyat) {
      notlar.push(`${u.ad} fiyatı ${paraGoster(k.birim_fiyat)} → ${paraGoster(u.fiyat)} oldu.`);
    }
    kalemler.push(kalemYap(u, adet));
  }
  yaz({ ...isletmeBilgisi(isletme), kalemler });
  return notlar;
}
