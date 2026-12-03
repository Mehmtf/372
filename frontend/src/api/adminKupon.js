import api from "./client.js";

// Admin kupon yönetimi (rapor 3.6, 5.3). Para ve oran alanları metin gider ("12.50"): kuruş kaybolmasın.
// Hatalar { detail: { kod: "KUPON_KOD_KULLANIMDA" } } biçiminde gelir.
export const adminKuponAPI = {
  listele: (signal) => api.get("/admin/kuponlar", { signal }),
  // { kod, indirim_orani, min_tutar, son_kullanma_tarihi: "2027-12-31", kullanim_limiti }
  olustur: (data) => api.post("/admin/kuponlar", data),
  // kod değiştirilemez; diğer alanlar
  guncelle: (id, data) => api.put("/admin/kuponlar/" + encodeURIComponent(id), data),
  aktiflik: (id, aktifMi) => api.patch("/admin/kuponlar/" + encodeURIComponent(id) + "/aktif", { aktif_mi: aktifMi }),
};
