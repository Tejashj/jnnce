"""
PharmaLead AI - Deterministic Compliance Firewall & Pharmacovigilance Listener.

Zero autonomous LLM rewriting of unapproved claims. Screens all promotional
drafts, voice notes, and sample/scheme dispatches against explicit statutory rules:
- UCPMP 2024 (12-pack/year cap, 3-patient course cap, prescriber-only Rx samples,
  controlled sedative block, travel/hospitality/brand-reminder > INR 1,000 block)
- CDSCO & Drugs and Magic Remedies Act 1954 / Schedule J (off-label, "100% safe",
  misuse of "New", prohibited consumer disease-cure claims)
- SHA-256 tamper-evident hash chain in `compliance_logs`
- Pharmacovigilance ADR & Medical Science Liaison (MSL) Inquiry Listener
"""

from __future__ import annotations

import hashlib
import re
from datetime import datetime, timezone
from typing import Any

from backend.database.dual_store import DualStore
from backend.ml.nlp_safety_classifier import classify_clinical_and_safety_intents

NON_PRESCRIBER_ORG_TYPES = {"Pharmacy", "Distributor", "General_Store"}

# Deterministic policy rules: (rule_id, regulation, pattern, description)
POLICY_RULES: list[tuple[str, str, re.Pattern[str], str]] = [
    (
        "ucpmp_travel_hospitality",
        "UCPMP_2024",
        re.compile(r"\b(free\s+flight|sponsored\s+trip|luxury\s+hotel|resort\s+stay|hospitality|cruise|all[- ]expenses[- ]paid)\b", re.I),
        "UCPMP 2024 prohibits travel sponsorships, hotel stays, and hospitality to HCPs.",
    ),
    (
        "ucpmp_high_value_gift",
        "UCPMP_2024",
        re.compile(r"(gift\s+voucher|gold\s+coin|cashback|ipad|tablet|watch|₹\s*[1-9]\d{3,}|rs\.?\s*[1-9]\d{3,}|inr\s*[1-9]\d{3,})", re.I),
        "UCPMP 2024 prohibits gifts, cashbacks, or brand reminders exceeding INR 1,000.",
    ),
    (
        "cdsco_zero_side_effects",
        "CDSCO",
        re.compile(r"\b(100%\s*safe|zero\s+side\s+effects|no\s+side\s+effects|completely\s+risk[- ]?free)\b", re.I),
        "CDSCO prohibits unsubstantiated '100% safe' or 'zero side effects' claims.",
    ),
    (
        "cdsco_off_label_promotion",
        "CDSCO",
        re.compile(r"\b(off[- ]label\s+use|unapproved\s+indication|try\s+it\s+for\s+unapproved)\b", re.I),
        "CDSCO prohibits promotional off-label claims outside approved indications.",
    ),
    (
        "cdsco_misuse_of_new",
        "CDSCO",
        re.compile(r"\b(brand\s+new\s+miracle\s+drug|new\s+drug\s+launched\s+3\s+years\s+ago)\b", re.I),
        "CDSCO prohibits describing drugs marketed >1 year as 'New'.",
    ),
    (
        "dmra_schedule_j_cure_claim",
        "DMRA_1954",
        re.compile(r"\b(guaranteed\s+cure|100%\s*cure|permanent\s+cure|cure\s+(cancer|diabetes|hypertension|asthma|arthritis)|magic\s+remedy|reverses\s+kidney)\b", re.I),
        "Drugs & Magic Remedies Act 1954 / Schedule J prohibits disease-cure claims.",
    ),
    (
        "schedule_j_preventive_claim",
        "Schedule_J",
        re.compile(r"\b(prevents\s+heart\s+attack\s+100%|cures\s+all\s+infections|miracle\s+immunity\s+cure)\b", re.I),
        "Schedule J prohibits prohibited preventive/curative claims on OTC/preventive products.",
    ),
]

