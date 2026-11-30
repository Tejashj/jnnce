"""
PharmaLead AI - Fuzzy Deduplication & NLP Taxonomy Enrichment Service.

- Normalizes phone numbers, emails, medical registration numbers, and GST/drug licenses.
- Uses `rapidfuzz` to match incoming leads against existing profiles and merge new
  engagement signals rather than creating duplicate records.
- Maps messy specialty/product/org strings into canonical Rx/OTC taxonomies and
  computes data quality completeness metrics.
"""

from __future__ import annotations

import re
from typing import Any

from rapidfuzz import fuzz

CANONICAL_SPECIALTIES: dict[str, list[str]] = {
    "Cardiology": ["cardio", "heart", "cardiac", "hypertension", "bp", "interventional"],
    "Oncology": ["onco", "cancer", "tumor", "chemo", "haematology", "hematology"],
    "Neurology": ["neuro", "brain", "stroke", "epilepsy", "migraine", "cns"],
    "Diabetology": ["diabet", "sugar", "endocrin", "insulin", "glycemic", "metabolic"],
    "General_Medicine": ["general", "physician", "mbbs", "md medicine", "internal medicine", "family"],
    "OTC_Retail": ["otc", "pharmacy", "chemist", "medical store", "druggist", "retail", "wellness", "pain", "cough"],
}

CANONICAL_ORG_TYPES: dict[str, tuple[str, list[str]]] = {
    "Hospital": ("Rx", ["hospital", "medical centre", "medical center", "institute", "nursing home"]),
    "Clinic": ("Rx", ["clinic", "polyclinic", "opd", "care centre", "consultation"]),
    "Diagnostic_Lab": ("Rx", ["diagnostic", "pathology", "lab", "imaging", "scan"]),
    "Pharmacy": ("OTC", ["pharmacy", "chemist", "medicals", "druggist", "medplus", "apollo pharmacy"]),
    "Distributor": ("OTC", ["distributor", "stockist", "wholesaler", "agency", "agencies", "pharma mart"]),
    "General_Store": ("OTC", ["general store", "supermarket", "kirana", "mart", "provision"]),
}


def normalize_phone(phone: str | None) -> str:
    if not phone:
        return ""
    digits = re.sub(r"\D", "", phone)
    if len(digits) > 10 and digits.startswith("91"):
        digits = digits[2:]
    elif len(digits) > 10 and digits.startswith("0"):
        digits = digits[1:]
    return digits[-10:] if len(digits) >= 10 else digits


def normalize_email(email: str | None) -> str:
    return (email or "").strip().lower()


def normalize_reg_id(reg_id: str | None) -> str:
    return re.sub(r"[^A-Z0-9]", "", (reg_id or "").strip().upper())


