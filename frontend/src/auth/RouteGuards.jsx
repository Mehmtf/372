import { Navigate, Outlet } from "react-router-dom";
import { getSession } from "./session.js";
import { homePath } from "../navigation.js";

// Giriş yapılmamışsa (veya token süresi dolmuşsa) içerdeki sayfalar yerine login'e gönderir
export function RequireAuth() {
  if (!getSession()) return <Navigate to="/login" replace />;
  return <Outlet />;
}

// Rolü listede olmayan kullanıcıyı kendi ana sayfasına gönderir (örn. müşteri /admin/... açarsa)
export function RequireRole({ roles }) {
  const session = getSession();
  if (!session) return <Navigate to="/login" replace />;
  if (!roles.includes(session.rol)) return <Navigate to={homePath(session.rol)} replace />;
  return <Outlet />;
}

// Giriş yapılmışsa login/register yerine kendi ana sayfasına gönderir
export function GuestOnly() {
  const session = getSession();
  if (session) return <Navigate to={homePath(session.rol)} replace />;
  return <Outlet />;
}

// "/" adresi: girişliyse rolünün ana sayfası, değilse login
export function HomeRedirect() {
  const session = getSession();
  return <Navigate to={session ? homePath(session.rol) : "/login"} replace />;
}
