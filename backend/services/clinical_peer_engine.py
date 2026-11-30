"""
PharmaLead AI - Senior-to-Junior Doctor (KOL-to-Peer) Peculiar-Case Recommendation Engine.

Combines:
1. NLP TF-IDF cosine similarity + domain flag overlap against historical peculiar clinical cases.
2. Institutional NetworkX hospital hierarchy matching (Senior KOL -> Consultant -> Junior Resident).
3. Drug Safety Engine verification on the patient's age/risk cohort before surfacing any SKU.
"""

from __future__ import annotations

import re
import uuid
from datetime import datetime, timezone
from typing import Any

from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.metrics.pairwise import cosine_similarity

from backend.database.dual_store import DualStore
from backend.ml.hybrid_rag import get_hybrid_rag_engine
from backend.ml.inference_engine import compute_kol_graph
from backend.services.compliance_firewall import ComplianceBlockError
from backend.services.drug_safety_engine import AGE_GROUPS, evaluate_medicine_safety

SENIORITY_WEIGHTS = {
    "Senior_KOL": 1.0,
    "Consultant": 0.78,
    "Junior_Resident": 0.45,
}


def _find_org_product(
    store: DualStore,
    org_id: str,
    product_code: str,
) -> dict[str, Any] | None:
    rows = store._select_rows("product_catalog", {"org_id": org_id, "sku_code": product_code})
    return rows[0] if rows else None


def _check_product_safety_for_age_group(
    product: dict[str, Any],
    patient_age_group: str,
) -> tuple[bool, str, str]:
    """Verify product suitability for `patient_age_group` using stored matrix or live evaluator."""
    suitability = product.get("age_group_suitability")
    if isinstance(suitability, dict) and patient_age_group in suitability:
        entry = suitability[patient_age_group]
        status = str(entry.get("status", "Safe"))
        note = str(entry.get("note", ""))
        verdict = str(product.get("safety_verdict", "Approved"))
        if verdict == "Blocked_Unsafe" or status == "Contraindicated":
            return False, status, note or f"Contraindicated for {patient_age_group}."
        return True, status, note or "Verified suitable."

    eval_res = evaluate_medicine_safety(
        composition=str(product.get("composition") or product.get("name") or ""),
        target_age_groups=[patient_age_group],
        rx_required=bool(product.get("rx_required", product.get("track_type", "Rx") == "Rx")),
        track_type=str(product.get("track_type", "Rx")),
        name=str(product.get("name", "")),
    )
    entry = eval_res["age_group_suitability"].get(patient_age_group, {"status": "Safe", "note": ""})
    is_safe = not eval_res["blocked"] and entry["status"] != "Contraindicated"
    return is_safe, str(entry["status"]), str(entry.get("note", ""))