def normalize_taxonomy(lead_data: dict[str, Any]) -> dict[str, Any]:
    """Map messy specialty, organization_type, and track_type into canonical Rx/OTC taxonomy."""
    enriched = dict(lead_data)
    raw_spec = str(enriched.get("specialty") or "").lower()
    raw_interest = str(enriched.get("product_interest") or "").lower()
    raw_org_type = str(enriched.get("organization_type") or "").lower()
    raw_org_name = str(enriched.get("organization_name") or "").lower()
    combined_org = f"{raw_org_type} {raw_org_name}".strip()
    combined_spec = f"{raw_spec} {raw_interest}".strip()

    # Canonical organization_type & inferred track_type
    matched_org_type = enriched.get("organization_type")
    inferred_track = enriched.get("track_type")

    if matched_org_type not in CANONICAL_ORG_TYPES:
        matched_org_type = None
        for canon_org, (track, keywords) in CANONICAL_ORG_TYPES.items():
            if any(kw in combined_org for kw in keywords):
                matched_org_type = canon_org
                inferred_track = inferred_track or track
                break
        if matched_org_type is None:
            matched_org_type = "Pharmacy" if inferred_track == "OTC" else "Clinic"
    else:
        inferred_track = inferred_track or CANONICAL_ORG_TYPES[matched_org_type][0]

    # Canonical specialty
    matched_spec = enriched.get("specialty")
    if matched_spec not in CANONICAL_SPECIALTIES:
        matched_spec = None
        for canon_spec, keywords in CANONICAL_SPECIALTIES.items():
            if any(kw in combined_spec for kw in keywords):
                matched_spec = canon_spec
                break
        if matched_spec is None:
            matched_spec = "OTC_Retail" if inferred_track == "OTC" else "General_Medicine"

    if inferred_track not in ("Rx", "OTC"):
        inferred_track = "OTC" if matched_spec == "OTC_Retail" else "Rx"

    enriched["organization_type"] = matched_org_type
    enriched["track_type"] = inferred_track
    enriched["specialty"] = matched_spec
    enriched["phone"] = normalize_phone(enriched.get("phone")) or enriched.get("phone")
    enriched["email"] = normalize_email(enriched.get("email")) or enriched.get("email")

    # Data quality completeness check
    required_fields = ["full_name", "organization_name", "city_zone", "specialty"]
    contact_ok = bool(enriched.get("phone") or enriched.get("email"))
    license_ok = bool(
        enriched.get("medical_reg_no") if inferred_track == "Rx" else enriched.get("gst_drug_license")
    )
    present_count = sum(1 for f in required_fields if enriched.get(f)) + int(contact_ok) + int(license_ok)
    total_checks = len(required_fields) + 2
    completeness_score = round(present_count / total_checks, 3)

    missing_fields = [f for f in required_fields if not enriched.get(f)]
    if not contact_ok:
        missing_fields.append("phone_or_email")
    if not license_ok:
        missing_fields.append("medical_reg_no" if inferred_track == "Rx" else "gst_drug_license")

    enriched["_enrichment_meta"] = {
        "completeness_score": completeness_score,
        "missing_fields": missing_fields,
        "normalized_track": inferred_track,
        "normalized_specialty": matched_spec,
        "normalized_org_type": matched_org_type,
    }
    return enriched


def find_duplicate_lead(
    incoming: dict[str, Any],
    existing_leads: list[dict[str, Any]],
    fuzzy_threshold: float = 88.0,
) -> tuple[dict[str, Any] | None, str | None]:
    """
    Search existing leads for a match using normalized phone, email, medical_reg_no,
    gst_drug_license, or rapidfuzz name+organization similarity.
    """
    in_phone = normalize_phone(incoming.get("phone"))
    in_email = normalize_email(incoming.get("email"))
    in_med = normalize_reg_id(incoming.get("medical_reg_no"))
    in_gst = normalize_reg_id(incoming.get("gst_drug_license"))
    in_identity = f"{incoming.get('full_name', '')} {incoming.get('organization_name', '')}".strip().lower()

    for existing in existing_leads:
        if in_phone and in_phone == normalize_phone(existing.get("phone")):
            return existing, "exact_phone_match"
        if in_email and in_email == normalize_email(existing.get("email")):
            return existing, "exact_email_match"
        if in_med and in_med == normalize_reg_id(existing.get("medical_reg_no")):
            return existing, "exact_medical_reg_match"
        if in_gst and in_gst == normalize_reg_id(existing.get("gst_drug_license")):
            return existing, "exact_gst_license_match"

        ex_identity = f"{existing.get('full_name', '')} {existing.get('organization_name', '')}".strip().lower()
        if in_identity and ex_identity:
            score = fuzz.token_sort_ratio(in_identity, ex_identity)
            if score >= fuzzy_threshold:
                return existing, f"fuzzy_identity_match_{int(score)}"

    return None, None


def merge_lead_signals(existing: dict[str, Any], incoming: dict[str, Any]) -> dict[str, Any]:
    """Merge new engagement signals from a duplicate submission into the existing profile."""
    merged = dict(existing)
    for field in (
        "email",
        "phone",
        "medical_reg_no",
        "gst_drug_license",
        "organization_name",
        "city_zone",
        "lat",
        "lng",
        "source_provenance_url",
    ):
        if not merged.get(field) and incoming.get(field):
            merged[field] = incoming[field]

    if incoming.get("consent_verified"):
        merged["consent_verified"] = True

    old_interest = str(merged.get("product_interest") or "").strip()
    new_interest = str(incoming.get("product_interest") or "").strip()
    if new_interest and new_interest.lower() not in old_interest.lower():
        merged["product_interest"] = f"{old_interest}; {new_interest}".strip("; ")

    return merged
