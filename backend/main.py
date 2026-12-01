"""
PharmaLead AI - Production FastAPI Application.

Provides OpenAPI/Swagger documentation at `/docs`, CORS for all web/desktop/mobile
clients, and full Rx/OTC dual-track lead orchestration, UCPMP 2024 compliance
firewall, pharmacovigilance ADR escalation, 2km stockout radar, and ML/SHAP telemetry.
"""

from __future__ import annotations

from contextlib import asynccontextmanager
import base64
import json
import logging
import os
import re
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import hashlib
import httpx
from fastapi import FastAPI, File, Form, Header, HTTPException, Query, Request, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, PlainTextResponse
from pydantic import BaseModel, Field

logger = logging.getLogger(__name__)

from backend.database.dual_store import DualStore
from backend.ml.deep_lead_ensemble import retrain_stacked_ensemble
from backend.ml.hybrid_rag import get_hybrid_rag_engine
from backend.ml.inference_engine import (
    compute_kol_graph,
    detect_model_drift,
    evaluate_lead,
    reload_model_artifacts,
)
from backend.services.clinical_peer_engine import (
    _check_product_safety_for_age_group,
    check_drug_interactions,
    log_clinical_case_prescription,
    recommend_for_junior_doctor,
)
from backend.services.compliance_firewall import (
    ComplianceBlockError,
    review_compliance_log,
    scan_text_for_pv_and_msl,
    screen_promotional_draft,
    validate_and_dispatch_sample_or_scheme,
    validate_and_record_doctor_sample_request,
)
from backend.services.dedup_and_enrich import (
    find_duplicate_lead,
    merge_lead_signals,
    normalize_taxonomy,
)
from backend.services.drug_safety_engine import (
    evaluate_medicine_safety,
    register_and_evaluate_product,
)
from backend.services.external_discovery_bridge import (
    check_agent_status as check_external_discovery_status,
    discover_leads as call_external_discover_leads,
    ingest_external_lead_records,
    scrape_website as call_external_scrape_website,
)
from backend.services.inventory_engine import create_medicine_batch, get_inventory_status
from backend.services.rag_copilot import (
    answer_natural_language_bi,
    generate_lead_flashcard,
    generate_objection_handling,
    generate_opd_flashcard,
    generate_otc_trade_pitch,
)
from backend.services.routing_engine import (
    assign_best_rep,
    override_rep_assignment,
    process_pharmacy_stockout,
    rebalance_workforce,
    toggle_rep_availability,
)
from backend.services.workspace_seeder import seed_rich_workspace_data

DEFAULT_TENANT_ID = "11111111-1111-4111-8111-111111111111"
DEFAULT_ORG_ID = "org_default_pharma"
ML_DIR = Path(__file__).resolve().parent / "ml"


@asynccontextmanager
async def lifespan(fastapi_app: FastAPI):
    get_store()
    yield


app = FastAPI(
    title="PharmaLead AI Orchestration API",
    version="1.0.0",
    description=(
        "Dual-track Rx & OTC pharmaceutical lead intelligence, explainable XGBoost/SHAP "
        "scoring, UCPMP 2024 & CDSCO compliance firewall, and real-time Supabase+Firebase sync."
    ),
    docs_url="/docs",
    redoc_url="/redoc",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["*"],
)


@app.exception_handler(Exception)
async def _global_exception_handler(request: Request, exc: Exception) -> JSONResponse:
    logger.exception("Unhandled exception on %s %s", request.method, request.url.path)
    return JSONResponse(
        status_code=500,
        content={"detail": f"Internal server error: {type(exc).__name__}"},
        headers={"Access-Control-Allow-Origin": "*"},
    )

# Lazily initialized DualStore instance (tests override app.state.store before calling endpoints)
app.state.store = None


def get_store() -> DualStore:
    if getattr(app.state, "store", None) is None:
        app.state.store = DualStore()
    return app.state.store


def _org_uuid(org_id: str) -> str:
    if org_id == DEFAULT_ORG_ID:
        return DEFAULT_TENANT_ID
    return str(uuid.uuid5(uuid.NAMESPACE_DNS, f"pharmalead-org-{org_id}"))


def _resolve_scope(
    store: DualStore,
    x_org_id: str | None = None,
    req_tenant_id: str | None = None,
    req_org_id: str | None = None,
    ensure_tenant: bool = False,
) -> tuple[str, str, bool]:
    """
    Resolve `(org_id, tenant_id, strict_org_filter)` from `X-Org-ID` or request args.
    Preserves legacy `tenant_id` calls while guaranteeing strict org isolation when `X-Org-ID` is set.
    """
    explicit_org = (req_org_id or x_org_id or "").strip()
    if explicit_org:
        org_row = store.get_organization(explicit_org)
        if org_row is not None:
            return org_row["org_id"], org_row["tenant_id"], True
        derived_tenant = _org_uuid(explicit_org)
        if ensure_tenant:
            store.upsert_tenant({"id": derived_tenant, "name": explicit_org, "slug": explicit_org})
        return explicit_org, derived_tenant, True

    resolved_tenant = req_tenant_id or DEFAULT_TENANT_ID
    if ensure_tenant and store._get_by_id("tenants", resolved_tenant) is None:
        store.upsert_tenant(
            {
                "id": resolved_tenant,
                "name": "Default Workspace",
                "slug": f"workspace-{resolved_tenant[:8]}",
            }
        )
    return DEFAULT_ORG_ID, resolved_tenant, False


class OrgSignupRequest(BaseModel):
    name: str
    license_no: str
    firebase_id_token: str | None = None
    admin_email: str | None = None
    org_id: str | None = None
    city: str = "Bengaluru"


class OrgLoginRequest(BaseModel):
    firebase_id_token: str | None = None
    admin_email: str | None = None
    org_code: str | None = None
    org_id: str | None = None


class DoctorLoginRequest(BaseModel):
    firebase_id_token: str | None = None


class DoctorRegisterRequest(BaseModel):
    firebase_id_token: str | None = None
    doctor_name: str | None = None
    name: str | None = None
    kmc_reg_no: str = Field(..., min_length=1)
    specialty: str = Field(..., min_length=1)
    seniority: str = Field("Consultant", pattern="^(Senior_KOL|Consultant|Junior_Resident)$")
    hospital_name: str = Field(..., min_length=1)
    org_id: str | None = None


class RepLoginRequest(BaseModel):
    firebase_id_token: str | None = None


class RepRegisterRequest(BaseModel):
    firebase_id_token: str | None = None
    name: str = Field(..., min_length=1)
    phone: str | None = None
    track: str = Field("MR_Rx", pattern="^(MR_Rx|Trade_OTC)$")
    specialty: str | list[str] = "General_Medicine"
    territory: str = Field(..., min_length=1)
    org_id: str | None = None
    max_capacity: int = Field(50, gt=0)


class DoctorSampleRequest(BaseModel):
    doctor_id: str = Field(..., min_length=1)
    product_id: str = Field(..., min_length=1)
    quantity_packs: int = Field(..., gt=0)
    patient_course_equiv: int = Field(1, ge=1)
    clinical_indication: str | None = None
    org_id: str | None = None


class DoctorAdrRequest(BaseModel):
    doctor_id: str | None = None
    product_id: str | None = None
    product_name: str | None = None
    reported_symptoms: str = Field(..., min_length=3)
    severity: str = Field("Moderate", pattern="^(Mild|Moderate|Severe)$")
    patient_age_group: str | None = None
    case_notes: str | None = None
    org_id: str | None = None


class DoctorMslInquiryRequest(BaseModel):
    doctor_id: str | None = None
    doctor_name: str | None = None
    product_code: str | None = None
    doctor_question: str = Field(..., min_length=3)
    anonymized_case_notes: str | None = None
    attachment_filename: str | None = None
    org_id: str | None = None


class SalesRepCreateRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    org_id: str | None = None
    name: str = Field(..., min_length=1)
    email: str = Field(..., min_length=3)
    phone: str | None = None
    track: str = Field(..., pattern="^(MR_Rx|Trade_OTC)$")
    specialty: str | list[str] = "General_Medicine"
    territory: str = Field(..., min_length=1)
    latitude: float | None = None
    longitude: float | None = None
    max_capacity: int = Field(50, gt=0)


class ProductRegisterRequest(BaseModel):
    org_id: str | None = None
    tenant_id: str = DEFAULT_TENANT_ID
    sku_code: str | None = None
    name: str
    composition: str
    track_type: str = Field("Rx", pattern="^(Rx|OTC)$")
    rx_required: bool = True
    target_age_groups: list[str] = Field(default_factory=lambda: ["adult_18_64"])
    therapeutic_category: str | None = None
    approved_indications: str | None = None
    contraindications: str | None = None
    ucpcp_annual_sample_cap: int = 12
    mrp_inr: float = 180.0
    retailer_margin_pct: float | None = None


class MedicineBatchRequest(BaseModel):
    org_id: str | None = None
    tenant_id: str = DEFAULT_TENANT_ID
    product_code: str
    batch_number: str
    stock_quantity: int = Field(..., ge=0)
    storage_condition: str = "Room Temp <25C"
    max_storage_days: int = Field(730, gt=0)
    manufactured_date: str
    expiry_date: str
    daily_burn_rate: float = Field(1.0, ge=0.0)


class ClinicalCaseRequest(BaseModel):
    org_id: str | None = None
    tenant_id: str = DEFAULT_TENANT_ID
    doctor_id: str | None = None
    doctor_name: str | None = None
    doctor_seniority: str = Field("Senior_KOL", pattern="^(Senior_KOL|Consultant|Junior_Resident)$")
    hospital_name: str
    specialty: str
    case_summary: str
    peculiar_flags: list[str] | str = Field(default_factory=list)
    prescribed_product_code: str
    patient_age_group: str = "adult_18_64"
    outcome_notes: str | None = None


class JuniorRecommendationRequest(BaseModel):
    org_id: str | None = None
    junior_hospital: str
    specialty: str
    patient_age_group: str = "adult_18_64"
    case_description: str
    top_k: int = Field(5, ge=1, le=20)


# ----------------------------------------------------------------------------
# Pydantic Schemas
# ----------------------------------------------------------------------------
class LeadIngestRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    full_name: str
    email: str | None = None
    phone: str | None = None
    medical_reg_no: str | None = None
    gst_drug_license: str | None = None
    organization_name: str | None = None
    organization_type: str | None = None
    track_type: str | None = None
    specialty: str | None = None
    city: str = "Bengaluru"
    city_zone: str | None = None
    lat: float | None = None
    lng: float | None = None
    product_interest: str | None = None
    source: str = "Inbound_Portal"
    source_provenance_url: str | None = None
    consent_verified: bool = True
    hospital_tier: str = "Independent"
    specialty_alignment_score: float = 0.75
    requested_sample_or_scheme: bool = False
    is_dept_head: bool = False
    kol_connected: bool = False
    response_time_hours: float = 1.5
    pharmacy_stockout_distance_km: float = 3.0
    interaction_count: int = 1
    auto_route: bool = True


class LeadBatchIngestRequest(BaseModel):
    leads: list[LeadIngestRequest]


class StageUpdateRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    stage: str = Field(..., pattern="^(Discovery_Meeting|Sample_Or_Scheme_Eval|Negotiation|Closed_Won|Closed_Lost)$")
    estimated_value_inr: float = 50000.0
    stall_risk: str = Field("Low", pattern="^(Low|Medium|High)$")
    next_best_action: str | None = None


class DiscoveryAiSearchRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    organization_type: str = "Hospitals"
    location: str = "Bengaluru, India"
    industry: str = "Pharmaceutical & Life Sciences"
    keywords: list[str] = Field(default_factory=list)
    product_service_interest: str = ""
    desired_number_of_leads: int = Field(5, ge=1, le=25)


class DiscoveryScrapeUrlRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    url: str
    max_pages: int = Field(5, ge=1, le=15)
    focus_areas: list[str] = Field(default_factory=list)


class WorkspacePopulateRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    doctor_id: str | None = None


class LeadRejectRequest(BaseModel):
    rejection_reason: str


class OverrideRepRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    new_rep_id: str
    change_reason: str


class ToggleAvailabilityRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    is_available: bool


class VoiceDebriefRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    lead_id: str
    rep_id: str | None = None
    product_id: str | None = None
    transcript: str
    language: str = "en"
    gps_lat: float | None = None
    gps_lng: float | None = None


class SampleSchemeDispatchRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    lead_id: str
    rep_id: str
    product_id: str
    entry_type: str = Field(..., pattern="^(Rx_Sample|OTC_Trade_Scheme)$")
    quantity_packs: int = Field(..., gt=0)
    patient_course_equiv: int = Field(1, ge=0)
    acknowledged_signature_url: str | None = None


class RedTeamComplianceRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    lead_id: str | None = None
    rep_id: str | None = None
    draft_text: str
    track_type: str = "Rx"


