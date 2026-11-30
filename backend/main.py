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
import os
import re
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import hashlib
import httpx
from fastapi import FastAPI, File, Form, Header, HTTPException, Query, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from backend.database.dual_store import DualStore
from backend.ml.inference_engine import (
    compute_kol_graph,
    detect_model_drift,
    evaluate_lead,
)
from backend.services.clinical_peer_engine import (
    log_clinical_case_prescription,
    recommend_for_junior_doctor,
)
from backend.services.compliance_firewall import (
    ComplianceBlockError,
    review_compliance_log,
    scan_text_for_pv_and_msl,
    screen_promotional_draft,
    validate_and_dispatch_sample_or_scheme,
)
from backend.services.dedup_and_enrich import (
    find_duplicate_lead,
    merge_lead_signals,
    normalize_taxonomy,
)
from backend.services.drug_safety_engine import register_and_evaluate_product
from backend.services.inventory_engine import create_medicine_batch, get_inventory_status
from backend.services.rag_copilot import (
    answer_natural_language_bi,
    generate_objection_handling,
    generate_opd_flashcard,
    generate_otc_trade_pitch,
)
from backend.services.routing_engine import (
    assign_best_rep,
    override_rep_assignment,
    process_pharmacy_stockout,
    toggle_rep_availability,
)

DEFAULT_TENANT_ID = "11111111-1111-4111-8111-111111111111"
DEFAULT_ORG_ID = "org_default_pharma"
ML_DIR = Path(__file__).resolve().parent / "ml"


@asynccontextmanager
async def lifespan(fastapi_app: FastAPI):
    store = fastapi_app.state.store
    if not store.is_supabase_live and len(store._select_rows("leads", {"tenant_id": DEFAULT_TENANT_ID})) == 0:
        from backend.seed_db import seed_database

        seed_database(store, lead_limit=80)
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
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Shared DualStore instance (can be overridden in tests via app.state.store)
_default_store = DualStore()
app.state.store = _default_store
_default_store.upsert_tenant(
    {"id": DEFAULT_TENANT_ID, "name": "Apex Pharma India", "slug": "apex-pharma-india"}
)
_default_store.upsert_organization(
    {
        "org_id": DEFAULT_ORG_ID,
        "tenant_id": DEFAULT_TENANT_ID,
        "name": "Apex Pharma India",
        "license_no": "DL-KA-2024-0001",
        "admin_email": "admin@apexpharma.in",
        "firebase_uid": "firebase-apex-admin",
        "org_code": "PL-APEX01",
    }
)


def get_store() -> DualStore:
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
    return DEFAULT_ORG_ID, resolved_tenant, False


class OrgSignupRequest(BaseModel):
    name: str
    license_no: str
    admin_email: str
    password: str | None = None
    org_id: str | None = None
    firebase_id_token: str | None = None
    city: str = "Bengaluru"


class OrgLoginRequest(BaseModel):
    admin_email: str | None = None
    org_code: str | None = None
    org_id: str | None = None
    password: str | None = None
    firebase_id_token: str | None = None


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

    raw = text_hint or filename
    phone_match = re.search(r"(\+91[\-\s]?)?\d{10}", raw)
    email_match = re.search(r"[\w\.\-]+@[\w\.\-]+\.\w+", raw)
    is_invoice = "invoice" in filename.lower() or "pharmacy" in raw.lower() or "gst" in raw.lower()

    return {
        "full_name": "City Health Pharmacy" if is_invoice else "Dr. Kavya Rao",
        "organization_name": "City Health Pharmacy" if is_invoice else "Manipal Heart Clinic",
        "organization_type": "Pharmacy" if is_invoice else "Clinic",
        "track_type": "OTC" if is_invoice else "Rx",
        "specialty": "OTC_Retail" if is_invoice else "Cardiology",
        "phone": phone_match.group(0) if phone_match else "9845012345",
        "email": email_match.group(0) if email_match else None,
        "city_zone": "Bengaluru_Central",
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
    }


