"""
PharmaLead AI - Medicine Composition & Age-Group Safety Evaluation Engine.

Combines deterministic CDSCO / Schedule H / H1 / X / AGS Beers Criteria rules
and NLP molecular parsing with Groq/Gemini (optional) XAI explanations to:
1. Evaluate molecule safety across 5 patient age/risk cohorts.
2. Detect unprescribed Rx/Schedule-H/unsafe sales on OTC channels.
3. Log CRITICAL compliance violations + Firestore `live_alerts` & block dispatch.
"""

from __future__ import annotations

import re
import uuid
from datetime import datetime, timezone
from typing import Any

from backend.database.dual_store import DualStore
from backend.ml.hybrid_rag import get_hybrid_rag_engine
from backend.services.rag_copilot import _call_llm_if_configured

AGE_GROUPS = (
    "pediatric_0_12",
    "adolescent_13_17",
    "adult_18_64",
    "geriatric_65_plus",
    "pregnancy",
)

# Banned FDCs / strictly unsafe formulations in India (CDSCO notifications)
BANNED_OR_UNSAFE_PATTERNS: list[tuple[re.Pattern[str], str]] = [
    (
        re.compile(r"\bnimesulide\b.*\bparacetamol\b|\bparacetamol\b.*\bnimesulide\b", re.I),
        "CDSCO Banned FDC: Nimesulide + Paracetamol carries severe hepatotoxicity risk.",
    ),
    (
        re.compile(r"\b(cisapride|phenylpropanolamine|sibutramine|rofecoxib|valdecoxib)\b", re.I),
        "CDSCO Prohibited Molecule: Withdrawn from Indian market due to fatal cardiac/cerebrovascular toxicity.",
    ),
    (
        re.compile(r"\bchloramphenicol\b.*\bstreptomycin\b|\bstreptomycin\b.*\bchloramphenicol\b", re.I),
        "CDSCO Prohibited Irrational Antibiotic FDC.",
    ),
]

# Controlled Schedule X / H1 / narcotic-psychotropic sedatives
CONTROLLED_SEDATIVE_MOLECULES = {
    "alprazolam",
    "diazepam",
    "clonazepam",
    "lorazepam",
    "zolpidem",
    "codeine",
    "tramadol",
    "morphine",
    "fentanyl",
}

# Rx-only / Schedule H / H1 therapeutic molecules
RX_ONLY_MOLECULES = {
    *CONTROLLED_SEDATIVE_MOLECULES,
    "atorvastatin",
    "rosuvastatin",
    "amlodipine",
    "telmisartan",
    "losartan",
    "enalapril",
    "ramipril",
    "metformin",
    "glimepiride",
    "glibenclamide",
    "sitagliptin",
    "insulin",
    "amoxicillin",
    "clavulanic",
    "azithromycin",
    "ciprofloxacin",
    "levofloxacin",
    "ofloxacin",
    "cefixime",
    "doxycycline",
    "tetracycline",
    "nimesulide",
    "warfarin",
    "clopidogrel",
    "osimertinib",
    "methotrexate",
    "isotretinoin",
    "valproate",
    "pregabalin",
    "gabapentin",
    "pantoprazole",
    "omeprazole",
    "diclofenac",
    "ketorolac",
    "indomethacin",
    "aspirin",
    "acetylsalicylic",
}

# Molecule-level age-group risk matrix
PEDIATRIC_CONTRAINDICATED = {
    "nimesulide": "CDSCO banned under 12 yrs: fulminant hepatic failure risk.",
    "aspirin": "Contraindicated under 12 yrs: Reye's syndrome risk in febrile illness.",
    "acetylsalicylic": "Contraindicated under 12 yrs: Reye's syndrome risk.",
    "ciprofloxacin": "Pediatric arthropathy & cartilage damage risk.",
    "levofloxacin": "Fluoroquinolone tendon/cartilage toxicity in growing children.",
    "ofloxacin": "Fluoroquinolone cartilage risk in pediatric patients.",
    "codeine": "Severe respiratory depression in pediatric patients (<12 yrs).",
    "tramadol": "Life-threatening respiratory depression risk under 12 yrs.",
    "tetracycline": "Permanent tooth discoloration & enamel hypoplasia (<8 yrs).",
    "doxycycline": "Caution/contraindicated under 8 yrs: dental & bone deposition.",
    "isotretinoin": "Severe systemic toxicity & premature epiphyseal closure.",
    "alprazolam": "Controlled CNS depressant — not indicated for routine pediatric use.",
    "diazepam": "Respiratory depression risk in children outside ICU supervision.",
    "clonazepam": "Specialist pediatric neurology supervision strictly required.",
    "warfarin": "Narrow therapeutic index — high pediatric hemorrhage risk.",
    "methotrexate": "High-toxicity antimetabolite requiring oncology monitoring.",
}

