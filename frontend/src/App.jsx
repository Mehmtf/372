import { Routes, Route, Navigate } from "react-router-dom";
import AuthPage from "./pages/AuthPage.jsx";
import PlaceholderPage from "./pages/PlaceholderPage.jsx";
import AdreslerimPage from "./pages/AdreslerimPage.jsx";
import AdminKatalogPage from "./pages/AdminKatalogPage.jsx";
import AdminSiparislerPage from "./pages/AdminSiparislerPage.jsx";
import AdminHesaplarPage from "./pages/AdminHesaplarPage.jsx";
import AdminKuponlarPage from "./pages/AdminKuponlarPage.jsx";
import ProfilimPage from "./pages/ProfilimPage.jsx";
import IsletmelerPage from "./pages/IsletmelerPage.jsx";
import IsletmeDetayPage from "./pages/IsletmeDetayPage.jsx";
import SepetPage from "./pages/SepetPage.jsx";
import SiparislerimPage from "./pages/SiparislerimPage.jsx";
import SiparisDetayPage from "./pages/SiparisDetayPage.jsx";
import KuryeHazirPage from "./pages/kurye/KuryeHazirPage.jsx";
import KuryeAktifPage from "./pages/kurye/KuryeAktifPage.jsx";
import KuryeGecmisPage from "./pages/kurye/KuryeGecmisPage.jsx";
import KuryeDurumPage from "./pages/kurye/KuryeDurumPage.jsx";
import AppLayout from "./layouts/AppLayout.jsx";
import { RequireAuth, RequireRole, GuestOnly, HomeRedirect } from "./auth/RouteGuards.jsx";

function App() {
  return (
    <Routes>
      <Route path="/" element={<HomeRedirect />} />

      {/* Yalnız giriş yapmamış kullanıcılar */}
      <Route element={<GuestOnly />}>
        <Route path="/login" element={<AuthPage mode="login" />} />
        <Route path="/register" element={<AuthPage mode="register" />} />
      </Route>

      {/* Yalnız giriş yapmış kullanıcılar; hepsi ortak üst menüyle gösterilir */}
      <Route element={<RequireAuth />}>
        <Route element={<AppLayout />}>
          {/* Her rol (rapor 5.2: ortak ekran) */}
          <Route path="/profilim" element={<ProfilimPage />} />

          <Route element={<RequireRole roles={["MUSTERI"]} />}>
            <Route path="/isletmeler" element={<IsletmelerPage />} />
            <Route path="/isletmeler/:isletmeId" element={<IsletmeDetayPage />} />
            <Route path="/sepet" element={<SepetPage />} />
            <Route path="/siparislerim" element={<SiparislerimPage />} />
            <Route path="/siparislerim/:siparisId" element={<SiparisDetayPage />} />
            <Route path="/adreslerim" element={<AdreslerimPage />} />
          </Route>

          <Route element={<RequireRole roles={["KURYE"]} />}>
            <Route path="/kurye/hazir" element={<KuryeHazirPage />} />
            <Route path="/kurye/aktif" element={<KuryeAktifPage />} />
            <Route path="/kurye/gecmis" element={<KuryeGecmisPage />} />
            <Route path="/kurye/durum" element={<KuryeDurumPage />} />
          </Route>

          <Route element={<RequireRole roles={["ADMIN"]} />}>
            <Route path="/admin/siparisler" element={<AdminSiparislerPage />} />
            <Route path="/admin/hesaplar" element={<AdminHesaplarPage />} />
            <Route path="/admin/katalog" element={<AdminKatalogPage />} />
            <Route path="/admin/kuponlar" element={<AdminKuponlarPage />} />
            <Route path="/admin/raporlar" element={<PlaceholderPage title="Raporlar" />} />
          </Route>
        </Route>
      </Route>

      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  );
}

export default App;
