import api from "./client.js";

// Müşteri: sipariş onayı, sipariş takibi ve kupon önizlemesi.
// İş kuralı hataları 409/422 ile { detail: { kod: "STOK_YETERSIZ", ... } } biçiminde gelir.
export const siparisAPI = {
  // { adres_id, isletme_id, odeme_yontem, kupon_kod, kalemler: [{ urun_id, adet, birim_fiyat }] }
  olustur: (data) => api.post("/siparisler", data),
  listele: (offset, signal) => api.get("/siparisler", { params: { limit: 20, offset }, signal }),
  detay: (id, signal) => api.get("/siparisler/" + encodeURIComponent(id), { signal }),
  iptalEt: (id) => api.post("/siparisler/" + encodeURIComponent(id) + "/iptal"),
};

export const kuponAPI = {
  // Yalnız bilgi: kupon hakkı düşmez. araToplam: "185.00" gibi metin
  dogrula: (kod, araToplam) => api.get("/kuponlar/dogrula", { params: { kod, ara_toplam: araToplam } }),
};
