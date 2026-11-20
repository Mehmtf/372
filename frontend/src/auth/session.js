import { MENUS } from "../navigation.js";

const TOKEN_KEY = "token";

// JWT payload'u ikinci parçadır (base64url). Türkçe karakterler için UTF-8 olarak çözülür.
function decodePayload(token) {
  const base64 = token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
  const bytes = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
  return JSON.parse(new TextDecoder().decode(bytes));
}

// Geçerli oturum varsa { kullanici_id, ad, rol } döner; yoksa veya süresi dolmuşsa null.
// İmza burada doğrulanmaz (gizli anahtar yalnız backend'de). Bu sadece arayüzün
// neyi göstereceğine karar vermek içindir; asıl yetki kontrolünü backend yapar.
export function getSession() {
  const token = localStorage.getItem(TOKEN_KEY);
  if (!token) return null;
  try {
    const payload = decodePayload(token);
    // exp saniye cinsinden, Date.now() milisaniye
    // Tanınmayan rol de geçersiz sayılır; yoksa yönlendirmeler döngüye girer
    if (!payload.exp || payload.exp * 1000 <= Date.now() || !(payload.rol in MENUS)) {
      clearSession();
      return null;
    }
    return { kullanici_id: Number(payload.sub), ad: payload.ad, rol: payload.rol };
  } catch {
    // Bozuk token: oturum yok sayılır
    clearSession();
    return null;
  }
}

// API isteklerine eklenecek ham token; oturum yoksa veya süresi dolmuşsa null
export function getToken() {
  return getSession() ? localStorage.getItem(TOKEN_KEY) : null;
}

export function saveToken(token) {
  localStorage.setItem(TOKEN_KEY, token);
}

export function clearSession() {
  localStorage.removeItem(TOKEN_KEY);
}