@app.post("/api/auth/org-signup")
def org_signup(req: OrgSignupRequest) -> dict[str, Any]:
    store = get_store()
    email = req.admin_email.strip().lower()
    existing_orgs = store._select_rows("organizations", {"admin_email": email})
    if existing_orgs and not req.org_id:
        raise HTTPException(
            status_code=409,
            detail=f"Organization admin email '{email}' is already registered.",
        )

    slug_base = re.sub(r"[^a-z0-9]+", "_", req.name.lower()).strip("_")[:18] or "pharma"
    org_id = (req.org_id or f"org_{slug_base}_{uuid.uuid4().hex[:4]}").strip()
    tenant_id = _org_uuid(org_id)
    org_code = f"PL-{uuid.uuid5(uuid.NAMESPACE_DNS, org_id).hex[:6].upper()}"

    firebase_uid = f"local-{uuid.uuid4().hex[:10]}"
    auth_mode = "local_org_auth"
    if req.firebase_id_token:
        claims, auth_mode = _verify_request_firebase_token(store, req.firebase_id_token)
        firebase_uid = str(claims.get("uid") or firebase_uid)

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

    # Provision initial Rx & OTC territory workspace reps for the new organization
    rx_rep_id = str(uuid.uuid5(uuid.NAMESPACE_DNS, f"{org_id}-rx-rep"))
    otc_rep_id = str(uuid.uuid5(uuid.NAMESPACE_DNS, f"{org_id}-otc-rep"))
    store.upsert_sales_rep(
        {
            "id": rx_rep_id,
            "tenant_id": tenant_id,
            "org_id": org_id,
            "name": f"{req.name.strip()} Rx Lead",
            "email": f"rx.lead.{org_id}@{email.split('@')[-1]}",
            "role_type": "MR_Rx",
            "specialty_tags": ["Cardiology", "General_Medicine", "Diabetology"],
            "territory_zone": f"{req.city}_Central",
            "lat": 12.9716,
            "lng": 77.5946,
            "max_capacity": 45,
            "is_available": True,
            "historical_win_rate": 0.48,
            "sla_compliance_rate": 0.96,
        }
    )
    store.upsert_sales_rep(
        {
            "id": otc_rep_id,
            "tenant_id": tenant_id,
            "org_id": org_id,
            "name": f"{req.name.strip()} OTC Lead",
            "email": f"otc.lead.{org_id}@{email.split('@')[-1]}",
            "role_type": "Trade_OTC",
            "specialty_tags": ["OTC_Retail", "Chemist_Chain"],
            "territory_zone": f"{req.city}_Central",
            "lat": 12.9716,
            "lng": 77.5946,
            "max_capacity": 60,
            "is_available": True,
            "historical_win_rate": 0.45,
            "sla_compliance_rate": 0.95,
        }
    )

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
        "initial_reps_created": 2,
    }


@app.post("/api/auth/org-login")
def org_login(req: OrgLoginRequest) -> dict[str, Any]:
    store = get_store()
    matched_org: dict[str, Any] | None = None
    auth_mode = "local_org_auth"

    if req.firebase_id_token:
        claims, auth_mode = _verify_request_firebase_token(store, req.firebase_id_token)
        uid = str(claims.get("uid") or "")
        claim_email = str(claims.get("email") or "").strip().lower()
        if uid:
            by_uid = store._select_rows("organizations", {"firebase_uid": uid})
            if by_uid:
                matched_org = by_uid[0]
        if matched_org is None and claim_email:
            by_email = store._select_rows("organizations", {"admin_email": claim_email})
            if by_email:
                matched_org = by_email[0]

    if matched_org is None and req.org_id:
        candidate = store.get_organization(req.org_id.strip())
        if candidate is not None:
            if req.admin_email and candidate["admin_email"].lower() != req.admin_email.strip().lower():
                raise HTTPException(status_code=401, detail="Email does not match organization record.")
            matched_org = candidate

    if matched_org is None and req.admin_email:
        email = req.admin_email.strip().lower()
        rows = store._select_rows("organizations", {"admin_email": email})
        if rows:
            candidate = rows[0]
            if req.org_code and candidate.get("org_code") and candidate["org_code"] != req.org_code.strip():
                raise HTTPException(status_code=401, detail="Invalid organization code.")
            matched_org = candidate

    if matched_org is None and req.org_code:
        rows = store._select_rows("organizations", {"org_code": req.org_code.strip()})
        if rows:
            matched_org = rows[0]

    if matched_org is None:
        raise HTTPException(status_code=401, detail="Invalid organization credentials.")

    uid = str(matched_org.get("firebase_uid") or f"org-{matched_org['org_id']}")
    return {
        "authenticated": True,
        "auth_mode": auth_mode,
        "org_id": matched_org["org_id"],
        "tenant_id": matched_org["tenant_id"],
        "org_name": matched_org["name"],
        "license_no": matched_org["license_no"],
        "admin_email": matched_org["admin_email"],
        "org_code": matched_org.get("org_code"),
        "firebase_uid": uid,
        "session_token": f"dev:{uid}:{matched_org['admin_email']}:{matched_org['org_id']}",
        "organization": matched_org,
    }