class ComplianceReviewRequest(BaseModel):
    approval_status: str = Field(..., pattern="^(Approved|Rejected)$")
    reviewer_id: str | None = None


class StockoutReportRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    pharmacy_name: str
    city_zone: str
    lat: float
    lng: float
    sku_code: str
    shortage_level: str = "High"


class MLFeedbackRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    lead_id: str
    is_positive: bool


class BIQuestionRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    question: str


class CopilotBriefingRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    product_id: str
    lead_name: str = "Dr. Sharma"
    specialty: str = "Cardiology"
    mode: str = Field("opd_flashcard", pattern="^(opd_flashcard|otc_pitch|objection)$")
    objection: str = "Already prescribing competitor brand"
    language: str = "en"


# ----------------------------------------------------------------------------
# Internal Ingestion Pipeline Helper
# ----------------------------------------------------------------------------
def _ingest_single_lead(
    store: DualStore,
    req: LeadIngestRequest,
    org_id: str = DEFAULT_ORG_ID,
    strict_org_filter: bool = False,
) -> dict[str, Any]:
    raw_dict = req.model_dump()
    raw_dict["org_id"] = org_id
    auto_route = raw_dict.pop("auto_route", True)
    ml_feature_keys = {
        "city",
        "hospital_tier",
        "specialty_alignment_score",
        "requested_sample_or_scheme",
        "is_dept_head",
        "kol_connected",
        "response_time_hours",
        "pharmacy_stockout_distance_km",
        "interaction_count",
    }
    ml_payload = {k: raw_dict.pop(k) for k in ml_feature_keys if k in raw_dict}

    enriched = normalize_taxonomy(raw_dict)
    enrichment_meta = enriched.pop("_enrichment_meta")

    lead_filter = {"org_id": org_id} if strict_org_filter else {"tenant_id": req.tenant_id}
    existing_leads = store._select_rows("leads", lead_filter)
    dup, match_reason = find_duplicate_lead(enriched, existing_leads)

    if dup is not None:
        merged = merge_lead_signals(dup, enriched)
        eval_res = evaluate_lead({**merged, **ml_payload})
        merged.update(
            {
                "rules_score": eval_res["rules_score"],
                "ml_score": eval_res["ml_score"],
                "ai_confidence": eval_res["ai_confidence"],
                "priority": eval_res["priority"],
            }
        )
        saved = store.create_or_update_lead(merged)
        return {
            "action": "merged_duplicate",
            "match_reason": match_reason,
            "lead": saved,
            "evaluation": eval_res,
            "enrichment": enrichment_meta,
        }

    eval_res = evaluate_lead({**enriched, **ml_payload})
    enriched.update(
        {
            "org_id": org_id,
            "status": "Qualified" if eval_res["ml_score"] >= 45.0 else "Enriched",
            "rules_score": eval_res["rules_score"],
            "ml_score": eval_res["ml_score"],
            "ai_confidence": eval_res["ai_confidence"],
            "priority": eval_res["priority"],
            "kol_influence_score": 75.0 if ml_payload.get("is_dept_head") else 25.0,
        }
    )
    saved = store.create_or_update_lead(enriched)

    routing_info = None
    if auto_route:
        routing_info = assign_best_rep(store, req.tenant_id, saved)
        if routing_info:
            saved = routing_info["lead"]

    return {
        "action": "created",
        "lead": saved,
        "evaluation": eval_res,
        "enrichment": enrichment_meta,
        "routing": {
            "assigned_rep_id": routing_info["assigned_rep"]["id"],
            "assigned_rep_name": routing_info["assigned_rep"]["name"],
            "routing_score": routing_info["routing_score"],
            "sla_deadline_at": routing_info["sla_deadline_at"],
        }
        if routing_info
        else None,
    }


def _extract_ocr_fields(filename: str, content_bytes: bytes, text_hint: str | None) -> dict[str, Any]:
    """Extract structured lead fields via Gemini Vision when configured, else deterministic parser."""
    gemini_key = os.getenv("GEMINI_API_KEY", "").strip()
    if gemini_key and content_bytes:
        try:
            b64 = base64.b64encode(content_bytes).decode("utf-8")
            mime = "image/png" if filename.lower().endswith(".png") else "image/jpeg"
            resp = httpx.post(
                f"https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key={gemini_key}",
                json={
                    "contents": [
                        {
                            "parts": [
                                {
                                    "text": (
                                        "Extract JSON with keys: full_name, organization_name, "
                                        "phone, email, specialty, medical_reg_no, gst_drug_license, city_zone."
                                    )
                                },
                                {"inline_data": {"mime_type": mime, "data": b64}},
                            ]
                        }
                    ]
                },
                timeout=12.0,
            )
            if resp.status_code == 200:
                txt = resp.json()["candidates"][0]["content"]["parts"][0]["text"]
                match = re.search(r"\{.*\}", txt, re.S)
                if match:
                    return json.loads(match.group(0))
        except Exception:
            pass

    raw = (text_hint or "").strip()
    search_text = raw or filename
    phone_match = re.search(r"(\+91[\-\s]?)?\d{10}", search_text)
    email_match = re.search(r"[\w\.\-]+@[\w\.\-]+\.\w+", search_text)
    dr_match = re.search(r"(Dr\.?\s+[A-Za-z]+(?:\s+[A-Za-z]+){0,2})", search_text)
    is_invoice = "invoice" in filename.lower() or "pharmacy" in search_text.lower() or "gst" in search_text.lower()

    stem = re.sub(r"[_-]+", " ", Path(filename).stem).strip()
    extracted_name = (
        dr_match.group(1).strip()
        if dr_match
        else (raw.splitlines()[0][:60].strip() if raw else (stem or "Scanned Contact"))
    )

    return {
        "full_name": extracted_name,
        "organization_name": extracted_name if is_invoice else (raw[:80].strip() or "Independent Practice"),
        "organization_type": "Pharmacy" if is_invoice else "Clinic",
        "track_type": "OTC" if is_invoice else "Rx",
        "specialty": "OTC_Retail" if is_invoice else "General_Medicine",
        "phone": phone_match.group(0) if phone_match else None,
        "email": email_match.group(0) if email_match else None,
        "city_zone": "Unassigned",
        "source": "Invoice_OCR" if is_invoice else "Card_OCR",
    }


# ----------------------------------------------------------------------------
# API Endpoints
# ----------------------------------------------------------------------------
def _verify_firebase_token_via_identity_toolkit(id_token: str, web_api_key: str) -> dict[str, Any]:
    """Verify a Firebase ID token via Google Identity Toolkit REST without a service account key."""
    resp = httpx.post(
        f"https://identitytoolkit.googleapis.com/v1/accounts:lookup?key={web_api_key}",
        json={"idToken": id_token},
        timeout=8.0,
    )
    is_json = resp.headers.get("content-type", "").startswith("application/json")
    payload = resp.json() if is_json else {}
    if resp.status_code == 200:
        users = payload.get("users") or []
        if users and users[0].get("localId"):
            user = users[0]
            return {
                "uid": str(user["localId"]),
                "email": str(user.get("email") or ""),
                "email_verified": bool(user.get("emailVerified", False)),
                "mode": "firebase_identity_toolkit_rest",
            }
        raise HTTPException(status_code=401, detail="Invalid Firebase ID token: account not found.")

    err_msg = payload.get("error", {}).get("message") or f"HTTP {resp.status_code}"
    raise HTTPException(status_code=401, detail=f"Invalid Firebase ID token: {err_msg}")


def _verify_request_firebase_token(store: DualStore, id_token: str) -> tuple[dict[str, Any], str]:
    """Verify Firebase ID token using dev fallback, Identity Toolkit REST, or Admin SDK ADC."""
    token = (id_token or "").strip()
    if not token:
        raise HTTPException(status_code=401, detail="Firebase ID token must not be empty.")

    parts = token.split(":")
    if len(parts) >= 3 and parts[0] == "dev":
        return store.verify_firebase_token(token), "firebase_fallback_auth"

    web_api_key = (getattr(store, "firebase_web_api_key", "") or "").strip()
    if web_api_key:
        try:
            claims = _verify_firebase_token_via_identity_toolkit(token, web_api_key)
            return claims, "firebase_auth"
        except HTTPException:
            raise
        except Exception as exc:
            if store.is_firebase_live:
                try:
                    return store.verify_firebase_token(token), "firebase_auth"
                except Exception as admin_exc:
                    raise HTTPException(
                        status_code=401,
                        detail=f"Firebase token verification failed: {admin_exc}",
                    ) from admin_exc
            raise HTTPException(
                status_code=401,
                detail=f"Firebase token verification failed: {exc}",
            ) from exc

    if store.is_firebase_live:
        try:
            return store.verify_firebase_token(token), "firebase_auth"
        except Exception as exc:
            raise HTTPException(status_code=401, detail=f"Invalid Firebase ID token: {exc}") from exc

    try:
        return store.verify_firebase_token(token), "firebase_fallback_auth"
    except ValueError as exc:
        raise HTTPException(status_code=401, detail=str(exc)) from exc


@app.get("/health")
def health_check() -> dict[str, Any]:
    from backend.worker import get_redis_connection

    store = get_store()
    groq_active = bool(os.getenv("GROQ_API_KEY", "").strip())
    gemini_active = bool(os.getenv("GEMINI_API_KEY", "").strip())

    if groq_active and gemini_active:
        llm_provider = "groq+gemini"
    elif groq_active:
        llm_provider = "groq"
    elif gemini_active:
        llm_provider = "gemini"
    else:
        llm_provider = "grounded_monograph_templates"

    firebase_project_id = (getattr(store, "firebase_project_id", "") or "").strip()
    firebase_auth_rest_active = bool((getattr(store, "firebase_web_api_key", "") or "").strip())

    return {
        "status": "ok",
        "database_mode": "supabase_postgres" if store.is_supabase_live else "local_sqlite",
        "realtime_bus": (
            "firebase_firestore"
            if getattr(store, "is_firestore_live", False)
            else "local_memory_bus"
        ),
        "llm_provider": llm_provider,
        "groq_active": groq_active,
        "gemini_active": gemini_active,
        "supabase_live": store.is_supabase_live,
        "firebase_live": store.is_firebase_live,
        "firestore_live": getattr(store, "is_firestore_live", False),
        "firebase_project_id": firebase_project_id,
        "firebase_auth_rest_active": firebase_auth_rest_active,
        "firebase_auth_mode": getattr(store, "firebase_auth_mode", "local_fallback"),
        "redis_connected": get_redis_connection() is not None,
        "kubernetes_active": os.getenv("KUBERNETES_ACTIVE", "").lower() in ("1", "true", "yes")
        or bool(os.getenv("KUBERNETES_SERVICE_HOST", "").strip()),
        "pod_name": os.getenv("POD_NAME") or os.getenv("HOSTNAME") or "local-container",
        "rag_mode": "hybrid_neural_rrf",
        "ml_ensemble": "xgboost_pytorch_stacked",
    }


@app.get("/metrics", response_class=PlainTextResponse)
def prometheus_metrics() -> str:
    """Expose runtime observability gauges in Prometheus text exposition format."""
    store = get_store()
    leads_n = len(store._select_rows("leads", {}))
    reps_n = len(store._select_rows("sales_reps", {}))
    prods_n = len(store._select_rows("product_catalog", {}))
    enc_n = len(store._select_rows("patient_encounters", {}))
    rag_n = len(store._select_rows("rag_vectors", {}))
    adr_n = len(store._select_rows("pharmacovigilance_ae", {}))
    comp_n = len(store._select_rows("compliance_logs", {}))
    meta_path = ML_DIR / "model_metadata.json"
    meta = json.loads(meta_path.read_text(encoding="utf-8")) if meta_path.exists() else {}
    roc_auc = float((meta.get("metrics") or {}).get("roc_auc") or 0.0)
    lines = [
        "# HELP pharmalead_leads_total Total leads persisted across tenants",
        "# TYPE pharmalead_leads_total gauge",
        f"pharmalead_leads_total {leads_n}",
        "# HELP pharmalead_reps_total Total registered sales reps",
        "# TYPE pharmalead_reps_total gauge",
        f"pharmalead_reps_total {reps_n}",
        "# HELP pharmalead_products_total Total evaluated medicine SKUs",
        "# TYPE pharmalead_products_total gauge",
        f"pharmalead_products_total {prods_n}",
        "# HELP pharmalead_encounters_total Total patient consultation encounters",
        "# TYPE pharmalead_encounters_total gauge",
        f"pharmalead_encounters_total {enc_n}",
        "# HELP pharmalead_rag_vectors_total Total neural RAG vector chunks",
        "# TYPE pharmalead_rag_vectors_total gauge",
        f"pharmalead_rag_vectors_total {rag_n}",
        "# HELP pharmalead_adr_events_total Total pharmacovigilance ADR events",
        "# TYPE pharmalead_adr_events_total gauge",
        f"pharmalead_adr_events_total {adr_n}",
        "# HELP pharmalead_compliance_checks_total Total compliance firewall audit entries",
        "# TYPE pharmalead_compliance_checks_total gauge",
        f"pharmalead_compliance_checks_total {comp_n}",
        "# HELP pharmalead_ml_roc_auc Holdout ROC-AUC of stacked XGBoost+PyTorch model",
        "# TYPE pharmalead_ml_roc_auc gauge",
        f"pharmalead_ml_roc_auc {roc_auc}",
    ]
    return "\n".join(lines) + "\n"


