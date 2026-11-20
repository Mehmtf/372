import api from "./client.js";

// İl/ilçe listesi sabit; sayfa her açıldığında yeniden indirilmesin diye bellekte tutulur.
// Hata olursa önbellek temizlenir, bir sonraki çağrı tekrar dener.
let ilIlcePromise = null;

// [{ il: "Adana", ilceler: ["Aladağ", ...] }, ...]  (Türk alfabesi sırasıyla)
export function getIlIlce() {
  if (!ilIlcePromise) {
    ilIlcePromise = api
      .get("/konum/il-ilce")
      .then((res) => res.data)
      .catch((err) => {
        ilIlcePromise = null;
        throw err;
      });
  }
  return ilIlcePromise;
}
