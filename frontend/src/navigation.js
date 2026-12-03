// Rol bazlı menüler (rapor Bölüm 5.2 ve 5.3).
// Her rolün ilk menü öğesi, giriş sonrası açılan ana sayfasıdır.
export const MENUS = {
  MUSTERI: [
    { path: "/isletmeler", label: "İşletmeler" },
    { path: "/sepet", label: "Sepetim" },
    { path: "/siparislerim", label: "Siparişlerim" },
    { path: "/adreslerim", label: "Adreslerim" },
    { path: "/profilim", label: "Profilim" },
  ],
  KURYE: [
    { path: "/kurye/hazir", label: "Hazır siparişler" },
    { path: "/kurye/aktif", label: "Aktif teslimat" },
    { path: "/kurye/gecmis", label: "Geçmiş" },
    { path: "/kurye/durum", label: "Çalışma durumu" },
    { path: "/profilim", label: "Profilim" },
  ],
  ADMIN: [
    { path: "/admin/siparisler", label: "Siparişler" },
    { path: "/admin/hesaplar", label: "Hesaplar" },
    { path: "/admin/katalog", label: "Katalog" },
    { path: "/admin/kuponlar", label: "Kuponlar" },
    { path: "/admin/raporlar", label: "Raporlar" },
    { path: "/profilim", label: "Profilim" },
  ],
};

export function homePath(rol) {
  return MENUS[rol]?.[0].path ?? "/login";
}
