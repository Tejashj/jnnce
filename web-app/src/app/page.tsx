"use client";

import React, { useCallback, useEffect, useState } from "react";
import {
  Activity,
  BarChart3,
  Cpu,
  GitBranch,
  Layers,
  Search,
  ShieldCheck,
  Users,
  Zap,
} from "lucide-react";

import {
  AiGovernanceView,
  CommandCenterView,
  ComplianceAndSafetyView,
  KolAndStockoutView,
  PipelineView,
  WorkforceFailoverView,
} from "@/components/CommandCenterViews";
import { LeadDrawer } from "@/components/LeadDrawer";
import {
  HealthStatus,
  LeadRecord,
  ProductRecord,
  SalesRepRecord,
  TrackFilter,
  pharmaApi,
} from "@/lib/api";
import { subscribeToLiveFeed } from "@/lib/firebase";

type NavView =
  | "command"
  | "pipeline"
  | "kol"
  | "workforce"
  | "compliance"
  | "governance";

const NAV_ITEMS: Array<{ id: NavView; label: string; icon: React.ComponentType<{ className?: string }> }> = [
  { id: "command", label: "Command Center", icon: BarChart3 },
  { id: "pipeline", label: "Dual-Track Pipeline", icon: Layers },
  { id: "kol", label: "KOL & Stockout Radar", icon: GitBranch },
  { id: "workforce", label: "Workforce & Failover", icon: Users },
  { id: "compliance", label: "Compliance & Safety", icon: ShieldCheck },
  { id: "governance", label: "AI Drift Monitor", icon: Cpu },
];

