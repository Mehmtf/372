import api from "./client.js";

// Admin hesap yönetimi (rapor 5.3). Hatalar 409/404 ile { detail: { kod: "EMAIL_KULLANIMDA" } } gelir.
export const adminHesapAPI = {
  // filtre: { rol?, aktif_mi?, arama? }
  listele: (filtre, offset, signal) => api.get("/admin/hesaplar", { params: { ...filtre, limit: 20, offset }, signal }),
  // { rol: "KURYE"|"ADMIN", ad, soyad, email, telefon, sifre, arac_tipi?, plaka?, yetki_seviyesi? }
  olustur: (data) => api.post("/admin/hesaplar", data),
  aktiflik: (id, aktifMi) => api.patch("/admin/hesaplar/" + encodeURIComponent(id) + "/aktiflik", { aktif_mi: aktifMi }),
};
