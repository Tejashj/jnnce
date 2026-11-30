export const API_URL =
  process.env.NEXT_PUBLIC_API_URL?.replace(/\/$/, "") || "http://localhost:8000";

export type TrackFilter = "All" | "Rx" | "OTC";

export interface LeadRecord {
  id: string;
  full_name: string;
  organization_name?: string;
  organization_type: string;
  track_type: "Rx" | "OTC";
  specialty?: string;
  city_zone?: string;
  lat?: number;
  lng?: number;
  source?: string;
  consent_verified: boolean;
  status: string;
  rules_score: number;
  ml_score: number;
  ai_confidence: number;
  priority: "Hot" | "Warm" | "Cold";
  kol_influence_score?: number;
  assigned_rep_id?: string | null;
  assigned_rep_name?: string | null;
  sla_deadline_at?: string | null;
  sla_breached: boolean;
  stage?: string;
  stall_risk?: "Low" | "Medium" | "High";
  estimated_value_inr?: number;
}

export interface SalesRepRecord {
  id: string;
  name: string;
  email: string;
  role_type: "MR_Rx" | "Trade_OTC";
  specialty_tags: string[];
  territory_zone: string;
  active_lead_count: number;
  max_capacity: number;
  is_available: boolean;
  historical_win_rate: number;
  sla_compliance_rate: number;
}

export interface ProductRecord {
  id: string;
  sku_code: string;
  name: string;
  track_type: "Rx" | "OTC";
  therapeutic_category: string;
  approved_indications?: string;
  contraindications?: string;
  is_controlled_sedative: boolean;
  ucpcp_annual_sample_cap: number;
  mrp_inr: number;
  retailer_margin_pct: number;
}

export interface HealthStatus {
  status: string;
  database_mode: "supabase_postgres" | "local_sqlite";
  realtime_bus: "firebase_firestore" | "local_memory_bus";
  llm_provider: "groq" | "gemini" | "groq+gemini" | "grounded_monograph_templates";
  groq_active: boolean;
  gemini_active: boolean;
  supabase_live: boolean;
  firebase_live: boolean;
  redis_connected: boolean;
}

async function apiFetch<T>(path: string, init?: RequestInit): Promise<T> {
  const resp = await fetch(`${API_URL}${path}`, {
    ...init,
    headers: {
      "Content-Type": "application/json",
      ...(init?.headers || {}),
    },
    cache: "no-store",
  });
  if (!resp.ok) {
    const errText = await resp.text();
    throw new Error(errText || `HTTP ${resp.status}`);
  }
  return resp.json() as Promise<T>;
}

export const pharmaApi = {
  getHealth: () => apiFetch<HealthStatus>("/health"),
  getTelemetry: (track: TrackFilter) =>
    apiFetch<Record<string, unknown>>(
      `/api/dashboard/telemetry${track !== "All" ? `?track_type=${track}` : ""}`
    ),
  getLeads: (track: TrackFilter) =>
    apiFetch<{ count: number; leads: LeadRecord[] }>(
      `/api/leads${track !== "All" ? `?track_type=${track}` : ""}`
    ),
  getLeadDetail: (leadId: string) =>
    apiFetch<Record<string, unknown>>(`/api/leads/${leadId}`),
  updateLeadStage: (leadId: string, stage: string) =>
    apiFetch(`/api/leads/${leadId}/stage`, {
      method: "PATCH",
      body: JSON.stringify({ stage }),
    }),
  rejectLead: (leadId: string, rejection_reason: string) =>
    apiFetch(`/api/leads/${leadId}/reject`, {
      method: "POST",
      body: JSON.stringify({ rejection_reason }),
    }),
  overrideRep: (leadId: string, new_rep_id: string, change_reason: string) =>
    apiFetch(`/api/leads/${leadId}/override-rep`, {
      method: "POST",
      body: JSON.stringify({ new_rep_id, change_reason }),
    }),
  getReps: () => apiFetch<{ count: number; reps: SalesRepRecord[] }>("/api/reps"),
  toggleRepAvailability: (repId: string, is_available: boolean) =>
    apiFetch<Record<string, unknown>>(`/api/reps/${repId}/toggle-availability`, {
      method: "POST",
      body: JSON.stringify({ is_available }),
    }),
  getProducts: () =>
    apiFetch<{ count: number; products: ProductRecord[] }>("/api/products"),
  getKolNetwork: () => apiFetch<Record<string, unknown>>("/api/graph/kol-network"),
  getStockouts: () => apiFetch<Record<string, unknown>>("/api/stockouts"),
  reportStockout: (payload: Record<string, unknown>) =>
    apiFetch<Record<string, unknown>>("/api/stockouts/report", {
      method: "POST",
      body: JSON.stringify(payload),
    }),
  getComplianceLogs: () => apiFetch<Record<string, unknown>>("/api/compliance/logs"),
  redTeamTest: (draft_text: string, track_type = "Rx") =>
    apiFetch<Record<string, unknown>>("/api/compliance/red-team-test", {
      method: "POST",
      body: JSON.stringify({ draft_text, track_type }),
    }),
  reviewCompliance: (logId: string, approval_status: "Approved" | "Rejected") =>
    apiFetch(`/api/compliance/${logId}/review`, {
      method: "POST",
      body: JSON.stringify({ approval_status }),
    }),
  getSafetyEvents: () => apiFetch<Record<string, unknown>>("/api/safety/events"),
  getMlMetrics: () => apiFetch<Record<string, unknown>>("/api/ml/metrics"),
  submitMlFeedback: (lead_id: string, is_positive: boolean) =>
    apiFetch("/api/ml/feedback", {
      method: "POST",
      body: JSON.stringify({ lead_id, is_positive }),
    }),
  askBi: (question: string) =>
    apiFetch<Record<string, unknown>>("/api/bi/ask", {
      method: "POST",
      body: JSON.stringify({ question }),
    }),
  getCopilotBriefing: (payload: Record<string, unknown>) =>
    apiFetch<Record<string, unknown>>("/api/copilot/briefing", {
      method: "POST",
      body: JSON.stringify(payload),
    }),
  simulateSurge: () =>
    apiFetch<Record<string, unknown>>("/api/demo/simulate-surge", {
      method: "POST",
    }),
};