def log_clinical_case_prescription(
    store: DualStore,
    org_id: str,
    tenant_id: str,
    payload: dict[str, Any],
) -> dict[str, Any]:
    """Log a doctor's peculiar-case prescription after verifying age-group drug safety."""
    product_code = str(payload["prescribed_product_code"]).strip()
    age_group = str(payload["patient_age_group"]).strip()
    if age_group not in AGE_GROUPS:
        age_group = "adult_18_64"

    product = _find_org_product(store, org_id, product_code)
    if product is None:
        raise ValueError(f"Product SKU '{product_code}' not found for organization '{org_id}'.")

    is_safe, cohort_status, cohort_note = _check_product_safety_for_age_group(product, age_group)
    if not is_safe:
        store.log_compliance_check(
            {
                "tenant_id": tenant_id,
                "org_id": org_id,
                "original_draft": (
                    f"UNSAFE CASE PRESCRIPTION BLOCKED: {product_code} prescribed for "
                    f"{age_group} ({payload.get('case_summary', '')[:120]})"
                ),
                "violated_rules": [f"Contraindicated for {age_group}: {cohort_note}"],
                "regulation_cited": "CDSCO",
                "approval_status": "Rejected",
            }
        )
        raise ComplianceBlockError(
            f"Safety Block: '{product['name']}' ({product_code}) is {cohort_status} for {age_group} — {cohort_note}",
            regulation="CDSCO",
            violated_rules=[f"age_group_contraindication_{age_group}"],
        )

    flags = payload.get("peculiar_flags") or []
    if isinstance(flags, str):
        flags = [f.strip() for f in flags.split(",") if f.strip()]

    case_id = str(payload.get("case_id") or f"case_{uuid.uuid4().hex[:10]}")
    saved = store.log_clinical_case(
        {
            "case_id": case_id,
            "tenant_id": tenant_id,
            "org_id": org_id,
            "doctor_id": payload.get("doctor_id"),
            "doctor_name": payload.get("doctor_name") or f"{payload.get('doctor_seniority', 'Senior_KOL')} ({payload['hospital_name']})",
            "doctor_seniority": payload["doctor_seniority"],
            "hospital_name": str(payload["hospital_name"]).strip(),
            "specialty": str(payload["specialty"]).strip(),
            "case_summary": str(payload["case_summary"]).strip(),
            "peculiar_flags": list(flags),
            "prescribed_product_code": product_code,
            "patient_age_group": age_group,
            "outcome_notes": payload.get("outcome_notes") or "Clinical stabilization observed.",
        }
    )
    get_hybrid_rag_engine().index_document(
        store=store,
        org_id=org_id,
        tenant_id=tenant_id,
        source_type="clinical_case",
        source_id=case_id,
        title=f"{product_code} Case ({saved['hospital_name']})",
        content=(
            f"{saved['specialty']} {saved['patient_age_group']} Product {product_code}. "
            f"Flags: {' '.join(flags)}. Summary: {saved['case_summary']}. Outcome: {saved.get('outcome_notes', '')}"
        ),
        metadata={
            "case_id": case_id,
            "prescribed_product_code": product_code,
            "patient_age_group": age_group,
        },
    )
    return {
        "case": saved,
        "age_group_status": cohort_status,
        "age_group_safety_verified": True,
        "rag_indexed": True,
    }


def _compute_text_similarities(query_text: str, case_texts: list[str]) -> list[float]:
    if not case_texts:
        return []
    try:
        vectorizer = TfidfVectorizer(stop_words="english", ngram_range=(1, 2))
        matrix = vectorizer.fit_transform([query_text, *case_texts])
        sims = cosine_similarity(matrix[0:1], matrix[1:]).flatten()
        return [float(s) for s in sims]
    except ValueError:
        q_tokens = set(re.findall(r"[a-z0-9]+", query_text.lower()))
        results: list[float] = []
        for txt in case_texts:
            d_tokens = set(re.findall(r"[a-z0-9]+", txt.lower()))
            union = q_tokens | d_tokens
            results.append(len(q_tokens & d_tokens) / max(1, len(union)))
        return results