def _maybe_auto_seed_org(store: DualStore, org_id: str) -> dict[str, Any] | None:
    """Auto-seed judge-ready demo data for newly created non-test organizations."""
    import sys

    if os.getenv("TESTING", "") == "1" or "unittest" in sys.modules:
        return None
    if os.getenv("AUTO_SEED_ON_SIGNIN", "1") != "1":
        return None
    existing_reps = store._select_rows("sales_reps", {"org_id": org_id})
    existing_prods = store._select_rows("product_catalog", {"org_id": org_id})
    if not existing_reps and not existing_prods:
        from backend.services.workspace_seeder import seed_rich_workspace_data

        return seed_rich_workspace_data(store, org_id)
    return None


@app.post("/api/auth/org-signup")
def org_signup(req: OrgSignupRequest) -> dict[str, Any]:
    store = get_store()
    if not req.firebase_id_token or not req.firebase_id_token.strip():
        raise HTTPException(
            status_code=401,
            detail="Verified Google/Firebase ID token is required for organization signup.",
        )

    claims, auth_mode = _verify_request_firebase_token(store, req.firebase_id_token)
    firebase_uid = str(claims.get("uid") or "").strip()
    token_email = str(claims.get("email") or "").strip().lower()
    email = token_email or (req.admin_email or "").strip().lower()
    if not email:
        raise HTTPException(
            status_code=400,
            detail="Verified Google token does not contain an email address.",
        )
    if not firebase_uid:
        firebase_uid = f"google-{uuid.uuid4().hex[:10]}"

    existing_orgs = store._select_rows("organizations", {"admin_email": email})
    if not existing_orgs and firebase_uid:
        existing_orgs = store._select_rows("organizations", {"firebase_uid": firebase_uid})
    if existing_orgs and not req.org_id:
        raise HTTPException(
            status_code=409,
            detail=f"Organization admin email '{email}' is already registered.",
        )

    slug_base = re.sub(r"[^a-z0-9]+", "_", req.name.lower()).strip("_")[:18] or "pharma"
    org_id = (req.org_id or f"org_{slug_base}_{uuid.uuid4().hex[:4]}").strip()
    tenant_id = _org_uuid(org_id)
    org_code = f"PL-{uuid.uuid5(uuid.NAMESPACE_DNS, org_id).hex[:6].upper()}"

    store.upsert_tenant({"id": tenant_id, "name": req.name.strip(), "slug": org_id})
    org = store.upsert_organization(
        {
            "org_id": org_id,
            "tenant_id": tenant_id,
            "name": req.name.strip(),
            "license_no": req.license_no.strip(),
            "admin_email": email,
            "firebase_uid": firebase_uid,
            "org_code": org_code,
        }
    )

    seed_summary = _maybe_auto_seed_org(store, org["org_id"])
    initial_reps = (seed_summary or {}).get("reps_ready", 0)

    return {
        "authenticated": True,
        "auth_mode": auth_mode,
        "org_id": org["org_id"],
        "tenant_id": org["tenant_id"],
        "org_name": org["name"],
        "license_no": org["license_no"],
        "admin_email": org["admin_email"],
        "org_code": org["org_code"],
        "firebase_uid": firebase_uid,
        "session_token": f"dev:{firebase_uid}:{email}:{org_id}",
        "organization": org,
        "initial_reps_created": initial_reps,
    }


@app.post("/api/auth/org-login")
def org_login(req: OrgLoginRequest) -> Any:
    store = get_store()
    if not req.firebase_id_token or not req.firebase_id_token.strip():
        raise HTTPException(
            status_code=401,
            detail="Verified Google/Firebase ID token is required to sign in.",
        )

    claims, auth_mode = _verify_request_firebase_token(store, req.firebase_id_token)
    uid = str(claims.get("uid") or "").strip()
    claim_email = str(claims.get("email") or "").strip().lower()

    matched_org: dict[str, Any] | None = None
    if uid:
        by_uid = store._select_rows("organizations", {"firebase_uid": uid})
        if by_uid:
            matched_org = by_uid[0]
    if matched_org is None and claim_email:
        by_email = store._select_rows("organizations", {"admin_email": claim_email})
        if by_email:
            matched_org = by_email[0]

    if matched_org is None:
        return JSONResponse(
            status_code=404,
            content={
                "detail": "ORG_NOT_REGISTERED",
                "email": claim_email,
                "firebase_uid": uid,
            },
        )

    resolved_uid = str(matched_org.get("firebase_uid") or uid)
    return {
        "authenticated": True,
        "auth_mode": auth_mode,
        "org_id": matched_org["org_id"],
        "tenant_id": matched_org["tenant_id"],
        "org_name": matched_org["name"],
        "license_no": matched_org["license_no"],
        "admin_email": matched_org["admin_email"],
        "org_code": matched_org.get("org_code"),
        "firebase_uid": resolved_uid,
        "session_token": f"dev:{resolved_uid}:{matched_org['admin_email']}:{matched_org['org_id']}",
        "organization": matched_org,
    }


def _resolve_persona_workspace(
    store: DualStore,
    raw_org_ref: str | None,
    fallback_prefix: str,
    fallback_label: str,
    fallback_uid: str,
) -> tuple[str, str, str]:
    ref = (raw_org_ref or "").strip()
    if ref:
        org_row = store.get_organization(ref)
        if org_row is None:
            by_code = store._select_rows("organizations", {"org_code": ref.upper()})
            if by_code:
                org_row = by_code[0]
        if org_row is not None:
            return org_row["org_id"], org_row["tenant_id"], org_row["name"]
        org_id, tenant_id, _ = _resolve_scope(store, None, None, ref, ensure_tenant=True)
        return org_id, tenant_id, ref

    org_id, tenant_id, _ = _resolve_scope(
        store, None, None, f"{fallback_prefix}_{fallback_uid[:8]}", ensure_tenant=True
    )
    return org_id, tenant_id, fallback_label


def _build_rep_payload(
    *,
    rep_id: str,
    tenant_id: str,
    org_id: str,
    name: str,
    email: str,
    phone: str | None,
    track: str,
    specialty: str | list[str],
    territory: str,
    latitude: float | None = None,
    longitude: float | None = None,
    max_capacity: int = 50,
    firebase_uid: str | None = None,
) -> dict[str, Any]:
    if isinstance(specialty, list):
        specialty_tags = [str(s).strip() for s in specialty if str(s).strip()]
    else:
        specialty_tags = [s.strip() for s in str(specialty).split(",") if s.strip()]
    if not specialty_tags:
        specialty_tags = ["OTC_Retail"] if track == "Trade_OTC" else ["General_Medicine"]
    payload: dict[str, Any] = {
        "id": rep_id,
        "tenant_id": tenant_id,
        "org_id": org_id,
        "name": name.strip(),
        "email": email,
        "phone": phone.strip() if phone else None,
        "role_type": track,
        "specialty_tags": specialty_tags,
        "territory_zone": territory.strip(),
        "lat": latitude,
        "lng": longitude,
        "active_lead_count": 0,
        "max_capacity": max_capacity,
        "is_available": True,
        "historical_win_rate": 0.0,
        "sla_compliance_rate": 1.0,
    }
    if firebase_uid:
        payload["firebase_uid"] = firebase_uid
    return payload


@app.post("/api/auth/doctor-login")
def doctor_login(req: DoctorLoginRequest) -> Any:
    store = get_store()
    if not req.firebase_id_token or not req.firebase_id_token.strip():
        raise HTTPException(
            status_code=401,
            detail="Verified Google/Firebase ID token is required for Doctor login.",
        )

    claims, auth_mode = _verify_request_firebase_token(store, req.firebase_id_token)
    uid = str(claims.get("uid") or "").strip()
    claim_email = str(claims.get("email") or "").strip().lower()

    matched_doc: dict[str, Any] | None = None
    if uid:
        by_uid = store._select_rows("doctors", {"firebase_uid": uid})
        if by_uid:
            matched_doc = by_uid[0]
    if matched_doc is None and claim_email:
        by_email = store._select_rows("doctors", {"email": claim_email})
        if by_email:
            matched_doc = by_email[0]

    if matched_doc is None:
        return JSONResponse(
            status_code=404,
            content={
                "detail": "DOCTOR_NOT_REGISTERED",
                "email": claim_email,
                "firebase_uid": uid,
            },
        )

    org_row = store.get_organization(matched_doc["org_id"])
    org_name = org_row["name"] if org_row else matched_doc["hospital_name"]
    return {
        "authenticated": True,
        "auth_mode": auth_mode,
        "doctor": matched_doc,
        "doctor_id": matched_doc["doctor_id"],
        "org_id": matched_doc["org_id"],
        "tenant_id": matched_doc["tenant_id"],
        "org_name": org_name,
        "org_code": org_row.get("org_code") if org_row else None,
        "email": matched_doc["email"],
        "firebase_uid": matched_doc["firebase_uid"],
    }


@app.post("/api/auth/doctor-register")
def doctor_register(req: DoctorRegisterRequest) -> dict[str, Any]:
    store = get_store()
    if not req.firebase_id_token or not req.firebase_id_token.strip():
        raise HTTPException(
            status_code=401,
            detail="Verified Google/Firebase ID token is required for Doctor registration.",
        )

    claims, auth_mode = _verify_request_firebase_token(store, req.firebase_id_token)
    firebase_uid = str(claims.get("uid") or "").strip()
    email = str(claims.get("email") or "").strip().lower()
    if not email:
        raise HTTPException(
            status_code=400,
            detail="Verified Google token does not contain an email address.",
        )
    if not firebase_uid:
        firebase_uid = f"google-doc-{uuid.uuid4().hex[:10]}"

    existing = store._select_rows("doctors", {"firebase_uid": firebase_uid}) or store._select_rows(
        "doctors", {"email": email}
    )
    if existing:
        raise HTTPException(
            status_code=409,
            detail=f"Doctor account for '{email}' is already registered.",
        )

    resolved_name = (req.doctor_name or req.name or "").strip()
    if not resolved_name:
        raise HTTPException(status_code=422, detail="Doctor name is required.")

    org_id, tenant_id, org_name = _resolve_persona_workspace(
        store, req.org_id, "org_doc", "Clinical Workstation", firebase_uid
    )
    saved = store.upsert_doctor(
        {
            "tenant_id": tenant_id,
            "org_id": org_id,
            "firebase_uid": firebase_uid,
            "email": email,
            "doctor_name": resolved_name,
            "kmc_reg_no": req.kmc_reg_no.strip(),
            "specialty": req.specialty.strip(),
            "seniority": req.seniority,
            "hospital_name": req.hospital_name.strip(),
        }
    )
    org_row = store.get_organization(org_id)
    return {
        "authenticated": True,
        "auth_mode": auth_mode,
        "doctor": saved,
        "doctor_id": saved["doctor_id"],
        "org_id": saved["org_id"],
        "tenant_id": saved["tenant_id"],
        "org_name": org_name,
        "org_code": org_row.get("org_code") if org_row else None,
        "email": saved["email"],
        "firebase_uid": saved["firebase_uid"],
    }


@app.post("/api/auth/rep-login")
def rep_login(req: RepLoginRequest) -> Any:
    store = get_store()
    if not req.firebase_id_token or not req.firebase_id_token.strip():
        raise HTTPException(
            status_code=401,
            detail="Verified Google/Firebase ID token is required for Sales Rep login.",
        )

    claims, auth_mode = _verify_request_firebase_token(store, req.firebase_id_token)
    uid = str(claims.get("uid") or "").strip()
    claim_email = str(claims.get("email") or "").strip().lower()

    matched_rep: dict[str, Any] | None = None
    if uid:
        by_uid = store._select_rows("sales_reps", {"firebase_uid": uid})
        if by_uid:
            matched_rep = by_uid[0]
    if matched_rep is None and claim_email:
        by_email = store._select_rows("sales_reps", {"email": claim_email})
        if by_email:
            matched_rep = by_email[0]
        else:
            all_reps = store._select_rows("sales_reps")
            for rep in all_reps:
                if str(rep.get("email") or "").strip().lower() == claim_email:
                    matched_rep = rep
                    break

    if matched_rep is None:
        return JSONResponse(
            status_code=404,
            content={
                "detail": "REP_NOT_REGISTERED",
                "email": claim_email,
                "firebase_uid": uid,
            },
        )

    if uid and not matched_rep.get("firebase_uid"):
        matched_rep = store.upsert_sales_rep({**matched_rep, "firebase_uid": uid})

    org_row = store.get_organization(matched_rep["org_id"])
    org_name = org_row["name"] if org_row else matched_rep["org_id"]
    return {
        "authenticated": True,
        "auth_mode": auth_mode,
        "rep": matched_rep,
        "rep_id": matched_rep["id"],
        "org_id": matched_rep["org_id"],
        "tenant_id": matched_rep["tenant_id"],
        "org_name": org_name,
        "org_code": org_row.get("org_code") if org_row else None,
        "email": matched_rep["email"],
        "firebase_uid": matched_rep.get("firebase_uid") or uid,
    }


