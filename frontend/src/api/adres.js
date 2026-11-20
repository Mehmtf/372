import api from "./client.js";

export const adresAPI = {
  list: () => api.get("/adresler"),
  create: (data) => api.post("/adresler", data),
  // Siparişte kullanılmış adreste yanıt yeni kaydın adres_id'sini taşır
  update: (adresId, data) => api.put(`/adresler/${adresId}`, data),
  deactivate: (adresId) => api.patch(`/adresler/${adresId}/pasif`),
};