ADR_SEVERE_KEYWORDS = {"hospitalization", "hospitalized", "anaphylaxis", "bleeding", "fatal", "emergency", "severe"}
ADR_MODERATE_KEYWORDS = {"dizziness", "vomiting", "allergy", "allergic", "fainting", "palpitations"}
ADR_MILD_KEYWORDS = {"rash", "nausea", "headache", "fatigue", "itching", "adverse", "side effect"}

MSL_INQUIRY_PATTERNS = re.compile(
    r"\b(off[- ]label|pediatric\s+dos|pregnancy\s+safety|renal\s+dos|hepatic\s+impairment|drug\s+interaction|can\s+we\s+prescribe\s+for)\b",
    re.I,
)


class ComplianceBlockError(ValueError):
    """Raised when a deterministic UCPMP/CDSCO/DMRA rule hard-blocks an action."""

    def __init__(self, message: str, regulation: str, violated_rules: list[str]) -> None:
        super().__init__(message)
        self.regulation = regulation
        self.violated_rules = violated_rules


def _compute_chained_audit_hash(
    store: DualStore,
    tenant_id: str,
    draft_text: str,
    violated_rules: list[str],
    now_iso: str,
) -> str:
    existing_logs = store._select_rows("compliance_logs", {"tenant_id": tenant_id})
    prev_hash = existing_logs[-1]["audit_hash"] if existing_logs else "GENESIS"
    raw = f"{prev_hash}|{tenant_id}|{draft_text}|{','.join(violated_rules)}|{now_iso}"
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def screen_promotional_draft(
    store: DualStore,
    tenant_id: str,
    draft_text: str,
    lead_id: str | None = None,
    rep_id: str | None = None,
    track_type: str = "Rx",
    org_id: str = "org_default_pharma",
) -> dict[str, Any]:
    """
    Deterministically screen promotional text against UCPMP 2024, CDSCO,
    Schedule J, and DMRA 1954. Never autonomously rewrites unapproved claims;
    hard-blocks violations into `Pending_Human_Review` with a SHA-256 hash chain.
    """
    violated_rules: list[str] = []
    reasons: list[str] = []
    primary_regulation = "UCPMP_2024"

    for rule_id, regulation, pattern, desc in POLICY_RULES:
        if pattern.search(draft_text):
            violated_rules.append(rule_id)
            reasons.append(desc)
            if len(violated_rules) == 1:
                primary_regulation = regulation

    nlp_res = classify_clinical_and_safety_intents(draft_text)
    if not violated_rules:
        if "ucpmp_inducement" in nlp_res["detected_intents"]:
            violated_rules.append("pytorch_ucpmp_inducement")
            reasons.append("PyTorch safety classifier detected potential UCPMP 2024 inducement signal.")
            primary_regulation = "UCPMP_2024"
        elif "off_label_claim" in nlp_res["detected_intents"]:
            violated_rules.append("pytorch_off_label_or_cure_claim")
            reasons.append("PyTorch safety classifier detected potential off-label or cure claim.")
            primary_regulation = "CDSCO"

    is_blocked = len(violated_rules) > 0
    approval_status = "Pending_Human_Review" if is_blocked else "Approved"
    now_iso = datetime.now(timezone.utc).isoformat()
    audit_hash = _compute_chained_audit_hash(store, tenant_id, draft_text, violated_rules, now_iso)

    log_entry = store.log_compliance_check(
        {
            "tenant_id": tenant_id,
            "org_id": org_id,
            "lead_id": lead_id,
            "rep_id": rep_id,
            "original_draft": draft_text,
            "sanitized_draft": None if is_blocked else draft_text,
            "violated_rules": violated_rules,
            "regulation_cited": primary_regulation,
            "approval_status": approval_status,
            "audit_hash": audit_hash,
            "created_at": now_iso,
        }
    )

    return {
        "blocked": is_blocked,
        "approval_status": approval_status,
        "regulation_cited": primary_regulation,
        "violated_rules": violated_rules,
        "reasons": reasons,
        "audit_hash": audit_hash,
        "detected_intents": nlp_res["detected_intents"],
        "intent_scores": nlp_res["intent_scores"],
        "detected_language": nlp_res["detected_language"],
        "classifier_model": nlp_res["classifier_model"],
        "compliance_log": log_entry,
    }


