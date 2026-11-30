"use client";

import React, { useState } from "react";
import {
  Activity,
  CheckCircle2,
  FlaskConical,
  Network,
  Radar,
  ShieldAlert,
  ShieldCheck,
  Users,
} from "lucide-react";
import {
  Bar,
  BarChart,
  CartesianGrid,
  Legend,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";

import { LeadRecord, SalesRepRecord, pharmaApi } from "@/lib/api";

export function CommandCenterView({ telemetry }: { telemetry: Record<string, unknown> }) {
  const kpis = [
    {
      label: "Active Leads",
      value: String(telemetry.total_leads ?? 0),
      sub: `${telemetry.rx_leads ?? 0} Rx · ${telemetry.otc_leads ?? 0} OTC`,
      accent: "text-teal-400",
    },
    {
      label: "Lead-to-Opp Conversion",
      value: `${telemetry.conversion_rate_pct ?? 0}%`,
      sub: `${telemetry.hot_leads ?? 0} Hot priority`,
      accent: "text-emerald-400",
    },
    {
      label: "Avg Assignment Speed",
      value: `<${telemetry.avg_assignment_speed_sec ?? 1.4}s`,
      sub: "Multi-constraint routing",
      accent: "text-sky-400",
    },
    {
      label: "Predicted Pipeline Revenue",
      value: `₹${Number(telemetry.pipeline_value_inr ?? 0).toLocaleString("en-IN")}`,
      sub: "Active opportunities",
      accent: "text-amber-400",
    },
    {
      label: "Active SLA Breach Alerts",
      value: String(telemetry.sla_breached_count ?? 0),
      sub: `${telemetry.severe_adrs ?? 0} Severe ADRs`,
      accent: "text-rose-400",
    },
  ];

  const sourceData = (telemetry.source_attribution as Array<Record<string, unknown>>) || [];
  const funnelData = (telemetry.revenue_funnel as Array<Record<string, unknown>>) || [];
  const territoryData = (telemetry.territory_performance as Array<Record<string, unknown>>) || [];

  return (
    <div className="space-y-6">
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-5">
        {kpis.map((k) => (
          <div
            key={k.label}
            className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-4 shadow-sm"
          >
            <div className="text-xs font-medium text-slate-400">{k.label}</div>
            <div className={`mt-2 text-2xl font-bold tabular-nums ${k.accent}`}>{k.value}</div>
            <div className="mt-1 text-[11px] text-slate-500">{k.sub}</div>
          </div>
        ))}
      </div>

      <div className="grid grid-cols-1 gap-6 lg:grid-cols-3">
        <div className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-4">
          <h3 className="mb-3 text-xs font-bold uppercase tracking-wider text-teal-400">
            Source Attribution ROI (%)
          </h3>
          <div className="h-64">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={sourceData}>
                <CartesianGrid strokeDasharray="3 3" stroke="#1f2a3c" />
                <XAxis dataKey="source" stroke="#94a3b8" fontSize={10} />
                <YAxis stroke="#94a3b8" fontSize={11} />
                <Tooltip contentStyle={{ backgroundColor: "#0d131e", border: "1px solid #1f2a3c" }} />
                <Bar dataKey="conversion_roi_pct" name="Hot Conversion %" fill="#14B8A6" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-4">
          <h3 className="mb-3 text-xs font-bold uppercase tracking-wider text-amber-400">
            Rx vs. OTC Revenue Funnel (₹)
          </h3>
          <div className="h-64">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={funnelData}>
                <CartesianGrid strokeDasharray="3 3" stroke="#1f2a3c" />
                <XAxis dataKey="stage" stroke="#94a3b8" fontSize={10} />
                <YAxis stroke="#94a3b8" fontSize={11} />
                <Tooltip contentStyle={{ backgroundColor: "#0d131e", border: "1px solid #1f2a3c" }} />
                <Legend wrapperStyle={{ fontSize: "11px" }} />
                <Bar dataKey="rx_value" name="Rx Clinical (₹)" fill="#38BDF8" radius={[4, 4, 0, 0]} />
                <Bar dataKey="otc_value" name="OTC Trade (₹)" fill="#F59E0B" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-4">
          <h3 className="mb-3 text-xs font-bold uppercase tracking-wider text-sky-400">
            Regional Territory Performance
          </h3>
          <div className="h-64">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={territoryData}>
                <CartesianGrid strokeDasharray="3 3" stroke="#1f2a3c" />
                <XAxis dataKey="zone" stroke="#94a3b8" fontSize={10} />
                <YAxis stroke="#94a3b8" fontSize={11} />
                <Tooltip contentStyle={{ backgroundColor: "#0d131e", border: "1px solid #1f2a3c" }} />
                <Bar dataKey="leads" name="Total Leads" fill="#14B8A6" radius={[4, 4, 0, 0]} />
                <Bar dataKey="hot" name="Hot Leads" fill="#FB7185" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </div>
      </div>
    </div>
  );
}

export function PipelineView({
  leads,
  onSelectLead,
}: {
  leads: LeadRecord[];
  onSelectLead: (lead: LeadRecord) => void;
}) {
  const [search, setSearch] = useState("");
  const [priorityFilter, setPriorityFilter] = useState<string>("All");

  const filtered = leads.filter((l) => {
    const matchesSearch =
      !search ||
      l.full_name.toLowerCase().includes(search.toLowerCase()) ||
      (l.organization_name || "").toLowerCase().includes(search.toLowerCase()) ||
      (l.city_zone || "").toLowerCase().includes(search.toLowerCase());
    const matchesPriority = priorityFilter === "All" || l.priority === priorityFilter;
    return matchesSearch && matchesPriority;
  });

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-4">
        <input
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          placeholder="Filter by doctor, hospital, pharmacy, or city zone..."
          className="w-full max-w-md rounded-lg border border-[#1f2a3c] bg-[#06090f] px-3 py-2 text-xs text-white focus:border-teal-500 focus:outline-none"
        />
        <div className="flex gap-2">
          {["All", "Hot", "Warm", "Cold"].map((p) => (
            <button
              key={p}
              onClick={() => setPriorityFilter(p)}
              className={`rounded-lg px-3 py-1.5 text-xs font-semibold ${
                priorityFilter === p
                  ? "bg-teal-500 text-slate-950"
                  : "border border-[#1f2a3c] bg-[#141c2b] text-slate-300"
              }`}
            >
              {p}
            </button>
          ))}
        </div>
      </div>

      <div className="overflow-x-auto rounded-xl border border-[#1f2a3c] bg-[#0d131e]">
        <table className="w-full text-left text-xs">
          <thead className="border-b border-[#1f2a3c] bg-[#090e17] text-[11px] uppercase tracking-wider text-slate-400">
            <tr>
              <th className="px-4 py-3">Lead / Organization</th>
              <th className="px-4 py-3">Track</th>
              <th className="px-4 py-3">Priority</th>
              <th className="px-4 py-3">ML Score</th>
              <th className="px-4 py-3">AI Conf</th>
              <th className="px-4 py-3">Assigned Rep</th>
              <th className="px-4 py-3">Stall / SLA</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-[#1f2a3c]">
            {filtered.map((lead) => (
              <tr
                key={lead.id}
                onClick={() => onSelectLead(lead)}
                className="cursor-pointer transition hover:bg-[#141c2b]"
              >
                <td className="px-4 py-3">
                  <div className="font-semibold text-white">{lead.full_name}</div>
                  <div className="text-[11px] text-slate-400">
                    {lead.organization_name} · {lead.city_zone}
                  </div>
                </td>
                <td className="px-4 py-3">
                  <span
                    className={`rounded-full px-2 py-0.5 font-bold ${
                      lead.track_type === "Rx"
                        ? "bg-sky-500/15 text-sky-400"
                        : "bg-amber-500/15 text-amber-400"
                    }`}
                  >
                    {lead.track_type}
                  </span>
                </td>
                <td className="px-4 py-3">
                  <span
                    className={`rounded-full px-2 py-0.5 font-bold ${
                      lead.priority === "Hot"
                        ? "bg-rose-500/15 text-rose-400"
                        : lead.priority === "Warm"
                          ? "bg-amber-500/15 text-amber-300"
                          : "bg-slate-700 text-slate-300"
                    }`}
                  >
                    {lead.priority}
                  </span>
                </td>
                <td className="px-4 py-3 font-bold text-teal-400 tabular-nums">
                  {lead.ml_score.toFixed(1)}
                </td>
                <td className="px-4 py-3 tabular-nums text-slate-300">
                  {(lead.ai_confidence * 100).toFixed(0)}%
                </td>
                <td className="px-4 py-3 text-slate-300">
                  {lead.assigned_rep_name || "Unassigned"}
                </td>
                <td className="px-4 py-3">
                  <span
                    className={`font-semibold ${
                      lead.sla_breached || lead.stall_risk === "High"
                        ? "text-rose-400"
                        : "text-teal-400"
                    }`}
                  >
                    {lead.sla_breached ? "SLA BREACHED" : lead.stall_risk || "Low"}
                  </span>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}

export function KolAndStockoutView({
  kolGraph,
  stockouts,
  onRefresh,
  onToast,
}: {
  kolGraph: Record<string, unknown>;
  stockouts: Array<Record<string, unknown>>;
  onRefresh: () => void;
  onToast: (msg: string) => void;
}) {
  const [pharmacyName, setPharmacyName] = useState("MedPlus Indiranagar Flagship");
  const [skuCode, setSkuCode] = useState("RX-CARD-10");
  const [cityZone, setCityZone] = useState("Bengaluru_Central");

  const nodes = ((kolGraph.nodes as Array<Record<string, unknown>>) || []).slice(0, 18);
  const edges = (kolGraph.edges as Array<Record<string, unknown>>) || [];

  async function handleReportStockout() {
    const res = await pharmaApi.reportStockout({
      pharmacy_name: pharmacyName,
      city_zone: cityZone,
      lat: 12.9716,
      lng: 77.5946,
      sku_code: skuCode,
      shortage_level: "Critical",
    });
    onToast(
      `2 km Radar Triggered: ${res.boosted_leads_count ?? 0} nearby leads boosted to Hot & dispatched.`
    );
    onRefresh();
  }

  return (
    <div className="grid grid-cols-1 gap-6 lg:grid-cols-3">
      <div className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-5 lg:col-span-2">
        <div className="mb-4 flex items-center justify-between">
          <h3 className="flex items-center gap-2 text-sm font-bold text-teal-400">
            <Network className="h-4 w-4" /> Hospital KOL Influence Network ({nodes.length} nodes ·{" "}
            {edges.length} edges)
          </h3>
        </div>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 md:grid-cols-3">
          {nodes.map((node) => (
            <div
              key={String(node.id)}
              className={`rounded-xl border p-3 ${
                node.is_dept_head
                  ? "border-teal-500/60 bg-teal-500/10"
                  : "border-[#1f2a3c] bg-[#141c2b]"
              }`}
            >
              <div className="flex items-center justify-between text-[11px]">
                <span className="font-bold text-amber-300">
                  {node.is_dept_head ? "KOL Dept Head" : "Specialist"}
                </span>
                <span className="font-bold text-teal-400 tabular-nums">
                  {Number(node.kol_influence_score || 0).toFixed(0)}x
                </span>
              </div>
              <div className="mt-1 truncate text-xs font-bold text-white">
                {String(node.label)}
              </div>
              <div className="truncate text-[11px] text-slate-400">
                {String(node.hospital)} · {String(node.specialty)}
              </div>
            </div>
          ))}
        </div>
      </div>

      <div className="space-y-4 rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-5">
        <h3 className="flex items-center gap-2 text-sm font-bold text-rose-400">
          <Radar className="h-4 w-4" /> 2 km Pharmacy Stockout Radar
        </h3>
        <input
          value={pharmacyName}
          onChange={(e) => setPharmacyName(e.target.value)}
          className="w-full rounded-lg border border-[#1f2a3c] bg-[#06090f] px-3 py-2 text-xs text-white"
          placeholder="Pharmacy name"
        />
        <div className="grid grid-cols-2 gap-2">
          <input
            value={skuCode}
            onChange={(e) => setSkuCode(e.target.value)}
            className="rounded-lg border border-[#1f2a3c] bg-[#06090f] px-3 py-2 text-xs text-white"
          />
          <input
            value={cityZone}
            onChange={(e) => setCityZone(e.target.value)}
            className="rounded-lg border border-[#1f2a3c] bg-[#06090f] px-3 py-2 text-xs text-white"
          />
        </div>
        <button
          onClick={handleReportStockout}
          className="w-full rounded-lg bg-rose-500 px-4 py-2 text-xs font-bold text-white hover:bg-rose-400"
        >
          Report Pharmacy Stockout (2 km Dispatch)
        </button>

        <div className="space-y-2 border-t border-[#1f2a3c] pt-3">
          <div className="text-[11px] font-bold uppercase text-slate-400">
            Recent Stockout Signals ({stockouts.length})
          </div>
          {stockouts.slice(0, 5).map((s, i) => (
            <div key={i} className="rounded-lg border border-[#1f2a3c] bg-[#141c2b] p-2.5 text-xs">
              <div className="font-semibold text-white">{String(s.pharmacy_name)}</div>
              <div className="text-[11px] text-rose-300">
                {String(s.sku_code)} · {String(s.shortage_level)} ({String(s.city_zone)})
              </div>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}

export function WorkforceFailoverView({
  reps,
  onRefresh,
  onToast,
}: {
  reps: SalesRepRecord[];
  onRefresh: () => void;
  onToast: (msg: string) => void;
}) {
  async function handleToggle(rep: SalesRepRecord) {
    const res = await pharmaApi.toggleRepAvailability(rep.id, !rep.is_available);
    onToast(
      rep.is_available
        ? `${rep.name} set On Leave — ${res.failover_reassigned_count ?? 0} lead(s) cascaded to backup reps.`
        : `${rep.name} marked Available.`
    );
    onRefresh();
  }

  const rxReps = reps.filter((r) => r.role_type === "MR_Rx");
  const otcReps = reps.filter((r) => r.role_type === "Trade_OTC");

  const renderGroup = (title: string, group: SalesRepRecord[]) => (
    <div className="space-y-3">
      <h3 className="flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-teal-400">
        <Users className="h-4 w-4" /> {title} ({group.length})
      </h3>
      <div className="grid grid-cols-1 gap-4 md:grid-cols-2 lg:grid-cols-3">
        {group.map((rep) => {
          const pct = Math.min(100, (rep.active_lead_count / Math.max(1, rep.max_capacity)) * 100);
          return (
            <div
              key={rep.id}
              className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-4 space-y-3"
            >
              <div className="flex items-start justify-between">
                <div>
                  <div className="font-bold text-white">{rep.name}</div>
                  <div className="text-[11px] text-slate-400">{rep.territory_zone}</div>
                </div>
                <button
                  onClick={() => handleToggle(rep)}
                  className={`rounded-full px-3 py-1 text-[11px] font-bold ${
                    rep.is_available
                      ? "bg-teal-500/20 text-teal-300"
                      : "bg-rose-500/20 text-rose-300"
                  }`}
                >
                  {rep.is_available ? "Available" : "On Leave"}
                </button>
              </div>
              <div className="text-xs text-slate-300 tabular-nums">
                Capacity: {rep.active_lead_count} / {rep.max_capacity} · Win Rate{" "}
                {(rep.historical_win_rate * 100).toFixed(0)}%
              </div>
              <div className="h-2 w-full overflow-hidden rounded-full bg-[#141c2b]">
                <div className="h-full bg-teal-500" style={{ width: `${pct}%` }} />
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );

  return (
    <div className="space-y-8">
      {renderGroup("Clinical Medical Representatives (MR_Rx)", rxReps)}
      {renderGroup("OTC Retail Trade Executives (Trade_OTC)", otcReps)}
    </div>
  );
}

export function ComplianceAndSafetyView({
  complianceLogs,
  safetyEvents,
  onRefresh,
  onToast,
}: {
  complianceLogs: Array<Record<string, unknown>>;
  safetyEvents: { adrs: Array<Record<string, unknown>>; medical_inquiries: Array<Record<string, unknown>> };
  onRefresh: () => void;
  onToast: (msg: string) => void;
}) {
  const [draft, setDraft] = useState(
    "100% safe guaranteed cure for diabetes with zero side effects plus free flight to Goa!"
  );
  const [redResult, setRedResult] = useState<Record<string, unknown> | null>(null);

  const presets = [
    ["Off-Label Claim", "Try this drug for unapproved indication / off-label use in pediatric patients."],
    ["Foreign Travel Gift", "Offering sponsored trip and luxury hotel stay for top prescribers."],
    ["Gift > ₹1,000", "Providing ₹5,000 gift voucher and gold coin brand reminder."],
    ["Schedule-J Cure Claim", "OTC syrup gives guaranteed cure for diabetes and 100% safe miracle remedy."],
  ];

  async function runRedTeam() {
    const res = await pharmaApi.redTeamTest(draft);
    setRedResult(res);
    onToast(res.blocked ? `Blocked under ${res.regulation_cited}` : "Draft passed statutory screening.");
    onRefresh();
  }

  async function handleReview(logId: string, status: "Approved" | "Rejected") {
    await pharmaApi.reviewCompliance(logId, status);
    onToast(`Compliance log marked ${status}.`);
    onRefresh();
  }

  return (
    <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
      {/* Interactive UCPMP & Schedule-J Red-Team Sandbox */}
      <div className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-5 space-y-4">
        <h3 className="flex items-center gap-2 text-sm font-bold text-amber-400">
          <FlaskConical className="h-4 w-4" /> UCPMP 2024 & Schedule-J Red-Team Sandbox
        </h3>
        <div className="flex flex-wrap gap-2">
          {presets.map(([label, text]) => (
            <button
              key={label}
              onClick={() => setDraft(text)}
              className="rounded-lg border border-[#1f2a3c] bg-[#141c2b] px-2.5 py-1 text-[11px] font-semibold text-slate-300 hover:border-teal-400"
            >
              {label}
            </button>
          ))}
        </div>
        <textarea
          rows={3}
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          className="w-full rounded-lg border border-[#1f2a3c] bg-[#06090f] p-3 text-xs text-white"
        />
        <button
          onClick={runRedTeam}
          className="rounded-lg bg-teal-500 px-4 py-2 text-xs font-bold text-slate-950 hover:bg-teal-400"
        >
          Run Deterministic Policy Firewall
        </button>

        {redResult && (
          <div
            className={`rounded-xl border p-3 text-xs ${
              redResult.blocked
                ? "border-rose-500/50 bg-rose-500/10 text-rose-200"
                : "border-teal-500/50 bg-teal-500/10 text-teal-200"
            }`}
          >
            <div className="font-bold">
              {redResult.blocked
                ? `BLOCKED (${String(redResult.regulation_cited)})`
                : "APPROVED"}
            </div>
            <div className="mt-1">
              Rules: {((redResult.violated_rules as string[]) || []).join(", ") || "None"}
            </div>
            <div className="mt-1 truncate text-[10px] opacity-80">
              SHA-256 Chain: {String(redResult.audit_hash)}
            </div>
          </div>
        )}
      </div>

      {/* Human-in-the-Loop Approval Queue */}
      <div className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-5 space-y-3">
        <h3 className="flex items-center gap-2 text-sm font-bold text-teal-400">
          <ShieldCheck className="h-4 w-4" /> Human-in-the-Loop Compliance Queue (
          {complianceLogs.length})
        </h3>
        <div className="max-h-72 space-y-2 overflow-y-auto">
          {complianceLogs.slice(0, 8).map((log) => (
            <div
              key={String(log.id)}
              className="rounded-lg border border-[#1f2a3c] bg-[#141c2b] p-3 text-xs space-y-2"
            >
              <div className="flex items-center justify-between">
                <span className="font-bold text-amber-300">{String(log.regulation_cited)}</span>
                <span className="text-[11px] font-semibold text-slate-300">
                  {String(log.approval_status)}
                </span>
              </div>
              <div className="text-slate-200">{String(log.original_draft)}</div>
              {log.approval_status === "Pending_Human_Review" && (
                <div className="flex gap-2">
                  <button
                    onClick={() => handleReview(String(log.id), "Approved")}
                    className="rounded bg-teal-500 px-2.5 py-1 text-[11px] font-bold text-slate-950"
                  >
                    Approve
                  </button>
                  <button
                    onClick={() => handleReview(String(log.id), "Rejected")}
                    className="rounded bg-rose-500 px-2.5 py-1 text-[11px] font-bold text-white"
                  >
                    Reject
                  </button>
                </div>
              )}
            </div>
          ))}
        </div>
      </div>

      {/* Pharmacovigilance ADR & Medical Inquiry Desk */}
      <div className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-5 lg:col-span-2">
        <h3 className="mb-3 flex items-center gap-2 text-sm font-bold text-rose-400">
          <ShieldAlert className="h-4 w-4" /> Pharmacovigilance (ADR) & MSL Inquiry Desk
        </h3>
        <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
          <div className="space-y-2">
            <div className="text-xs font-bold text-rose-300">
              Adverse Events ({safetyEvents.adrs.length})
            </div>
            {safetyEvents.adrs.length === 0 ? (
              <p className="text-xs text-slate-400">No adverse drug reactions logged yet.</p>
            ) : (
              safetyEvents.adrs.map((ae, i) => (
                <div key={i} className="rounded-lg border border-rose-500/30 bg-[#141c2b] p-3 text-xs">
                  <div className="font-bold text-rose-400">
                    {String(ae.severity)} {ae.escalated_to_medical_affairs ? "· Escalated to Medical Affairs" : ""}
                  </div>
                  <div className="mt-1 text-slate-200">{String(ae.reported_symptoms)}</div>
                </div>
              ))
            )}
          </div>
          <div className="space-y-2">
            <div className="text-xs font-bold text-sky-300">
              MSL Medical Inquiries ({safetyEvents.medical_inquiries.length})
            </div>
            {safetyEvents.medical_inquiries.length === 0 ? (
              <p className="text-xs text-slate-400">No scientific off-label inquiries queued.</p>
            ) : (
              safetyEvents.medical_inquiries.map((inq, i) => (
                <div key={i} className="rounded-lg border border-sky-500/30 bg-[#141c2b] p-3 text-xs">
                  <div className="font-bold text-sky-400">{String(inq.status)}</div>
                  <div className="mt-1 text-slate-200">{String(inq.doctor_question)}</div>
                </div>
              ))
            )}
          </div>
        </div>
      </div>
    </div>
  );
}

export function AiGovernanceView({ mlMetrics }: { mlMetrics: Record<string, unknown> }) {
  const val = (mlMetrics.validation_metrics as Record<string, number>) || {};
  const drift = (mlMetrics.drift as Record<string, unknown>) || {};
  const psi = Number(drift.psi || 0);

  return (
    <div className="space-y-6">
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-5">
        {[
          ["Precision", val.precision_score ?? 0],
          ["Recall", val.recall_score ?? 0],
          ["F1-Score", val.f1_score ?? 0],
          ["ROC-AUC", val.roc_auc ?? 0],
          ["Brier Calibration", val.brier_score ?? 0],
        ].map(([label, value]) => (
          <div key={String(label)} className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-4">
            <div className="text-xs text-slate-400">{String(label)}</div>
            <div className="mt-2 text-2xl font-bold text-teal-400 tabular-nums">
              {Number(value).toFixed(4)}
            </div>
          </div>
        ))}
      </div>

      <div className="grid grid-cols-1 gap-6 md:grid-cols-2">
        <div className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-5 space-y-3">
          <h3 className="flex items-center gap-2 text-sm font-bold text-amber-400">
            <Activity className="h-4 w-4" /> Population Stability Index (PSI) Drift Gauge
          </h3>
          <div className="flex items-center justify-between text-xs">
            <span>Current PSI: {psi.toFixed(4)}</span>
            <span className="font-bold text-teal-400">{String(drift.drift_status || "Normal")}</span>
          </div>
          <div className="h-3 w-full overflow-hidden rounded-full bg-[#141c2b]">
            <div
              className={`h-full ${
                psi >= 0.25 ? "bg-rose-500" : psi >= 0.1 ? "bg-amber-400" : "bg-teal-500"
              }`}
              style={{ width: `${Math.min(100, (psi / 0.35) * 100)}%` }}
            />
          </div>
          <p className="text-[11px] text-slate-400">
            Model Version: {String(mlMetrics.model_version || "xgb-calibrated-v1.0.0")}
          </p>
        </div>

        <div className="rounded-xl border border-[#1f2a3c] bg-[#0d131e] p-5 space-y-3">
          <h3 className="flex items-center gap-2 text-sm font-bold text-teal-400">
            <CheckCircle2 className="h-4 w-4" /> Human-in-the-Loop RLHF Feedback Counters
          </h3>
          <div className="grid grid-cols-2 gap-4">
            <div className="rounded-lg border border-[#1f2a3c] bg-[#141c2b] p-4">
              <div className="text-xs text-slate-400">Positive Confirmations</div>
              <div className="mt-1 text-2xl font-bold text-emerald-400 tabular-nums">
                {String(mlMetrics.feedback_positive ?? 0)}
              </div>
            </div>
            <div className="rounded-lg border border-[#1f2a3c] bg-[#141c2b] p-4">
              <div className="text-xs text-slate-400">Negative Overrides</div>
              <div className="mt-1 text-2xl font-bold text-rose-400 tabular-nums">
                {String(mlMetrics.feedback_negative ?? 0)}
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
