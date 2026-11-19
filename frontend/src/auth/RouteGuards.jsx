import { Navigate, Outlet } from "react-router-dom";
import { getSession } from "./session.js";

// Giriş yapılmamışsa (veya token süresi dolmuşsa) içerdeki sayfalar yerine login'e gönderir
export function RequireAuth() {
  if (!getSession()) return <Navigate to="/login" replace />;
  return <Outlet />;
}

// Giriş yapılmışsa login/register yerine ana sayfaya gönderir
export function GuestOnly() {
  if (getSession()) return <Navigate to="/dashboard" replace />;
  return <Outlet />;
}
