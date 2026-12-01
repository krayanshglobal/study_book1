import React from "react";
import { Link } from "react-router-dom";
import Navbar from "@/components/Navbar";

export default function Layout({ children }) {
  return (
    <div className="min-h-screen bg-[#F8FAFC] text-[#0F1B4C]">
      <Navbar />
      <main>{children}</main>
      <footer className="mt-24 border-t border-[#0F1B4C]/10 bg-white">
        <div className="max-w-7xl mx-auto px-6 py-8 flex flex-col sm:flex-row items-center justify-between gap-3 text-sm text-[#64748B]">
          <div>© {new Date().getFullYear()} C Maths. All rights reserved.</div>
          <div className="flex flex-wrap justify-center gap-x-5 gap-y-2">
            <Link to="/privacy-policy" className="hover:text-[#0F1B4C]">Privacy Policy</Link>
            <Link to="/privacy-policy#account-deletion" className="hover:text-[#0F1B4C]">Account deletion</Link>
            <Link to="/pricing" className="hover:text-[#0F1B4C]">Premium</Link>
            <Link to="/leaderboard" className="hover:text-[#0F1B4C]">Leaderboard</Link>
          </div>
        </div>
      </footer>
    </div>
  );
}
