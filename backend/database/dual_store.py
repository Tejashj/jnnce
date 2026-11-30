"""
PharmaLead AI - Unified Dual-Persistence Layer (Supabase + Firebase)

Combines:
1. Supabase (PostgreSQL) for relational ACID transactions, UCPMP 2024 compliance
   ledgers, pharmacovigilance records, and ML telemetry.
2. Firebase Admin SDK for Auth token verification, real-time Firestore live-feed
   broadcasting (`live_leads`, `live_alerts`, `rep_assignments`), and FCM push alerts.
3. Automatic local SQLite + in-memory Firestore/FCM fallback when cloud credentials
   are empty during local development and automated testing.
"""

from __future__ import annotations

import hashlib
import json
import logging
import os
import sqlite3
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

try:
    from dotenv import load_dotenv

    _BACKEND_DIR = Path(__file__).resolve().parents[1]
    _REPO_ROOT = Path(__file__).resolve().parents[2]
    load_dotenv(dotenv_path=_REPO_ROOT / ".env", override=False)
    load_dotenv(dotenv_path=_BACKEND_DIR / ".env", override=False)
except ImportError:
    pass

try:
    from supabase import Client as SupabaseClient
    from supabase import create_client as create_supabase_client
except ImportError:  # pragma: no cover - optional in minimal local env
    SupabaseClient = Any  # type: ignore[misc,assignment]
    create_supabase_client = None

try:
    import firebase_admin
    from firebase_admin import auth as firebase_auth
    from firebase_admin import credentials as firebase_credentials
    from firebase_admin import firestore as firebase_firestore
    from firebase_admin import messaging as firebase_messaging
except ImportError:  # pragma: no cover - optional in minimal local env
    firebase_admin = None
    firebase_auth = None
    firebase_credentials = None
    firebase_firestore = None
    firebase_messaging = None

logger = logging.getLogger(__name__)