def recommend_for_junior_doctor(
    store: DualStore,
    org_id: str,
    junior_hospital: str,
    specialty: str,
    patient_age_group: str,
    case_description: str,
    top_k: int = 5,
) -> dict[str, Any]:
    """
    Recommend ranked, safety-verified treatments for a junior doctor's peculiar case
    using TF-IDF case similarity + NetworkX hospital KOL hierarchy + Drug Safety checks.
    """
    age_group = patient_age_group if patient_age_group in AGE_GROUPS else "adult_18_64"
    cases = store._select_rows("clinical_case_prescriptions", {"org_id": org_id})
    # Prioritize Senior KOL & Consultant precedent cases
    peer_cases = [c for c in cases if c.get("doctor_seniority") in ("Senior_KOL", "Consultant")] or cases

    rx_leads = store._select_rows("leads", {"org_id": org_id, "track_type": "Rx"})
    kol_graph = compute_kol_graph(rx_leads)
    graph_nodes_by_id = {n["id"]: n for n in kol_graph.get("nodes", [])}

    query_text = f"{specialty} {age_group} {case_description}"
    rag_res = get_hybrid_rag_engine().search(
        store,
        org_id=org_id,
        query=query_text,
        top_k=max(10, len(peer_cases)),
        source_type="clinical_case",
    )
    rag_by_case = {r["source_id"]: r for r in rag_res.get("results", [])}
    doc_texts = [
        f"{c.get('specialty', '')} {c.get('patient_age_group', '')} {' '.join(c.get('peculiar_flags') or [])} {c.get('case_summary', '')}"
        for c in peer_cases
    ]
    tfidf_sims = _compute_text_similarities(query_text, doc_texts)
    query_tokens = set(re.findall(r"[a-z0-9]+", case_description.lower()))

    recommendations: list[dict[str, Any]] = []
    filtered_unsafe_count = 0

    for idx, case in enumerate(peer_cases):
        sku_code = str(case.get("prescribed_product_code", ""))
        product = _find_org_product(store, org_id, sku_code)
        if product is None:
            continue

        is_safe, age_status, age_note = _check_product_safety_for_age_group(product, age_group)
        if not is_safe:
            filtered_unsafe_count += 1
            continue

        flags = [str(f) for f in (case.get("peculiar_flags") or [])]
        doc_tokens = set(re.findall(r"[a-z0-9]+", f"{case.get('case_summary', '')} {' '.join(flags)}".lower()))
        jaccard = len(query_tokens & doc_tokens) / max(1, len(query_tokens | doc_tokens))
        rag_hit = rag_by_case.get(str(case.get("case_id")), {})
        dense_score = float(rag_hit.get("dense_score", 0.5))
        sparse_score = float(rag_hit.get("sparse_score", 0.0))
        rerank_conf = float(rag_hit.get("rerank_confidence", 0.5))
        blended_nlp = min(1.0, 0.50 * tfidf_sims[idx] + 0.20 * jaccard + 0.30 * rerank_conf)

        same_hospital = (
            str(case.get("hospital_name", "")).strip().lower()
            == junior_hospital.strip().lower()
        )
        same_specialty = (
            str(case.get("specialty", "")).strip().lower()
            == specialty.strip().lower()
        )
        seniority = str(case.get("doctor_seniority", "Consultant"))
        sen_weight = SENIORITY_WEIGHTS.get(seniority, 0.7)

        kol_node = graph_nodes_by_id.get(str(case.get("doctor_id") or ""))
        has_kol_edge = bool(kol_node and (kol_node.get("is_dept_head") or kol_node.get("out_degree", 0) > 0))

        if same_hospital and seniority == "Senior_KOL":
            hierarchy_score = 1.0
            hospital_link = f"Direct Same-Hospital Senior KOL ({case['hospital_name']})" + (
                " · NetworkX KOL Hub Verified" if has_kol_edge else ""
            )
        elif same_hospital:
            hierarchy_score = 0.85
            hospital_link = f"Same-Hospital Clinical Peer ({case['hospital_name']})"
        elif same_specialty and seniority == "Senior_KOL":
            hierarchy_score = 0.72
            hospital_link = f"Cross-Hospital {specialty} Senior KOL ({case['hospital_name']})"
        else:
            hierarchy_score = 0.45 * sen_weight
            hospital_link = f"Specialty Peer Precedent ({case['hospital_name']})"

        age_match_bonus = 0.08 if case.get("patient_age_group") == age_group else 0.0
        spec_bonus = 0.10 if same_specialty else 0.0
        composite = min(
            0.99,
            0.55 * blended_nlp + 0.27 * hierarchy_score + spec_bonus + age_match_bonus,
        )
        similarity_pct = round(max(12.0, min(99.0, composite * 100.0)), 1)

        senior_name = str(case.get("doctor_name") or f"{seniority} ({case['hospital_name']})")
        rationale = (
            f"Matched Senior Case by {senior_name} at {case['hospital_name']} ({similarity_pct}% match). "
            f"Peculiar flags: {', '.join(flags) if flags else 'complex clinical profile'}. "
            f"Outcome: {case.get('outcome_notes') or 'Favorable response'}. "
            f"Safety Check ({age_group}): {age_status} — {age_note}"
        )

        recommendations.append(
            {
                "case_id": case["case_id"],
                "prescribed_product_code": sku_code,
                "product_name": product.get("name", sku_code),
                "track_type": product.get("track_type", "Rx"),
                "case_similarity_pct": similarity_pct,
                "retrieval_mode": "hybrid_neural_rrf",
                "dense_score": dense_score,
                "sparse_score": sparse_score,
                "rerank_confidence": rerank_conf,
                "senior_kol_name": senior_name,
                "doctor_seniority": seniority,
                "hospital_name": case["hospital_name"],
                "hospital_link": hospital_link,
                "same_hospital": same_hospital,
                "peculiar_flags": flags,
                "case_summary": case["case_summary"],
                "outcome_notes": case.get("outcome_notes", ""),
                "age_group_safety_verified": True,
                "age_group_status": age_status,
                "clinical_rationale": rationale,
            }
        )

    recommendations.sort(
        key=lambda r: (r["same_hospital"], r["case_similarity_pct"]),
        reverse=True,
    )

    top_rec = recommendations[0] if recommendations else {}
    return {
        "org_id": org_id,
        "junior_hospital": junior_hospital,
        "specialty": specialty,
        "patient_age_group": age_group,
        "retrieval_mode": "hybrid_neural_rrf",
        "dense_score": top_rec.get("dense_score", 0.0),
        "sparse_score": top_rec.get("sparse_score", 0.0),
        "rerank_confidence": top_rec.get("rerank_confidence", 0.0),
        "filtered_unsafe_count": filtered_unsafe_count,
        "recommendations": recommendations[:top_k],
    }