ADOLESCENT_CONTRAINDICATED = {
    "nimesulide": "Hepatotoxicity warning in adolescents.",
    "isotretinoin": "Strict pregnancy-prevention & psychiatric monitoring required.",
    "codeine": "High abuse/respiratory depression risk in adolescents.",
    "tramadol": "Opioid toxicity & respiratory depression risk.",
    "alprazolam": "Schedule H1 dependency risk.",
}

GERIATRIC_BEERS_CAUTION = {
    "alprazolam": "AGS Beers Criteria: high fall, delirium & hip-fracture risk in >=65 yrs.",
    "diazepam": "AGS Beers Criteria: prolonged sedation & fall risk in elderly.",
    "clonazepam": "AGS Beers Criteria: cognitive impairment & fall risk in >=65 yrs.",
    "zolpidem": "AGS Beers Criteria: delirium & fall risk in elderly.",
    "glibenclamide": "AGS Beers Criteria: severe prolonged hypoglycemia risk in >=65 yrs.",
    "ketorolac": "AGS Beers Criteria: acute GI bleeding & AKI risk in >=65 yrs.",
    "indomethacin": "AGS Beers Criteria: severe CNS & GI adverse events in elderly.",
    "diclofenac": "Renal & cardiovascular risk in geriatric patients; minimize duration.",
    "tramadol": "CNS confusion, hyponatremia & fall risk in elderly.",
    "chlorpheniramine": "Strong anticholinergic — delirium risk in >=65 yrs.",
    "diphenhydramine": "Strong anticholinergic — acute confusion risk in elderly.",
}

PREGNANCY_CONTRAINDICATED = {
    "isotretinoin": "Category X teratogen — strictly contraindicated in pregnancy.",
    "warfarin": "Fetal warfarin embryopathy & hemorrhage risk.",
    "methotrexate": "Teratogenic & abortifacient — strictly contraindicated.",
    "valproate": "High neural tube defect teratogenicity.",
    "atorvastatin": "Statin teratogenicity risk — discontinue in pregnancy.",
    "rosuvastatin": "Statin teratogenicity risk — contraindicated in pregnancy.",
    "telmisartan": "Fetal renal dysplasia / oligohydramnios in 2nd/3rd trimester.",
    "losartan": "ARB fetotoxicity — contraindicated in pregnancy.",
    "enalapril": "ACE inhibitor fetotoxicity — contraindicated in pregnancy.",
    "ramipril": "ACE inhibitor fetotoxicity — contraindicated in pregnancy.",
    "tetracycline": "Fetal bone growth inhibition & maternal hepatotoxicity.",
    "doxycycline": "Contraindicated in 2nd/3rd trimester pregnancy.",
    "nimesulide": "Premature ductus arteriosus closure risk in 3rd trimester.",
    "alprazolam": "Neonatal withdrawal & congenital risk.",
}

SAFE_OTC_MOLECULES = {
    "paracetamol",
    "acetaminophen",
    "cetirizine",
    "loratadine",
    "oral rehydration",
    "electrolyte",
    "ors",
    "sodium chloride",
    "dextrose",
    "antacid",
    "magnesium hydroxide",
    "simethicone",
    "menthol",
    "methyl salicylate",
    "aloe",
    "calamine",
    "multivitamin",
    "vitamin",
    "zinc",
    "tulsi",
    "honey",
    "ginger",
}


