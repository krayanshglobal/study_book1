import React, { useEffect, useState } from "react";
import { LOGO_URL_EXPORT } from "@/components/Logo";
import { Link } from "react-router-dom";
import api from "@/lib/api";
import { useAuth } from "@/contexts/AuthContext";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { motion } from "framer-motion";
import { Calendar, Trophy, Users, Video, ArrowUpRight, Sparkles, TrendingUp, Bell, Clock, ArrowRight, Ruler, GraduationCap, Copy, Check, ChevronLeft, ChevronRight, Flame, BookOpen } from "lucide-react";
import { toast } from "sonner";

function timeUntil(t) {
  const now = new Date();
  const start = new Date(`${t.scheduled_date}T${t.start_time}:00+05:30`);
  let end = new Date(`${t.scheduled_date}T${t.end_time}:00+05:30`);
  if (end <= start) {
    end.setDate(end.getDate() + 1);
  }
  return { start, end, now, msToStart: start - now, msToEnd: end - now };
}
function fmtCountdown(ms) {
  if (ms <= 0) return "starts now";
  const s = Math.floor(ms / 1000);
  const d = Math.floor(s / 86400);
  const h = Math.floor((s % 86400) / 3600);
  const m = Math.floor((s % 3600) / 60);
  if (d > 0) return `in ${d}d ${h}h`;
  if (h > 0) return `in ${h}h ${m}m`;
  return `in ${m}m`;
}

function StatCard({ icon: Icon, label, value, tone = "blue" }) {
  const toneMap = {
    blue: "text-[#2563EB]",
    violet: "text-[#7C3AED]",
    navy: "text-[#0F1B4C]",
  };
  return (
    <Card className="p-6 rounded-2xl border-slate-200 shadow-none hover:shadow-[0_16px_36px_-24px_rgba(15,27,76,0.35)] transition-shadow">
      <div className="flex items-start justify-between">
        <div>
          <div className="text-xs tracking-[0.22em] uppercase text-[#64748B] font-semibold">{label}</div>
          <div className="mt-2 font-serif text-3xl text-[#0F1B4C] font-semibold">{value}</div>
        </div>
        <div className={`w-10 h-10 rounded-xl grid place-items-center bg-slate-50 ${toneMap[tone]}`}>
          <Icon size={20} />
        </div>
      </div>
    </Card>
  );
}

