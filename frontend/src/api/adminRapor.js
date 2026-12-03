import api from "./client.js";

// Admin raporlar (rapor 5.3, 7.1). Yalnız okuma. Yanıt: { baslangic, bitis, satirlar: [...] }
// tur: "isletme-ciro" | "urun-siralama" | "kurye-performans" | "musteri-harcama" | "kupon-etkinligi"
// params: { baslangic: "2026-01-01", bitis: "2026-12-31", il? }
export const adminRaporAPI = {
  getir: (tur, params, signal) => api.get("/admin/raporlar/" + encodeURIComponent(tur), { params, signal }),
};