def _extract_molecules(composition: str) -> list[str]:
    lower = composition.lower()
    tokens = set(re.findall(r"[a-z]+", lower))
    matched: list[str] = []
    known = sorted(
        {
            *RX_ONLY_MOLECULES,
            *PEDIATRIC_CONTRAINDICATED.keys(),
            *GERIATRIC_BEERS_CAUTION.keys(),
            *PREGNANCY_CONTRAINDICATED.keys(),
            *SAFE_OTC_MOLECULES,
            "cisapride",
            "phenylpropanolamine",
            "sibutramine",
            "rofecoxib",
            "valdecoxib",
            "chloramphenicol",
            "streptomycin",
        }
    )
    for mol in known:
        if " " in mol:
            if mol in lower:
                matched.append(mol)
        elif mol in tokens or mol in lower:
            matched.append(mol)
    return matched


def evaluate_medicine_safety(
    composition: str,
    target_age_groups: list[str] | None = None,
    rx_required: bool = True,
    track_type: str = "Rx",
    name: str = "",
) -> dict[str, Any]:
    """
    Evaluate chemical composition safety across age/risk groups, Schedule H/H1/X rules,
    banned FDCs, and unprescribed OTC channel compliance.
    """
    comp_text = f"{name} {composition}".strip()
    molecules = _extract_molecules(comp_text)
    requested_groups = [g for g in (target_age_groups or ["adult_18_64"]) if g in AGE_GROUPS]
    if not requested_groups:
        requested_groups = ["adult_18_64"]

    suitability: dict[str, dict[str, str]] = {
        g: {"status": "Safe", "note": "No primary contraindication detected at standard dosage."}
        for g in AGE_GROUPS
    }
    critical_violations: list[str] = []
    clinical_notes: list[str] = []
    score = 92.0

    # 1. Check banned FDCs / withdrawn drugs
    is_banned_fdc = False
    for pattern, reason in BANNED_OR_UNSAFE_PATTERNS:
        if pattern.search(comp_text):
            is_banned_fdc = True
            critical_violations.append(reason)
            score -= 55.0
            for grp in AGE_GROUPS:
                suitability[grp] = {"status": "Contraindicated", "note": reason}

    # 2. Check molecular Rx / Schedule-X requirements
    is_controlled = any(m in CONTROLLED_SEDATIVE_MOLECULES for m in molecules)
    requires_rx_molecular = rx_required or is_banned_fdc or any(m in RX_ONLY_MOLECULES for m in molecules)

    # 3. Age-group & pregnancy risk rules
    for mol in molecules:
        if mol in PEDIATRIC_CONTRAINDICATED and not is_banned_fdc:
            note = PEDIATRIC_CONTRAINDICATED[mol]
            suitability["pediatric_0_12"] = {"status": "Contraindicated", "note": note}
            clinical_notes.append(f"Pediatric (0-12): {note}")
            score -= 10.0

        if mol in ADOLESCENT_CONTRAINDICATED and not is_banned_fdc:
            note = ADOLESCENT_CONTRAINDICATED[mol]
            suitability["adolescent_13_17"] = {"status": "Contraindicated", "note": note}
            clinical_notes.append(f"Adolescent (13-17): {note}")
            score -= 6.0

        if mol in GERIATRIC_BEERS_CAUTION and not is_banned_fdc:
            note = GERIATRIC_BEERS_CAUTION[mol]
            suitability["geriatric_65_plus"] = {
                "status": "Contraindicated" if is_controlled or mol in ("glibenclamide", "ketorolac") else "Caution",
                "note": note,
            }
            clinical_notes.append(f"Geriatric (65+): {note}")
            score -= 8.0

        if mol in PREGNANCY_CONTRAINDICATED and not is_banned_fdc:
            note = PREGNANCY_CONTRAINDICATED[mol]
            suitability["pregnancy"] = {"status": "Contraindicated", "note": note}
            clinical_notes.append(f"Pregnancy: {note}")
            score -= 8.0

    # Paracetamol high-dose pediatric caution (>650mg)
    lower_comp = comp_text.lower()
    if "paracetamol" in molecules and re.search(r"\b(650|1000)\s*mg\b", lower_comp):
        if suitability["pediatric_0_12"]["status"] == "Safe":
            suitability["pediatric_0_12"] = {
                "status": "Caution",
                "note": "High adult tablet strength (>=650mg) — use weight-based pediatric suspension instead.",
            }
            score -= 5.0

    # 4. Unprescribed OTC push & contraindicated target-group enforcement
    normalized_track = "OTC" if str(track_type).upper() == "OTC" else "Rx"
    unprescribed_sale_alert = normalized_track == "OTC" and (
        rx_required or requires_rx_molecular or is_controlled or is_banned_fdc
    )
    if unprescribed_sale_alert:
        msg = (
            f"CRITICAL UNPRESCRIBED SALE VIOLATION: Schedule-H/Rx formulation '{name or composition}' "
            "cannot be sold or promoted via the unprescribed OTC channel."
        )
        critical_violations.append(msg)
        score -= 45.0

    contraindicated_targets = [
        g for g in requested_groups if suitability[g]["status"] == "Contraindicated"
    ]
    if contraindicated_targets and not is_banned_fdc:
        for g in contraindicated_targets:
            critical_violations.append(
                f"Contraindicated Age-Group Target ({g}): {suitability[g]['note']}"
            )
        score -= 30.0

    score = round(max(0.0, min(100.0, score)), 1)

    if is_banned_fdc or unprescribed_sale_alert or contraindicated_targets:
        safety_verdict = "Blocked_Unsafe"
    elif any(v["status"] in ("Contraindicated", "Caution") for v in suitability.values()) or is_controlled:
        safety_verdict = "Restricted"
    else:
        safety_verdict = "Approved"

    summary_lines = [
        f"Verdict: {safety_verdict} (Score {score}/100 | Track: {normalized_track} | Rx Required: {requires_rx_molecular}).",
        f"Detected Active Molecules: {', '.join(molecules) if molecules else 'Standard excipient / monograph blend'}.",
    ]
    if critical_violations:
        summary_lines.append("CRITICAL ALERTS: " + " | ".join(critical_violations))
    elif clinical_notes:
        summary_lines.append("Age/Cohort Safeguards: " + " | ".join(clinical_notes[:3]))
    else:
        summary_lines.append("All evaluated age cohorts meet CDSCO baseline safety thresholds.")

    deterministic_rationale = " ".join(summary_lines)
    llm_rationale = None
    if critical_violations or clinical_notes:
        llm_rationale = _call_llm_if_configured(
            f"Provide a 2-sentence factual CDSCO/Beers clinical safety rationale for '{name}' "
            f"(composition: {composition}, track: {normalized_track}, target_groups: {requested_groups}). "
            f"Findings: {deterministic_rationale}"
        )

    return {
        "safety_score": score,
        "safety_verdict": safety_verdict,
        "rx_required_inferred": requires_rx_molecular,
        "is_controlled_sedative": is_controlled,
        "is_banned_fdc": is_banned_fdc,
        "unprescribed_sale_alert": unprescribed_sale_alert,
        "contraindicated_target_groups": contraindicated_targets,
        "blocked": safety_verdict == "Blocked_Unsafe",
        "detected_molecules": molecules,
        "age_group_suitability": suitability,
        "critical_violations": critical_violations,
        "xai_safety_rationale": llm_rationale or deterministic_rationale,
    }


