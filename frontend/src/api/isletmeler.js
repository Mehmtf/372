import api from "./client.js";

// Müşteri: işletmeler ve ürünler (yalnız MUSTERI; sunucu yalnız aktif kayıtları döner).
export const isletmelerAPI = {
  // filtre: { il, ilce, tur, arama }; boş değerler gönderilmez
  list: (filtre) => {
    const params = Object.fromEntries(Object.entries(filtre).filter(([, deger]) => deger));
    return api.get("/isletmeler", { params });
  },
  detay: (isletmeId) => api.get(`/isletmeler/${isletmeId}`),
};