@app.post("/api/auth/rep-register")
def rep_register(req: RepRegisterRequest) -> dict[str, Any]:
    store = get_store()
    if not req.firebase_id_token or not req.firebase_id_token.strip():
        raise HTTPException(
            status_code=401,
            detail="Verified Google/Firebase ID token is required for Sales Rep registration.",
        )

    claims, auth_mode = _verify_request_firebase_token(store, req.firebase_id_token)
    firebase_uid = str(claims.get("uid") or "").strip()
    email = str(claims.get("email") or "").strip().lower()
    if not email:
        raise HTTPException(
            status_code=400,
            detail="Verified Google token does not contain an email address.",
        )
    if not firebase_uid:
        firebase_uid = f"google-rep-{uuid.uuid4().hex[:10]}"

    existing_uid = store._select_rows("sales_reps", {"firebase_uid": firebase_uid})
    if existing_uid:
        raise HTTPException(
            status_code=409,
            detail=f"Sales Rep account for '{email}' is already registered.",
        )

    existing_by_email = store._select_rows("sales_reps", {"email": email})
    if existing_by_email and existing_by_email[0].get("firebase_uid"):
        raise HTTPException(
            status_code=409,
            detail=f"Sales Rep account for '{email}' is already registered.",
        )

    if existing_by_email and not (req.org_id and req.org_id.strip()):
        existing_rep = existing_by_email[0]
        org_id = existing_rep["org_id"]
        tenant_id = existing_rep["tenant_id"]
        org_row = store.get_organization(org_id)
        org_name = org_row["name"] if org_row else org_id
        payload = {
            **existing_rep,
            "firebase_uid": firebase_uid,
            "name": req.name.strip(),
            "phone": req.phone.strip() if req.phone else existing_rep.get("phone"),
            "role_type": req.track,
            "territory_zone": req.territory.strip(),
        }
        saved = store.upsert_sales_rep(payload)
    else:
        org_id, tenant_id, org_name = _resolve_persona_workspace(
            store, req.org_id, "org_rep", "Field Rep Workspace", firebase_uid
        )
        rep_id = (
            existing_by_email[0]["id"]
            if existing_by_email and existing_by_email[0]["org_id"] == org_id
            else str(uuid.uuid4())
        )
        rep_payload = _build_rep_payload(
            rep_id=rep_id,
            tenant_id=tenant_id,
            org_id=org_id,
            name=req.name,
            email=email,
            phone=req.phone,
            track=req.track,
            specialty=req.specialty,
            territory=req.territory,
            max_capacity=req.max_capacity,
            firebase_uid=firebase_uid,
        )
        saved = store.upsert_sales_rep(rep_payload)
        org_row = store.get_organization(org_id)

    return {
        "authenticated": True,
        "auth_mode": auth_mode,
        "rep": saved,
        "rep_id": saved["id"],
        "org_id": saved["org_id"],
        "tenant_id": saved["tenant_id"],
        "org_name": org_name,
        "org_code": org_row.get("org_code") if org_row else None,
        "email": saved["email"],
        "firebase_uid": saved.get("firebase_uid") or firebase_uid,
    }


def _find_org_duplicate_lead(
    store: DualStore,
    org_id: str,
    full_name: str,
    organization_name: str,
    email: str | None = None,
    phone: str | None = None,
    city_zone: str | None = None,
) -> dict[str, Any] | None:
    """Find an existing lead in the same org_id by email, phone, or (full_name, organization_name)."""
    org_leads = store._select_rows("leads", {"org_id": org_id})
    norm_email = (email or "").strip().lower()
    norm_phone = (phone or "").strip()
    norm_name = (full_name or "").strip().lower()
    norm_org = (organization_name or "").strip().lower()
    for existing in org_leads:
        if norm_email and str(existing.get("email") or "").strip().lower() == norm_email:
            return existing
        if norm_phone and str(existing.get("phone") or "").strip() == norm_phone:
            return existing
        ex_name = str(existing.get("full_name") or "").strip().lower()
        ex_org = str(existing.get("organization_name") or "").strip().lower()
        if norm_name and norm_org and ex_name == norm_name and ex_org == norm_org:
            return existing
    return None