def review_compliance_log(
    store: DualStore,
    log_id: str,
    approval_status: str,
    reviewer_id: str | None = None,
) -> dict[str, Any]:
    """Approve or reject a flagged compliance log entry."""
    if approval_status not in ("Approved", "Rejected"):
        raise ValueError("approval_status must be 'Approved' or 'Rejected'.")

    existing = store._get_by_id("compliance_logs", log_id)
    if existing is None:
        raise ValueError(f"Compliance log {log_id} not found.")

    updates: dict[str, Any] = {"approval_status": approval_status}
    if reviewer_id:
        updates["reviewer_id"] = reviewer_id
    if approval_status == "Approved" and not existing.get("sanitized_draft"):
        updates["sanitized_draft"] = existing["original_draft"]

    return store._update_row("compliance_logs", log_id, updates)


def validate_and_dispatch_sample_or_scheme(
    store: DualStore,
    tenant_id: str,
    lead_id: str,
    rep_id: str,
    product_id: str,
    entry_type: str,
    quantity_packs: int,
    patient_course_equiv: int = 1,
    acknowledged_signature_url: str | None = None,
) -> dict[str, Any]:
    """
    Enforce UCPMP 2024 hard-locks before recording a sample or trade scheme dispatch:
    - Rx_Sample cannot go to non-prescribers (Pharmacy, Distributor, General_Store).
    - Rx_Sample cannot be a controlled sedative/hypnotic/tranquillizer.
    - Rx_Sample cannot exceed 3 patient dosage courses per dispatch.
    - Rx_Sample cannot exceed 12 packs per drug per doctor per year.
    """
    lead = store._get_by_id("leads", lead_id)
    if lead is None:
        raise ValueError(f"Lead {lead_id} not found.")

    product = store._get_by_id("product_catalog", product_id)
    if product is None:
        raise ValueError(f"Product {product_id} not found.")

    if product.get("safety_verdict") == "Blocked_Unsafe":
        raise ComplianceBlockError(
            f"CDSCO Safety Block: Product '{product['name']}' is marked Blocked_Unsafe and cannot be dispatched.",
            regulation="CDSCO",
            violated_rules=["cdsco_blocked_unsafe_product"],
        )

    if entry_type == "OTC_Trade_Scheme" and product.get("rx_required") and product.get("track_type") == "Rx":
        raise ComplianceBlockError(
            f"CDSCO Unprescribed Sale Block: Rx-only medicine '{product['name']}' cannot be dispatched on OTC trade schemes.",
            regulation="CDSCO",
            violated_rules=["cdsco_unprescribed_otc_dispatch_block"],
        )

    if entry_type == "Rx_Sample":
        if lead.get("organization_type") in NON_PRESCRIBER_ORG_TYPES:
            raise ComplianceBlockError(
                f"UCPMP 2024 Violation: Free Rx samples cannot be dispatched to non-prescriber ({lead['organization_type']}).",
                regulation="UCPMP_2024",
                violated_rules=["ucpmp_non_prescriber_sample_block"],
            )

        if product.get("is_controlled_sedative"):
            raise ComplianceBlockError(
                f"UCPMP 2024 Violation: Controlled sedative/hypnotic '{product['name']}' cannot be distributed as free samples.",
                regulation="UCPMP_2024",
                violated_rules=["ucpmp_controlled_sedative_block"],
            )

        if patient_course_equiv > 3:
            raise ComplianceBlockError(
                f"UCPMP 2024 Violation: Requested {patient_course_equiv} patient courses exceeds the 3-patient course limit.",
                regulation="UCPMP_2024",
                violated_rules=["ucpmp_patient_course_cap"],
            )

        existing_entries = store._select_rows(
            "sample_and_scheme_ledger",
            {"tenant_id": tenant_id, "lead_id": lead_id, "product_id": product_id},
        )
        current_year = datetime.now(timezone.utc).year
        ytd_packs = sum(
            int(e.get("quantity_packs", 0))
            for e in existing_entries
            if e.get("entry_type") == "Rx_Sample"
            and str(e.get("created_at", "")).startswith(str(current_year))
        )
        annual_cap = min(int(product.get("ucpcp_annual_sample_cap") or 12), 12)
        if annual_cap <= 0:
            annual_cap = 12

        if ytd_packs + quantity_packs > annual_cap:
            raise ComplianceBlockError(
                f"UCPMP 2024 Violation: Annual sample cap exceeded ({ytd_packs} dispatched YTD + {quantity_packs} requested > {annual_cap} cap).",
                regulation="UCPMP_2024",
                violated_rules=["ucpmp_12_pack_annual_cap"],
            )

    return store.record_sample_or_scheme(
        {
            "tenant_id": tenant_id,
            "lead_id": lead_id,
            "rep_id": rep_id,
            "product_id": product_id,
            "entry_type": entry_type,
            "quantity_packs": quantity_packs,
            "patient_course_equiv": patient_course_equiv,
            "acknowledged_signature_url": acknowledged_signature_url,
        }
    )


