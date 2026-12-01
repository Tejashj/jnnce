"""
PharmaLead AI - 5-Layer Medicine & Stock Scrutiny Engine.

Performs comprehensive clinical, regulatory, demographic, portfolio DDI,
and FEFO/cold-chain stock scrutiny for single or multi-medicine batches:
1. Composition & FDC Scrutiny (molecule parsing, CDSCO banned FDCs, NTI drugs)
2. Regulatory Schedule, UCPMP 2024 & DMRA Scrutiny (Schedule H/H1/X vs OTC, sample caps, DMRA claims)
3. Demographic & Organ-System Safety Matrix (Pediatric, Adolescent, Adult, Geriatric Beers, Pregnancy, Renal/Hepatic)
4. Portfolio DDI Cross-Scrutiny (against existing org_id medicines + same-batch items)
5. Stock, Cold-Chain & FEFO Expiry Scrutiny (PyTorch GRU demand velocity, expiry, 2-8C / Vault)
"""

from __future__ import annotations

import re
from datetime import datetime, timezone
from typing import Any

from backend.database.dual_store import DualStore
from backend.ml.temporal_inventory import forecast_batch_depletion
from backend.services.clinical_peer_engine import check_drug_interactions

# CDSCO banned / irrational FDC patterns (lowercase molecule pairs)
_BANNED_FDC_PAIRS: list[tuple[set[str], str]] = [
    ({"nimesulide", "paracetamol"}, "CDSCO banned FDC: Nimesulide + Paracetamol carries hepatotoxicity risk."),
    ({"aceclofenac", "paracetamol", "rabeprazole"}, "Restricted irrational FDC: triple NSAID-PPI combo."),
    ({"azithromycin", "cefixime"}, "CDSCO restricted FDC: irrational dual-antibiotic combination."),
    ({"ofloxacin", "ornidazole"}, "Restricted FDC: irrational fluoroquinolone + nitroimidazole combo."),
    ({"betamethasone", "gentamicin", "miconazole"}, "CDSCO flagged irrational steroid-antibiotic-antifungal FDC."),
    ({"dexamethasone", "chloramphenicol"}, "Restricted irrational steroid-antibiotic FDC."),
    ({"codeine", "chlorpheniramine"}, "CDSCO restricted narcotic cough FDC."),
]

_NTI_DRUGS: set[str] = {
    "warfarin", "digoxin", "lithium", "methotrexate",
    "phenytoin", "theophylline", "cyclosporine", "tacrolimus",
}

_DMRA_PROHIBITED_CLAIMS: list[str] = [
    "cure cancer", "cures cancer", "cancer cure",
    "cure diabetes", "cures diabetes", "permanent cure for diabetes",
    "cure aids", "cure hiv", "hiv cure",
    "cure blindness", "cure deafness", "sexual impotence cure",
    "guaranteed cure", "miracle cure",
]

_GERIATRIC_BEERS_MOLECULES: set[str] = {
    "diazepam", "alprazolam", "amitriptyline", "diphenhydramine",
    "chlorpheniramine", "indomethacin", "ketorolac", "piroxicam",
    "glibenclamide", "glyburide", "digoxin", "nifedipine",
}

_PREGNANCY_CONTRAINDICATED: set[str] = {
    "methotrexate", "warfarin", "isotretinoin", "valproate",
    "atorvastatin", "rosuvastatin", "simvastatin", "losartan",
    "enalapril", "lisinopril", "misoprostol", "thalidomide",
}

_PEDIATRIC_CONTRAINDICATED: set[str] = {
    "ciprofloxacin", "levofloxacin", "ofloxacin", "aspirin",
    "nimesulide", "doxycycline", "tetracycline", "codeine",
}

_RENAL_CAUTION: set[str] = {
    "metformin", "gentamicin", "amikacin", "vancomycin",
    "lithium", "methotrexate", "ibuprofen", "diclofenac", "naproxen",
    "ketorolac", "tenofovir", "cisplatin",
}


def _parse_molecules(composition: str) -> list[str]:
    """Extract normalized molecule names from a composition string."""
    if not composition:
        return []
    parts = re.split(r"[+,/&;]+", composition)
    molecules: list[str] = []
    for part in parts:
        # Strip dosage strengths like 500mg, 10 mg, 0.5%, 200IU
        cleaned = re.sub(r"\b\d+(?:\.\d+)?\s*(?:mg|mcg|ug|g|ml|iu|%|w/v|w/w)\b", "", part, flags=re.IGNORECASE)
        cleaned = re.sub(r"[^a-zA-Z\s-]", " ", cleaned).strip().lower()
        # Take meaningful words
        tokens = [t for t in cleaned.split() if len(t) >= 3]
        if tokens:
            molecules.append(" ".join(tokens))
    return molecules