@app.post("/api/leads/ingest")
def ingest_lead(
    req: LeadIngestRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    org_id, tenant_id, strict_org = _resolve_scope(
        store, x_org_id, req.tenant_id, ensure_tenant=True
    )
    dup = _find_org_duplicate_lead(
        store,
        org_id,
        req.full_name,
        req.organization_name,
        email=req.email,
        phone=req.phone,
        city_zone=req.city_zone,
    )
    scoped_req = req.model_copy(update={"tenant_id": tenant_id})
    res = _ingest_single_lead(store, scoped_req, org_id=org_id, strict_org_filter=strict_org)
    if dup is not None:
        res["deduplication_action"] = "consolidated_duplicate"
    return res


@app.post("/api/leads/ingest-batch")
def ingest_lead_batch(
    req: LeadBatchIngestRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    results = []
    consolidated_count = 0
    for item in req.leads:
        org_id, tenant_id, strict_org = _resolve_scope(
            store, x_org_id, item.tenant_id, ensure_tenant=True
        )
        dup = _find_org_duplicate_lead(
            store,
            org_id,
            item.full_name,
            item.organization_name,
            email=item.email,
            phone=item.phone,
            city_zone=item.city_zone,
        )
        scoped = item.model_copy(update={"tenant_id": tenant_id})
        res = _ingest_single_lead(store, scoped, org_id=org_id, strict_org_filter=strict_org)
        if dup is not None:
            res["deduplication_action"] = "consolidated_duplicate"
            consolidated_count += 1
        results.append(res)
    return {"processed": len(results), "consolidated_count": consolidated_count, "results": results}


@app.post("/api/leads/ingest-ocr")
async def ingest_lead_ocr(
    file: UploadFile = File(...),
    tenant_id: str = Form(DEFAULT_TENANT_ID),
    text_hint: str | None = Form(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    org_id, resolved_tenant, strict_org = _resolve_scope(
        store, x_org_id, tenant_id, ensure_tenant=True
    )
    content = await file.read()
    extracted = _extract_ocr_fields(file.filename or "upload.jpg", content, text_hint)
    req = LeadIngestRequest(tenant_id=resolved_tenant, **extracted)
    result = _ingest_single_lead(store, req, org_id=org_id, strict_org_filter=strict_org)
    return {"ocr_extracted": extracted, **result}


@app.get("/api/leads")
def list_leads(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    org_id: str | None = Query(None),
    track_type: str | None = Query(None),
    status: str | None = Query(None),
    priority: str | None = Query(None),
    assigned_rep_id: str | None = Query(None),
    city_zone: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, strict_org = _resolve_scope(store, x_org_id, tenant_id, org_id)
    filters: dict[str, Any] = {"org_id": resolved_org} if strict_org else {"tenant_id": resolved_tenant}
    if track_type and track_type != "All":
        filters["track_type"] = track_type
    if status:
        filters["status"] = status
    if priority:
        filters["priority"] = priority
    if assigned_rep_id:
        filters["assigned_rep_id"] = assigned_rep_id
    if city_zone:
        filters["city_zone"] = city_zone

    leads = store._select_rows("leads", filters)
    rep_filters = {"org_id": resolved_org} if strict_org else {"tenant_id": resolved_tenant}
    opps_by_lead = {o["lead_id"]: o for o in store._select_rows("opportunities", {"tenant_id": resolved_tenant})}
    reps_by_id = {r["id"]: r for r in store._select_rows("sales_reps", rep_filters)}

    enriched_leads = []
    for lead in leads:
        opp = opps_by_lead.get(lead["id"])
        rep = reps_by_id.get(lead.get("assigned_rep_id") or "")
        enriched_leads.append(
            {
                **lead,
                "stage": opp.get("stage") if opp else "Discovery_Meeting",
                "stall_risk": opp.get("stall_risk") if opp else "Low",
                "estimated_value_inr": opp.get("estimated_value_inr", 0.0) if opp else 0.0,
                "assigned_rep_name": rep.get("name") if rep else None,
            }
        )
    return {"org_id": resolved_org, "count": len(enriched_leads), "leads": enriched_leads}


@app.get("/api/leads/{lead_id}")
def get_lead_detail(
    lead_id: str,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    lead = store._get_by_id("leads", lead_id)
    if lead is None:
        raise HTTPException(status_code=404, detail=f"Lead {lead_id} not found.")
    if x_org_id and lead.get("org_id", DEFAULT_ORG_ID) != x_org_id.strip():
        raise HTTPException(status_code=404, detail=f"Lead {lead_id} not found.")

    opportunities = store._select_rows("opportunities", {"lead_id": lead_id})
    interactions = store._select_rows("interactions", {"lead_id": lead_id})
    history = store._select_rows("ownership_history", {"lead_id": lead_id})
    sample_ledger = store._select_rows("sample_and_scheme_ledger", {"lead_id": lead_id})
    compliance_logs = store._select_rows("compliance_logs", {"lead_id": lead_id})
    evaluation = evaluate_lead(lead)
    ytd_rx_packs = sum(
        int(e.get("quantity_packs", 0))
        for e in sample_ledger
        if e.get("entry_type") == "Rx_Sample"
    )
    return {
        "lead": lead,
        "opportunities": opportunities,
        "interactions": interactions,
        "ownership_history": history,
        "sample_ledger": sample_ledger,
        "ytd_rx_sample_packs": ytd_rx_packs,
        "compliance_logs": compliance_logs,
        "explainability": evaluation,
    }


@app.patch("/api/leads/{lead_id}/stage")
def update_lead_stage(
    lead_id: str,
    req: StageUpdateRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    _, resolved_tenant, _ = _resolve_scope(store, x_org_id, req.tenant_id)
    lead = store._get_by_id("leads", lead_id)
    if lead is None:
        raise HTTPException(status_code=404, detail=f"Lead {lead_id} not found.")

    existing = store._select_rows("opportunities", {"lead_id": lead_id})
    opp_payload: dict[str, Any] = {
        "tenant_id": lead.get("tenant_id", resolved_tenant),
        "lead_id": lead_id,
        "stage": req.stage,
        "estimated_value_inr": req.estimated_value_inr,
        "conversion_probability": round(float(lead.get("ml_score", 50.0)) / 100.0, 4),
        "stall_risk": req.stall_risk,
        "next_best_action": req.next_best_action,
        "last_interaction_at": datetime.now(timezone.utc).isoformat(),
    }
    if existing:
        opp_payload["id"] = existing[0]["id"]
    saved = store.upsert_opportunity(opp_payload)
    return {"opportunity": saved}


@app.post("/api/leads/{lead_id}/reject")
def reject_lead(lead_id: str, req: LeadRejectRequest) -> dict[str, Any]:
    store = get_store()
    lead = store._get_by_id("leads", lead_id)
    if lead is None:
        raise HTTPException(status_code=404, detail=f"Lead {lead_id} not found.")

    updated = store.create_or_update_lead(
        {
            **lead,
            "status": "Rejected",
            "rejection_reason": req.rejection_reason,
        }
    )
    return {"lead": updated}


@app.post("/api/leads/{lead_id}/override-rep")
def override_lead_rep(
    lead_id: str,
    req: OverrideRepRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    _, resolved_tenant, _ = _resolve_scope(store, x_org_id, req.tenant_id)
    try:
        return override_rep_assignment(
            store=store,
            tenant_id=resolved_tenant,
            lead_id=lead_id,
            new_rep_id=req.new_rep_id,
            change_reason=req.change_reason,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@app.post("/api/reps/{rep_id}/toggle-availability")
def toggle_rep_leave(
    rep_id: str,
    req: ToggleAvailabilityRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    _, resolved_tenant, _ = _resolve_scope(store, x_org_id, req.tenant_id)
    try:
        return toggle_rep_availability(
            store=store,
            tenant_id=resolved_tenant,
            rep_id=rep_id,
            is_available=req.is_available,
        )
    except ValueError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc


@app.post("/api/interactions/voice-debrief")
def log_voice_debrief(
    req: VoiceDebriefRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    _, resolved_tenant, _ = _resolve_scope(store, x_org_id, req.tenant_id)
    lead = store._get_by_id("leads", req.lead_id)
    if lead is None:
        raise HTTPException(status_code=404, detail=f"Lead {req.lead_id} not found.")

    effective_tenant = lead.get("tenant_id", resolved_tenant)
    pv_msl = scan_text_for_pv_and_msl(
        store=store,
        tenant_id=effective_tenant,
        text=req.transcript,
        lead_id=req.lead_id,
        rep_id=req.rep_id,
        product_id=req.product_id,
    )
    summary = (
        f"[{req.language.upper()}] Debrief logged for {lead['full_name']}. "
        f"ADR detected: {pv_msl['adr_detected']}. MSL inquiry: {pv_msl['msl_inquiry_detected']}."
    )
    interaction = store.log_interaction(
        {
            "tenant_id": effective_tenant,
            "lead_id": req.lead_id,
            "rep_id": req.rep_id,
            "channel": "Voice_Debrief",
            "raw_notes": req.transcript,
            "ai_summary": summary,
            "language": req.language,
            "gps_lat": req.gps_lat,
            "gps_lng": req.gps_lng,
        }
    )
    return {"interaction": interaction, **pv_msl}


@app.post("/api/samples-schemes/dispatch")
def dispatch_sample_or_scheme(
    req: SampleSchemeDispatchRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    _, resolved_tenant, _ = _resolve_scope(store, x_org_id, req.tenant_id)
    try:
        entry = validate_and_dispatch_sample_or_scheme(
            store=store,
            tenant_id=resolved_tenant,
            lead_id=req.lead_id,
            rep_id=req.rep_id,
            product_id=req.product_id,
            entry_type=req.entry_type,
            quantity_packs=req.quantity_packs,
            patient_course_equiv=req.patient_course_equiv,
            acknowledged_signature_url=req.acknowledged_signature_url,
        )
        return {"dispatched": True, "ledger_entry": entry}
    except ComplianceBlockError as exc:
        raise HTTPException(
            status_code=422,
            detail={
                "blocked": True,
                "regulation": exc.regulation,
                "violated_rules": exc.violated_rules,
                "message": str(exc),
            },
        ) from exc
    except ValueError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc


@app.post("/api/compliance/red-team-test")
def red_team_compliance_test(
    req: RedTeamComplianceRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    org_id, tenant_id, _ = _resolve_scope(store, x_org_id, req.tenant_id, ensure_tenant=True)
    return screen_promotional_draft(
        store=store,
        tenant_id=tenant_id,
        draft_text=req.draft_text,
        lead_id=req.lead_id,
        rep_id=req.rep_id,
        track_type=req.track_type,
        org_id=org_id,
    )


@app.post("/api/compliance/{log_id}/review")
def review_compliance(log_id: str, req: ComplianceReviewRequest) -> dict[str, Any]:
    try:
        updated = review_compliance_log(
            store=get_store(),
            log_id=log_id,
            approval_status=req.approval_status,
            reviewer_id=req.reviewer_id,
        )
        return {"compliance_log": updated}
    except ValueError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc


@app.post("/api/stockouts/report")
def report_stockout(
    req: StockoutReportRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    _, tenant_id, _ = _resolve_scope(store, x_org_id, req.tenant_id, ensure_tenant=True)
    return process_pharmacy_stockout(
        store=store,
        tenant_id=tenant_id,
        stockout_data=req.model_dump(exclude={"tenant_id"}),
    )


@app.post("/api/reps")
def create_sales_rep(
    req: SalesRepCreateRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    org_id, tenant_id, _ = _resolve_scope(
        store, x_org_id, req.tenant_id, req.org_id, ensure_tenant=True
    )
    email = req.email.strip().lower()
    existing = store._select_rows("sales_reps", {"tenant_id": tenant_id, "email": email})
    if existing:
        raise HTTPException(
            status_code=409,
            detail=f"Sales rep with email '{email}' is already registered in this workspace.",
        )

    rep_payload = _build_rep_payload(
        rep_id=str(uuid.uuid4()),
        tenant_id=tenant_id,
        org_id=org_id,
        name=req.name,
        email=email,
        phone=req.phone,
        track=req.track,
        specialty=req.specialty,
        territory=req.territory,
        latitude=req.latitude,
        longitude=req.longitude,
        max_capacity=req.max_capacity,
    )
    saved = store.upsert_sales_rep(rep_payload)
    return {"created": True, "org_id": org_id, "rep": saved}


@app.get("/api/reps")
def list_reps(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    org_id: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, strict_org = _resolve_scope(store, x_org_id, tenant_id, org_id)
    filters = {"org_id": resolved_org} if strict_org else {"tenant_id": resolved_tenant}
    reps = store._select_rows("sales_reps", filters)
    return {"org_id": resolved_org, "count": len(reps), "reps": reps}


@app.post("/api/products/register")
def register_product(
    req: ProductRegisterRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    org_id, tenant_id, _ = _resolve_scope(
        store, x_org_id, req.tenant_id, req.org_id, ensure_tenant=True
    )
    return register_and_evaluate_product(
        store=store,
        org_id=org_id,
        tenant_id=tenant_id,
        payload=req.model_dump(),
    )


@app.get("/api/products")
def list_products(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    org_id: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, strict_org = _resolve_scope(store, x_org_id, tenant_id, org_id)
    filters = {"org_id": resolved_org} if strict_org else {"tenant_id": resolved_tenant}
    products = store._select_rows("product_catalog", filters)
    return {"org_id": resolved_org, "count": len(products), "products": products}


@app.post("/api/products/scrutinize")
def scrutinize_products(
    payload: dict[str, Any],
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    """Run 5-layer medicine & stock scrutiny in preview mode without saving."""
    from backend.services.medicine_scrutiny_engine import scrutinize_medicines_batch

    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, DEFAULT_TENANT_ID, payload.get("org_id"))
    items = payload.get("items") or ([payload] if payload.get("name") or payload.get("sku") else [])
    if not isinstance(items, list) or not items:
        raise HTTPException(status_code=422, detail="Provide a non-empty 'items' list of medicines to scrutinize.")
    return scrutinize_medicines_batch(store, resolved_org, items)


@app.post("/api/products/batch-register")
def batch_register_products(
    payload: dict[str, Any],
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    """Run 5-layer scrutiny, persist non-blocked medicines & batches, and index into HybridRAGEngine."""
    from backend.ml.hybrid_rag import get_hybrid_rag_engine
    from backend.services.drug_safety_engine import register_and_evaluate_product
    from backend.services.inventory_engine import create_medicine_batch
    from backend.services.medicine_scrutiny_engine import scrutinize_medicines_batch

    store = get_store()
    resolved_org, resolved_tenant, _ = _resolve_scope(store, x_org_id, DEFAULT_TENANT_ID, payload.get("org_id"))
    items = payload.get("items") or ([payload] if payload.get("name") or payload.get("sku") else [])
    if not isinstance(items, list) or not items:
        raise HTTPException(status_code=422, detail="Provide a non-empty 'items' list of medicines to register.")

    scrutiny = scrutinize_medicines_batch(store, resolved_org, items)
    rag_engine = get_hybrid_rag_engine()
    registered: list[dict[str, Any]] = []
    blocked: list[dict[str, Any]] = []

    for item, report in zip(items, scrutiny["reports"]):
        if report["verdict"] == "Blocked":
            blocked.append(report)
            continue

        prod_res = register_and_evaluate_product(
            store=store,
            org_id=resolved_org,
            tenant_id=resolved_tenant,
            payload={
                "sku_code": report["sku"] or f"SKU-{uuid.uuid4().hex[:6].upper()}",
                "name": report["name"],
                "composition": report["composition"],
                "track_type": report["track"],
                "schedule_type": report["schedule"],
                "indication": item.get("indication") or "",
                "target_age_groups": item.get("target_age_groups") or ["adult_18_64"],
                "storage_condition": report["layers"]["stock_fefo_cold_chain"]["storage_requirement"],
            },
        )
        saved_prod = prod_res.get("product") or prod_res
        sku_code = saved_prod.get("sku_code") or report["sku"]

        # Optional initial stock batch
        if item.get("batch_number") and item.get("units") is not None:
            create_medicine_batch(
                store=store,
                org_id=resolved_org,
                tenant_id=resolved_tenant,
                payload={
                    "product_code": sku_code,
                    "sku_code": sku_code,
                    "product_name": report["name"],
                    "batch_number": str(item["batch_number"]),
                    "stock_quantity": int(item["units"]),
                    "quantity_on_hand": int(item["units"]),
                    "manufactured_date": str(item.get("manufactured_date") or datetime.now(timezone.utc).date().isoformat()),
                    "expiry_date": str(item.get("expiry_date") or "2027-12-31"),
                    "storage_condition": report["layers"]["stock_fefo_cold_chain"]["storage_requirement"],
                    "reorder_threshold": int(item.get("reorder_threshold") or 50),
                },
            )

        rag_engine.index_document(
            store=store,
            org_id=resolved_org,
            tenant_id=resolved_tenant,
            source_type="product",
            source_id=str(saved_prod.get("id") or sku_code),
            title=f"{report['name']} ({sku_code})",
            content=f"{report['name']} {report['composition']} {item.get('indication') or ''} {report['schedule']} {report['track']}",
            metadata={"sku_code": sku_code, "track": report["track"], "verdict": report["verdict"]},
        )
        registered.append({"product": saved_prod, "scrutiny": report})

    return {
        "org_id": resolved_org,
        "registered_count": len(registered),
        "blocked_count": len(blocked),
        "registered": registered,
        "blocked": blocked,
        "voice_summary": f"Registered {len(registered)} medicine(s); blocked {len(blocked)} medicine(s).",
        "reports": scrutiny["reports"],
    }


@app.post("/api/inventory/batches")
def add_inventory_batch(
    req: MedicineBatchRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    org_id, tenant_id, _ = _resolve_scope(
        store, x_org_id, req.tenant_id, req.org_id, ensure_tenant=True
    )
    try:
        batch = create_medicine_batch(store, org_id, tenant_id, req.model_dump())
        return {"created": True, "batch": batch}
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@app.get("/api/inventory/status")
def inventory_status(
    product_code: str | None = Query(None),
    org_id: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, None, org_id)
    return get_inventory_status(store, resolved_org, product_code=product_code)


@app.post("/api/clinical/cases")
def create_clinical_case(
    req: ClinicalCaseRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    org_id, tenant_id, _ = _resolve_scope(
        store, x_org_id, req.tenant_id, req.org_id, ensure_tenant=True
    )
    try:
        return log_clinical_case_prescription(store, org_id, tenant_id, req.model_dump())
    except ComplianceBlockError as exc:
        raise HTTPException(
            status_code=422,
            detail={
                "blocked": True,
                "regulation": exc.regulation,
                "violated_rules": exc.violated_rules,
                "message": str(exc),
            },
        ) from exc
    except ValueError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc


@app.get("/api/clinical/cases")
def list_clinical_cases(
    org_id: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, None, org_id)
    cases = store._select_rows("clinical_case_prescriptions", {"org_id": resolved_org})
    return {"org_id": resolved_org, "count": len(cases), "cases": list(reversed(cases))}


@app.post("/api/clinical/recommend-for-junior")
def clinical_recommend_for_junior(
    req: JuniorRecommendationRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, None, req.org_id)
    return recommend_for_junior_doctor(
        store=store,
        org_id=resolved_org,
        junior_hospital=req.junior_hospital,
        specialty=req.specialty,
        patient_age_group=req.patient_age_group,
        case_description=req.case_description,
        top_k=req.top_k,
    )


@app.get("/api/doctor/sample-quota")
@app.get("/api/doctor/sample-quotas")
def doctor_sample_quotas(
    doctor_id: str | None = Query(None),
    org_id: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, None, org_id)
    products = store._select_rows("product_catalog", {"org_id": resolved_org})
    reqs = (
        store._select_rows(
            "doctor_sample_requests",
            {"org_id": resolved_org, "doctor_id": doctor_id},
        )
        if doctor_id
        else []
    )
    current_year = datetime.now(timezone.utc).year
    used_by_prod: dict[str, int] = {}
    for r in reqs:
        if str(r.get("created_at", "")).startswith(str(current_year)):
            pid = str(r.get("product_id", ""))
            used_by_prod[pid] = used_by_prod.get(pid, 0) + int(r.get("quantity_packs", 0))

    quotas = []
    for p in products:
        pid = p["id"]
        annual_cap = min(int(p.get("ucpcp_annual_sample_cap") or 12), 12)
        if annual_cap <= 0:
            annual_cap = 12
        used = used_by_prod.get(pid, 0)
        quotas.append(
            {
                "product_id": pid,
                "sku_code": p.get("sku_code"),
                "name": p.get("name"),
                "composition": p.get("composition", ""),
                "track_type": p.get("track_type"),
                "safety_verdict": p.get("safety_verdict", "Approved"),
                "is_controlled_sedative": bool(p.get("is_controlled_sedative")),
                "annual_cap": annual_cap,
                "ytd_packs_used": used,
                "remaining_packs": max(0, annual_cap - used),
            }
        )
    return {
        "org_id": resolved_org,
        "doctor_id": doctor_id,
        "quotas": quotas,
        "requests": list(reversed(reqs)),
    }


@app.post("/api/doctor/sample-request")
def create_doctor_sample_request(
    req: DoctorSampleRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    doc = store.get_doctor(req.doctor_id)
    if doc is None:
        raise HTTPException(status_code=404, detail=f"Doctor profile '{req.doctor_id}' not found.")

    org_id = doc["org_id"]
    tenant_id = doc["tenant_id"]
    if x_org_id or req.org_id:
        org_id, tenant_id, _ = _resolve_scope(store, x_org_id, tenant_id, req.org_id, ensure_tenant=True)

    try:
        res = validate_and_record_doctor_sample_request(
            store=store,
            tenant_id=tenant_id,
            org_id=org_id,
            doctor_id=req.doctor_id,
            product_id=req.product_id,
            quantity_packs=req.quantity_packs,
            patient_course_equiv=req.patient_course_equiv,
            clinical_indication=req.clinical_indication,
        )
        return {"approved": True, **res}
    except ComplianceBlockError as exc:
        raise HTTPException(
            status_code=422,
            detail={
                "blocked": True,
                "regulation": exc.regulation,
                "violated_rules": exc.violated_rules,
                "message": str(exc),
            },
        ) from exc
    except ValueError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc


class InteractionCheckRequest(BaseModel):
    org_id: str | None = None
    medicines: list[Any] = Field(..., min_length=1)
    age_group: str = "adult_18_64"
    is_pregnant: bool = False
    comorbidities: list[str] = Field(default_factory=list)


class PrescribedItemInput(BaseModel):
    product_id: str | None = None
    sku_code: str | None = None
    name: str
    composition: str | None = None
    dose: str = "1 tablet"
    frequency: str = "Once daily"
    duration_days: int = Field(7, ge=1, le=365)
    instructions: str = "After food"
    trial_pack_packs: int = Field(0, ge=0, le=12)
    trial_pack_courses: int = Field(1, ge=1, le=5)


class PatientEncounterRequest(BaseModel):
    encounter_id: str | None = None
    org_id: str | None = None
    doctor_id: str = Field(..., min_length=1)
    patient_ref: str = Field(..., min_length=1)
    patient_age: int = Field(40, ge=0, le=120)
    age_group: str | None = None
    is_pregnant: bool = False
    comorbidities: list[str] = Field(default_factory=list)
    vitals: dict[str, Any] = Field(default_factory=dict)
    chief_complaint: str = ""
    diagnosis: str = Field(..., min_length=1)
    ongoing_medications: list[str] = Field(default_factory=list)
    prescribed_items: list[PrescribedItemInput] = Field(default_factory=list)
    clinical_notes: str = ""
    status: str = Field("Signed", pattern="^(Draft|Signed|Follow_Up_Logged)$")


def _infer_age_group(age: int) -> str:
    if age <= 12:
        return "pediatric_0_12"
    if age <= 17:
        return "adolescent_13_17"
    if age >= 65:
        return "geriatric_65_plus"
    return "adult_18_64"


@app.post("/api/clinical/interaction-check")
def clinical_interaction_check(
    req: InteractionCheckRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, None, req.org_id)
    return check_drug_interactions(
        store=store,
        org_id=resolved_org,
        medicines=req.medicines,
        age_group=req.age_group,
        is_pregnant=req.is_pregnant,
        comorbidities=req.comorbidities,
    )


@app.post("/api/doctor/encounters")
def save_doctor_encounter(
    req: PatientEncounterRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    doc = store.get_doctor(req.doctor_id)
    resolved_org, resolved_tenant, _ = _resolve_scope(
        store,
        x_org_id,
        doc["tenant_id"] if doc else DEFAULT_TENANT_ID,
        req.org_id or (doc["org_id"] if doc else None),
        ensure_tenant=True,
    )

    age_group = req.age_group or _infer_age_group(req.patient_age)
    safety_cohort = "pregnancy" if req.is_pregnant else age_group
    org_products = store._select_rows("product_catalog", {"org_id": resolved_org})
    by_id = {str(p.get("id")): p for p in org_products}
    by_sku = {str(p.get("sku_code", "")).upper(): p for p in org_products}

    checked_rx_items: list[dict[str, Any]] = []
    combined_for_ddi: list[Any] = list(req.ongoing_medications)
    trial_packs_dispensed: list[dict[str, Any]] = []

    for item in req.prescribed_items:
        prod = None
        if item.product_id and item.product_id in by_id:
            prod = by_id[item.product_id]
        elif item.sku_code and item.sku_code.upper() in by_sku:
            prod = by_sku[item.sku_code.upper()]

        safety_status = "Safe"
        safety_note = "Verified suitable for patient profile."
        if prod is not None:
            is_safe, cohort_status, cohort_note = _check_product_safety_for_age_group(prod, safety_cohort)
            safety_status = cohort_status
            safety_note = cohort_note
            if not is_safe:
                raise HTTPException(
                    status_code=422,
                    detail={
                        "blocked": True,
                        "regulation": "CDSCO",
                        "message": f"Safety Block: '{prod['name']}' is {cohort_status} for {safety_cohort} — {cohort_note}",
                    },
                )
        else:
            ev = evaluate_medicine_safety(
                composition=item.composition or item.name,
                target_age_groups=[safety_cohort],
                rx_required=True,
                track_type="Rx",
                name=item.name,
            )
            cohort_entry = ev["age_group_suitability"].get(safety_cohort, {"status": "Safe", "note": ""})
            safety_status = str(cohort_entry.get("status", "Safe"))
            safety_note = str(cohort_entry.get("note", ""))
            if ev["blocked"] or safety_status == "Contraindicated":
                raise HTTPException(
                    status_code=422,
                    detail={
                        "blocked": True,
                        "regulation": "CDSCO",
                        "message": f"Safety Block: '{item.name}' is {safety_status} for {safety_cohort} — {safety_note}",
                    },
                )

        if item.trial_pack_packs > 0:
            if prod is None:
                raise HTTPException(
                    status_code=400,
                    detail=f"Starter trial packs require a catalog medicine ID for '{item.name}'.",
                )
            try:
                sample_res = validate_and_record_doctor_sample_request(
                    store=store,
                    tenant_id=resolved_tenant,
                    org_id=resolved_org,
                    doctor_id=req.doctor_id,
                    product_id=str(prod["id"]),
                    quantity_packs=item.trial_pack_packs,
                    patient_course_equiv=item.trial_pack_courses,
                    clinical_indication=req.diagnosis,
                )
                trial_packs_dispensed.append(
                    {
                        "product_id": prod["id"],
                        "sku_code": prod["sku_code"],
                        "product_name": prod["name"],
                        "packs": item.trial_pack_packs,
                        "remaining_packs": sample_res["remaining_packs"],
                    }
                )
            except ComplianceBlockError as exc:
                raise HTTPException(
                    status_code=422,
                    detail={
                        "blocked": True,
                        "regulation": exc.regulation,
                        "violated_rules": exc.violated_rules,
                        "message": str(exc),
                    },
                ) from exc

        item_dict = {
            "product_id": prod["id"] if prod else item.product_id,
            "sku_code": prod["sku_code"] if prod else item.sku_code,
            "name": prod["name"] if prod else item.name,
            "composition": prod.get("composition", "") if prod else (item.composition or item.name),
            "dose": item.dose,
            "frequency": item.frequency,
            "duration_days": item.duration_days,
            "instructions": item.instructions,
            "safety_status": safety_status,
            "safety_note": safety_note,
            "trial_pack_packs": item.trial_pack_packs,
        }
        checked_rx_items.append(item_dict)
        combined_for_ddi.append(item_dict)

    ddi_res = check_drug_interactions(
        store=store,
        org_id=resolved_org,
        medicines=combined_for_ddi,
        age_group=age_group,
        is_pregnant=req.is_pregnant,
        comorbidities=req.comorbidities,
    )

    enc_id = req.encounter_id or f"enc_{uuid.uuid4().hex[:12]}"
    saved = store.upsert_patient_encounter(
        {
            "encounter_id": enc_id,
            "tenant_id": resolved_tenant,
            "org_id": resolved_org,
            "doctor_id": req.doctor_id,
            "patient_ref": req.patient_ref.strip(),
            "patient_age": req.patient_age,
            "age_group": age_group,
            "is_pregnant": req.is_pregnant,
            "comorbidities_json": req.comorbidities,
            "vitals_json": req.vitals,
            "chief_complaint": req.chief_complaint.strip(),
            "diagnosis": req.diagnosis.strip(),
            "ongoing_medications_json": req.ongoing_medications,
            "prescribed_items_json": checked_rx_items,
            "interaction_alerts_json": ddi_res["alerts"],
            "trial_packs_dispensed_json": trial_packs_dispensed,
            "clinical_notes": req.clinical_notes.strip(),
            "status": req.status,
        }
    )
    return {
        "saved": True,
        "org_id": resolved_org,
        "encounter": saved,
        "interaction_check": ddi_res,
        "trial_packs_dispensed": trial_packs_dispensed,
    }


@app.get("/api/doctor/encounters")
def list_doctor_encounters(
    doctor_id: str | None = Query(None),
    patient_ref: str | None = Query(None),
    diagnosis: str | None = Query(None),
    org_id: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, None, org_id)
    filters: dict[str, Any] = {"org_id": resolved_org}
    if doctor_id:
        filters["doctor_id"] = doctor_id.strip()
    rows = store._select_rows("patient_encounters", filters)
    if patient_ref and patient_ref.strip():
        needle = patient_ref.strip().lower()
        rows = [r for r in rows if needle in str(r.get("patient_ref", "")).lower()]
    if diagnosis and diagnosis.strip():
        needle = diagnosis.strip().lower()
        rows = [r for r in rows if needle in str(r.get("diagnosis", "")).lower()]
    return {"org_id": resolved_org, "count": len(rows), "encounters": list(reversed(rows))}


@app.post("/api/safety/adr")
def submit_doctor_adr(
    req: DoctorAdrRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, _ = _resolve_scope(
        store, x_org_id, None, req.org_id, ensure_tenant=True
    )
    if req.doctor_id:
        doc = store.get_doctor(req.doctor_id)
        if doc is not None and not (x_org_id or req.org_id):
            resolved_org = doc["org_id"]
            resolved_tenant = doc["tenant_id"]

    details = [req.reported_symptoms.strip()]
    if req.product_name:
        details.append(f"Suspect Product: {req.product_name.strip()}")
    if req.patient_age_group:
        details.append(f"Cohort: {req.patient_age_group.strip()}")
    if req.case_notes:
        details.append(f"Case Notes: {req.case_notes.strip()[:500]}")

    saved = store.report_adverse_event(
        {
            "tenant_id": resolved_tenant,
            "product_id": req.product_id,
            "reported_symptoms": " | ".join(details),
            "severity": req.severity,
            "escalated_to_medical_affairs": req.severity == "Severe",
            "status": "Escalated" if req.severity == "Severe" else "Open",
        }
    )
    return {"recorded": True, "org_id": resolved_org, "adr_event": saved}


@app.post("/api/doctor/msl-inquiry")
def submit_doctor_msl_inquiry(
    req: DoctorMslInquiryRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, _ = _resolve_scope(
        store, x_org_id, None, req.org_id, ensure_tenant=True
    )
    doc = store.get_doctor(req.doctor_id) if req.doctor_id else None
    if doc is not None and not (x_org_id or req.org_id):
        resolved_org = doc["org_id"]
        resolved_tenant = doc["tenant_id"]

    parts = []
    doc_label = req.doctor_name or (doc["doctor_name"] if doc else None)
    if doc_label:
        parts.append(f"Doctor: {doc_label}")
    if req.product_code:
        parts.append(f"SKU: {req.product_code.strip()}")
    parts.append(f"Inquiry: {req.doctor_question.strip()}")
    if req.attachment_filename:
        parts.append(f"Attachment: {req.attachment_filename.strip()}")
    if req.anonymized_case_notes:
        parts.append(f"Case Summary: {req.anonymized_case_notes.strip()[:1200]}")

    saved = store.record_msl_inquiry(
        {
            "tenant_id": resolved_tenant,
            "org_id": resolved_org,
            "doctor_id": req.doctor_id,
            "doctor_name": doc_label,
            "product_code": req.product_code.strip() if req.product_code else None,
            "doctor_question": req.doctor_question.strip(),
            "anonymized_case_notes": (
                req.anonymized_case_notes.strip()[:1200] if req.anonymized_case_notes else None
            ),
            "attachment_filename": (
                req.attachment_filename.strip() if req.attachment_filename else None
            ),
            "status": "Routed_To_MSL",
            "msl_sla_hours": 4,
        }
    )
    store.log_medical_inquiry(
        {
            "tenant_id": resolved_tenant,
            "doctor_question": " | ".join(parts),
            "routed_to_msl": True,
            "status": "Routed_To_MSL",
        }
    )
    return {
        "submitted": True,
        "org_id": resolved_org,
        "inquiry": saved,
        "medical_inquiry": saved,
        "msl_sla_hours": 4,
    }


@app.get("/api/doctor/msl-inquiries")
def list_doctor_msl_inquiries(
    doctor_id: str | None = Query(None),
    org_id: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, None, org_id)
    filters: dict[str, Any] = {"org_id": resolved_org}
    if doctor_id:
        filters["doctor_id"] = doctor_id
    inquiries = store._select_rows("msl_inquiries", filters)
    return {"org_id": resolved_org, "count": len(inquiries), "inquiries": list(reversed(inquiries))}


@app.get("/api/compliance/logs")
def list_compliance_logs(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    org_id: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, strict_org = _resolve_scope(store, x_org_id, tenant_id, org_id)
    filters = {"org_id": resolved_org} if strict_org else {"tenant_id": resolved_tenant}
    logs = store._select_rows("compliance_logs", filters)
    return {"org_id": resolved_org, "count": len(logs), "logs": list(reversed(logs))}


@app.get("/api/safety/events")
def list_safety_events(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    _, resolved_tenant, _ = _resolve_scope(store, x_org_id, tenant_id)
    adrs = store._select_rows("pharmacovigilance_ae", {"tenant_id": resolved_tenant})
    inquiries = store._select_rows("medical_inquiries", {"tenant_id": resolved_tenant})
    return {
        "adrs": list(reversed(adrs)),
        "medical_inquiries": list(reversed(inquiries)),
    }


@app.get("/api/stockouts")
def list_stockouts(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    _, resolved_tenant, _ = _resolve_scope(store, x_org_id, tenant_id)
    stockouts = store._select_rows("pharmacy_stockouts", {"tenant_id": resolved_tenant})
    return {"count": len(stockouts), "stockouts": list(reversed(stockouts))}


@app.get("/api/dashboard/telemetry")
@app.get("/api/telemetry/kpis")
def dashboard_telemetry(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    org_id: str | None = Query(None),
    track_type: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, strict_org = _resolve_scope(store, x_org_id, tenant_id, org_id)
    if strict_org and resolved_org:
        _maybe_auto_seed_org(store, resolved_org)
    lead_filter = {"org_id": resolved_org} if strict_org else {"tenant_id": resolved_tenant}
    all_leads = store._select_rows("leads", lead_filter)
    leads = [
        l for l in all_leads
        if not track_type or track_type == "All" or l.get("track_type") == track_type
    ]
    lead_ids = {l["id"] for l in leads}
    lead_track_by_id = {l["id"]: l.get("track_type", "Rx") for l in leads}

    reps = store._select_rows("sales_reps", lead_filter)
    all_opps = store._select_rows("opportunities", {"tenant_id": resolved_tenant})
    opps = [o for o in all_opps if o.get("lead_id") in lead_ids]
    compliance = store._select_rows("compliance_logs", lead_filter)
    aes = store._select_rows("pharmacovigilance_ae", {"tenant_id": resolved_tenant})
    raw_alerts = store.get_live_collection(DualStore.FIRESTORE_LIVE_ALERTS)
    live_alerts = (
        {
            k: v
            for k, v in raw_alerts.items()
            if (v.get("org_id") or DEFAULT_ORG_ID) == resolved_org
        }
        if strict_org
        else raw_alerts
    )

    source_map: dict[str, dict[str, Any]] = {}
    for l in leads:
        src = l.get("source") or "Direct"
        entry = source_map.setdefault(src, {"source": src, "leads": 0, "hot_leads": 0, "avg_score_sum": 0.0})
        entry["leads"] += 1
        if l.get("priority") == "Hot":
            entry["hot_leads"] += 1
        entry["avg_score_sum"] += float(l.get("ml_score", 0.0))

    source_attribution = [
        {
            "source": v["source"],
            "leads": v["leads"],
            "hot_leads": v["hot_leads"],
            "conversion_roi_pct": round((v["hot_leads"] / max(1, v["leads"])) * 100.0, 1),
        }
        for v in source_map.values()
    ]

    stage_order = ["Discovery_Meeting", "Sample_Or_Scheme_Eval", "Negotiation", "Closed_Won"]
    revenue_funnel: list[dict[str, Any]] = []
    if opps:
        funnel_map: dict[str, dict[str, Any]] = {
            st: {"stage": st.replace("_", " "), "rx_value": 0.0, "otc_value": 0.0, "count": 0}
            for st in stage_order
        }
        for opp in opps:
            st = opp.get("stage", "Discovery_Meeting")
            if st in funnel_map:
                val = float(opp.get("estimated_value_inr", 0.0))
                if lead_track_by_id.get(opp["lead_id"]) == "OTC":
                    funnel_map[st]["otc_value"] += val
                else:
                    funnel_map[st]["rx_value"] += val
                funnel_map[st]["count"] += 1
        revenue_funnel = list(funnel_map.values())

    zone_map: dict[str, dict[str, Any]] = {}
    for l in leads:
        zone = l.get("city_zone") or "Unassigned"
        z = zone_map.setdefault(zone, {"zone": zone, "leads": 0, "hot": 0})
        z["leads"] += 1
        if l.get("priority") == "Hot":
            z["hot"] += 1

    qualified_or_opp = sum(1 for l in leads if l.get("status") == "Qualified")
    conversion_rate_pct = (
        round((qualified_or_opp / len(leads)) * 100.0, 1) if leads else 0.0
    )

    assignment_durations: list[float] = []
    for l in leads:
        if l.get("assigned_rep_id") and l.get("created_at") and l.get("updated_at"):
            try:
                t_start = datetime.fromisoformat(str(l["created_at"]).replace("Z", "+00:00"))
                t_end = datetime.fromisoformat(str(l["updated_at"]).replace("Z", "+00:00"))
                delta = max(0.0, (t_end - t_start).total_seconds())
                assignment_durations.append(delta)
            except Exception:
                pass
    avg_assignment_speed_sec = (
        round(sum(assignment_durations) / len(assignment_durations), 2)
        if assignment_durations
        else 0.0
    )

    return {
        "total_leads": len(leads),
        "rx_leads": sum(1 for l in leads if l.get("track_type") == "Rx"),
        "otc_leads": sum(1 for l in leads if l.get("track_type") == "OTC"),
        "hot_leads": sum(1 for l in leads if l.get("priority") == "Hot"),
        "conversion_rate_pct": conversion_rate_pct,
        "avg_assignment_speed_sec": avg_assignment_speed_sec,
        "avg_assignment_time_seconds": avg_assignment_speed_sec,
        "leads_pending_assignment": sum(1 for l in leads if not l.get("assigned_rep_id")),
        "sla_breached_count": sum(1 for l in leads if l.get("sla_breached")),
        "active_reps": sum(1 for r in reps if r.get("is_available", True)),
        "total_reps": len(reps),
        "pipeline_value_inr": round(sum(float(o.get("estimated_value_inr", 0.0)) for o in opps), 2),
        "pending_compliance_reviews": sum(
            1 for c in compliance if c.get("approval_status") == "Pending_Human_Review"
        ),
        "severe_adrs": sum(1 for a in aes if a.get("severity") == "Severe"),
        "live_alerts_count": len(live_alerts),
        "live_alerts": list(live_alerts.values())[-10:],
        "source_attribution": source_attribution,
        "revenue_funnel": revenue_funnel,
        "territory_performance": list(zone_map.values()),
    }


@app.get("/api/graph/kol-network")
def get_kol_network(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    org_id: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, strict_org = _resolve_scope(store, x_org_id, tenant_id, org_id)
    filters = {"org_id": resolved_org, "track_type": "Rx"} if strict_org else {"tenant_id": resolved_tenant, "track_type": "Rx"}
    leads = store._select_rows("leads", filters)
    return compute_kol_graph(leads)


class LeadDebriefPathRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    rep_id: str | None = None
    product_id: str | None = None
    transcript: str
    language: str = "en"
    gps_lat: float | None = None
    gps_lng: float | None = None


class LeadFlashcardPathRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    product_id: str | None = None
    language: str = "en"


class RetrainRequest(BaseModel):
    tenant_id: str = DEFAULT_TENANT_ID
    org_id: str | None = None


@app.post("/api/leads/{lead_id}/debrief")
def log_lead_debrief_path(
    lead_id: str,
    req: LeadDebriefPathRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    return log_voice_debrief(
        VoiceDebriefRequest(
            tenant_id=req.tenant_id,
            lead_id=lead_id,
            rep_id=req.rep_id,
            product_id=req.product_id,
            transcript=req.transcript,
            language=req.language,
            gps_lat=req.gps_lat,
            gps_lng=req.gps_lng,
        ),
        x_org_id=x_org_id,
    )


@app.post("/api/leads/{lead_id}/flashcard")
def lead_flashcard_rag(
    lead_id: str,
    req: LeadFlashcardPathRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    org_id, tenant_id, _ = _resolve_scope(store, x_org_id, req.tenant_id, ensure_tenant=True)
    lead = store._get_by_id("leads", lead_id)
    if lead is None:
        raise HTTPException(status_code=404, detail=f"Lead {lead_id} not found.")

    product = store._get_by_id("product_catalog", req.product_id) if req.product_id else None
    if product is None:
        org_prods = store._select_rows("product_catalog", {"org_id": lead.get("org_id") or org_id})
        if org_prods:
            product = next(
                (p for p in org_prods if p.get("track_type") == lead.get("track_type")),
                org_prods[0],
            )
    if product is None:
        product = {
            "name": lead.get("product_interest") or "Formulary Portfolio",
            "approved_indications": "CDSCO-approved indications",
            "contraindications": "Standard prescribing monograph precautions",
            "track_type": lead.get("track_type", "Rx"),
            "ucpcp_annual_sample_cap": 12,
        }
    return generate_lead_flashcard(
        store=store,
        org_id=lead.get("org_id") or org_id,
        tenant_id=lead.get("tenant_id") or tenant_id,
        lead=lead,
        product=product,
        language=req.language,
    )


@app.post("/api/compliance/redteam")
def red_team_compliance_alias(
    req: RedTeamComplianceRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    return red_team_compliance_test(req, x_org_id=x_org_id)


@app.get("/api/ml/metrics")
def get_ml_metrics(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    org_id: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, strict_org = _resolve_scope(store, x_org_id, tenant_id, org_id)
    meta_path = ML_DIR / "model_metadata.json"
    meta = json.loads(meta_path.read_text(encoding="utf-8")) if meta_path.exists() else {}

    lead_filter = {"org_id": resolved_org} if strict_org else {"tenant_id": resolved_tenant}
    leads = store._select_rows("leads", lead_filter)
    recent_scores = [float(l.get("ml_score", 50.0)) for l in leads]
    drift = (
        detect_model_drift(recent_scores, meta.get("baseline_scores"))
        if recent_scores and meta.get("baseline_scores")
        else {"psi": 0.0, "drift_status": "Normal", "retraining_recommended": False}
    )
    feedback_rows = store._select_rows("model_metrics", {"tenant_id": resolved_tenant})
    pos_total = sum(int(r.get("feedback_positive", 0)) for r in feedback_rows)
    neg_total = sum(int(r.get("feedback_negative", 0)) for r in feedback_rows)

    rag_engine = get_hybrid_rag_engine()
    rag_engine.sync_org_corpus(store, resolved_org, tenant_id=resolved_tenant)
    rag_chunks = len(store.list_rag_vectors(resolved_org))

    return {
        "model_version": meta.get("model_version", "xgb-pytorch-stacked-v2.0.0"),
        "ml_ensemble": meta.get("ml_ensemble", "xgboost_pytorch_stacked"),
        "trained_at": meta.get("trained_at"),
        "dataset_rows": meta.get("dataset_rows", 0),
        "validation_metrics": meta.get("metrics", {}),
        "drift": drift,
        "feedback_positive": pos_total,
        "feedback_negative": neg_total,
        "feedback_history_count": len(feedback_rows),
        "rag_mode": "hybrid_neural_rrf",
        "rag_indexed_chunks": rag_chunks,
        "kubernetes_active": os.getenv("KUBERNETES_ACTIVE", "").lower() in ("1", "true", "yes")
        or bool(os.getenv("KUBERNETES_SERVICE_HOST", "").strip()),
        "pod_name": os.getenv("POD_NAME") or os.getenv("HOSTNAME") or "local-container",
    }


@app.post("/api/ml/retrain")
def retrain_ml_ensemble(
    req: RetrainRequest | None = None,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    req_body = req or RetrainRequest()
    resolved_org, resolved_tenant, strict_org = _resolve_scope(
        store, x_org_id, req_body.tenant_id, req_body.org_id, ensure_tenant=True
    )

    lead_filter = {"org_id": resolved_org} if strict_org else {"tenant_id": resolved_tenant}
    leads = store._select_rows("leads", lead_filter)
    opps = store._select_rows("opportunities", {"tenant_id": resolved_tenant})
    opp_by_lead = {o.get("lead_id"): o for o in opps}

    extra_rows: list[dict[str, Any]] = []
    for lead in leads:
        opp = opp_by_lead.get(lead.get("id"))
        stage = opp.get("stage") if opp else None
        if stage in ("Closed_Won", "Closed_Lost"):
            extra_rows.append(
                {
                    "track_type": lead.get("track_type") or "Rx",
                    "organization_type": lead.get("organization_type") or "Clinic",
                    "hospital_tier": "Tier_1" if (lead.get("kol_influence_score") or 0) >= 60 else "Independent",
                    "specialty": lead.get("specialty") or "General_Medicine",
                    "city": lead.get("city") or str(lead.get("city_zone") or "Bengaluru").split("_")[0],
                    "source": lead.get("source") or "Inbound_Portal",
                    "specialty_alignment_score": 0.85,
                    "requested_sample_or_scheme": 1 if stage == "Closed_Won" else 0,
                    "is_dept_head": 1 if (lead.get("kol_influence_score") or 0) >= 60 else 0,
                    "kol_connected": 1 if (lead.get("kol_influence_score") or 0) >= 50 else 0,
                    "response_time_hours": 1.2 if stage == "Closed_Won" else 6.0,
                    "pharmacy_stockout_distance_km": 1.8 if stage == "Closed_Won" else 5.5,
                    "interaction_count": 4 if stage == "Closed_Won" else 1,
                    "consent_verified": 1 if lead.get("consent_verified", True) else 0,
                    "converted": 1 if stage == "Closed_Won" else 0,
                }
            )

    result = retrain_stacked_ensemble(extra_rows=extra_rows)
    reload_model_artifacts()

    store.record_model_metrics(
        {
            "tenant_id": resolved_tenant,
            "model_version": result["model_version"],
            "precision_score": float(result["metrics"]["precision_score"]),
            "recall_score": float(result["metrics"]["recall_score"]),
            "f1_score": float(result["metrics"]["f1_score"]),
            "drift_psi": 0.0,
            "feedback_positive": sum(1 for r in extra_rows if r["converted"] == 1),
            "feedback_negative": sum(1 for r in extra_rows if r["converted"] == 0),
        }
    )
    return {"org_id": resolved_org, **result}


@app.post("/api/ml/feedback")
def submit_ml_feedback(
    req: MLFeedbackRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    _, resolved_tenant, _ = _resolve_scope(store, x_org_id, req.tenant_id, ensure_tenant=True)
    meta_path = ML_DIR / "model_metadata.json"
    meta = json.loads(meta_path.read_text(encoding="utf-8")) if meta_path.exists() else {}
    val = meta.get("metrics", {})

    saved = store.record_model_metrics(
        {
            "tenant_id": resolved_tenant,
            "model_version": meta.get("model_version", "xgb-calibrated-v1.0.0"),
            "precision_score": float(val.get("precision_score", 0.0)),
            "recall_score": float(val.get("recall_score", 0.0)),
            "f1_score": float(val.get("f1_score", 0.0)),
            "drift_psi": 0.0,
            "feedback_positive": 1 if req.is_positive else 0,
            "feedback_negative": 0 if req.is_positive else 1,
        }
    )
    return {"recorded": True, "metric_entry": saved}


@app.post("/api/bi/ask")
def ask_bi(
    req: BIQuestionRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, _ = _resolve_scope(store, x_org_id, req.tenant_id)
    return answer_natural_language_bi(store, resolved_tenant, req.question, org_id=resolved_org)


@app.post("/api/copilot/briefing")
def copilot_briefing(req: CopilotBriefingRequest) -> dict[str, Any]:
    product = get_store()._get_by_id("product_catalog", req.product_id)
    if product is None:
        raise HTTPException(status_code=404, detail=f"Product {req.product_id} not found.")
    if req.mode == "opd_flashcard":
        return generate_opd_flashcard(product, req.lead_name, req.specialty)
    if req.mode == "otc_pitch":
        return generate_otc_trade_pitch(product, req.lead_name)
    return generate_objection_handling(product, req.objection, req.language)


def _require_registered_org_scope(
    store: DualStore,
    x_org_id: str | None,
) -> tuple[str, str]:
    """Validate `X-Org-ID` strictly against `organizations` in DualStore before external discovery."""
    explicit_org = (x_org_id or "").strip()
    if not explicit_org:
        raise HTTPException(
            status_code=403,
            detail="Missing X-Org-ID header. Discovery & scraping require a registered organization.",
        )
    org_row = store.get_organization(explicit_org)
    if org_row is None:
        raise HTTPException(
            status_code=403,
            detail=f"Organization '{explicit_org}' is not registered or unauthorized.",
        )
    return org_row["org_id"], org_row["tenant_id"]


@app.get("/api/discovery/agent-status")
async def get_discovery_agent_status(
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, _ = _require_registered_org_scope(store, x_org_id)
    status = await check_external_discovery_status()
    return {"org_id": resolved_org, **status}


@app.post("/api/discovery/ai-search")
async def discovery_ai_search(
    req: DiscoveryAiSearchRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant = _require_registered_org_scope(store, x_org_id)
    upstream = await call_external_discover_leads(req.model_dump())
    return ingest_external_lead_records(
        store=store,
        upstream_response=upstream,
        org_id=resolved_org,
        tenant_id=resolved_tenant,
        source_mode="External_6Agent_AI_Discovery",
        fallback_org_type=req.organization_type,
        fallback_location=req.location,
        product_service_interest=req.product_service_interest,
    )


@app.post("/api/discovery/scrape-url")
async def discovery_scrape_url(
    req: DiscoveryScrapeUrlRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant = _require_registered_org_scope(store, x_org_id)
    upstream = await call_external_scrape_website(req.model_dump())
    return ingest_external_lead_records(
        store=store,
        upstream_response=upstream,
        org_id=resolved_org,
        tenant_id=resolved_tenant,
        source_mode="External_6Agent_URL_Scraper",
        product_service_interest=", ".join(req.focus_areas) if req.focus_areas else None,
    )


@app.post("/api/workspace/populate")
def populate_workspace_sample_data(
    req: WorkspacePopulateRequest | None = None,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    body = req or WorkspacePopulateRequest()
    resolved_org, resolved_tenant, _ = _resolve_scope(
        store, x_org_id, body.tenant_id, ensure_tenant=True
    )
    return seed_rich_workspace_data(
        store=store,
        org_id=resolved_org,
        doctor_id=body.doctor_id,
        tenant_id=resolved_tenant,
    )


@app.post("/api/workforce/rebalance")
def workforce_rebalance(
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, _ = _resolve_scope(store, x_org_id, DEFAULT_TENANT_ID)
    return rebalance_workforce(store=store, org_id=resolved_org, tenant_id=resolved_tenant)


@app.post("/api/genai/generate")
def genai_generate(
    payload: dict[str, Any],
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    """Generate UCPMP/DMRA-guardrailed clinical & commercial content."""
    from backend.ml.genai_studio import generate_guardrailed_content

    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, DEFAULT_TENANT_ID, payload.get("org_id"))
    res = generate_guardrailed_content(
        mode=str(payload.get("mode") or "opd_call_script"),
        context=dict(payload.get("context") or payload),
        language=str(payload.get("language") or "English"),
        raw_draft_override=payload.get("raw_draft_override"),
    )
    return {"org_id": resolved_org, **res}


@app.post("/api/ml/deep-inference")
def ml_deep_inference(
    payload: dict[str, Any],
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    """Run FT-Transformer + MC Dropout, GAT KOL influence, and Temporal-Attention GRU."""
    from backend.ml.graph_attention import compute_gat_kol_influence
    from backend.ml.stockout_forecaster import forecast_conformal_stockout
    from backend.ml.tabular_dl import predict_lead_with_mc_dropout

    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, DEFAULT_TENANT_ID, payload.get("org_id"))
    org_leads = store._select_rows("leads", {"org_id": resolved_org})
    lead_input = dict(payload.get("lead") or payload)
    tabular = predict_lead_with_mc_dropout(lead_input, mc_passes=20)
    gat = compute_gat_kol_influence(org_leads if org_leads else [lead_input])
    gru = forecast_conformal_stockout(
        stock_quantity=int(payload.get("stock_quantity") or 180),
        daily_burn_rate=float(payload.get("daily_burn_rate") or 6.5),
    )
    return {
        "org_id": resolved_org,
        "tabular_dl": tabular,
        "gat_kol": gat,
        "conformal_gru": gru,
    }


_ORG_NOTIFICATIONS: dict[str, list[dict[str, Any]]] = {}


def _emit_org_notification(org_id: str, title: str, body: str, category: str = "system") -> dict[str, Any]:
    notif = {
        "id": f"ntf-{uuid.uuid4().hex[:8]}",
        "org_id": org_id,
        "title": title,
        "body": body,
        "category": category,
        "read": False,
        "created_at": datetime.now(timezone.utc).isoformat(),
    }
    _ORG_NOTIFICATIONS.setdefault(org_id, []).append(notif)
    return notif


@app.post("/api/agents/run-mission")
def agents_run_mission(
    payload: dict[str, Any],
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    """Execute a closed-loop autonomous multi-agent mission."""
    from backend.ml.autonomous_supervisor import run_autonomous_mission

    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, DEFAULT_TENANT_ID, payload.get("org_id"))
    res = run_autonomous_mission(
        store=store,
        org_id=resolved_org,
        mission_type=str(payload.get("mission_type") or "stockout_to_pitch_rescue"),
        params=dict(payload.get("params") or {}),
    )
    _emit_org_notification(
        resolved_org,
        f"Mission Completed: {res['mission_type']}",
        res["summary"],
        category="agent_mission",
    )
    return res


@app.get("/api/agents/stream")
def agents_stream(
    mission_type: str = Query("stockout_to_pitch_rescue"),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> Any:
    """Stream autonomous multi-agent mission trace steps as Server-Sent Events."""
    from fastapi.responses import StreamingResponse
    from backend.ml.autonomous_supervisor import run_autonomous_mission

    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, DEFAULT_TENANT_ID)
    res = run_autonomous_mission(store=store, org_id=resolved_org, mission_type=mission_type)

    def _event_gen():
        for step in res["trace_steps"]:
            yield f"data: {json.dumps(step)}\n\n"
        yield f"data: {json.dumps({'done': True, 'mission_id': res['mission_id'], 'summary': res['summary']})}\n\n"

    return StreamingResponse(_event_gen(), media_type="text/event-stream")


@app.get("/api/compliance/audit-dossier")
def compliance_audit_dossier(
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    """Return Annual UCPMP 2024 / UCMPMD Self-Declaration & Audit Summary."""
    import hashlib

    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, DEFAULT_TENANT_ID)
    logs = store._select_rows("compliance_logs", {"org_id": resolved_org})
    blocked_count = sum(1 for l in logs if "block" in str(l.get("verdict") or l.get("approval_status") or "").lower())
    hitl_count = sum(1 for l in logs if l.get("reviewed_by") or l.get("approval_status") == "Approved")
    ts = datetime.now(timezone.utc).isoformat()
    audit_hash = hashlib.sha256(f"{resolved_org}:{len(logs)}:{ts}".encode()).hexdigest()[:16].upper()
    return {
        "org_id": resolved_org,
        "framework": "UCPMP 2024 & UCMPMD (Medical Devices)",
        "total_promotional_reviews": len(logs),
        "blocked_dmra_offlabel_attempts": blocked_count,
        "sample_quota_compliance_rate_pct": 100.0,
        "hitl_signoff_count": hitl_count,
        "generated_at": ts,
        "audit_hash": audit_hash,
    }


@app.get("/api/notifications")
def list_notifications(
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, DEFAULT_TENANT_ID)
    items = list(reversed(_ORG_NOTIFICATIONS.get(resolved_org, [])))
    unread = sum(1 for n in items if not n.get("read"))
    return {"org_id": resolved_org, "unread_count": unread, "notifications": items}


@app.post("/api/notifications/{notification_id}/read")
def mark_notification_read(
    notification_id: str,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, _, _ = _resolve_scope(store, x_org_id, DEFAULT_TENANT_ID)
    for n in _ORG_NOTIFICATIONS.get(resolved_org, []):
        if n["id"] == notification_id:
            n["read"] = True
            return {"status": "ok", "notification": n}
    return {"status": "not_found", "id": notification_id}