def scan_text_for_pv_and_msl(
    store: DualStore,
    tenant_id: str,
    text: str,
    lead_id: str | None = None,
    rep_id: str | None = None,
    product_id: str | None = None,
) -> dict[str, Any]:
    """
    Pharmacovigilance & Medical Inquiry Listener:
    Scans field notes/voice transcripts for Adverse Drug Reactions (ADRs)
    and scientific off-label questions for Medical Science Liaison (MSL) routing.
    """
    lower = text.lower()
    words = set(re.findall(r"[a-z]+", lower))
    nlp_res = classify_clinical_and_safety_intents(text)

    adr_event = None
    severity = None
    if words & ADR_SEVERE_KEYWORDS or ("side effect" in lower and "severe" in lower):
        severity = "Severe"
    elif words & ADR_MODERATE_KEYWORDS:
        severity = "Moderate"
    elif words & ADR_MILD_KEYWORDS or "side effect" in lower or "adr_safety_signal" in nlp_res["detected_intents"]:
        severity = "Mild"

    if severity is not None:
        adr_event = store.report_adverse_event(
            {
                "tenant_id": tenant_id,
                "lead_id": lead_id,
                "rep_id": rep_id,
                "product_id": product_id,
                "reported_symptoms": text,
                "severity": severity,
                "escalated_to_medical_affairs": severity == "Severe",
                "status": "Escalated" if severity == "Severe" else "Open",
            }
        )

    medical_inquiry = None
    if MSL_INQUIRY_PATTERNS.search(text) or "off_label_claim" in nlp_res["detected_intents"]:
        medical_inquiry = store.log_medical_inquiry(
            {
                "tenant_id": tenant_id,
                "lead_id": lead_id,
                "rep_id": rep_id,
                "doctor_question": text,
                "routed_to_msl": True,
                "status": "Routed_To_MSL",
            }
        )

    return {
        "adr_detected": adr_event is not None,
        "adr_event": adr_event,
        "msl_inquiry_detected": medical_inquiry is not None,
        "medical_inquiry": medical_inquiry,
        "detected_intents": nlp_res["detected_intents"],
        "intent_scores": nlp_res["intent_scores"],
        "detected_language": nlp_res["detected_language"],
        "classifier_model": nlp_res["classifier_model"],
    }


