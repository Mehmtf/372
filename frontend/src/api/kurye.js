import api from "./client.js";

const SAYFA_BOYUTU = 20;

export const kuryeAPI = {
  async durum(signal) {
    const { data } = await api.get("/kurye/durum", { signal });
    return data;
  },
  async durumKaydet(form) {
    const { data } = await api.put("/kurye/durum", form);
    return data;
  },
  async listele(tur, offset, il, ilce, signal) {
    const params = { limit: SAYFA_BOYUTU, offset };
    if (il) params.il = il;
    if (ilce) params.ilce = ilce;
    const { data } = await api.get("/kurye/" + tur, { params, signal });
    return data;
  },
  ustlen: (id) => api.post("/kurye/hazir/" + encodeURIComponent(id) + "/ustlen"),
  async aktif(signal) {
    const { data } = await api.get("/kurye/aktif", { signal });
    return data;
  },
  teslimatiIlerlet: (id, islem) => api.post("/kurye/aktif/" + encodeURIComponent(id) + "/" + islem),
};

export { SAYFA_BOYUTU };