_DDI_PAIR_RULES: list[tuple[tuple[str, ...], tuple[str, ...], str, str, str]] = [
    (
        ("nimesulide", "ibuprofen", "diclofenac", "naproxen", "ketorolac", "aceclofenac"),
        ("ciprofloxacin", "levofloxacin", "ofloxacin", "moxifloxacin"),
        "Critical",
        "NSAID + Fluoroquinolone CNS Toxicity",
        "Combining an NSAID with a fluoroquinolone lowers the seizure threshold and increases central nervous system excitation.",
    ),
    (
        ("nimesulide", "ibuprofen", "diclofenac", "naproxen", "aspirin"),
        ("warfarin", "clopidogrel", "apixaban", "rivaroxaban", "heparin"),
        "Critical",
        "NSAID + Anticoagulant / Antiplatelet Bleed Risk",
        "Concurrent NSAID and blood thinner sharply raises upper gastrointestinal and systemic bleeding risk.",
    ),
    (
        ("atorvastatin", "simvastatin", "rosuvastatin"),
        ("clarithromycin", "erythromycin", "itraconazole", "ketoconazole"),
        "Critical",
        "Statin + CYP3A4 Inhibitor Myopathy Risk",
        "Strong enzyme inhibition elevates statin blood levels and can trigger severe muscle injury (rhabdomyolysis).",
    ),
    (
        ("nitroglycerin", "isosorbide"),
        ("sildenafil", "tadalafil", "vardenafil"),
        "Critical",
        "Nitrate + PDE5 Inhibitor Severe Hypotension",
        "Taking nitrates with PDE5 inhibitors can cause life-threatening drops in blood pressure.",
    ),
    (
        ("clonazepam", "diazepam", "alprazolam", "lorazepam"),
        ("tramadol", "morphine", "codeine", "oxycodone", "zolpidem"),
        "Critical",
        "Benzodiazepine + Sedative/Opioid Respiratory Risk",
        "Combined central nervous system depressants can cause excessive sedation and slowed breathing.",
    ),
    (
        ("amlodipine", "verapamil", "diltiazem", "nifedipine"),
        ("atenolol", "metoprolol", "propranolol", "bisoprolol"),
        "High",
        "Calcium Channel Blocker + Beta-Blocker Overlap",
        "Monitor heart rate and blood pressure closely for additive hypotension or slow heart rate.",
    ),
    (
        ("glimepiride", "glibenclamide", "glipizide", "insulin"),
        ("ciprofloxacin", "levofloxacin", "ofloxacin"),
        "High",
        "Antidiabetic + Fluoroquinolone Blood Sugar Swing",
        "Fluoroquinolones can trigger unexpected low blood sugar when taken alongside insulin or sulfonylureas.",
    ),
    (
        ("enalapril", "ramipril", "telmisartan", "losartan"),
        ("spironolactone", "eplerenone", "potassium"),
        "High",
        "ACEi / ARB + Potassium-Sparing Hyperkalemia Risk",
        "Check serum potassium and kidney function regularly due to additive potassium retention.",
    ),
]