# Local SQLite schema mirroring backend/database/schema.sql for offline/test parity
_SQLITE_FALLBACK_DDL = """
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS tenants (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    slug TEXT NOT NULL UNIQUE,
    plan_tier TEXT NOT NULL DEFAULT 'enterprise',
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS organizations (
    org_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    license_no TEXT NOT NULL,
    admin_email TEXT NOT NULL,
    firebase_uid TEXT,
    org_code TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    UNIQUE (admin_email)
);

CREATE TABLE IF NOT EXISTS sales_reps (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    firebase_uid TEXT,
    name TEXT NOT NULL,
    email TEXT NOT NULL,
    phone TEXT,
    role_type TEXT NOT NULL CHECK (role_type IN ('MR_Rx', 'Trade_OTC')),
    specialty_tags TEXT NOT NULL DEFAULT '[]',
    territory_zone TEXT NOT NULL,
    lat REAL,
    lng REAL,
    active_lead_count INTEGER NOT NULL DEFAULT 0 CHECK (active_lead_count >= 0),
    max_capacity INTEGER NOT NULL DEFAULT 50 CHECK (max_capacity > 0),
    is_available INTEGER NOT NULL DEFAULT 1,
    historical_win_rate REAL NOT NULL DEFAULT 0.0,
    sla_compliance_rate REAL NOT NULL DEFAULT 1.0,
    fcm_token TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    UNIQUE (tenant_id, email)
);

CREATE TABLE IF NOT EXISTS leads (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    full_name TEXT NOT NULL,
    email TEXT,
    phone TEXT,
    medical_reg_no TEXT,
    gst_drug_license TEXT,
    organization_name TEXT,
    organization_type TEXT NOT NULL CHECK (
        organization_type IN ('Hospital', 'Clinic', 'Diagnostic_Lab', 'Pharmacy', 'Distributor', 'General_Store')
    ),
    track_type TEXT NOT NULL CHECK (track_type IN ('Rx', 'OTC')),
    specialty TEXT,
    city_zone TEXT,
    lat REAL,
    lng REAL,
    product_interest TEXT,
    source TEXT,
    source_provenance_url TEXT,
    consent_verified INTEGER NOT NULL DEFAULT 0,
    suppression_blocked INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'Discovered' CHECK (
        status IN ('Discovered', 'Enriched', 'Qualified', 'Rejected')
    ),
    rejection_reason TEXT,
    rules_score REAL NOT NULL DEFAULT 0.0,
    ml_score REAL NOT NULL DEFAULT 0.0,
    ai_confidence REAL NOT NULL DEFAULT 0.0,
    priority TEXT NOT NULL DEFAULT 'Warm' CHECK (priority IN ('Hot', 'Warm', 'Cold')),
    kol_influence_score REAL NOT NULL DEFAULT 0.0,
    assigned_rep_id TEXT REFERENCES sales_reps(id) ON DELETE SET NULL,
    sla_deadline_at TEXT,
    sla_breached INTEGER NOT NULL DEFAULT 0,
    enrichment_json TEXT NOT NULL DEFAULT '{}',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS opportunities (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id TEXT NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
    stage TEXT NOT NULL DEFAULT 'Discovery_Meeting' CHECK (
        stage IN ('Discovery_Meeting', 'Sample_Or_Scheme_Eval', 'Negotiation', 'Closed_Won', 'Closed_Lost')
    ),
    estimated_value_inr REAL NOT NULL DEFAULT 0.0,
    conversion_probability REAL NOT NULL DEFAULT 0.0,
    stall_risk TEXT NOT NULL DEFAULT 'Low' CHECK (stall_risk IN ('Low', 'Medium', 'High')),
    counterfactual_tip TEXT,
    next_best_action TEXT,
    last_interaction_at TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS ownership_history (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id TEXT NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
    previous_rep_id TEXT REFERENCES sales_reps(id) ON DELETE SET NULL,
    new_rep_id TEXT REFERENCES sales_reps(id) ON DELETE SET NULL,
    change_reason TEXT NOT NULL,
    overridden_by_manager INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS interactions (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id TEXT NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
    rep_id TEXT REFERENCES sales_reps(id) ON DELETE SET NULL,
    channel TEXT NOT NULL CHECK (
        channel IN ('Clinic_Visit', 'Pharmacy_Visit', 'Voice_Debrief', 'WhatsApp', 'Email', 'Card_OCR', 'Invoice_OCR')
    ),
    raw_notes TEXT,
    ai_summary TEXT,
    language TEXT NOT NULL DEFAULT 'en',
    gps_lat REAL,
    gps_lng REAL,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS product_catalog (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    sku_code TEXT NOT NULL,
    name TEXT NOT NULL,
    track_type TEXT NOT NULL CHECK (track_type IN ('Rx', 'OTC')),
    therapeutic_category TEXT NOT NULL,
    composition TEXT NOT NULL DEFAULT '',
    rx_required INTEGER NOT NULL DEFAULT 1,
    age_group_suitability TEXT NOT NULL DEFAULT '{}',
    safety_score REAL NOT NULL DEFAULT 85.0,
    safety_verdict TEXT NOT NULL DEFAULT 'Approved' CHECK (safety_verdict IN ('Approved', 'Restricted', 'Blocked_Unsafe')),
    xai_safety_rationale TEXT NOT NULL DEFAULT '',
    approved_indications TEXT,
    contraindications TEXT,
    is_controlled_sedative INTEGER NOT NULL DEFAULT 0,
    ucpcp_annual_sample_cap INTEGER NOT NULL DEFAULT 0,
    mrp_inr REAL NOT NULL DEFAULT 0.0,
    retailer_margin_pct REAL NOT NULL DEFAULT 0.0,
    stock_status TEXT NOT NULL DEFAULT 'In_Stock',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    UNIQUE (org_id, sku_code)
);

CREATE TABLE IF NOT EXISTS sample_and_scheme_ledger (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id TEXT NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
    rep_id TEXT NOT NULL REFERENCES sales_reps(id) ON DELETE RESTRICT,
    product_id TEXT NOT NULL REFERENCES product_catalog(id) ON DELETE RESTRICT,
    entry_type TEXT NOT NULL CHECK (entry_type IN ('Rx_Sample', 'OTC_Trade_Scheme')),
    quantity_packs INTEGER NOT NULL CHECK (quantity_packs > 0),
    patient_course_equiv INTEGER NOT NULL DEFAULT 0,
    acknowledged_signature_url TEXT,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS compliance_logs (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    lead_id TEXT REFERENCES leads(id) ON DELETE SET NULL,
    rep_id TEXT REFERENCES sales_reps(id) ON DELETE SET NULL,
    original_draft TEXT NOT NULL,
    sanitized_draft TEXT,
    violated_rules TEXT NOT NULL DEFAULT '[]',
    regulation_cited TEXT NOT NULL CHECK (
        regulation_cited IN ('UCPMP_2024', 'CDSCO', 'Schedule_J', 'DMRA_1954')
    ),
    approval_status TEXT NOT NULL DEFAULT 'Pending_Human_Review' CHECK (
        approval_status IN ('Approved', 'Pending_Human_Review', 'Rejected')
    ),
    reviewer_id TEXT REFERENCES sales_reps(id) ON DELETE SET NULL,
    audit_hash TEXT NOT NULL,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS pharmacovigilance_ae (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id TEXT REFERENCES leads(id) ON DELETE SET NULL,
    rep_id TEXT REFERENCES sales_reps(id) ON DELETE SET NULL,
    product_id TEXT REFERENCES product_catalog(id) ON DELETE SET NULL,
    reported_symptoms TEXT NOT NULL,
    severity TEXT NOT NULL CHECK (severity IN ('Mild', 'Moderate', 'Severe')),
    escalated_to_medical_affairs INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'Open',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS medical_inquiries (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id TEXT REFERENCES leads(id) ON DELETE SET NULL,
    rep_id TEXT REFERENCES sales_reps(id) ON DELETE SET NULL,
    doctor_question TEXT NOT NULL,
    routed_to_msl INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'Open',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS pharmacy_stockouts (
    id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    pharmacy_name TEXT NOT NULL,
    city_zone TEXT NOT NULL,
    lat REAL,
    lng REAL,
    sku_code TEXT NOT NULL,
    shortage_level TEXT NOT NULL DEFAULT 'Moderate',
    reported_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS model_metrics (
    id TEXT PRIMARY KEY,
    tenant_id TEXT REFERENCES tenants(id) ON DELETE CASCADE,
    model_version TEXT NOT NULL,
    precision_score REAL NOT NULL,
    recall_score REAL NOT NULL,
    f1_score REAL NOT NULL,
    drift_psi REAL NOT NULL DEFAULT 0.0,
    feedback_positive INTEGER NOT NULL DEFAULT 0,
    feedback_negative INTEGER NOT NULL DEFAULT 0,
    trained_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS medicine_batches (
    batch_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    product_code TEXT NOT NULL,
    batch_number TEXT NOT NULL,
    stock_quantity INTEGER NOT NULL DEFAULT 0 CHECK (stock_quantity >= 0),
    storage_condition TEXT NOT NULL DEFAULT 'Room Temp <25C',
    max_storage_days INTEGER NOT NULL DEFAULT 730 CHECK (max_storage_days > 0),
    manufactured_date TEXT NOT NULL,
    expiry_date TEXT NOT NULL,
    daily_burn_rate REAL NOT NULL DEFAULT 1.0 CHECK (daily_burn_rate >= 0.0),
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS clinical_case_prescriptions (
    case_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    doctor_id TEXT,
    doctor_name TEXT,
    doctor_seniority TEXT NOT NULL CHECK (
        doctor_seniority IN ('Senior_KOL', 'Consultant', 'Junior_Resident')
    ),
    hospital_name TEXT NOT NULL,
    specialty TEXT NOT NULL,
    case_summary TEXT NOT NULL,
    peculiar_flags TEXT NOT NULL DEFAULT '[]',
    prescribed_product_code TEXT NOT NULL,
    patient_age_group TEXT NOT NULL,
    outcome_notes TEXT,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS doctors (
    doctor_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    firebase_uid TEXT NOT NULL UNIQUE,
    email TEXT NOT NULL UNIQUE,
    doctor_name TEXT NOT NULL,
    kmc_reg_no TEXT NOT NULL,
    specialty TEXT NOT NULL,
    seniority TEXT NOT NULL CHECK (seniority IN ('Senior_KOL', 'Consultant', 'Junior_Resident')),
    hospital_name TEXT NOT NULL,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS doctor_sample_requests (
    request_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    doctor_id TEXT NOT NULL REFERENCES doctors(doctor_id) ON DELETE CASCADE,
    product_id TEXT NOT NULL REFERENCES product_catalog(id) ON DELETE RESTRICT,
    sku_code TEXT NOT NULL,
    product_name TEXT NOT NULL,
    quantity_packs INTEGER NOT NULL CHECK (quantity_packs > 0),
    patient_course_equiv INTEGER NOT NULL DEFAULT 1,
    clinical_indication TEXT,
    status TEXT NOT NULL DEFAULT 'Approved_Quota',
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS msl_inquiries (
    inquiry_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    doctor_id TEXT REFERENCES doctors(doctor_id) ON DELETE SET NULL,
    doctor_name TEXT,
    product_code TEXT,
    doctor_question TEXT NOT NULL,
    anonymized_case_notes TEXT,
    attachment_filename TEXT,
    status TEXT NOT NULL DEFAULT 'Routed_To_MSL',
    msl_sla_hours INTEGER NOT NULL DEFAULT 4,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS rag_vectors (
    vector_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    source_type TEXT NOT NULL,
    source_id TEXT NOT NULL,
    title TEXT NOT NULL DEFAULT '',
    content TEXT NOT NULL,
    embedding_json TEXT NOT NULL DEFAULT '[]',
    metadata_json TEXT NOT NULL DEFAULT '{}',
    embedding_dim INTEGER NOT NULL DEFAULT 128,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS patient_encounters (
    encounter_id TEXT PRIMARY KEY,
    tenant_id TEXT NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    doctor_id TEXT NOT NULL,
    patient_ref TEXT NOT NULL,
    patient_age INTEGER NOT NULL DEFAULT 40,
    age_group TEXT NOT NULL DEFAULT 'adult_18_64',
    is_pregnant INTEGER NOT NULL DEFAULT 0,
    comorbidities_json TEXT NOT NULL DEFAULT '[]',
    vitals_json TEXT NOT NULL DEFAULT '{}',
    chief_complaint TEXT NOT NULL DEFAULT '',
    diagnosis TEXT NOT NULL DEFAULT '',
    ongoing_medications_json TEXT NOT NULL DEFAULT '[]',
    prescribed_items_json TEXT NOT NULL DEFAULT '[]',
    interaction_alerts_json TEXT NOT NULL DEFAULT '[]',
    trial_packs_dispensed_json TEXT NOT NULL DEFAULT '[]',
    clinical_notes TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'Signed',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
"""

