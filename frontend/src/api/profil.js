import api from "./client.js";

// Profilim (rapor 5.2): her rol kendi profilini görür ve günceller.
export const profilAPI = {
  getir: (signal) => api.get("/profil", { signal }),
  // { ad, soyad, telefon } -> { profil, access_token }: ad değişince menüdeki ad için yeni token
  guncelle: (data) => api.put("/profil", data),
  // { mevcut_sifre, yeni_sifre } -> 204. Mevcut şifre yanlışsa 400 { detail: { kod: "MEVCUT_SIFRE_YANLIS" } }
  sifreDegistir: (data) => api.put("/profil/sifre", data),
};