_ACTIVE_MOLECULES = (
    "amlodipine",
    "atorvastatin",
    "rosuvastatin",
    "metformin",
    "sitagliptin",
    "glimepiride",
    "amoxicillin",
    "clavulanic",
    "pantoprazole",
    "omeprazole",
    "clonazepam",
    "pregabalin",
    "nimesulide",
    "ibuprofen",
    "diclofenac",
    "paracetamol",
    "acetaminophen",
    "ciprofloxacin",
    "levofloxacin",
    "osimertinib",
    "aspirin",
    "clopidogrel",
    "warfarin",
    "telmisartan",
    "losartan",
)


def check_drug_interactions(
    store: DualStore,
    org_id: str,
    medicines: list[Any],
    age_group: str = "adult_18_64",
    is_pregnant: bool = False,
    comorbidities: list[str] | None = None,
) -> dict[str, Any]:
    """
    Evaluate 1+ prescribed/ongoing medicines (IDs, SKUs, or raw molecule names) against
    the DDI pair graph, duplicate ingredient rules, age/pregnancy checks, and organ comorbidities.
    """
    effective_age_group = "pregnancy" if is_pregnant else (
        age_group if age_group in AGE_GROUPS else "adult_18_64"
    )
    comorb_list = [str(c).strip() for c in (comorbidities or []) if str(c).strip()]
    comorb_lower = {c.lower() for c in comorb_list}

    org_products = store._select_rows("product_catalog", {"org_id": org_id})
    by_id = {str(p.get("id")): p for p in org_products}
    by_sku = {str(p.get("sku_code", "")).upper(): p for p in org_products}

    resolved_items: list[dict[str, Any]] = []
    for raw in medicines:
        if isinstance(raw, dict):
            ref = str(raw.get("product_id") or raw.get("sku_code") or raw.get("name") or "").strip()
            fallback_name = str(raw.get("name") or ref).strip()
            fallback_comp = str(raw.get("composition") or fallback_name).strip()
        else:
            ref = str(raw).strip()
            fallback_name = ref
            fallback_comp = ref
        if not ref:
            continue

        prod = by_id.get(ref) or by_sku.get(ref.upper())
        if prod is None:
            for p in org_products:
                if p.get("name", "").strip().lower() == ref.lower():
                    prod = p
                    break

        if prod is not None:
            resolved_items.append(
                {
                    "product_id": prod.get("id"),
                    "sku_code": prod.get("sku_code"),
                    "name": prod.get("name"),
                    "composition": str(prod.get("composition") or prod.get("name") or ""),
                    "product_record": prod,
                }
            )
        else:
            resolved_items.append(
                {
                    "product_id": None,
                    "sku_code": None,
                    "name": fallback_name,
                    "composition": fallback_comp,
                    "product_record": None,
                }
            )

    alerts: list[dict[str, Any]] = []

    # 1. Per-medicine Age / Pregnancy & Organ Comorbidity Safety
    for item in resolved_items:
        comp_lower = f"{item['name']} {item['composition']}".lower()
        prod_rec = item["product_record"]
        if prod_rec is not None:
            is_safe, cohort_status, cohort_note = _check_product_safety_for_age_group(
                prod_rec, effective_age_group
            )
            if not is_safe or cohort_status in ("Contraindicated", "Caution"):
                alerts.append(
                    {
                        "severity": "Critical" if not is_safe else "Moderate",
                        "type": "Pregnancy" if is_pregnant else "Age_Safety",
                        "pair": [item["name"]],
                        "title": f"{item['name']} · {'Pregnancy' if is_pregnant else effective_age_group} ({cohort_status})",
                        "plain_english_advice": cohort_note,
                    }
                )
        elif is_pregnant and any(
            k in comp_lower
            for k in ("atorvastatin", "rosuvastatin", "simvastatin", "warfarin", "nimesulide", "ciprofloxacin", "telmisartan", "losartan")
        ):
            alerts.append(
                {
                    "severity": "Critical",
                    "type": "Pregnancy",
                    "pair": [item["name"]],
                    "title": f"{item['name']} · Pregnancy Contraindication",
                    "plain_english_advice": f"{item['name']} carries fetal risk in pregnancy and should be avoided.",
                }
            )

        if any("renal" in c or "kidney" in c or "ckd" in c for c in comorb_lower):
            if any(k in comp_lower for k in ("metformin", "pregabalin", "nimesulide", "ibuprofen", "diclofenac")):
                alerts.append(
                    {
                        "severity": "High",
                        "type": "Comorbidity",
                        "pair": [item["name"]],
                        "title": f"{item['name']} · Kidney Caution",
                        "plain_english_advice": f"Patient has Renal Impairment: verify kidney function (eGFR) and adjust or avoid {item['name']}.",
                    }
                )
        if any("hepatic" in c or "liver" in c for c in comorb_lower):
            if any(k in comp_lower for k in ("atorvastatin", "simvastatin", "rosuvastatin", "nimesulide", "paracetamol")):
                alerts.append(
                    {
                        "severity": "High",
                        "type": "Comorbidity",
                        "pair": [item["name"]],
                        "title": f"{item['name']} · Liver Caution",
                        "plain_english_advice": f"Patient has Hepatic Impairment: check liver enzymes before continuing {item['name']}.",
                    }
                )

    # 2. Pairwise DDI & Duplicate Ingredient Graph
    seen_pairs: set[tuple[str, str, str]] = set()
    for i in range(len(resolved_items)):
        for j in range(i + 1, len(resolved_items)):
            a = resolved_items[i]
            b = resolved_items[j]
            text_a = f"{a['name']} {a['composition']}".lower()
            text_b = f"{b['name']} {b['composition']}".lower()

            for mol in _ACTIVE_MOLECULES:
                if mol in text_a and mol in text_b:
                    key = ("dup", mol, f"{min(a['name'], b['name'])}|{max(a['name'], b['name'])}")
                    if key not in seen_pairs:
                        seen_pairs.add(key)
                        alerts.append(
                            {
                                "severity": "High",
                                "type": "Duplicate_Ingredient",
                                "pair": [a["name"], b["name"]],
                                "title": f"Duplicate Active Ingredient ({mol.title()})",
                                "plain_english_advice": f"Both '{a['name']}' and '{b['name']}' contain {mol.title()}. Avoid double dosing.",
                            }
                        )

            for group1, group2, severity, title, advice in _DDI_PAIR_RULES:
                match_ab = any(g in text_a for g in group1) and any(g in text_b for g in group2)
                match_ba = any(g in text_b for g in group1) and any(g in text_a for g in group2)
                if match_ab or match_ba:
                    key = ("ddi", title, f"{min(a['name'], b['name'])}|{max(a['name'], b['name'])}")
                    if key not in seen_pairs:
                        seen_pairs.add(key)
                        alerts.append(
                            {
                                "severity": severity,
                                "type": "DDI",
                                "pair": [a["name"], b["name"]],
                                "title": f"{title}: {a['name']} + {b['name']}",
                                "plain_english_advice": advice,
                            }
                        )

    has_critical = any(al["severity"] == "Critical" for al in alerts)
    if not alerts:
        summary = "No drug-drug interactions, duplicate ingredients, or age/organ conflicts detected."
    elif has_critical:
        summary = f"CRITICAL SAFETY ALERT: {len(alerts)} conflict(s) detected. Review before signing prescription."
    else:
        summary = f"Caution: {len(alerts)} monitoring note(s) identified for this combination."

    return {
        "org_id": org_id,
        "age_group": effective_age_group,
        "is_pregnant": is_pregnant,
        "comorbidities": comorb_list,
        "medicine_count": len(resolved_items),
        "checked_medicines": [
            {
                "product_id": r["product_id"],
                "sku_code": r["sku_code"],
                "name": r["name"],
                "composition": r["composition"],
            }
            for r in resolved_items
        ],
        "has_critical_conflict": has_critical,
        "alert_count": len(alerts),
        "alerts": alerts,
        "safety_summary": summary,
    }