def _normalize_schedule(raw_schedule: str | None, track: str) -> str:
    s = (raw_schedule or "").strip().upper()
    if s in ("H", "SCHEDULE H"):
        return "Schedule H"
    if s in ("H1", "SCHEDULE H1"):
        return "Schedule H1"
    if s in ("X", "SCHEDULE X"):
        return "Schedule X"
    if s == "OTC":
        return "OTC"
    return "OTC" if track.upper() == "OTC" else "Schedule H"


def _scrutinize_single_medicine(
    store: DualStore,
    org_id: str,
    item: dict[str, Any],
    existing_products: list[dict[str, Any]],
    batch_peers: list[dict[str, Any]],
) -> dict[str, Any]:
    sku = str(item.get("sku") or item.get("sku_code") or "").strip().upper()
    name = str(item.get("name") or "").strip()
    composition = str(item.get("composition") or "").strip()
    track = "OTC" if str(item.get("track") or item.get("track_type") or "Rx").strip().upper() == "OTC" else "Rx"
    category = str(item.get("category") or "Pharmaceutical").strip()
    is_device = category.lower() in ("medical_device", "medical device", "device")
    schedule = _normalize_schedule(item.get("schedule"), track)
    indication = str(item.get("indication") or "").strip()
    storage_condition = str(item.get("storage_condition") or "Ambient (15-25°C)").strip()
    target_ages = item.get("target_age_groups") or ["adult_18_64"]

    score = 100
    warnings: list[str] = []
    blocks: list[str] = []

    # ------------------------------------------------------------------
    # Layer 1: Composition & FDC Scrutiny
    # ------------------------------------------------------------------
    molecules = _parse_molecules(composition)
    mol_tokens = {tok for m in molecules for tok in m.split()}
    is_fdc = len(molecules) > 1
    fdc_flags: list[str] = []
    nti_flags: list[str] = []

    for banned_set, reason in _BANNED_FDC_PAIRS:
        if banned_set.issubset(mol_tokens):
            fdc_flags.append(reason)
            warnings.append(reason)
            score -= 25

    for nti in _NTI_DRUGS:
        if nti in mol_tokens:
            nti_flags.append(f"Narrow Therapeutic Index (NTI): {nti.title()} requires TDM monitoring.")
            warnings.append(f"NTI drug detected: {nti.title()}.")
            score -= 10

    if not composition:
        warnings.append("Composition is empty; molecular scrutiny limited.")
        score -= 10

    layer1_composition = {
        "status": "warn" if (fdc_flags or nti_flags or not composition) else "pass",
        "molecules_parsed": molecules,
        "is_fdc": is_fdc,
        "fdc_flags": fdc_flags,
        "nti_flags": nti_flags,
    }

    # ------------------------------------------------------------------
    # Layer 2: Regulatory Schedule, UCPMP 2024 & DMRA Scrutiny
    # ------------------------------------------------------------------
    reg_blocks: list[str] = []
    reg_warnings: list[str] = []

    if track == "OTC" and schedule in ("Schedule H", "Schedule H1", "Schedule X"):
        msg = f"Regulatory Block: {schedule} medicine cannot be registered under OTC track."
        reg_blocks.append(msg)
        blocks.append(msg)
        score -= 50

    if is_device:
        ucpmp_sample_cap = 0
        device_class = str(item.get("device_class") or "Class B").strip()
        msg = f"UCMPMD ({device_class}): Demo/evaluation units only; HCP travel/hospitality inducements strictly prohibited."
        reg_warnings.append(msg)
        warnings.append(msg)
    elif schedule == "Schedule X" or track == "OTC":
        ucpmp_sample_cap = 0
    else:
        ucpmp_sample_cap = 12

    combined_claim_text = f"{name} {indication}".lower()
    dmra_hits = [claim for claim in _DMRA_PROHIBITED_CLAIMS if claim in combined_claim_text]
    if dmra_hits:
        msg = f"DMRA Prohibited Claim detected: {', '.join(dmra_hits)}."
        reg_blocks.append(msg)
        blocks.append(msg)
        score -= 40

    layer2_regulatory = {
        "status": "block" if reg_blocks else ("warn" if reg_warnings else "pass"),
        "track": track,
        "schedule": schedule,
        "ucpmp_annual_sample_cap": ucpmp_sample_cap,
        "dmra_violations": dmra_hits,
        "messages": reg_blocks + reg_warnings,
    }

    # ------------------------------------------------------------------
    # Layer 3: Demographic & Organ-System Safety Matrix
    # ------------------------------------------------------------------
    pediatric = "Safe"
    adolescent = "Safe"
    adult = "Safe"
    geriatric = "Safe"
    pregnancy = "Safe"
    renal_hepatic = "Safe"

    if mol_tokens & _PEDIATRIC_CONTRAINDICATED:
        pediatric = "Contraindicated"
        warnings.append("Pediatric (0-12): Contraindicated due to active molecule.")
        score -= 5
    elif is_fdc:
        pediatric = "Caution"

    if mol_tokens & _GERIATRIC_BEERS_MOLECULES:
        geriatric = "Caution"
        warnings.append("Geriatric (65+ Beers Criteria): Use with caution.")
        score -= 5

    if mol_tokens & _PREGNANCY_CONTRAINDICATED:
        pregnancy = "Contraindicated"
        warnings.append("Pregnancy/Lactation: Contraindicated.")
        score -= 5

    if mol_tokens & _RENAL_CAUTION:
        renal_hepatic = "Caution"
        warnings.append("Renal/Hepatic Impairment: Dose adjustment / monitoring advised.")
        score -= 5

    demographic_matrix = {
        "Pediatric (0-12)": pediatric,
        "Adolescent (13-17)": adolescent,
        "Adult (18-64)": adult,
        "Geriatric (65+ Beers Criteria)": geriatric,
        "Pregnancy / Lactation": pregnancy,
        "Renal / Hepatic Impairment": renal_hepatic,
    }
    has_contra = any(v == "Contraindicated" for v in demographic_matrix.values())
    has_caution = any(v == "Caution" for v in demographic_matrix.values())
    layer3_demographic = {
        "status": "warn" if (has_contra or has_caution) else "pass",
        "matrix": demographic_matrix,
        "target_age_groups": target_ages,
    }

    # ------------------------------------------------------------------
    # Layer 4: Portfolio DDI Cross-Scrutiny
    # ------------------------------------------------------------------
    peer_names: list[str] = []
    peer_map: dict[str, str] = {}
    for p in existing_products:
        p_comp = str(p.get("composition") or p.get("name") or "")
        p_sku = str(p.get("sku_code") or p.get("sku") or p.get("name") or "ORG-SKU")
        if p_comp and p_sku != sku:
            peer_names.append(p_comp)
            peer_map[p_comp.lower()] = p_sku
    for bp in batch_peers:
        bp_sku = str(bp.get("sku") or bp.get("sku_code") or "").strip().upper()
        bp_comp = str(bp.get("composition") or bp.get("name") or "")
        if bp_comp and bp_sku != sku:
            peer_names.append(bp_comp)
            peer_map[bp_comp.lower()] = bp_sku or "BATCH-PEER"

    ddi_alerts: list[dict[str, Any]] = []
    if composition and peer_names:
        raw_ddi = check_drug_interactions(store, org_id, [composition, *peer_names])
        for alert in raw_ddi.get("alerts", []):
            sev = alert.get("severity", "Moderate")
            other = str(alert.get("drug_b") or alert.get("interacting_drug") or "")
            matched_sku = peer_map.get(other.lower(), "ORG-PORTFOLIO")
            ddi_alerts.append({
                "severity": sev,
                "interacting_sku": matched_sku,
                "interacting_molecule": other,
                "mechanism": alert.get("mechanism") or alert.get("description") or "Pharmacodynamic/PK interaction",
            })
            if sev == "Major":
                warnings.append(f"Major Portfolio DDI with {matched_sku} ({other}).")
                score -= 10
            else:
                score -= 5

    layer4_ddi = {
        "status": "warn" if ddi_alerts else "pass",
        "alerts_count": len(ddi_alerts),
        "alerts": ddi_alerts,
    }

    # ------------------------------------------------------------------
    # Layer 5: Stock, Cold-Chain & FEFO Expiry Scrutiny
    # ------------------------------------------------------------------
    batch_num = str(item.get("batch_number") or "").strip()
    units = item.get("units")
    expiry_str = str(item.get("expiry_date") or "").strip()
    reorder_threshold = int(item.get("reorder_threshold") or 50)

    stock_blocks: list[str] = []
    stock_warnings: list[str] = []
    fefo_status = "Healthy"
    gru_forecast: dict[str, Any] | None = None

    if expiry_str:
        try:
            exp_dt = datetime.fromisoformat(expiry_str.replace("Z", "+00:00"))
            if exp_dt.tzinfo is None:
                exp_dt = exp_dt.replace(tzinfo=timezone.utc)
            days_to_exp = (exp_dt - datetime.now(timezone.utc)).days
            if days_to_exp < 0:
                fefo_status = "Expired_Blocked"
                msg = f"Batch {batch_num or 'N/A'} is already expired ({expiry_str})."
                stock_blocks.append(msg)
                blocks.append(msg)
                score -= 40
            elif days_to_exp < 60:
                fefo_status = "FEFO_Priority_Dispatch"
                msg = f"Batch expires in {days_to_exp} days (<60d): flagged FEFO_Priority_Dispatch."
                stock_warnings.append(msg)
                warnings.append(msg)
                score -= 10
        except ValueError:
            stock_warnings.append(f"Could not parse expiry_date '{expiry_str}'; use YYYY-MM-DD.")

    if units is not None:
        qty = int(units)
        gru_forecast = forecast_batch_depletion(
            stock_quantity=qty,
            daily_burn_rate=max(1.0, reorder_threshold / 15.0),
            days_until_expiry=60 if fefo_status == "FEFO_Priority_Dispatch" else 180,
            total_shelf_life_days=365,
            storage_condition=storage_condition,
        )
        if qty <= reorder_threshold:
            stock_warnings.append(f"Initial stock ({qty} units) is at/below reorder threshold ({reorder_threshold}).")

    if "cold" in storage_condition.lower() or "2-8" in storage_condition or "2–8" in storage_condition:
        storage_req = "Cold Chain (2-8°C) Monitored"
    elif schedule == "Schedule X":
        storage_req = "Schedule X Controlled Vault"
    else:
        storage_req = storage_condition

    layer5_stock = {
        "status": "block" if stock_blocks else ("warn" if stock_warnings else "pass"),
        "batch_number": batch_num or None,
        "units": units,
        "expiry_date": expiry_str or None,
        "fefo_status": fefo_status,
        "storage_requirement": storage_req,
        "gru_forecast": gru_forecast,
        "messages": stock_blocks + stock_warnings,
    }

    score = max(0, min(100, score))
    if blocks:
        verdict = "Blocked"
    elif warnings:
        verdict = "Approved_With_Warnings"
    else:
        verdict = "Approved"

    voice_summary = (
        f"{name or sku}: {verdict.replace('_', ' ')} with scrutiny score {score} out of 100. "
        + (f"Blocked: {'; '.join(blocks)}. " if blocks else "")
        + (f"Warnings: {'; '.join(warnings[:2])}." if warnings else "All 5 clinical and regulatory layers passed.")
    )

    return {
        "sku": sku,
        "name": name,
        "composition": composition,
        "track": track,
        "schedule": schedule,
        "scrutiny_score": score,
        "verdict": verdict,
        "blocks": blocks,
        "warnings": warnings,
        "voice_summary": voice_summary,
        "layers": {
            "composition_fdc": layer1_composition,
            "regulatory_ucpmp_dmra": layer2_regulatory,
            "demographic_safety": layer3_demographic,
            "portfolio_ddi": layer4_ddi,
            "stock_fefo_cold_chain": layer5_stock,
        },
    }


def scrutinize_medicines_batch(
    store: DualStore,
    org_id: str,
    items: list[dict[str, Any]],
) -> dict[str, Any]:
    """Run 5-layer scrutiny on a list of medicine items for an organization."""
    existing_products = store._select_rows("product_catalog", {"org_id": org_id})
    reports: list[dict[str, Any]] = []
    for item in items:
        reports.append(_scrutinize_single_medicine(store, org_id, item, existing_products, items))

    approved_count = sum(1 for r in reports if r["verdict"] == "Approved")
    warn_count = sum(1 for r in reports if r["verdict"] == "Approved_With_Warnings")
    blocked_count = sum(1 for r in reports if r["verdict"] == "Blocked")

    overall_voice = (
        f"5-layer scrutiny complete for {len(reports)} medicine(s): "
        f"{approved_count} approved, {warn_count} approved with warnings, and {blocked_count} blocked."
    )

    return {
        "org_id": org_id,
        "total": len(reports),
        "approved_count": approved_count,
        "warnings_count": warn_count,
        "blocked_count": blocked_count,
        "voice_summary": overall_voice,
        "reports": reports,
    }