const bannerConfigs = [
  // Slide 1: Creamy Gold & Red — now FIRST
  {
    theme: "creamy",
    gradient: "linear-gradient(135deg, #FFFBEB 0%, #FEF3C7 50%, #FDE68A 100%)",
    layoutClass: "flex-col md:flex-row",
    textColor: "text-slate-900",
    shapes: (
      <>
        <div className="absolute -right-10 -top-10 w-48 h-48 rounded-full bg-orange-400/10 blur-2xl pointer-events-none" />
        <div className="absolute -left-20 -bottom-20 w-64 h-64 rounded-full bg-rose-500/10 blur-3xl pointer-events-none" />
      </>
    ),
    renderContent: (p) => (
      <div className="flex-1 space-y-3 z-10 text-left text-slate-900">
        <h2 className="font-serif text-2xl md:text-3xl font-extrabold tracking-tight text-red-600">
          {p.title || "Get upto 80% Off"}
        </h2>
        <p className="text-sm text-[#0F1B4C] leading-relaxed font-extrabold">{p.subtitle || "Unlock all Videos, Tests & Notes"}</p>
        {p.code ? (
          <div className="text-xs text-slate-900 font-semibold bg-white/40 px-3 py-1 rounded-full border border-red-500/20 inline-block">
            Use Code: <span className="font-mono text-red-600 font-bold">{p.code}</span>
          </div>
        ) : null}
        <div className="pt-2">
          <Link to={p.link_url || "/pricing"}>
            <Button className="rounded-md bg-[#0F1B4C] hover:bg-slate-800 text-white font-extrabold px-6 py-2 h-auto text-xs transition-transform hover:scale-105 shadow-md border-0">
              Join Now
            </Button>
          </Link>
        </div>
      </div>
    ),
    renderRight: () => (
      <div className="hidden md:flex flex-col items-center justify-center shrink-0 w-32 h-24 bg-red-600 border border-red-700 rounded-xl p-3 text-center shadow-lg transform -rotate-3 z-10 text-white">
        <div className="text-[9px] uppercase tracking-widest text-amber-200 font-bold">C Maths Infinity</div>
        <div className="font-serif text-sm font-extrabold mt-0.5 tracking-tight">LAUNCH</div>
        <div className="text-[9px] uppercase font-bold text-white bg-black/20 px-2 py-0.5 rounded mt-1.5">OFFER</div>
      </div>
    )
  },
  // Slide 2: Geometric Outline Theme
  {
    theme: "geometric",
    gradient: "linear-gradient(135deg, #1E3A8A 0%, #0D9488 100%)",
    layoutClass: "flex-col md:flex-row",
    textColor: "text-white",
    shapes: (
      <>
        <div className="absolute -left-10 -top-10 w-56 h-56 rounded-full bg-emerald-400/10 blur-3xl pointer-events-none" />
        <div className="absolute -right-20 -bottom-20 w-44 h-44 rounded-full bg-teal-300/10 blur-2xl pointer-events-none" />
      </>
    ),
    renderContent: (p) => (
      <div className="flex-1 space-y-3 z-10 text-left">
        <h2 className="font-serif text-2xl md:text-3xl font-extrabold tracking-tight text-[#FBBF24]">
          {p.title || "₹200 off for New Users"}
        </h2>
        <p className="text-sm text-slate-100 leading-relaxed font-semibold">{p.subtitle}</p>
        {p.code ? (
          <div className="text-xs text-white/95 font-semibold bg-white/10 px-3 py-1 rounded-full border border-yellow-500/20 inline-block">
            Use Code: <span className="font-mono text-[#FBBF24] font-bold">{p.code}</span>
          </div>
        ) : null}
        <div className="pt-2">
          <Link to={p.link_url || "/pricing"}>
            <Button className="rounded-md bg-[#FBBF24] hover:bg-yellow-500 text-slate-900 font-extrabold px-6 py-2 h-auto text-xs uppercase tracking-wider transition-transform hover:scale-105 shadow-md border-0">
              JOIN NOW
            </Button>
          </Link>
        </div>
      </div>
    ),
    renderRight: () => (
      <div className="hidden md:block relative shrink-0 z-10">
        <div className="absolute -left-9 top-[35%] w-0 h-0 border-l-[9px] border-l-transparent border-r-[9px] border-r-transparent border-b-[16px] border-b-yellow-400/35 transform rotate-12 pointer-events-none" />
        <div className="absolute -right-5 bottom-[20%] w-0 h-0 border-l-[11px] border-l-transparent border-r-[11px] border-r-transparent border-b-[18px] border-b-white/25 transform -rotate-45 pointer-events-none" />
        <div className="flex flex-col items-center justify-center w-28 h-28 bg-[#1E3A8A]/50 border-2 border-[#FBBF24] rounded-2xl p-4 text-[#FBBF24] text-center shadow-xl transform rotate-6">
          <div className="font-serif text-xs font-bold text-[#FBBF24]">C Maths</div>
          <div className="text-xs font-bold text-white uppercase tracking-wider mt-0.5">Infinity</div>
          <div className="text-[8px] text-yellow-300 mt-1.5 uppercase font-semibold tracking-wider">*Limited Offer</div>
        </div>
      </div>
    )
  },
  // Slide 3: Astro Starry Space theme
  {
    theme: "astro",
    gradient: "radial-gradient(circle, rgba(255,255,255,0.08) 1px, transparent 1px) 0 0/18px 18px, linear-gradient(135deg, #020617 0%, #0F172A 50%, #1E293B 100%)",
    layoutClass: "flex-col md:flex-row",
    textColor: "text-white",
    shapes: (
      <>
        <div className="absolute -right-10 -top-10 w-60 h-60 rounded-full bg-white/5 blur-3xl pointer-events-none" />
        <div className="absolute -left-20 -bottom-20 w-44 h-44 rounded-full bg-purple500/10 blur-2xl pointer-events-none" />
      </>
    ),
    renderContent: (p, user) => (
      <div className="flex-1 space-y-3.5 z-10 text-left">
        <h2 className="font-serif text-2xl md:text-3xl font-extrabold tracking-tight text-[#FBBF24]">
          {p.title || `Get ₹500 off on Grade ${user?.class_level || "8"} package today`}
        </h2>
        <p className="text-sm text-slate-200 leading-relaxed font-semibold">{p.subtitle}</p>
        {p.code ? (
          <div className="text-xs text-white/95 font-semibold bg-white/10 px-3 py-1 rounded-full border border-yellow-500/20 inline-block">
            Use Code: <span className="font-mono text-[#FBBF24] font-bold">{p.code}</span>
          </div>
        ) : null}
        <div className="flex items-center gap-3 pt-2">
          <Link to={p.link_url || "/pricing"}>
            <Button className="rounded-md bg-[#FBBF24] hover:bg-yellow-500 text-slate-900 font-extrabold px-5 py-2 h-auto text-xs transition-transform hover:scale-105 shadow-md border-0">
              View Plans
            </Button>
          </Link>
        </div>
      </div>
    ),
    renderRight: () => (
      <div className="hidden md:flex items-center justify-center shrink-0 w-24 h-24 bg-white rounded-full shadow-lg z-10 border border-slate-100/10">
        <GraduationCap size={44} className="text-yellow-500" />
      </div>
    )
  },
];