export default function ManagerCommandCenterPage() {
  const [activeView, setActiveView] = useState<NavView>("command");
  const [trackFilter, setTrackFilter] = useState<TrackFilter>("All");
  const [biQuery, setBiQuery] = useState("");
  const [biAnswer, setBiAnswer] = useState<string | null>(null);
  const [toast, setToast] = useState<string | null>(null);

  const [telemetry, setTelemetry] = useState<Record<string, unknown>>({});
  const [leads, setLeads] = useState<LeadRecord[]>([]);
  const [reps, setReps] = useState<SalesRepRecord[]>([]);
  const [products, setProducts] = useState<ProductRecord[]>([]);
  const [kolGraph, setKolGraph] = useState<Record<string, unknown>>({});
  const [stockouts, setStockouts] = useState<Array<Record<string, unknown>>>([]);
  const [complianceLogs, setComplianceLogs] = useState<Array<Record<string, unknown>>>([]);
  const [safetyEvents, setSafetyEvents] = useState<{
    adrs: Array<Record<string, unknown>>;
    medical_inquiries: Array<Record<string, unknown>>;
  }>({ adrs: [], medical_inquiries: [] });
  const [mlMetrics, setMlMetrics] = useState<Record<string, unknown>>({});
  const [health, setHealth] = useState<HealthStatus | null>(null);
  const [selectedLead, setSelectedLead] = useState<LeadRecord | null>(null);

  const showToast = useCallback((msg: string) => {
    setToast(msg);
    setTimeout(() => setToast(null), 4500);
  }, []);

  const refreshAll = useCallback(async () => {
    try {
      const [hlth, tel, lds, rps, prods, kol, stks, comp, safe, ml] = await Promise.all([
        pharmaApi.getHealth(),
        pharmaApi.getTelemetry(trackFilter),
        pharmaApi.getLeads(trackFilter),
        pharmaApi.getReps(),
        pharmaApi.getProducts(),
        pharmaApi.getKolNetwork(),
        pharmaApi.getStockouts(),
        pharmaApi.getComplianceLogs(),
        pharmaApi.getSafetyEvents(),
        pharmaApi.getMlMetrics(),
      ]);
      setHealth(hlth);
      setTelemetry(tel);
      setLeads(lds.leads || []);
      setReps(rps.reps || []);
      setProducts(prods.products || []);
      setKolGraph(kol);
      setStockouts((stks.stockouts as Array<Record<string, unknown>>) || []);
      setComplianceLogs((comp.logs as Array<Record<string, unknown>>) || []);
      setSafetyEvents({
        adrs: (safe.adrs as Array<Record<string, unknown>>) || [],
        medical_inquiries: (safe.medical_inquiries as Array<Record<string, unknown>>) || [],
      });
      setMlMetrics(ml);
    } catch {
      // Backend offline
    }
  }, [trackFilter]);

  useEffect(() => {
    refreshAll();
    const unsub = subscribeToLiveFeed(() => refreshAll());
    return unsub;
  }, [refreshAll]);

  async function handleBiSearch(e: React.FormEvent) {
    e.preventDefault();
    if (!biQuery.trim()) return;
    try {
      const res = await pharmaApi.askBi(biQuery.trim());
      setBiAnswer(String(res.answer));
    } catch {
      showToast("Backend unreachable for BI query.");
    }
  }

  async function handleSimulateSurge() {
    try {
      const res = await pharmaApi.simulateSurge();
      showToast(`Simulated Conference Surge: ${res.injected ?? 5} Rx & OTC leads injected.`);
      refreshAll();
    } catch {
      showToast("Backend unreachable for demo surge.");
    }
  }

  return (
    <div className="flex min-h-screen bg-[#06090f] text-slate-100">
      {/* Left Sidebar Navigation */}
      <aside className="hidden w-64 shrink-0 flex-col border-r border-[#1f2a3c] bg-[#0d131e] md:flex">
        <div className="flex items-center gap-2.5 border-b border-[#1f2a3c] px-5 py-4">
          <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-teal-500/20 text-teal-400">
            <Activity className="h-5 w-5" />
          </div>
          <div>
            <div className="text-sm font-extrabold tracking-tight text-white">PharmaLead AI</div>
            <div className="text-[10px] font-semibold uppercase tracking-widest text-teal-400">
              Command Center
            </div>
          </div>
        </div>

        <nav className="flex-1 space-y-1 p-3">
          {NAV_ITEMS.map((item) => {
            const Icon = item.icon;
            const active = activeView === item.id;
            return (
              <button
                key={item.id}
                onClick={() => setActiveView(item.id)}
                className={`flex w-full items-center gap-3 rounded-xl px-3.5 py-2.5 text-left text-xs font-semibold transition ${
                  active
                    ? "bg-teal-500/15 text-teal-300 border border-teal-500/30"
                    : "text-slate-400 hover:bg-[#141c2b] hover:text-slate-200"
                }`}
              >
                <Icon className="h-4 w-4 shrink-0" />
                {item.label}
              </button>
            );
          })}
        </nav>
      </aside>

      {/* Main Content Area */}
      <div className="flex flex-1 flex-col overflow-hidden">
        {/* Top Header Bar */}
        <header className="flex flex-wrap items-center justify-between gap-3 border-b border-[#1f2a3c] bg-[#0d131e] px-6 py-3">
          {/* Track Filter Toggle */}
          <div className="flex items-center gap-1 rounded-xl border border-[#1f2a3c] bg-[#06090f] p-1">
            {(
              [
                ["All", "All Tracks"],
                ["Rx", "Rx Clinical"],
                ["OTC", "OTC Preventive"],
              ] as const
            ).map(([val, label]) => (
              <button
                key={val}
                onClick={() => setTrackFilter(val)}
                className={`rounded-lg px-3 py-1.5 text-xs font-bold transition ${
                  trackFilter === val
                    ? "bg-teal-500 text-slate-950"
                    : "text-slate-400 hover:text-white"
                }`}
              >
                {label}
              </button>
            ))}
          </div>

          {/* Natural Language BI Search Bar */}
          <form onSubmit={handleBiSearch} className="relative flex-1 max-w-md">
            <Search className="absolute left-3 top-2.5 h-4 w-4 text-slate-500" />
            <input
              value={biQuery}
              onChange={(e) => setBiQuery(e.target.value)}
              placeholder="Ask PharmaLead AI... (e.g., SLA breaches or hot Rx leads)"
              className="w-full rounded-xl border border-[#1f2a3c] bg-[#06090f] py-2 pl-9 pr-4 text-xs text-white placeholder-slate-500 focus:border-teal-500 focus:outline-none"
            />
          </form>

          {/* Live Infrastructure Status Pill */}
          <div className="flex items-center gap-1.5 rounded-xl border border-[#1f2a3c] bg-[#06090f] px-2.5 py-1.5 text-[11px] font-bold">
            <span
              className={`rounded-md px-2 py-0.5 ${
                health?.database_mode === "supabase_postgres"
                  ? "bg-emerald-500/15 text-emerald-300"
                  : "bg-amber-500/15 text-amber-300"
              }`}
            >
              DB: {health?.database_mode === "supabase_postgres" ? "Supabase" : "SQLite"}
            </span>
            <span
              className={`rounded-md px-2 py-0.5 ${
                health?.realtime_bus === "firebase_firestore"
                  ? "bg-emerald-500/15 text-emerald-300"
                  : "bg-amber-500/15 text-amber-300"
              }`}
            >
              Sync: {health?.realtime_bus === "firebase_firestore" ? "Firestore" : "Local"}
            </span>
            <span
              className={`rounded-md px-2 py-0.5 ${
                health && health.llm_provider !== "grounded_monograph_templates"
                  ? "bg-emerald-500/15 text-emerald-300"
                  : "bg-amber-500/15 text-amber-300"
              }`}
            >
              AI:{" "}
              {health?.llm_provider === "groq+gemini"
                ? "Groq/Gemini"
                : health?.llm_provider === "groq"
                  ? "Groq"
                  : health?.llm_provider === "gemini"
                    ? "Gemini"
                    : "Monograph KB"}
            </span>
          </div>

          {/* Simulate Conference Surge Button */}
          <button
            onClick={handleSimulateSurge}
            className="flex items-center gap-2 rounded-xl bg-amber-500 px-4 py-2 text-xs font-extrabold text-slate-950 transition hover:bg-amber-400"
          >
            <Zap className="h-4 w-4" />
            Simulate Conference Surge
          </button>
        </header>

        {/* BI Answer Banner */}
        {biAnswer && (
          <div className="flex items-center justify-between border-b border-[#1f2a3c] bg-teal-500/10 px-6 py-2.5 text-xs text-teal-200">
            <span>
              <strong className="text-teal-400">BI Answer:</strong> {biAnswer}
            </span>
            <button onClick={() => setBiAnswer(null)} className="text-teal-400 hover:underline">
              Dismiss
            </button>
          </div>
        )}

        {/* Toast Notification */}
        {toast && (
          <div className="fixed bottom-5 right-5 z-50 rounded-xl border border-teal-500 bg-[#0d131e] px-4 py-3 text-xs font-semibold text-teal-300 shadow-2xl">
            {toast}
          </div>
        )}

        {/* Active View Body */}
        <main className="flex-1 overflow-y-auto p-6">
          {activeView === "command" && <CommandCenterView telemetry={telemetry} />}
          {activeView === "pipeline" && (
            <PipelineView leads={leads} onSelectLead={setSelectedLead} />
          )}
          {activeView === "kol" && (
            <KolAndStockoutView
              kolGraph={kolGraph}
              stockouts={stockouts}
              onRefresh={refreshAll}
              onToast={showToast}
            />
          )}
          {activeView === "workforce" && (
            <WorkforceFailoverView reps={reps} onRefresh={refreshAll} onToast={showToast} />
          )}
          {activeView === "compliance" && (
            <ComplianceAndSafetyView
              complianceLogs={complianceLogs}
              safetyEvents={safetyEvents}
              onRefresh={refreshAll}
              onToast={showToast}
            />
          )}
          {activeView === "governance" && <AiGovernanceView mlMetrics={mlMetrics} />}
        </main>
      </div>

      {/* Doctor/Customer 360 Slide-Over Drawer */}
      <LeadDrawer
        lead={selectedLead}
        reps={reps}
        products={products}
        onClose={() => setSelectedLead(null)}
        onRefresh={refreshAll}
        onToast={showToast}
      />
    </div>
  );
}
