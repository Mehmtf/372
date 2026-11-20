import axios from "axios";
import { getToken } from "../auth/session.js";

// Bütün API dosyalarının kullandığı ortak axios örneği. /api, Vite proxy ile backend'e gider.
const api = axios.create({
  baseURL: "/api",
});

// Oturum varsa her isteğe "Authorization: Bearer <token>" başlığı eklenir;
// backend'deki get_current_user bu başlığı okur.
api.interceptors.request.use((config) => {
  const token = getToken();
  if (token) config.headers.Authorization = `Bearer ${token}`;
  return config;
});

export default api;
