import axios from "axios";
import { getToken, clearSession } from "../auth/session.js";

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

// 401 gelince ne yapılacağını AppLayout belirler (React Router'ın navigate'i yalnız
// bileşen içinde kullanılabildiği için buraya dışarıdan verilir).
let onUnauthorized = null;
export function setUnauthorizedHandler(handler) {
  onUnauthorized = handler;
}

// Token ile gönderilmiş bir istek 401 aldıysa oturum artık geçersizdir (süresi doldu,
// imza bozuk ya da hesap pasife alındı): oturum silinir ve login'e gidilir.
// Token'sız istekler (ör. yanlış şifreyle login) 401 alırsa çıkış yapılmaz; o hata sayfada gösterilir.
api.interceptors.response.use(
  (response) => response,
  (error) => {
    if (error.response?.status === 401 && error.config?.headers?.Authorization) {
      clearSession();
      const detail = error.response.data?.detail;
      if (onUnauthorized) onUnauthorized(detail);
      else window.location.replace("/login");
    }
    // Hata yine de çağırana iletilir; sayfa isterse kendi mesajını gösterir
    return Promise.reject(error);
  }
);

export default api;
