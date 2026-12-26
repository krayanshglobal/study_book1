import axios from "axios";

const BACKEND_URL = process.env.REACT_APP_BACKEND_URL || "http://localhost:8000";
export const API_BASE = `${BACKEND_URL}/api`;

const api = axios.create({
  baseURL: BACKEND_URL,
  withCredentials: true,
  // Never leave protected routes stuck on their initial loading screen when
  // the hosted API is waking up or a network request has stalled.
  timeout: 30000,
  headers: { "Content-Type": "application/json" },
});

export function formatApiError(err) {
  const d = err?.response?.data?.detail;
  if (d == null) return err?.message || "Something went wrong.";
  if (typeof d === "string") return d;
  if (Array.isArray(d))
    return d.map((e) => (e && typeof e.msg === "string" ? e.msg : JSON.stringify(e))).join(" ");
  if (typeof d === "object" && typeof d.msg === "string") return d.msg;
  return String(d);
}

// Global 401 interceptor: auto-redirect to /login on session expiry.
// We use a lazy import to avoid circular dependency with AuthContext.
api.interceptors.response.use(
  (response) => response,
  (error) => {
    if (error?.response?.status === 401) {
      const requestPath = error?.config?.url || "";
      // Only redirect if not already on an auth page
      const pathname = window.location.pathname;
      const authPaths = ["/login", "/register", "/forgot-password", "/reset-password"];
      // AuthContext owns the initial /me check. Let it finish and render the
      // router's normal <Navigate> instead of reloading during initialization.
      const isSessionCheck = requestPath.endsWith("/api/auth/me");
      if (!isSessionCheck && !authPaths.some((p) => pathname.startsWith(p))) {
        // Clear any stale state and redirect
        window.location.href = "/login";
      }
    }
    return Promise.reject(error);
  }
);

export default api;