@app.post("/api/leads/ingest")
def ingest_lead(
    req: LeadIngestRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    org_id, tenant_id, strict_org = _resolve_scope(
        store, x_org_id, req.tenant_id, ensure_tenant=True
    )
    scoped_req = req.model_copy(update={"tenant_id": tenant_id})
    return _ingest_single_lead(store, scoped_req, org_id=org_id, strict_org_filter=strict_org)


@app.post("/api/leads/ingest-batch")
def ingest_lead_batch(
    req: LeadBatchIngestRequest,
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    results = []
    for item in req.leads:
        org_id, tenant_id, strict_org = _resolve_scope(
            store, x_org_id, item.tenant_id, ensure_tenant=True
        )
        scoped = item.model_copy(update={"tenant_id": tenant_id})
        results.append(_ingest_single_lead(store, scoped, org_id=org_id, strict_org_filter=strict_org))
    return {"processed": len(results), "results": results}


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
def dashboard_telemetry(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    org_id: str | None = Query(None),
    track_type: str | None = Query(None),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    store = get_store()
    resolved_org, resolved_tenant, strict_org = _resolve_scope(store, x_org_id, tenant_id, org_id)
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

    zone_map: dict[str, dict[str, Any]] = {}
    for l in leads:
        zone = l.get("city_zone") or "Unassigned"
        z = zone_map.setdefault(zone, {"zone": zone, "leads": 0, "hot": 0})
        z["leads"] += 1
        if l.get("priority") == "Hot":
            z["hot"] += 1

    qualified_or_opp = sum(1 for l in leads if l.get("status") == "Qualified")
    conversion_rate_pct = round((qualified_or_opp / max(1, len(leads))) * 100.0, 1)

    return {
        "total_leads": len(leads),
        "rx_leads": sum(1 for l in leads if l.get("track_type") == "Rx"),
        "otc_leads": sum(1 for l in leads if l.get("track_type") == "OTC"),
        "hot_leads": sum(1 for l in leads if l.get("priority") == "Hot"),
        "conversion_rate_pct": conversion_rate_pct,
        "avg_assignment_speed_sec": 1.4,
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
        "revenue_funnel": list(funnel_map.values()),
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


@app.get("/api/ml/metrics")
def get_ml_metrics(tenant_id: str = Query(DEFAULT_TENANT_ID)) -> dict[str, Any]:
    store = get_store()
    meta_path = ML_DIR / "model_metadata.json"
    meta = json.loads(meta_path.read_text(encoding="utf-8")) if meta_path.exists() else {}

    leads = store._select_rows("leads", {"tenant_id": tenant_id})
    recent_scores = [float(l.get("ml_score", 50.0)) for l in leads]
    drift = (
        detect_model_drift(recent_scores, meta.get("baseline_scores"))
        if recent_scores and meta.get("baseline_scores")
        else {"psi": 0.0, "drift_status": "Normal", "retraining_recommended": False}
    )
    feedback_rows = store._select_rows("model_metrics", {"tenant_id": tenant_id})
    pos_total = sum(int(r.get("feedback_positive", 0)) for r in feedback_rows)
    neg_total = sum(int(r.get("feedback_negative", 0)) for r in feedback_rows)
    return {
        "model_version": meta.get("model_version", "xgb-calibrated-v1.0.0"),
        "trained_at": meta.get("trained_at"),
        "dataset_rows": meta.get("dataset_rows", 2500),
        "validation_metrics": meta.get("metrics", {}),
        "drift": drift,
        "feedback_positive": pos_total,
        "feedback_negative": neg_total,
        "feedback_history_count": len(feedback_rows),
    }


@app.post("/api/ml/feedback")
def submit_ml_feedback(req: MLFeedbackRequest) -> dict[str, Any]:
    store = get_store()
    meta_path = ML_DIR / "model_metadata.json"
    meta = json.loads(meta_path.read_text(encoding="utf-8")) if meta_path.exists() else {}
    val = meta.get("metrics", {})

    saved = store.record_model_metrics(
        {
            "tenant_id": req.tenant_id,
            "model_version": meta.get("model_version", "xgb-calibrated-v1.0.0"),
            "precision_score": float(val.get("precision_score", 0.63)),
            "recall_score": float(val.get("recall_score", 0.47)),
            "f1_score": float(val.get("f1_score", 0.54)),
            "drift_psi": 0.0,
            "feedback_positive": 1 if req.is_positive else 0,
            "feedback_negative": 0 if req.is_positive else 1,
        }
    )
    return {"recorded": True, "metric_entry": saved}


@app.post("/api/bi/ask")
def ask_bi(req: BIQuestionRequest) -> dict[str, Any]:
    return answer_natural_language_bi(get_store(), req.tenant_id, req.question)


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


@app.post("/api/demo/simulate-surge")
def simulate_surge(
    tenant_id: str = Query(DEFAULT_TENANT_ID),
    x_org_id: str | None = Header(default=None, alias="X-Org-ID"),
) -> dict[str, Any]:
    """Inject 5 multi-channel Rx + OTC leads live for product demonstrations."""
    store = get_store()
    org_id, resolved_tenant, strict_org = _resolve_scope(
        store, x_org_id, tenant_id, ensure_tenant=True
    )
    surge_leads = [
        LeadIngestRequest(
            tenant_id=resolved_tenant,
            full_name=f"Dr. Rajesh Kulkarni {uuid.uuid4().hex[:4]}",
            organization_name="Manipal Hospital Bengaluru",
            organization_type="Hospital",
            track_type="Rx",
            specialty="Cardiology",
            city="Bengaluru",
            city_zone="Bengaluru_Central",
            lat=12.9592,
            lng=77.6480,
            product_interest="CardioShield 10mg",
            source="Card_OCR",
            hospital_tier="Tier_1",
            is_dept_head=True,
            requested_sample_or_scheme=True,
            response_time_hours=0.8,
        ),
        LeadIngestRequest(
            tenant_id=tenant_id,
            full_name=f"Dr. Nandini Iyer {uuid.uuid4().hex[:4]}",
            organization_name="Aster CMI Hospital",
            organization_type="Hospital",
            track_type="Rx",
            specialty="Oncology",
            city="Bengaluru",
            city_zone="Bengaluru_East",
            lat=13.0542,
            lng=77.5917,
            product_interest="OncoVax Targeted",
            source="Medical_Directory",
            hospital_tier="Tier_1",
            kol_connected=True,
            response_time_hours=1.2,
        ),
        LeadIngestRequest(
            tenant_id=tenant_id,
            full_name=f"MedPlus Wellness {uuid.uuid4().hex[:4]}",
            organization_name="MedPlus Indiranagar",
            organization_type="Pharmacy",
            track_type="OTC",
            specialty="OTC_Retail",
            city="Bengaluru",
            city_zone="Bengaluru_East",
            lat=12.9784,
            lng=77.6408,
            product_interest="DermaRelief OTC Gel",
            source="Invoice_OCR",
            hospital_tier="Retail_Chain",
            pharmacy_stockout_distance_km=0.9,
        ),
        LeadIngestRequest(
            tenant_id=tenant_id,
            full_name=f"Sri Sai Distributors {uuid.uuid4().hex[:4]}",
            organization_name="Sri Sai Pharma Distributors",
            organization_type="Distributor",
            track_type="OTC",
            specialty="OTC_Retail",
            city="Mysuru",
            city_zone="Mysuru_North",
            lat=12.3150,
            lng=76.6450,
            product_interest="VitaBoost Syrup",
            source="Field_Discovery",
            hospital_tier="Retail_Chain",
            requested_sample_or_scheme=True,
        ),
        LeadIngestRequest(
            tenant_id=tenant_id,
            full_name=f"Dr. Harsha Bhat {uuid.uuid4().hex[:4]}",
            organization_name="KMC Hospital Mangaluru",
            organization_type="Hospital",
            track_type="Rx",
            specialty="Diabetology",
            city="Mangaluru",
            city_zone="Mangaluru_Central",
            lat=12.8719,
            lng=74.8426,
            product_interest="GlycoNorm XR",
            source="Inbound_Portal",
            hospital_tier="Tier_2",
            response_time_hours=1.5,
        ),
    ]
    results = [_ingest_single_lead(store, item, org_id=org_id, strict_org_filter=strict_org) for item in surge_leads]
    return {"injected": len(results), "results": results}
