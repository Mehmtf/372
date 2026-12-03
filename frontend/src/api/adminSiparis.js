import api from "./client.js";

// Admin sipariş yönetimi (rapor 5.3). İşlemler güncel sipariş satırını döner.
// İş kuralı hataları 409 ile { detail: { kod: "KURYE_MUSAIT_DEGIL", ... } } biçiminde gelir.
const yol = (id) => "/admin/siparisler/" + encodeURIComponent(id);

export const adminSiparisAPI = {
  // durum: "AKTIF" | "HAZIRLANIYOR" | "HAZIR" | "YOLDA" | "TESLIM_EDILDI" | "IPTAL"
  listele: (durum, offset, signal) => api.get("/admin/siparisler", { params: { durum, limit: 20, offset }, signal }),
  musaitKuryeler: (signal) => api.get("/admin/musait-kuryeler", { signal }),
  hazirla: (id) => api.post(yol(id) + "/hazir"),
  kuryeAta: (id, kuryeId) => api.post(yol(id) + "/kurye", { kurye_id: kuryeId }),
  iptalEt: (id) => api.post(yol(id) + "/iptal"),
};