def register_and_evaluate_product(
    store: DualStore,
    org_id: str,
    tenant_id: str,
    payload: dict[str, Any],
) -> dict[str, Any]:
    """
    Evaluate product composition & age-group safety, log CRITICAL compliance + Firestore
    `live_alerts` whenever an Rx/unsafe formulation targets OTC or contraindicated cohorts,
    and persist approved/restricted products scoped to `org_id`.
    """
    sku_code = str(payload.get("sku_code") or f"SKU-{uuid.uuid4().hex[:6].upper()}").strip()
    name = str(payload["name"]).strip()
    composition = str(payload.get("composition") or name).strip()
    track_type = "OTC" if str(payload.get("track_type", "Rx")).upper() == "OTC" else "Rx"
    rx_required = bool(payload.get("rx_required", track_type == "Rx"))
    target_age_groups = list(payload.get("target_age_groups") or ["adult_18_64"])

    evaluation = evaluate_medicine_safety(
        composition=composition,
        target_age_groups=target_age_groups,
        rx_required=rx_required,
        track_type=track_type,
        name=name,
    )

    is_blocked = bool(evaluation["blocked"])
    compliance_log = None
    live_alert = None

    if is_blocked:
        now_iso = datetime.now(timezone.utc).isoformat()
        violations = evaluation["critical_violations"] or ["Unsafe formulation / channel mismatch."]
        compliance_log = store.log_compliance_check(
            {
                "tenant_id": tenant_id,
                "org_id": org_id,
                "original_draft": f"PRODUCT REGISTRATION BLOCKED [{sku_code}] {name} ({composition}) on {track_type} for {target_age_groups}",
                "sanitized_draft": None,
                "violated_rules": violations,
                "regulation_cited": "CDSCO",
                "approval_status": "Rejected",
                "created_at": now_iso,
            }
        )
        alert_id = f"unsafe_med_{uuid.uuid4().hex[:10]}"
        live_alert = {
            "alert_id": alert_id,
            "alert_category": "UNPRESCRIBED_MEDICINE_ALERT",
            "tenant_id": tenant_id,
            "org_id": org_id,
            "sku_code": sku_code,
            "product_name": name,
            "severity": "Critical",
            "unprescribed_sale_alert": evaluation["unprescribed_sale_alert"],
            "contraindicated_target_groups": evaluation["contraindicated_target_groups"],
            "message": " | ".join(violations),
            "created_at": now_iso,
        }
        store._mirror_to_firestore(DualStore.FIRESTORE_LIVE_ALERTS, alert_id, live_alert)

    product_record: dict[str, Any] = {
        "id": str(uuid.uuid5(uuid.NAMESPACE_DNS, f"{org_id}:{sku_code}")),
        "tenant_id": tenant_id,
        "org_id": org_id,
        "sku_code": sku_code,
        "name": name,
        "track_type": track_type,
        "therapeutic_category": payload.get("therapeutic_category") or ("OTC_Retail" if track_type == "OTC" else "General_Medicine"),
        "composition": composition,
        "rx_required": bool(rx_required or evaluation["rx_required_inferred"]),
        "age_group_suitability": evaluation["age_group_suitability"],
        "safety_score": evaluation["safety_score"],
        "safety_verdict": evaluation["safety_verdict"],
        "xai_safety_rationale": evaluation["xai_safety_rationale"],
        "approved_indications": payload.get("approved_indications") or f"Evaluated for {', '.join(target_age_groups)}",
        "contraindications": payload.get("contraindications") or evaluation["xai_safety_rationale"],
        "is_controlled_sedative": bool(evaluation["is_controlled_sedative"]),
        "ucpcp_annual_sample_cap": 0
        if (is_blocked or evaluation["is_controlled_sedative"] or track_type == "OTC")
        else int(
            payload.get("ucpcp_annual_sample_cap")
            if payload.get("ucpcp_annual_sample_cap") is not None
            else 12
        ),
        "mrp_inr": float(payload.get("mrp_inr") if payload.get("mrp_inr") is not None else 180.0),
        "retailer_margin_pct": float(
            payload.get("retailer_margin_pct")
            if payload.get("retailer_margin_pct") is not None
            else (22.0 if track_type == "OTC" else 16.0)
        ),
        "stock_status": "Blocked_Unsafe" if is_blocked else "In_Stock",
    }

    # Always persist so the compliance block record & Safety Matrix remain auditable on the SKU,
    # while blocking dispatch & OTC promotion whenever safety_verdict == Blocked_Unsafe.
    saved_product = store.upsert_product(product_record)
    get_hybrid_rag_engine().index_document(
        store=store,
        org_id=org_id,
        tenant_id=tenant_id,
        source_type="product_monograph",
        source_id=sku_code,
        title=f"{name} ({sku_code})",
        content=(
            f"SKU {sku_code} {name}. Track {track_type}. Composition: {composition}. "
            f"Indications: {saved_product.get('approved_indications', '')}. "
            f"Contraindications: {saved_product.get('contraindications', '')}. "
            f"Safety Verdict: {evaluation['safety_verdict']}. {evaluation['xai_safety_rationale']}"
        ),
        metadata={
            "sku_code": sku_code,
            "track_type": track_type,
            "safety_verdict": evaluation["safety_verdict"],
        },
    )

    return {
        "registered": not is_blocked,
        "blocked": is_blocked,
        "dispatch_blocked": is_blocked,
        "alert_triggered": is_blocked,
        "safety_verdict": evaluation["safety_verdict"],
        "safety_score": evaluation["safety_score"],
        "product": saved_product,
        "evaluation": evaluation,
        "compliance_log": compliance_log,
        "live_alert": live_alert,
        "rag_indexed": True,
    }