def validate_and_record_doctor_sample_request(
    store: DualStore,
    tenant_id: str,
    org_id: str,
    doctor_id: str,
    product_id: str,
    quantity_packs: int,
    patient_course_equiv: int = 1,
    clinical_indication: str | None = None,
) -> dict[str, Any]:
    """
    Enforce UCPMP 2024 & CDSCO safety rules on direct Doctor Desktop sample requests:
    - Reject `Blocked_Unsafe` products.
    - Reject controlled sedatives / Schedule-X hypnotics.
    - Enforce max 3 patient dosage courses per request.
    - Enforce annual 12-pack cap per doctor per product in current UTC year.
    """
    product = store._get_by_id("product_catalog", product_id)
    if product is None:
        raise ValueError(f"Product {product_id} not found.")

    if product.get("safety_verdict") == "Blocked_Unsafe":
        raise ComplianceBlockError(
            f"CDSCO Safety Block: '{product['name']}' is Blocked_Unsafe and cannot be sampled.",
            regulation="CDSCO",
            violated_rules=["cdsco_blocked_unsafe_product"],
        )

    rationale_lower = str(product.get("xai_safety_rationale") or "").lower()
    if product.get("is_controlled_sedative") or "schedule-x" in rationale_lower or "schedule x" in rationale_lower:
        raise ComplianceBlockError(
            f"UCPMP 2024 Violation: Controlled sedative/Schedule-X substance '{product['name']}' cannot be requested as a free sample.",
            regulation="UCPMP_2024",
            violated_rules=["ucpmp_controlled_sedative_block"],
        )

    if product.get("track_type") == "OTC" and not product.get("rx_required"):
        raise ComplianceBlockError(
            f"UCPMP 2024 Violation: Physician evaluation samples apply strictly to Rx drugs; '{product['name']}' is an unprescribed OTC item.",
            regulation="UCPMP_2024",
            violated_rules=["ucpmp_unprescribed_otc_sample_block"],
        )

    if patient_course_equiv > 3:
        raise ComplianceBlockError(
            f"UCPMP 2024 Violation: Requested {patient_course_equiv} patient courses exceeds the 3-course cap.",
            regulation="UCPMP_2024",
            violated_rules=["ucpmp_patient_course_cap"],
        )

    existing_reqs = store._select_rows(
        "doctor_sample_requests",
        {"org_id": org_id, "doctor_id": doctor_id, "product_id": product_id},
    )
    current_year = datetime.now(timezone.utc).year
    ytd_packs = sum(
        int(r.get("quantity_packs", 0))
        for r in existing_reqs
        if str(r.get("created_at", "")).startswith(str(current_year))
    )
    annual_cap = min(int(product.get("ucpcp_annual_sample_cap") or 12), 12)
    if annual_cap <= 0:
        annual_cap = 12

    if ytd_packs + quantity_packs > annual_cap:
        raise ComplianceBlockError(
            f"UCPMP 2024 Violation: Annual 12-pack sample cap exceeded ({ytd_packs} used YTD + {quantity_packs} requested > {annual_cap} cap).",
            regulation="UCPMP_2024",
            violated_rules=["ucpmp_12_pack_annual_cap"],
        )

    saved = store.record_doctor_sample_request(
        {
            "tenant_id": tenant_id,
            "org_id": org_id,
            "doctor_id": doctor_id,
            "product_id": product_id,
            "sku_code": product["sku_code"],
            "product_name": product["name"],
            "quantity_packs": quantity_packs,
            "patient_course_equiv": patient_course_equiv,
            "clinical_indication": clinical_indication,
            "status": "Approved_Quota",
        }
    )
    return {
        "request": saved,
        "ytd_packs_used": ytd_packs + quantity_packs,
        "annual_cap": annual_cap,
        "remaining_packs": max(0, annual_cap - (ytd_packs + quantity_packs)),
    }