export default function StudentDashboard() {
  const { user, refresh } = useAuth();
  const [upcoming, setUpcoming] = useState([]);
  const [lb, setLb] = useState([]);
  const [refs, setRefs] = useState(null);
  const [announcements, setAnn] = useState([]);
  const [tick, setTick] = useState(0);

  // Promos state
  const [promos, setPromos] = useState([]);
  const [promoTimes, setPromoTimes] = useState({});
  const [activePromoIndex, setActivePromoIndex] = useState(0);

  // Announcements state
  const [activeAnnIndex, setActiveAnnIndex] = useState(0);

  // Daily practice state
  const [dailyPractice, setDailyPractice] = useState(null);

  // Referral copy state
  const [copied, setCopied] = useState(false);
  const handleCopyCode = () => {
    if (!refs?.referral_code) return;
    navigator.clipboard.writeText(refs.referral_code);
    setCopied(true);
    toast.success("Referral code copied!");
    setTimeout(() => setCopied(false), 2000);
  };

  // Auto-play timer for dynamic moving banners
  useEffect(() => {
    setActivePromoIndex((current) => promos.length ? Math.min(current, promos.length - 1) : 0);
    if (promos.length <= 1) return;
    const timer = setInterval(() => {
      setActivePromoIndex((prev) => (prev + 1) % promos.length);
    }, 5000);
    return () => clearInterval(timer);
  }, [promos.length]);

  // Auto-play timer for dynamic moving announcements
  useEffect(() => {
    setActiveAnnIndex((current) => announcements.length ? Math.min(current, announcements.length - 1) : 0);
    if (announcements.length <= 1) return;
    const timer = setInterval(() => {
      setActiveAnnIndex((prev) => (prev + 1) % announcements.length);
    }, 6000);
    return () => clearInterval(timer);
  }, [announcements.length]);

  useEffect(() => {
    const t = setInterval(() => setTick((x) => x + 1), 30000);
    return () => clearInterval(t);
  }, []);

  // Browser notifications for tests starting within 15 min
  useEffect(() => {
    if (typeof Notification === "undefined") return;
    if (Notification.permission === "default") Notification.requestPermission();
    if (Notification.permission !== "granted") return;
    upcoming.forEach((t) => {
      const { msToStart } = timeUntil(t);
      const key = `notified_${t._id}`;
      if (msToStart > 0 && msToStart < 15 * 60 * 1000 && !sessionStorage.getItem(key)) {
        try {
          new Notification("C Maths — test starting soon", {
            body: `${t.title} starts ${fmtCountdown(msToStart)}`,
            icon: "/c_maths_logo.png",
          });
          sessionStorage.setItem(key, "1");
        } catch {}
      }
    });
  }, [upcoming, tick]);

  useEffect(() => {
    if (refresh) refresh();
  }, [refresh]);

  useEffect(() => {
    (async () => {
      const fetchUpcoming = api.get("/api/tests/upcoming").then((r) => setUpcoming(r.data.items || [])).catch(() => {});
      const fetchLb = api.get("/api/leaderboard", { params: { class_level: user?.class_level, limit: 5 } }).then((r) => setLb(r.data.items || [])).catch(() => {});
      const fetchRefs = api.get("/api/referrals/me").then((r) => setRefs(r.data)).catch(() => {});
      const fetchAnn = api.get("/api/announcements").then((r) => setAnn(r.data.items || [])).catch(() => {});
      const fetchPromos = api.get("/api/promos").then((r) => setPromos(r.data.items || [])).catch(() => {});

      const fetchDaily = api.get("/api/students/daily-practice").then((r) => setDailyPractice(r.data)).catch(() => {});

      await Promise.allSettled([fetchUpcoming, fetchLb, fetchRefs, fetchAnn, fetchPromos, fetchDaily]);
    })();
  }, [user]);

  // Live countdown timer for active promos
  useEffect(() => {
    if (promos.length === 0) return;
    const interval = setInterval(() => {
      const updated = {};
      promos.forEach((p) => {
        const totalMs = (p.countdown_hours || 24) * 3600000;
        const createdAtMs = p.created_at ? new Date(p.created_at).getTime() : Date.now();
        let diff = (createdAtMs + totalMs) - Date.now();
        if (diff <= 0) {
          const elapsed = (Date.now() - createdAtMs) % totalMs;
          diff = totalMs - elapsed;
        }
        const hours = Math.floor(diff / 3600000);
        const mins = Math.floor((diff % 3600000) / 60000);
        const secs = Math.floor((diff % 60000) / 1000);
        updated[p._id] = `${hours}h : ${mins}m : ${secs}s left`;
      });
      setPromoTimes(updated);
    }, 1000);
    return () => clearInterval(interval);
  }, [promos]);

  const myRank = lb.findIndex((x) => x.user_id === user?._id) + 1 || "—";

  // Compute reminder banner for the closest upcoming test starting within 24h
  const soonest = upcoming
    .map((t) => ({ t, ...timeUntil(t) }))
    .filter((x) => x.msToEnd > 0)
    .sort((a, b) => a.msToStart - b.msToStart)[0];
  const showReminder = soonest && soonest.msToStart > 0 && soonest.msToStart < 24 * 60 * 60 * 1000;
  const isLiveNow = soonest && soonest.msToStart <= 0 && soonest.msToEnd > 0;

  const currentPromo = promos[activePromoIndex];

  return (
    <div className="max-w-7xl mx-auto px-6 sm:px-10 py-10">
      <motion.div initial={{ opacity: 0, y: 12 }} animate={{ opacity: 1, y: 0 }}>
        <div className="text-xs tracking-[0.24em] uppercase text-[#2563EB] font-semibold">Welcome</div>
        <h1 className="mt-2 font-serif text-4xl sm:text-5xl text-[#0F1B4C] font-semibold">
          Hey, {user?.name?.split(" ")[0]}.
        </h1>
        <p className="mt-2 text-[#475569]">
          {user?.subscription_active ? "Premium member" : "Free plan"} · Your personalised study space.
        </p>
      </motion.div>

      {/* Alert Banner for Admin Uploaded Daily Questions */}
      {dailyPractice && !dailyPractice.completed && (dailyPractice.questions?.length > 0) && (
        <motion.div
          initial={{ opacity: 0, y: -8 }}
          animate={{ opacity: 1, y: 0 }}
          className="mt-6 p-4 rounded-2xl bg-gradient-to-r from-amber-500 via-orange-500 to-red-500 text-white shadow-lg flex items-center justify-between gap-4 flex-wrap"
        >
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-xl bg-white/20 backdrop-blur-md flex items-center justify-center shrink-0">
              <Flame size={22} className="animate-pulse" />
            </div>
            <div>
              <div className="font-bold text-sm sm:text-base flex items-center gap-2">
                🔥 New Daily Practice Uploaded by Admin!
                <span className="text-[10px] bg-white text-orange-600 font-extrabold uppercase px-2 py-0.5 rounded-full">
                  24h Only
                </span>
              </div>
              <p className="text-xs text-orange-100 mt-0.5">
                {dailyPractice.attempted_ids?.length ?? 0} / {dailyPractice.total ?? 10} questions answered today. Solve now before 24-hour expiration!
              </p>
            </div>
          </div>
          <Link to="/questions?mode=daily">
            <Button className="rounded-full bg-white text-orange-600 hover:bg-orange-50 font-extrabold text-xs px-5 py-2 shadow-md shrink-0">
              Solve Daily Questions <ArrowRight size={14} className="ml-1" />
            </Button>
          </Link>
        </motion.div>
      )}

      {/* Promos Banner Slider Section */}
      {promos.length > 0 && (
        <motion.div
          initial={{ opacity: 0, scale: 0.98 }}
          animate={{ opacity: 1, scale: 1 }}
          className="mt-8 relative overflow-hidden w-full"
        >
          {/* Prev / Next nav buttons */}
          {promos.length > 1 && (
            <>
              <button
                type="button"
                onClick={() => setActivePromoIndex((prev) => (prev - 1 + promos.length) % promos.length)}
                className="absolute left-3 top-1/2 -translate-y-1/2 z-30 w-9 h-9 rounded-full bg-[#0F1B4C]/50 hover:bg-[#0F1B4C] backdrop-blur-md border border-white/30 shadow-xl flex items-center justify-center text-white transition-all hover:scale-110"
                aria-label="Previous banner"
              >
                <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
              </button>
              <button
                type="button"
                onClick={() => setActivePromoIndex((prev) => (prev + 1) % promos.length)}
                className="absolute right-3 top-1/2 -translate-y-1/2 z-30 w-9 h-9 rounded-full bg-[#0F1B4C]/50 hover:bg-[#0F1B4C] backdrop-blur-md border border-white/30 shadow-xl flex items-center justify-center text-white transition-all hover:scale-110"
                aria-label="Next banner"
              >
                <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round"><polyline points="9 18 15 12 9 6"/></svg>
              </button>
            </>
          )}

          {/* Sliding inner container */}
          <div
            className="flex transition-transform duration-500 ease-in-out w-full"
            style={{ transform: `translateX(-${activePromoIndex * 100}%)` }}
          >
            {promos.map((p, idx) => {
              const cfg = bannerConfigs[idx % bannerConfigs.length];
              return (
                <div key={p._id} className="w-full flex-shrink-0 flex flex-col">
                  {/* The Banner Card */}
                  <div
                    className={`rounded-3xl p-8 sm:px-12 pb-11 flex justify-between items-start md:items-center gap-6 relative overflow-hidden shadow-xl min-h-[220px] md:h-[220px] ${cfg.textColor} ${cfg.layoutClass}`}
                    style={{ background: cfg.gradient }}
                  >
                    {cfg.shapes}
                    {cfg.renderContent(p, user)}
                    {/* If banner has a custom image or PDF, render appropriate preview */}
                    {p.image_url ? (
                      p.image_url.includes("application/pdf") || p.image_url.endsWith(".pdf") ? (
                        <a
                          href={p.image_url}
                          target="_blank"
                          rel="noreferrer"
                          className="hidden md:flex flex-col items-center justify-center shrink-0 z-10 w-44 h-36 rounded-2xl bg-white/20 hover:bg-white/30 backdrop-blur-md border border-white/40 text-white p-3 text-center transition-transform hover:scale-105"
                        >
                          <span className="font-mono text-xs font-bold bg-red-600 px-2 py-0.5 rounded shadow-sm">PDF</span>
                          <span className="text-xs mt-2 font-semibold underline leading-tight">View Attachment</span>
                        </a>
                      ) : (
                        <div className="hidden md:flex shrink-0 z-10 items-center justify-center w-44 h-36 rounded-2xl overflow-hidden shadow-2xl border-2 border-white/40 bg-white/10">
                          <img src={p.image_url} alt={p.title} className="w-full h-full object-cover" />
                        </div>
                      )
                    ) : (
                      cfg.renderRight()
                    )}

                    {/* Dot navigation */}
                    {promos.length > 1 && (
                      <div className="absolute bottom-3 left-1/2 -translate-x-1/2 flex gap-1.5 z-20">
                        {promos.map((_, i) => (
                          <button
                            key={i}
                            type="button"
                            onClick={() => setActivePromoIndex(i)}
                            className={`w-2 h-2 rounded-full transition-all ${
                              activePromoIndex === i ? "bg-white w-4" : "bg-white/40"
                            }`}
                          />
                        ))}
                      </div>
                    )}
                  </div>

                  {/* Countdown Timer */}
                  <div className="mt-3 text-center text-xs sm:text-sm font-semibold">
                    <span className="font-mono text-amber-900 font-bold bg-amber-50 px-4 py-1.5 rounded-full border border-amber-300 inline-flex items-center gap-1.5 shadow-sm">
                      ⏱️ Offer ends in: <span className="text-red-600 font-extrabold">{promoTimes[p._id] || `${p.countdown_hours || 24}h : 00m : 00s left`}</span>
                    </span>
                  </div>
                </div>
              );
            })}
          </div>
        </motion.div>
      )}

      {/* Announcements — Side-by-side moving slider with navigation buttons */}
      {announcements.length > 0 && (
        <div className="mt-6 relative group">
          <div className="flex items-center justify-between gap-3 bg-[#0F1B4C] border border-[#0F1B4C] rounded-2xl px-5 py-3 shadow-md">
            <button
              onClick={() => setActiveAnnIndex((prev) => (prev === 0 ? announcements.length - 1 : prev - 1))}
              className="w-8 h-8 rounded-full bg-white/15 hover:bg-white/25 text-white grid place-items-center shrink-0 transition-colors cursor-pointer"
              title="Previous Announcement"
            >
              <ChevronLeft size={16} />
            </button>

            <div className="flex-1 min-w-0 flex items-center gap-3 overflow-hidden">
              {announcements[activeAnnIndex]?.image_url && (
                <img
                  src={announcements[activeAnnIndex].image_url.startsWith("/api/") ? `${process.env.REACT_APP_BACKEND_URL || "http://localhost:8000"}${announcements[activeAnnIndex].image_url}` : announcements[activeAnnIndex].image_url}
                  alt=""
                  className="w-14 h-12 rounded-lg object-cover border border-white/20 shrink-0"
                />
              )}
              <div className="w-7 h-7 rounded-lg grid place-items-center bg-white/10 text-white shrink-0">
                <Bell size={14} className="animate-pulse" />
              </div>
              <div className="flex-1 min-w-0">
                <div className="flex items-center gap-2">
                  <span className="text-[10px] uppercase font-bold tracking-wider text-[#A78BFA] bg-white/10 px-2 py-0.5 rounded-full">
                    Announcement ({activeAnnIndex + 1}/{announcements.length})
                  </span>
                  <span className="text-[10px] text-white/50">
                    {new Date(announcements[activeAnnIndex]?.created_at).toLocaleDateString("en-IN", { day: "numeric", month: "short" })}
                  </span>
                </div>
                <div className="font-semibold text-sm text-white truncate mt-0.5">
                  {announcements[activeAnnIndex]?.title}
                </div>
                {announcements[activeAnnIndex]?.body && (
                  <p className="text-xs text-white/80 line-clamp-2 mt-0.5 leading-snug">
                    {announcements[activeAnnIndex]?.body}
                  </p>
                )}
              </div>
            </div>

            <button
              onClick={() => setActiveAnnIndex((prev) => (prev + 1) % announcements.length)}
              className="w-8 h-8 rounded-full bg-white/15 hover:bg-white/25 text-white grid place-items-center shrink-0 transition-colors cursor-pointer"
              title="Next Announcement"
            >
              <ChevronRight size={16} />
            </button>
          </div>
        </div>
      )}

      <div className="grid grid-cols-1 md:grid-cols-2 gap-5 mt-8">
        {/* Left Card: Test Status */}
        {isLiveNow || showReminder ? (
          <motion.div
            initial={{ opacity: 0, y: 8 }}
            animate={{ opacity: 1, y: 0 }}
            className={`rounded-3xl p-6 border flex flex-col justify-between h-44 shadow-sm hover:shadow-md transition-shadow ${
              isLiveNow ? "bg-[#7C3AED]/5 border-[#7C3AED]/20" : "bg-[#2563EB]/5 border-[#2563EB]/20"
            }`}
            data-testid="test-reminder-banner"
          >
            <div className="flex items-start gap-4">
              <div className={`w-12 h-12 rounded-2xl grid place-items-center shrink-0 ${isLiveNow ? "bg-[#7C3AED] text-white" : "bg-[#2563EB]/10 text-[#2563EB]"}`}>
                {isLiveNow ? <Clock size={22} className="animate-pulse" /> : <Bell size={22} />}
              </div>
              <div>
                <div className={`text-xs tracking-widest uppercase font-semibold ${isLiveNow ? "text-[#7C3AED]" : "text-[#2563EB]"}`}>
                  {isLiveNow ? "Test is live" : "Upcoming test"}
                </div>
                <div className="font-serif text-lg text-[#0F1B4C] font-semibold mt-1 line-clamp-1">
                  {soonest.t.title}
                </div>
                <div className="text-xs text-[#64748B] mt-0.5 font-medium">
                  {isLiveNow ? `Ends ${fmtCountdown(soonest.msToEnd)}` : `Starts ${fmtCountdown(soonest.msToStart)}`}
                </div>
              </div>
            </div>
            <div className="flex justify-end pt-2">
              <Link to={isLiveNow ? `/tests/${soonest.t._id}/live` : "/tests"}>
                <Button className={`rounded-full px-5 py-1.5 h-auto text-xs font-bold ${isLiveNow ? "bg-[#7C3AED] hover:bg-[#6D28D9]" : "bg-[#0F1B4C] hover:bg-[#2563EB]"}`} data-testid="reminder-cta-btn">
                  {isLiveNow ? "Start now" : "View details"}
                </Button>
              </Link>
            </div>
          </motion.div>
        ) : (
          <motion.div
            initial={{ opacity: 0, y: 8 }}
            animate={{ opacity: 1, y: 0 }}
            className="rounded-3xl p-6 border border-slate-200 bg-slate-50/50 flex flex-col justify-between h-44 shadow-sm hover:shadow-md transition-shadow"
          >
            <div className="flex items-start gap-4">
              <div className="w-12 h-12 rounded-2xl grid place-items-center bg-slate-100 text-slate-500 shrink-0">
                <Calendar size={22} />
              </div>
              <div>
                <div className="text-xs tracking-widest uppercase font-semibold text-slate-500">
                  Test Schedule
                </div>
                <div className="font-serif text-lg text-[#0F1B4C] font-semibold mt-1">
                  No active tests
                </div>
                <div className="text-xs text-[#64748B] mt-0.5 font-medium">
                  All caught up! No Consistency League tests scheduled today.
                </div>
              </div>
            </div>
            <div className="flex justify-end pt-2">
              <Link to="/tests">
                <Button variant="outline" className="rounded-full px-5 py-1.5 h-auto text-xs font-bold border-slate-300 text-[#0F1B4C]">
                  View Schedule
                </Button>
              </Link>
            </div>
          </motion.div>
        )}

        {/* Right Card: Daily Practice Widget */}
        <motion.div
          initial={{ opacity: 0, y: 8 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ delay: 0.1 }}
          className="rounded-3xl p-6 border border-amber-500/20 bg-gradient-to-br from-amber-50 to-orange-50 flex flex-col justify-between shadow-sm hover:shadow-md transition-shadow"
        >
          <div className="flex items-start justify-between gap-3">
            <div className="flex items-start gap-3">
              <div className="w-12 h-12 rounded-2xl grid place-items-center bg-amber-100 text-amber-600 shrink-0">
                <Flame size={22} />
              </div>
              <div>
                <div className="text-xs tracking-widest uppercase font-semibold text-amber-600">Daily Practice</div>
                <div className="font-serif text-lg text-[#0F1B4C] font-semibold mt-0.5">
                  {dailyPractice?.total === 0
                    ? "No daily questions today"
                    : dailyPractice?.completed
                    ? "All done today! ✅"
                    : "Today's Daily Practice"}
                </div>
                <div className="text-xs text-[#64748B] mt-0.5 font-medium">
                  {dailyPractice
                    ? dailyPractice.total === 0
                      ? "Admin hasn't uploaded 24h daily practice today"
                      : `${dailyPractice.attempted_ids?.length ?? 0} / ${dailyPractice.total} answered`
                    : "Loading…"}
                </div>
              </div>
            </div>
            {(dailyPractice?.streak ?? 0) > 0 && (
              <div className="flex items-center gap-1 bg-amber-500/15 text-amber-700 rounded-full px-2.5 py-1 text-xs font-bold shrink-0">
                <Flame size={12} /> {dailyPractice.streak}d
              </div>
            )}
          </div>

          {/* Progress bar */}
          <div className="mt-3">
            <div className="w-full h-2 bg-amber-100 rounded-full overflow-hidden">
              <div
                className="h-full bg-gradient-to-r from-amber-400 to-orange-500 rounded-full transition-all duration-700"
                style={{ width: `${dailyPractice && dailyPractice.total > 0 ? Math.round(((dailyPractice.attempted_ids?.length ?? 0) / dailyPractice.total) * 100) : 0}%` }}
              />
            </div>
          </div>

          <div className="flex justify-end pt-2">
            <Link to="/questions?mode=daily">
              <Button className="rounded-full px-5 py-1.5 h-auto text-xs font-bold bg-[#0F1B4C] hover:bg-amber-600 text-white">
                <BookOpen size={12} className="mr-1" />
                {dailyPractice?.completed ? "Review" : "Practice Now"}
              </Button>
            </Link>
          </div>
        </motion.div>
      </div>

      <div className="mt-8 grid sm:grid-cols-2 gap-4">
        <StatCard icon={Users} label="Referrals" value={refs?.count ?? 0} tone="navy" />

        {/* Referral code card */}
        <Card className="p-6 rounded-2xl border-slate-200 shadow-none hover:shadow-[0_16px_36px_-24px_rgba(15,27,76,0.35)] transition-shadow flex flex-col justify-between gap-4">
          <div className="flex items-start justify-between">
            <div>
              <div className="text-xs tracking-[0.22em] uppercase text-[#64748B] font-semibold">Referral code</div>
              <div className="mt-2 font-mono text-3xl text-[#0F1B4C] font-semibold tracking-widest">
                {refs?.referral_code || "—"}
              </div>
            </div>
            <div className="w-10 h-10 rounded-xl grid place-items-center bg-slate-50 text-[#7C3AED] shrink-0">
              <Sparkles size={20} />
            </div>
          </div>
          {refs?.referral_code && (
            <div className="flex justify-end">
              <button
                type="button"
                onClick={handleCopyCode}
                className="flex items-center gap-1.5 text-xs font-bold px-3 py-1.5 rounded-lg border border-slate-200 hover:bg-[#2563EB] hover:text-white hover:border-[#2563EB] text-slate-600 bg-white transition-all shadow-sm"
                title="Copy referral code"
              >
                {copied ? <Check size={13} className="text-green-500" /> : <Copy size={13} />}
                {copied ? "Copied!" : "Copy Code"}
              </button>
            </div>
          )}
        </Card>
      </div>

      <div className="mt-10 grid lg:grid-cols-3 gap-6">
        {/* Upcoming */}
        <div className={`rounded-2xl bg-white border border-slate-200 p-7 ${user?.subscription_active ? "lg:col-span-2" : "lg:col-span-3"}`}>
          <div className="flex items-center justify-between">
            <div>
              <div className="text-xs tracking-[0.22em] uppercase text-[#7C3AED] font-semibold">Upcoming</div>
              <h2 className="mt-1 font-serif text-2xl text-[#0F1B4C]">Your next Consistency League tests</h2>
            </div>
            <Link to="/tests" className="text-sm text-[#2563EB] hover:underline inline-flex items-center gap-1">
              All tests <ArrowUpRight size={14} />
            </Link>
          </div>
          <div className="mt-6 space-y-3">
            {upcoming.slice(0, 3).map((t) => {
              const { start, msToStart, msToEnd } = timeUntil(t);
              const live = msToStart <= 0 && msToEnd > 0;
              const over = msToEnd <= 0;
              return (
                <div key={t._id} className="flex items-center gap-4 p-4 rounded-xl border border-slate-100 hover:border-slate-200 transition-colors">
                  <div className="flex-1">
                    <div className="font-serif text-base text-[#0F1B4C] font-semibold">{t.title}</div>
                    <div className="text-xs text-[#64748B] mt-0.5">
                      {new Date(t.scheduled_date).toLocaleDateString()} · {t.start_time} - {t.end_time} IST
                    </div>
                  </div>
                  {live ? (
                    <span className="text-xs font-bold text-red-500 animate-pulse uppercase">Live</span>
                  ) : over ? (
                    <span className="text-xs text-[#64748B]">Finished</span>
                  ) : (
                    <span className="text-xs bg-slate-100 text-[#334155] px-2.5 py-1 rounded-full font-medium">
                      {fmtCountdown(msToStart)}
                    </span>
                  )}
                </div>
              );
            })}
            {upcoming.length === 0 && (
              <div className="text-center text-[#64748B] py-10">No tests scheduled at the moment. Check back soon!</div>
            )}
          </div>
        </div>

        {/* Leaderboard (Only shown for Premium Users) */}
        {user?.subscription_active && (
          <div className="lg:col-span-1 rounded-2xl bg-white border border-slate-200 p-7">
            <div>
              <div className="text-xs tracking-[0.22em] uppercase text-[#2563EB] font-semibold">Top Performers</div>
              <h2 className="mt-1 font-serif text-2xl text-[#0F1B4C]">Leaderboard</h2>
            </div>
            <div className="mt-6 space-y-4">
              {lb.map((x, i) => (
                <div key={x.user_id} className="flex items-center gap-3">
                  <div className={`w-6 h-6 rounded-full grid place-items-center text-xs font-bold ${
                    i === 0 ? "bg-amber-100 text-amber-700" : i === 1 ? "bg-slate-100 text-slate-700" : "text-[#64748B]"
                  }`}>
                    {i + 1}
                  </div>
                  <div className="flex-1 text-[#0F1B4C] font-medium text-sm truncate">{x.name}</div>
                  <div className="font-mono text-xs text-[#64748B]">{x.total_points} pts</div>
                </div>
              ))}
              {lb.length === 0 && (
                <div className="text-center text-[#64748B] py-10">Leaderboard is empty.</div>
              )}
            </div>
          </div>
        )}
      </div>

    </div>
  );
}
