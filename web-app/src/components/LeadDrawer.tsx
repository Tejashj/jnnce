"use client";

import React, { useEffect, useState } from "react";
import {
  AlertTriangle,
  CheckCircle2,
  ShieldCheck,
  Sparkles,
  ThumbsDown,
  ThumbsUp,
  UserCheck,
  X,
} from "lucide-react";
import {
  Bar,
  BarChart,
  Cell,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";

import { LeadRecord, ProductRecord, SalesRepRecord, pharmaApi } from "@/lib/api";

interface LeadDrawerProps {
  lead: LeadRecord | null;
  reps: SalesRepRecord[];
  products: ProductRecord[];
  onClose: () => void;
  onRefresh: () => void;
  onToast: (msg: string) => void;
}

const STAGES = [
  "Discovery_Meeting",
  "Sample_Or_Scheme_Eval",
  "Negotiation",
  "Closed_Won",
  "Closed_Lost",
];

function parseShapPoints(attr: string): { name: string; value: number } {
  const match = attr.match(/^([+-]?\d+)\s+(.*)$/);
  if (!match) return { name: attr, value: 0 };
  return { name: match[2], value: Number(match[1]) };
}

export function LeadDrawer({
  lead,
  reps,
  products,
  onClose,
  onRefresh,
  onToast,
}: LeadDrawerProps) {
  const [tab, setTab] = useState<"xai" | "ownership" | "copilot" | "compliance">("xai");
  const [detail, setDetail] = useState<Record<string, unknown> | null>(null);
  const [overrideRepId, setOverrideRepId] = useState("");
  const [overrideReason, setOverrideReason] = useState("");
  const [rejectReason, setRejectReason] = useState("");
  const [showRejectBox, setShowRejectBox] = useState(false);
  const [copilotLang, setCopilotLang] = useState<"en" | "kn" | "hi">("en");
  const [copilotData, setCopilotData] = useState<Record<string, unknown> | null>(null);
  const [objectionData, setObjectionData] = useState<Record<string, unknown> | null>(null);

  useEffect(() => {
    if (!lead) return;
    setDetail(null);
    pharmaApi
      .getLeadDetail(lead.id)
      .then((res) => setDetail(res))
      .catch(() => {});
  }, [lead]);

  const matchedProduct =
    products.find((p) => p.track_type === lead?.track_type && !p.is_controlled_sedative) ||
    products[0];

  useEffect(() => {
    if (!lead || !matchedProduct) return;
    pharmaApi
      .getCopilotBriefing({
        product_id: matchedProduct.id,
        lead_name: lead.full_name,
        specialty: lead.specialty || "General_Medicine",
        mode: lead.track_type === "Rx" ? "opd_flashcard" : "otc_pitch",
      })
      .then(setCopilotData)
      .catch(() => {});

    pharmaApi
      .getCopilotBriefing({
        product_id: matchedProduct.id,
        lead_name: lead.full_name,
        specialty: lead.specialty || "General_Medicine",
        mode: "objection",
        language: copilotLang,
      })
      .then(setObjectionData)
      .catch(() => {});
  }, [lead, matchedProduct, copilotLang]);

  if (!lead) return null;

  const explainability = (detail?.explainability as Record<string, unknown>) || {};
  const shapStrings = (explainability.shap_attributions as string[]) || [];
  const shapData = shapStrings.map(parseShapPoints);
  const counterfactuals =
    (explainability.counterfactual_recommendations as Array<Record<string, unknown>>) || [];
  const history = (detail?.ownership_history as Array<Record<string, unknown>>) || [];
  const opportunities = (detail?.opportunities as Array<Record<string, unknown>>) || [];
  const currentStage = (opportunities[0]?.stage as string) || lead.stage || "Discovery_Meeting";
  const ytdPacks = Number(detail?.ytd_rx_sample_packs || 0);

  async function handleStageChange(stage: string) {
    if (!lead) return;
    await pharmaApi.updateLeadStage(lead.id, stage);
    onToast(`Stage updated to ${stage.replace(/_/g, " ")}.`);
    onRefresh();
  }

  async function handleOverride() {
    if (!lead || !overrideRepId || !overrideReason.trim()) {
      onToast("Select a rep and provide a mandatory audit reason.");
      return;
    }
    await pharmaApi.overrideRep(lead.id, overrideRepId, overrideReason.trim());
    setOverrideReason("");
    onToast("Rep override recorded to ownership_history.");
    onRefresh();
  }

  async function handleReject() {
    if (!lead || !rejectReason.trim()) {
      onToast("Provide a rejection reason.");
      return;
    }
    await pharmaApi.rejectLead(lead.id, rejectReason.trim());
    setShowRejectBox(false);
    setRejectReason("");
    onToast("Lead marked Rejected.");
    onRefresh();
    onClose();
  }

  async function handleFeedback(isPositive: boolean) {
    if (!lead) return;
    await pharmaApi.submitMlFeedback(lead.id, isPositive);
    onToast(isPositive ? "Positive RLHF score feedback logged." : "Negative feedback logged.");
  }

  return (
    <div className="fixed inset-0 z-50 flex justify-end bg-black/70 backdrop-blur-xs">
      <div className="flex h-full w-full max-w-2xl flex-col border-l border-[#1f2a3c] bg-[#0d131e] text-slate-100 shadow-2xl">
        {/* Drawer Header */}
        <div className="flex items-start justify-between border-b border-[#1f2a3c] px-6 py-4">
          <div>
            <div className="flex items-center gap-2">
              <span
                className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${
                  lead.track_type === "Rx"
                    ? "bg-sky-500/15 text-sky-400"
                    : "bg-amber-500/15 text-amber-400"
                }`}
              >
                {lead.track_type}
              </span>
              <span
                className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${
                  lead.priority === "Hot"
                    ? "bg-rose-500/15 text-rose-400"
                    : lead.priority === "Warm"
                      ? "bg-amber-500/15 text-amber-300"
                      : "bg-slate-700 text-slate-300"
                }`}
              >
                {lead.priority} · ML {lead.ml_score.toFixed(1)}
              </span>
            </div>
            <h2 className="mt-2 text-lg font-bold text-white">{lead.full_name}</h2>
            <p className="text-xs text-slate-400">
              {lead.organization_name} ({lead.organization_type}) · {lead.city_zone}
            </p>
          </div>
          <button
            onClick={onClose}
            className="rounded-lg border border-[#1f2a3c] p-2 text-slate-400 hover:text-white"
          >
            <X className="h-4 w-4" />
          </button>
        </div>

        {/* 4 Tabs */}
        <div className="grid grid-cols-4 border-b border-[#1f2a3c] bg-[#090e17] text-xs font-semibold">
          {(
            [
              ["xai", "XAI & What-If"],
              ["ownership", "Stage & Ownership"],
              ["copilot", "GenAI Copilot"],
              ["compliance", "Quota & Consent"],
            ] as const
          ).map(([id, label]) => (
            <button
              key={id}
              onClick={() => setTab(id)}
              className={`border-b-2 py-3 transition ${
                tab === id
                  ? "border-teal-400 text-teal-400"
                  : "border-transparent text-slate-400 hover:text-slate-200"
              }`}
            >
              {label}
            </button>
          ))}
        </div>

        {/* Drawer Body */}
        <div className="flex-1 space-y-5 overflow-y-auto p-6">
          {tab === "xai" && (
            <>
              <div className="grid grid-cols-3 gap-3">
                <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-3">
                  <div className="text-[11px] text-slate-400">XGBoost Score</div>
                  <div className="mt-1 text-xl font-bold text-teal-400 tabular-nums">
                    {lead.ml_score.toFixed(1)} / 100
                  </div>
                </div>
                <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-3">
                  <div className="text-[11px] text-slate-400">Rules Score</div>
                  <div className="mt-1 text-xl font-bold text-slate-200 tabular-nums">
                    {lead.rules_score.toFixed(1)} / 100
                  </div>
                </div>
                <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-3">
                  <div className="text-[11px] text-slate-400">AI Confidence</div>
                  <div className="mt-1 text-xl font-bold text-amber-400 tabular-nums">
                    {(lead.ai_confidence * 100).toFixed(0)}%
                  </div>
                </div>
              </div>

              {lead.ai_confidence < 0.7 && (
                <div className="flex items-center gap-2 rounded-xl border border-amber-500/40 bg-amber-500/10 p-3 text-xs text-amber-200">
                  <AlertTriangle className="h-4 w-4 shrink-0 text-amber-400" />
                  Confidence below 70% threshold — flagged for Human-in-the-Loop review.
                </div>
              )}

              <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-4">
                <div className="mb-3 flex items-center justify-between">
                  <h3 className="text-xs font-bold uppercase tracking-wider text-teal-400">
                    Top SHAP Feature Attributions
                  </h3>
                  <div className="flex items-center gap-2">
                    <button
                      onClick={() => handleFeedback(true)}
                      className="rounded border border-[#1f2a3c] p-1 text-slate-300 hover:border-teal-400 hover:text-teal-400"
                      title="Accurate Score"
                    >
                      <ThumbsUp className="h-3.5 w-3.5" />
                    </button>
                    <button
                      onClick={() => handleFeedback(false)}
                      className="rounded border border-[#1f2a3c] p-1 text-slate-300 hover:border-rose-400 hover:text-rose-400"
                      title="Inaccurate Score"
                    >
                      <ThumbsDown className="h-3.5 w-3.5" />
                    </button>
                  </div>
                </div>
                <div className="h-44 w-full">
                  <ResponsiveContainer width="100%" height="100%">
                    <BarChart data={shapData} layout="vertical" margin={{ left: 20, right: 20 }}>
                      <XAxis type="number" stroke="#64748b" fontSize={11} />
                      <YAxis type="category" dataKey="name" width={160} stroke="#cbd5e1" fontSize={11} />
                      <Tooltip
                        contentStyle={{
                          backgroundColor: "#0d131e",
                          border: "1px solid #1f2a3c",
                          fontSize: "12px",
                        }}
                      />
                      <Bar dataKey="value" radius={[4, 4, 4, 4]}>
                        {shapData.map((entry, idx) => (
                          <Cell
                            key={idx}
                            fill={entry.value >= 0 ? "#14B8A6" : "#FB7185"}
                          />
                        ))}
                      </Bar>
                    </BarChart>
                  </ResponsiveContainer>
                </div>
              </div>

              <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-4">
                <h3 className="mb-3 flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-amber-400">
                  <Sparkles className="h-3.5 w-3.5" /> What-If Counterfactual Recommendations
                </h3>
                {counterfactuals.length === 0 ? (
                  <p className="text-xs text-slate-400">Lead is already at peak conversion configuration.</p>
                ) : (
                  <div className="space-y-2">
                    {counterfactuals.map((cf, i) => (
                      <div
                        key={i}
                        className="flex items-center justify-between rounded-lg border border-[#1f2a3c] bg-[#0d131e] p-3 text-xs"
                      >
                        <span className="text-slate-200">{String(cf.action)}</span>
                        <span className="ml-3 shrink-0 rounded-full bg-teal-500/15 px-2.5 py-1 font-bold text-teal-300 tabular-nums">
                          +{Number(cf.score_delta).toFixed(1)} → {Number(cf.projected_ml_score).toFixed(1)}
                        </span>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            </>
          )}

          {tab === "ownership" && (
            <>
              <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-4">
                <h3 className="mb-3 text-xs font-bold uppercase tracking-wider text-teal-400">
                  Opportunity Stage Progression
                </h3>
                <div className="flex flex-wrap gap-2">
                  {STAGES.map((st) => (
                    <button
                      key={st}
                      onClick={() => handleStageChange(st)}
                      className={`rounded-lg border px-3 py-1.5 text-xs font-semibold transition ${
                        currentStage === st
                          ? "border-teal-400 bg-teal-500/20 text-teal-300"
                          : "border-[#1f2a3c] bg-[#0d131e] text-slate-300 hover:border-slate-500"
                      }`}
                    >
                      {st.replace(/_/g, " ")}
                    </button>
                  ))}
                </div>
              </div>

              <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-4 space-y-3">
                <h3 className="flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-amber-400">
                  <UserCheck className="h-3.5 w-3.5" /> Manual Rep Override (Audited)
                </h3>
                <select
                  value={overrideRepId}
                  onChange={(e) => setOverrideRepId(e.target.value)}
                  className="w-full rounded-lg border border-[#1f2a3c] bg-[#0d131e] px-3 py-2 text-xs text-white"
                >
                  <option value="">Select target representative...</option>
                  {reps.map((r) => (
                    <option key={r.id} value={r.id}>
                      {r.name} ({r.role_type} · {r.territory_zone})
                    </option>
                  ))}
                </select>
                <input
                  value={overrideReason}
                  onChange={(e) => setOverrideReason(e.target.value)}
                  placeholder="Mandatory manager override reason..."
                  className="w-full rounded-lg border border-[#1f2a3c] bg-[#0d131e] px-3 py-2 text-xs text-white"
                />
                <div className="flex gap-2">
                  <button
                    onClick={handleOverride}
                    className="rounded-lg bg-teal-500 px-3 py-2 text-xs font-bold text-slate-950 hover:bg-teal-400"
                  >
                    Apply Rep Override
                  </button>
                  <button
                    onClick={() => setShowRejectBox(!showRejectBox)}
                    className="rounded-lg border border-rose-500/40 px-3 py-2 text-xs font-semibold text-rose-400 hover:bg-rose-500/10"
                  >
                    Reject Lead
                  </button>
                </div>

                {showRejectBox && (
                  <div className="space-y-2 border-t border-[#1f2a3c] pt-3">
                    <input
                      value={rejectReason}
                      onChange={(e) => setRejectReason(e.target.value)}
                      placeholder="Enter mandatory rejection reason..."
                      className="w-full rounded-lg border border-rose-500/40 bg-[#0d131e] px-3 py-2 text-xs text-white"
                    />
                    <button
                      onClick={handleReject}
                      className="rounded-lg bg-rose-500 px-3 py-1.5 text-xs font-bold text-white"
                    >
                      Confirm Reject
                    </button>
                  </div>
                )}
              </div>

              <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-4">
                <h3 className="mb-3 text-xs font-bold uppercase tracking-wider text-slate-400">
                  Ownership Audit Timeline
                </h3>
                {history.length === 0 ? (
                  <p className="text-xs text-slate-400">No ownership changes logged yet.</p>
                ) : (
                  <div className="space-y-2 text-xs">
                    {history.map((h, i) => (
                      <div key={i} className="rounded-lg border border-[#1f2a3c] bg-[#0d131e] p-2.5">
                        <div className="font-semibold text-teal-300">{String(h.change_reason)}</div>
                        <div className="mt-1 text-[11px] text-slate-400">
                          {String(h.created_at)} {h.overridden_by_manager ? "· Manager Override" : ""}
                        </div>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            </>
          )}

          {tab === "copilot" && (
            <>
              <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-4 space-y-2">
                <h3 className="text-xs font-bold uppercase tracking-wider text-teal-400">
                  {lead.track_type === "Rx"
                    ? "60-Second OPD Waiting Room Flashcard"
                    : "OTC Retailer Trade Margin & Volume Slab Pitch"}
                </h3>
                {copilotData ? (
                  lead.track_type === "Rx" ? (
                    <ul className="list-disc space-y-1.5 pl-4 text-xs text-slate-200">
                      {((copilotData.bullets as string[]) || []).map((b, i) => (
                        <li key={i}>{b}</li>
                      ))}
                    </ul>
                  ) : (
                    <div className="space-y-2 text-xs text-slate-200">
                      <p>{String(copilotData.pitch_summary || "")}</p>
                      <div className="grid grid-cols-3 gap-2 pt-1">
                        {((copilotData.volume_slabs as Array<Record<string, unknown>>) || []).map(
                          (slab, i) => (
                            <div
                              key={i}
                              className="rounded-lg border border-[#1f2a3c] bg-[#0d131e] p-2"
                            >
                              <div className="font-bold text-amber-300">{String(slab.tier)}</div>
                              <div className="text-slate-400">
                                {String(slab.effective_margin_pct)}% margin
                              </div>
                            </div>
                          )
                        )}
                      </div>
                    </div>
                  )
                ) : (
                  <p className="text-xs text-slate-400">Loading monograph briefing...</p>
                )}
              </div>

              <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-4 space-y-3">
                <div className="flex items-center justify-between">
                  <h3 className="text-xs font-bold uppercase tracking-wider text-amber-400">
                    Multilingual Objection Handling
                  </h3>
                  <div className="flex gap-1">
                    {(["en", "kn", "hi"] as const).map((lng) => (
                      <button
                        key={lng}
                        onClick={() => setCopilotLang(lng)}
                        className={`rounded px-2.5 py-1 text-xs font-bold uppercase ${
                          copilotLang === lng
                            ? "bg-teal-500 text-slate-950"
                            : "bg-[#0d131e] text-slate-300"
                        }`}
                      >
                        {lng}
                      </button>
                    ))}
                  </div>
                </div>
                <p className="rounded-lg border border-[#1f2a3c] bg-[#0d131e] p-3 text-xs leading-relaxed text-slate-200">
                  {String(objectionData?.response || "Loading response...")}
                </p>
              </div>
            </>
          )}

          {tab === "compliance" && (
            <div className="space-y-4">
              <div className="rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-4">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-bold uppercase tracking-wider text-amber-400">
                    UCPMP 2024 Annual Sample Quota
                  </span>
                  <span className="text-xs font-bold text-white tabular-nums">
                    {ytdPacks} / 12 Packs Used
                  </span>
                </div>
                <div className="mt-3 h-2.5 w-full overflow-hidden rounded-full bg-[#0d131e]">
                  <div
                    className={`h-full ${ytdPacks >= 12 ? "bg-rose-500" : "bg-teal-500"}`}
                    style={{ width: `${Math.min(100, (ytdPacks / 12) * 100)}%` }}
                  />
                </div>
                {lead.track_type === "OTC" && (
                  <p className="mt-3 text-xs text-rose-300">
                    Non-prescriber OTC account: Rx physician samples are hard-locked by UCPMP 2024.
                  </p>
                )}
              </div>

              <div className="flex items-center gap-3 rounded-xl border border-[#1f2a3c] bg-[#141c2b] p-4">
                {lead.consent_verified ? (
                  <CheckCircle2 className="h-5 w-5 text-teal-400" />
                ) : (
                  <ShieldCheck className="h-5 w-5 text-rose-400" />
                )}
                <div>
                  <div className="text-xs font-bold text-white">
                    {lead.consent_verified ? "DPDP Digital Consent Verified" : "Consent Unverified"}
                  </div>
                  <div className="text-[11px] text-slate-400">
                    Source: {lead.source || "Field Discovery"}
                  </div>
                </div>
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
