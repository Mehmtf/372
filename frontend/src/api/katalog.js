import api from "./client.js";

// Admin katalog (yalnız ADMIN). Para alanları (fiyat, min_sepet_tutari) metin olarak gelir ve
// gider ("120.50"): JavaScript sayısı (float) kuruşları kaybedebilir, backend Decimal kullanır.
// Değiştiren isteklerin yanıtı kaydın sunucudaki son halidir.

export const isletmeAPI = {
  list: () => api.get("/admin/isletmeler"),
  create: (data) => api.post("/admin/isletmeler", data),
  update: (isletmeId, data) => api.put(`/admin/isletmeler/${isletmeId}`, data),
  setAktif: (isletmeId, aktif_mi) => api.patch(`/admin/isletmeler/${isletmeId}/aktif`, { aktif_mi }),
};

export const kategoriAPI = {
  list: () => api.get("/admin/kategoriler"),
  create: (data) => api.post("/admin/kategoriler", data),
  update: (kategoriId, data) => api.put(`/admin/kategoriler/${kategoriId}`, data),
};

export const urunAPI = {
  list: (isletmeId) => api.get("/admin/urunler", { params: { isletme_id: isletmeId } }),
  create: (data) => api.post("/admin/urunler", data),
  // isletme_id ve stok gönderilmez: işletme değişmez, stok yalnız stok() ile değişir
  update: (urunId, data) => api.put(`/admin/urunler/${urunId}`, data),
  // fark: eklenecek (+) veya düşülecek (-) adet; yanıttaki stok sunucunun hesapladığı değerdir
  stok: (urunId, fark) => api.patch(`/admin/urunler/${urunId}/stok`, { fark }),
  setAktif: (urunId, aktif_mi) => api.patch(`/admin/urunler/${urunId}/aktif`, { aktif_mi }),
};