_TABLE_PK: dict[str, str] = {
    "organizations": "org_id",
    "medicine_batches": "batch_id",
    "clinical_case_prescriptions": "case_id",
    "doctors": "doctor_id",
    "doctor_sample_requests": "request_id",
    "msl_inquiries": "inquiry_id",
    "rag_vectors": "vector_id",
    "patient_encounters": "encounter_id",
}

_JSON_ARRAY_FIELDS = {
    "specialty_tags",
    "violated_rules",
    "peculiar_flags",
    "embedding_json",
    "comorbidities_json",
    "ongoing_medications_json",
    "prescribed_items_json",
    "interaction_alerts_json",
    "trial_packs_dispensed_json",
}
_JSON_DICT_FIELDS = {"age_group_suitability", "metadata_json", "vitals_json", "enrichment_json"}
_BOOL_FIELDS = {
    "is_active",
    "is_available",
    "consent_verified",
    "suppression_blocked",
    "sla_breached",
    "overridden_by_manager",
    "is_controlled_sedative",
    "rx_required",
    "escalated_to_medical_affairs",
    "routed_to_msl",
    "is_pregnant",
}


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def _new_uuid() -> str:
    return str(uuid.uuid4())


class DualStore:
    """
    Unified relational + real-time persistence client.

    Writes ACID relational records to Supabase PostgreSQL (or local SQLite fallback)
    and mirrors live pipeline updates, SLA alerts, and ADR escalations to Firestore
    collections (`live_leads`, `live_alerts`, `rep_assignments`) and FCM.
    """

    FIRESTORE_LIVE_LEADS = "live_leads"
    FIRESTORE_LIVE_ALERTS = "live_alerts"
    FIRESTORE_REP_ASSIGNMENTS = "rep_assignments"
    FIRESTORE_ORGANIZATIONS = "organizations"
    FIRESTORE_SALES_REPS = "sales_reps"
    FIRESTORE_DOCTORS = "doctors"
    FIRESTORE_MSL_INQUIRIES = "msl_inquiries"
    FIRESTORE_PATIENT_ENCOUNTERS = "patient_encounters"
    FIRESTORE_RAG_VECTORS = "rag_vectors"

    def __init__(
        self,
        supabase_url: str | None = None,
        supabase_key: str | None = None,
        firebase_credentials_path: str | None = None,
        local_db_path: str | None = None,
        firebase_project_id: str | None = None,
        firebase_web_api_key: str | None = None,
    ) -> None:
        self.supabase_url = (supabase_url if supabase_url is not None else os.getenv("SUPABASE_URL", "")).strip()
        self.supabase_key = (
            supabase_key if supabase_key is not None else os.getenv("SUPABASE_SERVICE_ROLE_KEY", "")
        ).strip()
        self.firebase_credentials_path = (
            firebase_credentials_path
            if firebase_credentials_path is not None
            else os.getenv("FIREBASE_CREDENTIALS_PATH", "")
        ).strip()
        explicit_offline_firebase = firebase_credentials_path == "" and firebase_project_id is None
        self.firebase_project_id = (
            firebase_project_id
            if firebase_project_id is not None
            else ("" if explicit_offline_firebase else os.getenv("FIREBASE_PROJECT_ID", ""))
        ).strip()
        self.firebase_web_api_key = (
            firebase_web_api_key
            if firebase_web_api_key is not None
            else ("" if explicit_offline_firebase else os.getenv("FIREBASE_WEB_API_KEY", ""))
        ).strip()

        self.supabase: SupabaseClient | None = None
        self.is_supabase_live: bool = False
        self._sqlite_conn: sqlite3.Connection | None = None

        self.firebase_app: Any = None
        self.firestore_db: Any = None
        self.is_firebase_live: bool = False
        self.is_firestore_live: bool = False
        self.firebase_auth_mode: str = "local_fallback"

        # In-memory mirrors for local fallback / testing
        self._local_firestore: dict[str, dict[str, dict[str, Any]]] = {
            self.FIRESTORE_LIVE_LEADS: {},
            self.FIRESTORE_LIVE_ALERTS: {},
            self.FIRESTORE_REP_ASSIGNMENTS: {},
            self.FIRESTORE_ORGANIZATIONS: {},
            self.FIRESTORE_SALES_REPS: {},
            self.FIRESTORE_DOCTORS: {},
            self.FIRESTORE_MSL_INQUIRIES: {},
            self.FIRESTORE_PATIENT_ENCOUNTERS: {},
            self.FIRESTORE_RAG_VECTORS: {},
        }
        self._local_fcm_outbox: list[dict[str, Any]] = []

        resolved_local_db = (
            local_db_path
            if local_db_path is not None
            else os.getenv(
                "LOCAL_SQLITE_PATH",
                str(Path(__file__).resolve().parent / "pharmalead_local.db"),
            )
        )
        self._init_relational_store(resolved_local_db)
        self._init_firebase_store()

    def _init_relational_store(self, local_db_path: str) -> None:
        if self.supabase_url and self.supabase_key and create_supabase_client is not None:
            try:
                self.supabase = create_supabase_client(self.supabase_url, self.supabase_key)
                self.is_supabase_live = True
                logger.info("[DualStore] Connected to Supabase Postgres")
                return
            except Exception as exc:
                logger.warning("[DualStore] Supabase connection failed (%s); falling back to SQLite.", exc)

        self._sqlite_conn = sqlite3.connect(local_db_path, check_same_thread=False)
        self._sqlite_conn.row_factory = sqlite3.Row
        self._sqlite_conn.executescript(_SQLITE_FALLBACK_DDL)
        self._ensure_sqlite_migrations()
        self._sqlite_conn.commit()
        logger.info("[DualStore] Running in local SQLite fallback mode (%s)", local_db_path)

    def _ensure_sqlite_migrations(self) -> None:
        """Idempotently add new multi-tenant / safety columns to existing SQLite DB files."""
        assert self._sqlite_conn is not None
        alter_columns: dict[str, list[tuple[str, str]]] = {
            "sales_reps": [
                ("org_id", "TEXT NOT NULL DEFAULT 'org_default_pharma'"),
                ("firebase_uid", "TEXT"),
                ("phone", "TEXT"),
            ],
            "leads": [
                ("org_id", "TEXT NOT NULL DEFAULT 'org_default_pharma'"),
                ("enrichment_json", "TEXT NOT NULL DEFAULT '{}'"),
            ],
            "compliance_logs": [("org_id", "TEXT NOT NULL DEFAULT 'org_default_pharma'")],
            "product_catalog": [
                ("org_id", "TEXT NOT NULL DEFAULT 'org_default_pharma'"),
                ("composition", "TEXT NOT NULL DEFAULT ''"),
                ("rx_required", "INTEGER NOT NULL DEFAULT 1"),
                ("age_group_suitability", "TEXT NOT NULL DEFAULT '{}'"),
                ("safety_score", "REAL NOT NULL DEFAULT 85.0"),
                ("safety_verdict", "TEXT NOT NULL DEFAULT 'Approved'"),
                ("xai_safety_rationale", "TEXT NOT NULL DEFAULT ''"),
            ],
        }
        for table, cols in alter_columns.items():
            existing = {
                row["name"]
                for row in self._sqlite_conn.execute(f"PRAGMA table_info({table})").fetchall()
            }
            for col_name, col_def in cols:
                if col_name not in existing:
                    self._sqlite_conn.execute(
                        f"ALTER TABLE {table} ADD COLUMN {col_name} {col_def}"
                    )

    @staticmethod
    def _resolve_credentials_path(raw_path: str) -> Path | None:
        if not raw_path:
            return None
        candidate = Path(raw_path)
        if candidate.is_file():
            return candidate
        backend_rel = Path(__file__).resolve().parents[1] / raw_path
        if backend_rel.is_file():
            return backend_rel
        root_rel = Path(__file__).resolve().parents[2] / raw_path
        if root_rel.is_file():
            return root_rel
        return None

    def _init_firebase_store(self) -> None:
        cred_path = self._resolve_credentials_path(self.firebase_credentials_path)
        if firebase_admin is not None and firebase_firestore is not None:
            if cred_path is not None and firebase_credentials is not None:
                try:
                    if not firebase_admin._apps:
                        cred = firebase_credentials.Certificate(str(cred_path))
                        opts = {"projectId": self.firebase_project_id} if self.firebase_project_id else None
                        self.firebase_app = firebase_admin.initialize_app(cred, options=opts)
                    else:
                        self.firebase_app = firebase_admin.get_app()
                    self.firestore_db = firebase_firestore.client(app=self.firebase_app)
                    self.is_firebase_live = True
                    self.is_firestore_live = True
                    self.firebase_auth_mode = "service_account"
                    logger.info("[DualStore] Connected to Firebase Firestore via service account")
                    return
                except Exception as exc:
                    logger.warning(
                        "[DualStore] Firebase service-account init failed (%s); checking keyless ADC/fallback.",
                        exc,
                    )

            if self.firebase_project_id:
                try:
                    if not firebase_admin._apps:
                        self.firebase_app = firebase_admin.initialize_app(
                            options={"projectId": self.firebase_project_id}
                        )
                    else:
                        existing_app = firebase_admin.get_app()
                        if getattr(existing_app, "project_id", None) == self.firebase_project_id:
                            self.firebase_app = existing_app
                        else:
                            app_name = f"pharmalead-{self.firebase_project_id}"
                            try:
                                self.firebase_app = firebase_admin.get_app(app_name)
                            except ValueError:
                                self.firebase_app = firebase_admin.initialize_app(
                                    options={"projectId": self.firebase_project_id},
                                    name=app_name,
                                )
                    self.firestore_db = firebase_firestore.client(app=self.firebase_app)
                    self.is_firebase_live = True
                    self.is_firestore_live = True
                    self.firebase_auth_mode = "adc_keyless"
                    logger.info(
                        "[DualStore] Connected to Firebase Admin SDK (project=%s) via keyless ADC",
                        self.firebase_project_id,
                    )
                    return
                except Exception as exc:
                    logger.warning(
                        "[DualStore] Keyless Firebase ADC init failed (%s); falling back to local memory bus.",
                        exc,
                    )

        if self.firebase_web_api_key:
            self.firebase_auth_mode = "identity_toolkit_rest"
        logger.info("[DualStore] Running in local in-memory Firestore/FCM fallback mode")

    def close(self) -> None:
        """Close local SQLite connection if open."""
        if self._sqlite_conn is not None:
            self._sqlite_conn.close()
            self._sqlite_conn = None

    # ------------------------------------------------------------------
    # Low-level relational helpers (Supabase / SQLite)
    # ------------------------------------------------------------------
    @staticmethod
    def _pk_col(table: str) -> str:
        return _TABLE_PK.get(table, "id")

    @staticmethod
    def _serialize_for_sqlite(payload: dict[str, Any]) -> dict[str, Any]:
        serialized: dict[str, Any] = {}
        for k, v in payload.items():
            if k in _JSON_ARRAY_FIELDS and isinstance(v, (list, tuple)):
                serialized[k] = json.dumps(list(v))
            elif k in _JSON_DICT_FIELDS and isinstance(v, dict):
                serialized[k] = json.dumps(v)
            elif k in _BOOL_FIELDS and isinstance(v, bool):
                serialized[k] = int(v)
            else:
                serialized[k] = v
        return serialized

    @staticmethod
    def _deserialize_from_sqlite(row: sqlite3.Row) -> dict[str, Any]:
        data = dict(row)
        for k in _JSON_ARRAY_FIELDS:
            if k in data and isinstance(data[k], str):
                data[k] = json.loads(data[k])
        for k in _JSON_DICT_FIELDS:
            if k in data and isinstance(data[k], str):
                data[k] = json.loads(data[k]) if data[k] else {}
        for k in _BOOL_FIELDS:
            if k in data and data[k] is not None:
                data[k] = bool(data[k])
        return data

    def _insert_row(self, table: str, payload: dict[str, Any]) -> dict[str, Any]:
        pk = self._pk_col(table)
        record = dict(payload)
        record.setdefault(pk, _new_uuid())

        if self.is_supabase_live and self.supabase is not None:
            response = self.supabase.table(table).insert(record).execute()
            return response.data[0] if response.data else record

        assert self._sqlite_conn is not None
        serialized = self._serialize_for_sqlite(record)
        cols = ", ".join(serialized.keys())
        placeholders = ", ".join(["?"] * len(serialized))
        sql = f"INSERT INTO {table} ({cols}) VALUES ({placeholders})"
        self._sqlite_conn.execute(sql, list(serialized.values()))
        self._sqlite_conn.commit()
        return self._get_by_id(table, record[pk]) or record

    def _upsert_row(self, table: str, payload: dict[str, Any]) -> dict[str, Any]:
        pk = self._pk_col(table)
        record = dict(payload)
        record.setdefault(pk, _new_uuid())

        if self.is_supabase_live and self.supabase is not None:
            response = self.supabase.table(table).upsert(record).execute()
            return response.data[0] if response.data else record

        assert self._sqlite_conn is not None
        existing = self._get_by_id(table, record[pk])
        if existing is None:
            return self._insert_row(table, record)
        return self._update_row(table, record[pk], record)

    def _update_row(self, table: str, row_id: str, updates: dict[str, Any]) -> dict[str, Any]:
        pk = self._pk_col(table)
        if self.is_supabase_live and self.supabase is not None:
            response = self.supabase.table(table).update(updates).eq(pk, row_id).execute()
            return response.data[0] if response.data else {pk: row_id, **updates}

        assert self._sqlite_conn is not None
        serialized = self._serialize_for_sqlite(updates)
        set_clause = ", ".join(f"{col} = ?" for col in serialized.keys())
        sql = f"UPDATE {table} SET {set_clause} WHERE {pk} = ?"
        self._sqlite_conn.execute(sql, [*serialized.values(), row_id])
        self._sqlite_conn.commit()
        return self._get_by_id(table, row_id) or {pk: row_id, **updates}

    def _get_by_id(self, table: str, row_id: str) -> dict[str, Any] | None:
        pk = self._pk_col(table)
        if self.is_supabase_live and self.supabase is not None:
            response = self.supabase.table(table).select("*").eq(pk, row_id).limit(1).execute()
            return response.data[0] if response.data else None

        assert self._sqlite_conn is not None
        cur = self._sqlite_conn.execute(f"SELECT * FROM {table} WHERE {pk} = ? LIMIT 1", (row_id,))
        row = cur.fetchone()
        return self._deserialize_from_sqlite(row) if row is not None else None

    def _select_rows(self, table: str, filters: dict[str, Any] | None = None) -> list[dict[str, Any]]:
        filters = filters or {}
        if self.is_supabase_live and self.supabase is not None:
            query = self.supabase.table(table).select("*")
            for col, val in filters.items():
                query = query.eq(col, val)
            return query.execute().data or []

        assert self._sqlite_conn is not None
        if not filters:
            cur = self._sqlite_conn.execute(f"SELECT * FROM {table}")
        else:
            where = " AND ".join(f"{col} = ?" for col in filters.keys())
            cur = self._sqlite_conn.execute(f"SELECT * FROM {table} WHERE {where}", list(filters.values()))
        return [self._deserialize_from_sqlite(r) for r in cur.fetchall()]

    # ------------------------------------------------------------------
    # Firestore, Firebase Auth, & FCM helpers
    # ------------------------------------------------------------------
    def _handle_firestore_rpc_error(self, op: str, exc: Exception) -> None:
        err_text = str(exc)
        if any(
            token in err_text
            for token in (
                "SERVICE_DISABLED",
                "PERMISSION_DENIED",
                "Permission denied",
                "insufficient permissions",
                "has not been used in project",
                "does not exist",
            )
        ):
            self.is_firestore_live = False
            logger.warning(
                "[DualStore] Cloud Firestore unavailable during %s (%s); circuit-breaking Firestore bus to local memory mirror.",
                op,
                err_text.splitlines()[0][:240],
            )
            return
        logger.warning("[DualStore] Firestore %s skipped (%s); kept in local memory mirror.", op, exc)

    def _mirror_to_firestore(self, collection: str, doc_id: str, payload: dict[str, Any]) -> None:
        doc_payload = {**payload, "synced_at": _utc_now_iso()}
        bucket = self._local_firestore.setdefault(collection, {})
        existing = bucket.get(doc_id, {})
        bucket[doc_id] = {**existing, **doc_payload}

        if self.is_firebase_live and self.is_firestore_live and self.firestore_db is not None:
            try:
                self.firestore_db.collection(collection).document(doc_id).set(doc_payload, merge=True)
            except Exception as exc:
                self._handle_firestore_rpc_error(f"write {collection}/{doc_id}", exc)

    def get_live_collection(self, collection: str) -> dict[str, dict[str, Any]]:
        """Return all documents in a Firestore live collection (live or local fallback)."""
        if self.is_firebase_live and self.is_firestore_live and self.firestore_db is not None:
            try:
                docs = self.firestore_db.collection(collection).stream()
                return {doc.id: doc.to_dict() for doc in docs}
            except Exception as exc:
                self._handle_firestore_rpc_error(f"read {collection}", exc)
        return dict(self._local_firestore.get(collection, {}))

    def verify_firebase_token(self, id_token: str) -> dict[str, Any]:
        """Verify a Firebase ID token (or decode a local dev token in fallback mode)."""
        if not id_token or not id_token.strip():
            raise ValueError("Firebase ID token must not be empty.")

        # Explicit dev fallback token format: "dev:<uid>:<email>"
        parts = id_token.strip().split(":")
        if len(parts) >= 3 and parts[0] == "dev":
            return {"uid": parts[1], "email": parts[2], "mode": "local_fallback"}

        if self.is_firebase_live and firebase_auth is not None:
            return firebase_auth.verify_id_token(id_token, app=self.firebase_app)

        return {"uid": "local-dev-user", "email": "dev@pharmalead.local", "mode": "local_fallback"}

    def send_fcm_alert(
        self,
        fcm_token: str,
        title: str,
        body: str,
        data: dict[str, str] | None = None,
    ) -> str | None:
        """Send an FCM push notification to a field rep device (or queue locally)."""
        if not fcm_token:
            return None

        str_data = {str(k): str(v) for k, v in (data or {}).items()}
        if self.is_firebase_live and firebase_messaging is not None:
            try:
                message = firebase_messaging.Message(
                    notification=firebase_messaging.Notification(title=title, body=body),
                    data=str_data,
                    token=fcm_token,
                )
                return firebase_messaging.send(message, app=self.firebase_app)
            except Exception as exc:
                logger.warning("[DualStore] FCM send failed (%s); queuing alert in local outbox.", exc)

        msg_id = f"local-fcm-{_new_uuid()}"
        self._local_fcm_outbox.append(
            {
                "message_id": msg_id,
                "token": fcm_token,
                "title": title,
                "body": body,
                "data": str_data,
                "sent_at": _utc_now_iso(),
            }
        )
        return msg_id

    # ------------------------------------------------------------------
    # Domain Operations (Dual Persistence: Supabase + Firestore)
    # ------------------------------------------------------------------
    def upsert_tenant(self, tenant_data: dict[str, Any]) -> dict[str, Any]:
        now = _utc_now_iso()
        payload = {**tenant_data}
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        return self._upsert_row("tenants", payload)

    def upsert_organization(self, org_data: dict[str, Any]) -> dict[str, Any]:
        """Persist a SaaS pharma organization and sync to Firestore `organizations/{org_id}`."""
        now = _utc_now_iso()
        payload = {**org_data}
        payload.setdefault("org_id", f"org_{_new_uuid()[:8]}")
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        saved = self._upsert_row("organizations", payload)
        self._mirror_to_firestore(
            self.FIRESTORE_ORGANIZATIONS,
            saved["org_id"],
            {
                "org_id": saved["org_id"],
                "tenant_id": saved["tenant_id"],
                "name": saved["name"],
                "license_no": saved["license_no"],
                "admin_email": saved["admin_email"],
                "firebase_uid": saved.get("firebase_uid"),
                "org_code": saved.get("org_code"),
                "created_at": saved.get("created_at", now),
            },
        )
        return saved

    def get_organization(self, org_id: str) -> dict[str, Any] | None:
        return self._get_by_id("organizations", org_id)

    def upsert_sales_rep(self, rep_data: dict[str, Any]) -> dict[str, Any]:
        now = _utc_now_iso()
        payload = {**rep_data}
        payload.setdefault("org_id", "org_default_pharma")
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        saved = self._upsert_row("sales_reps", payload)
        self._mirror_to_firestore(
            self.FIRESTORE_SALES_REPS,
            saved["id"],
            {
                "rep_id": saved["id"],
                "tenant_id": saved["tenant_id"],
                "org_id": saved.get("org_id", "org_default_pharma"),
                "firebase_uid": saved.get("firebase_uid"),
                "name": saved["name"],
                "email": saved["email"],
                "phone": saved.get("phone"),
                "role_type": saved["role_type"],
                "specialty_tags": saved.get("specialty_tags", []),
                "territory_zone": saved.get("territory_zone"),
                "lat": saved.get("lat"),
                "lng": saved.get("lng"),
                "max_capacity": saved.get("max_capacity", 50),
                "is_available": bool(saved.get("is_available", True)),
                "created_at": saved.get("created_at", now),
            },
        )
        return saved

    def upsert_product(self, product_data: dict[str, Any]) -> dict[str, Any]:
        now = _utc_now_iso()
        payload = {**product_data}
        payload.setdefault("org_id", "org_default_pharma")
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        return self._upsert_row("product_catalog", payload)

    def upsert_medicine_batch(self, batch_data: dict[str, Any]) -> dict[str, Any]:
        now = _utc_now_iso()
        payload = {**batch_data}
        payload.setdefault("org_id", "org_default_pharma")
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        return self._upsert_row("medicine_batches", payload)

    def log_clinical_case(self, case_data: dict[str, Any]) -> dict[str, Any]:
        payload = {**case_data}
        payload.setdefault("org_id", "org_default_pharma")
        payload.setdefault("created_at", _utc_now_iso())
        return self._upsert_row("clinical_case_prescriptions", payload)

    def create_or_update_lead(self, lead_data: dict[str, Any]) -> dict[str, Any]:
        """Persist a lead to Supabase/SQLite and mirror its live state to `live_leads`."""
        now = _utc_now_iso()
        payload = {**lead_data}
        payload.setdefault("org_id", "org_default_pharma")
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        saved = self._upsert_row("leads", payload)

        self._mirror_to_firestore(
            self.FIRESTORE_LIVE_LEADS,
            saved["id"],
            {
                "lead_id": saved["id"],
                "tenant_id": saved["tenant_id"],
                "org_id": saved.get("org_id", "org_default_pharma"),
                "full_name": saved["full_name"],
                "organization_name": saved.get("organization_name"),
                "organization_type": saved["organization_type"],
                "track_type": saved["track_type"],
                "city_zone": saved.get("city_zone"),
                "status": saved["status"],
                "priority": saved["priority"],
                "rules_score": saved.get("rules_score", 0.0),
                "ml_score": saved.get("ml_score", 0.0),
                "ai_confidence": saved.get("ai_confidence", 0.0),
                "assigned_rep_id": saved.get("assigned_rep_id"),
                "sla_deadline_at": saved.get("sla_deadline_at"),
                "sla_breached": saved.get("sla_breached", False),
                "enrichment_json": saved.get("enrichment_json") or {},
                "updated_at": saved.get("updated_at", now),
            },
        )
        return saved

    def assign_lead_to_rep(
        self,
        tenant_id: str,
        lead_id: str,
        new_rep_id: str,
        change_reason: str,
        overridden_by_manager: bool = False,
        sla_deadline_at: str | None = None,
    ) -> dict[str, Any]:
        """
        Atomically reassign a lead, record `ownership_history`, update rep workloads,
        and broadcast to Firestore `live_leads` and `rep_assignments`.
        """
        lead = self._get_by_id("leads", lead_id)
        if lead is None:
            raise ValueError(f"Lead {lead_id} not found.")

        previous_rep_id = lead.get("assigned_rep_id")
        now = _utc_now_iso()

        lead_updates: dict[str, Any] = {
            "assigned_rep_id": new_rep_id,
            "updated_at": now,
        }
        if sla_deadline_at is not None:
            lead_updates["sla_deadline_at"] = sla_deadline_at

        updated_lead = self._update_row("leads", lead_id, lead_updates)

        history = self._insert_row(
            "ownership_history",
            {
                "tenant_id": tenant_id,
                "lead_id": lead_id,
                "previous_rep_id": previous_rep_id,
                "new_rep_id": new_rep_id,
                "change_reason": change_reason,
                "overridden_by_manager": overridden_by_manager,
                "created_at": now,
            },
        )

        # Update active_lead_count on previous and new rep
        if previous_rep_id and previous_rep_id != new_rep_id:
            prev_rep = self._get_by_id("sales_reps", previous_rep_id)
            if prev_rep is not None:
                new_count = max(0, int(prev_rep.get("active_lead_count", 0)) - 1)
                self._update_row("sales_reps", previous_rep_id, {"active_lead_count": new_count, "updated_at": now})

        new_rep = self._get_by_id("sales_reps", new_rep_id)
        if new_rep is not None and previous_rep_id != new_rep_id:
            inc_count = int(new_rep.get("active_lead_count", 0)) + 1
            self._update_row("sales_reps", new_rep_id, {"active_lead_count": inc_count, "updated_at": now})

        # Mirror to Firestore live_leads & rep_assignments
        self._mirror_to_firestore(
            self.FIRESTORE_LIVE_LEADS,
            lead_id,
            {
                "lead_id": lead_id,
                "tenant_id": tenant_id,
                "assigned_rep_id": new_rep_id,
                "sla_deadline_at": updated_lead.get("sla_deadline_at"),
                "updated_at": now,
            },
        )
        assignment_doc_id = f"{new_rep_id}_{lead_id}"
        self._mirror_to_firestore(
            self.FIRESTORE_REP_ASSIGNMENTS,
            assignment_doc_id,
            {
                "assignment_id": assignment_doc_id,
                "tenant_id": tenant_id,
                "lead_id": lead_id,
                "previous_rep_id": previous_rep_id,
                "new_rep_id": new_rep_id,
                "change_reason": change_reason,
                "overridden_by_manager": overridden_by_manager,
                "assigned_at": now,
            },
        )

        if new_rep and new_rep.get("fcm_token"):
            self.send_fcm_alert(
                fcm_token=new_rep["fcm_token"],
                title=f"New {updated_lead.get('priority', '')} Lead Assigned",
                body=f"{updated_lead['full_name']} ({updated_lead.get('organization_name') or updated_lead['organization_type']})",
                data={"lead_id": lead_id, "event": "rep_assignment"},
            )

        return {"lead": updated_lead, "ownership_history": history}

    def upsert_opportunity(self, opportunity_data: dict[str, Any]) -> dict[str, Any]:
        now = _utc_now_iso()
        payload = {**opportunity_data}
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        saved = self._upsert_row("opportunities", payload)

        # Mirror stage/stall update onto live_leads
        self._mirror_to_firestore(
            self.FIRESTORE_LIVE_LEADS,
            saved["lead_id"],
            {
                "lead_id": saved["lead_id"],
                "opportunity_id": saved["id"],
                "stage": saved["stage"],
                "estimated_value_inr": saved.get("estimated_value_inr", 0.0),
                "conversion_probability": saved.get("conversion_probability", 0.0),
                "stall_risk": saved.get("stall_risk", "Low"),
                "next_best_action": saved.get("next_best_action"),
                "updated_at": now,
            },
        )
        if saved.get("stall_risk") == "High":
            self._mirror_to_firestore(
                self.FIRESTORE_LIVE_ALERTS,
                f"stall_{saved['id']}",
                {
                    "alert_id": f"stall_{saved['id']}",
                    "alert_category": "STALL_RISK",
                    "tenant_id": saved["tenant_id"],
                    "lead_id": saved["lead_id"],
                    "opportunity_id": saved["id"],
                    "severity": "High",
                    "message": saved.get("counterfactual_tip") or "Opportunity flagged as High stall risk.",
                    "created_at": now,
                },
            )
        return saved

    def record_sla_alert(
        self,
        tenant_id: str,
        lead_id: str,
        rep_id: str | None,
        alert_type: str,
        message: str,
        severity: str = "High",
        mark_breached: bool = True,
    ) -> dict[str, Any]:
        """Mark SLA breach in relational store and broadcast an SLA alert to `live_alerts`."""
        now = _utc_now_iso()
        if mark_breached:
            self._update_row("leads", lead_id, {"sla_breached": True, "updated_at": now})
            self._mirror_to_firestore(
                self.FIRESTORE_LIVE_LEADS,
                lead_id,
                {"lead_id": lead_id, "sla_breached": True, "updated_at": now},
            )

        alert_id = f"sla_{_new_uuid()}"
        alert_payload = {
            "alert_id": alert_id,
            "alert_category": "SLA_ALERT",
            "alert_type": alert_type,
            "tenant_id": tenant_id,
            "lead_id": lead_id,
            "rep_id": rep_id,
            "severity": severity,
            "message": message,
            "created_at": now,
        }
        self._mirror_to_firestore(self.FIRESTORE_LIVE_ALERTS, alert_id, alert_payload)

        if rep_id:
            rep = self._get_by_id("sales_reps", rep_id)
            if rep and rep.get("fcm_token"):
                self.send_fcm_alert(
                    fcm_token=rep["fcm_token"],
                    title=f"SLA Alert: {alert_type}",
                    body=message,
                    data={"lead_id": lead_id, "alert_id": alert_id, "event": "sla_alert"},
                )

        return alert_payload

    def report_adverse_event(self, ae_data: dict[str, Any]) -> dict[str, Any]:
        """
        Log a Pharmacovigilance Adverse Event (ADR) to Supabase/SQLite and immediately
        broadcast an ADR escalation to Firestore `live_alerts`.
        """
        now = _utc_now_iso()
        payload = {**ae_data}
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        if payload.get("severity") == "Severe":
            payload["escalated_to_medical_affairs"] = True

        saved = self._insert_row("pharmacovigilance_ae", payload)

        alert_id = f"adr_{saved['id']}"
        self._mirror_to_firestore(
            self.FIRESTORE_LIVE_ALERTS,
            alert_id,
            {
                "alert_id": alert_id,
                "alert_category": "ADR_ESCALATION",
                "tenant_id": saved["tenant_id"],
                "ae_id": saved["id"],
                "lead_id": saved.get("lead_id"),
                "rep_id": saved.get("rep_id"),
                "product_id": saved.get("product_id"),
                "severity": saved["severity"],
                "escalated_to_medical_affairs": saved.get("escalated_to_medical_affairs", False),
                "reported_symptoms": saved["reported_symptoms"],
                "created_at": now,
            },
        )
        return saved

    def log_interaction(self, interaction_data: dict[str, Any]) -> dict[str, Any]:
        now = _utc_now_iso()
        payload = {**interaction_data}
        payload.setdefault("created_at", now)
        saved = self._insert_row("interactions", payload)

        # Touch opportunity last_interaction_at if one exists for this lead
        opps = self._select_rows("opportunities", {"lead_id": saved["lead_id"]})
        for opp in opps:
            self._update_row("opportunities", opp["id"], {"last_interaction_at": now, "updated_at": now})
        return saved

    def log_compliance_check(self, compliance_data: dict[str, Any]) -> dict[str, Any]:
        now = _utc_now_iso()
        payload = {**compliance_data}
        payload.setdefault("org_id", "org_default_pharma")
        payload.setdefault("created_at", now)
        if not payload.get("audit_hash"):
            raw = f"{payload.get('tenant_id', '')}|{payload.get('org_id', '')}|{payload.get('lead_id', '')}|{payload.get('original_draft', '')}|{now}"
            payload["audit_hash"] = hashlib.sha256(raw.encode("utf-8")).hexdigest()

        saved = self._insert_row("compliance_logs", payload)

        if saved.get("approval_status") in ("Pending_Human_Review", "Rejected"):
            alert_id = f"comp_{saved['id']}"
            self._mirror_to_firestore(
                self.FIRESTORE_LIVE_ALERTS,
                alert_id,
                {
                    "alert_id": alert_id,
                    "alert_category": "COMPLIANCE_REVIEW",
                    "tenant_id": saved["tenant_id"],
                    "org_id": saved.get("org_id", "org_default_pharma"),
                    "compliance_log_id": saved["id"],
                    "lead_id": saved.get("lead_id"),
                    "rep_id": saved.get("rep_id"),
                    "regulation_cited": saved["regulation_cited"],
                    "approval_status": saved["approval_status"],
                    "created_at": now,
                },
            )
        return saved

    def record_sample_or_scheme(self, ledger_data: dict[str, Any]) -> dict[str, Any]:
        payload = {**ledger_data}
        payload.setdefault("created_at", _utc_now_iso())
        return self._insert_row("sample_and_scheme_ledger", payload)

    def log_medical_inquiry(self, inquiry_data: dict[str, Any]) -> dict[str, Any]:
        now = _utc_now_iso()
        payload = {**inquiry_data}
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        return self._insert_row("medical_inquiries", payload)

    def report_pharmacy_stockout(self, stockout_data: dict[str, Any]) -> dict[str, Any]:
        now = _utc_now_iso()
        payload = {**stockout_data}
        payload.setdefault("reported_at", now)
        saved = self._insert_row("pharmacy_stockouts", payload)

        if str(saved.get("shortage_level", "")).lower() in ("high", "critical"):
            alert_id = f"stockout_{saved['id']}"
            self._mirror_to_firestore(
                self.FIRESTORE_LIVE_ALERTS,
                alert_id,
                {
                    "alert_id": alert_id,
                    "alert_category": "PHARMACY_STOCKOUT",
                    "tenant_id": saved["tenant_id"],
                    "pharmacy_name": saved["pharmacy_name"],
                    "city_zone": saved["city_zone"],
                    "sku_code": saved["sku_code"],
                    "shortage_level": saved["shortage_level"],
                    "created_at": now,
                },
            )
        return saved

    def record_model_metrics(self, metrics_data: dict[str, Any]) -> dict[str, Any]:
        payload = {**metrics_data}
        payload.setdefault("trained_at", _utc_now_iso())
        return self._insert_row("model_metrics", payload)

    def upsert_doctor(self, doctor_data: dict[str, Any]) -> dict[str, Any]:
        """Persist a Google-authenticated Doctor profile and mirror to Firestore `doctors/{doctor_id}`."""
        now = _utc_now_iso()
        payload = {**doctor_data}
        payload.setdefault("doctor_id", _new_uuid())
        payload.setdefault("org_id", "org_default_pharma")
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        saved = self._upsert_row("doctors", payload)
        self._mirror_to_firestore(
            self.FIRESTORE_DOCTORS,
            saved["doctor_id"],
            {
                "doctor_id": saved["doctor_id"],
                "tenant_id": saved["tenant_id"],
                "org_id": saved["org_id"],
                "firebase_uid": saved["firebase_uid"],
                "email": saved["email"],
                "doctor_name": saved["doctor_name"],
                "kmc_reg_no": saved["kmc_reg_no"],
                "specialty": saved["specialty"],
                "seniority": saved["seniority"],
                "hospital_name": saved["hospital_name"],
                "created_at": saved.get("created_at", now),
            },
        )
        return saved

    def get_doctor(self, doctor_id: str) -> dict[str, Any] | None:
        return self._get_by_id("doctors", doctor_id)

    def record_doctor_sample_request(self, request_data: dict[str, Any]) -> dict[str, Any]:
        now = _utc_now_iso()
        payload = {**request_data}
        payload.setdefault("request_id", _new_uuid())
        payload.setdefault("created_at", now)
        return self._insert_row("doctor_sample_requests", payload)

    def record_msl_inquiry(self, inquiry_data: dict[str, Any]) -> dict[str, Any]:
        """Persist a Doctor -> MSL inquiry in `msl_inquiries` and mirror to Firestore."""
        now = _utc_now_iso()
        payload = {**inquiry_data}
        payload.setdefault("inquiry_id", _new_uuid())
        payload.setdefault("org_id", "org_default_pharma")
        payload.setdefault("status", "Routed_To_MSL")
        payload.setdefault("msl_sla_hours", 4)
        payload.setdefault("created_at", now)
        saved = self._insert_row("msl_inquiries", payload)
        self._mirror_to_firestore(
            self.FIRESTORE_MSL_INQUIRIES,
            saved["inquiry_id"],
            {
                "inquiry_id": saved["inquiry_id"],
                "tenant_id": saved["tenant_id"],
                "org_id": saved["org_id"],
                "doctor_id": saved.get("doctor_id"),
                "doctor_name": saved.get("doctor_name"),
                "product_code": saved.get("product_code"),
                "doctor_question": saved["doctor_question"],
                "status": saved.get("status", "Routed_To_MSL"),
                "created_at": saved.get("created_at", now),
            },
        )
        return saved

    def upsert_rag_vector(self, vector_data: dict[str, Any]) -> dict[str, Any]:
        """Persist an L2-normalized embedding vector record scoped to `org_id`."""
        now = _utc_now_iso()
        payload = {**vector_data}
        payload.setdefault("org_id", "org_default_pharma")
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        saved = self._upsert_row("rag_vectors", payload)
        self._mirror_to_firestore(
            self.FIRESTORE_RAG_VECTORS,
            saved["vector_id"],
            {
                "vector_id": saved["vector_id"],
                "org_id": saved["org_id"],
                "source_type": saved["source_type"],
                "source_id": saved["source_id"],
                "title": saved.get("title", ""),
                "updated_at": saved.get("updated_at", now),
            },
        )
        return saved

    def list_rag_vectors(
        self,
        org_id: str,
        source_type: str | None = None,
    ) -> list[dict[str, Any]]:
        filters: dict[str, Any] = {"org_id": org_id}
        if source_type:
            filters["source_type"] = source_type
        return self._select_rows("rag_vectors", filters)

    def upsert_patient_encounter(self, encounter_data: dict[str, Any]) -> dict[str, Any]:
        """Persist a patient consultation & e-prescription encounter and mirror to Firestore."""
        now = _utc_now_iso()
        payload = {**encounter_data}
        payload.setdefault("encounter_id", _new_uuid())
        payload.setdefault("org_id", "org_default_pharma")
        payload.setdefault("status", "Signed")
        payload.setdefault("created_at", now)
        payload["updated_at"] = now
        saved = self._upsert_row("patient_encounters", payload)
        self._mirror_to_firestore(
            self.FIRESTORE_PATIENT_ENCOUNTERS,
            saved["encounter_id"],
            {
                "encounter_id": saved["encounter_id"],
                "org_id": saved["org_id"],
                "doctor_id": saved["doctor_id"],
                "patient_ref": saved["patient_ref"],
                "patient_age": saved.get("patient_age"),
                "age_group": saved.get("age_group"),
                "diagnosis": saved.get("diagnosis", ""),
                "status": saved.get("status", "Signed"),
                "updated_at": saved.get("updated_at", now),
            },
        )
        return saved
