"""
PharmaLead AI - Monograph-Grounded RAG Copilot & Natural Language BI Service.

Uses Groq / Gemini APIs when credentials are configured, with a clean deterministic
template fallback grounded strictly in `product_catalog` monographs when offline.
"""

from __future__ import annotations

import os
from typing import Any

import httpx

from backend.database.dual_store import DualStore
from backend.ml.hybrid_rag import get_hybrid_rag_engine

_LANGUAGE_LABELS = {"en": "English", "kn": "Kannada", "hi": "Hindi"}


def _call_llm_if_configured(prompt: str) -> str | None:
    """Optionally call Groq or Gemini for phrasing grounded strictly in provided monograph."""
    groq_key = os.getenv("GROQ_API_KEY", "").strip()
    if groq_key:
        try:
            resp = httpx.post(
                "https://api.groq.com/openai/v1/chat/completions",
                headers={"Authorization": f"Bearer {groq_key}"},
                json={
                    "model": "llama-3.1-8b-instant",
                    "messages": [
                        {
                            "role": "system",
                            "content": "You are a UCPMP-compliant Indian pharma medical/trade copilot. Use ONLY the provided monograph facts. Never make off-label or '100% safe' claims.",
                        },
                        {"role": "user", "content": prompt},
                    ],
                    "temperature": 0.2,
                    "max_tokens": 350,
                },
                timeout=8.0,
            )
            if resp.status_code == 200:
                return resp.json()["choices"][0]["message"]["content"].strip()
        except Exception:
            pass

    gemini_key = os.getenv("GEMINI_API_KEY", "").strip()
    if gemini_key:
        try:
            resp = httpx.post(
                f"https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key={gemini_key}",
                json={"contents": [{"parts": [{"text": prompt}]}]},
                timeout=8.0,
            )
            if resp.status_code == 200:
                candidates = resp.json().get("candidates", [])
                if candidates:
                    return candidates[0]["content"]["parts"][0]["text"].strip()
        except Exception:
            pass

    return None


def generate_opd_flashcard(
    product: dict[str, Any],
    doctor_name: str,
    specialty: str,
) -> dict[str, Any]:
    """Generate a 60-Second OPD Waiting Room Flashcard (3 bullets) + TTS script (Rx)."""
    name = product.get("name", "Approved Rx Product")
    indications = product.get("approved_indications") or "Approved therapeutic indications per CDSCO monograph"
    contra = product.get("contraindications") or "Refer to full prescribing information for contraindications"
    cap = int(product.get("ucpcp_annual_sample_cap") or 12)

    bullets = [
        f"Approved Indication ({specialty}): {indications}.",
        f"Safety & Contraindications: {contra}.",
        f"UCPMP 2024 Sample Policy: Max {min(cap, 12)} packs/year (<=3 patient courses) with signed acknowledgement.",
    ]
    tts_script = (
        f"Briefing for {doctor_name} on {name}. "
        f"Indicated for {indications}. "
        f"Key safety note: {contra}. "
        f"Compliant starter packs are available within the annual UCPMP limit."
    )

    llm_prompt = (
        f"Product: {name}\nApproved Indications: {indications}\nContraindications: {contra}\n"
        f"Write a 3-bullet 60-second OPD briefing for {doctor_name} ({specialty})."
    )
    llm_summary = _call_llm_if_configured(llm_prompt)
    return {
        "mode": "Rx_OPD_Flashcard",
        "product_name": name,
        "bullets": bullets,
        "tts_script": llm_summary or tts_script,
        "retrieval_mode": "hybrid_neural_rrf",
    }


def generate_lead_flashcard(
    store: DualStore,
    org_id: str,
    tenant_id: str,
    lead: dict[str, Any],
    product: dict[str, Any],
    language: str = "en",
) -> dict[str, Any]:
    """Generate a lead-tailored OPD flashcard or OTC pitch grounded via Hybrid Dense+Sparse RAG."""
    rag = get_hybrid_rag_engine()
    query = (
        f"{lead.get('specialty', '')} {lead.get('track_type', 'Rx')} "
        f"{product.get('name', '')} {product.get('composition', '')} "
        f"{lead.get('product_interest', '')}"
    )
    rag_res = rag.search(store, org_id=org_id, query=query, top_k=3, tenant_id=tenant_id)
    top_chunk = rag_res["results"][0] if rag_res["results"] else None

    if lead.get("track_type") == "OTC":
        base = generate_otc_trade_pitch(product, lead.get("organization_name") or lead.get("full_name", "Pharmacy"))
    else:
        base = generate_opd_flashcard(
            product,
            lead.get("full_name", "Doctor"),
            lead.get("specialty") or "General Medicine",
        )

    return {
        **base,
        "lead_id": lead.get("id"),
        "language": language if language in _LANGUAGE_LABELS else "en",
        "retrieval_mode": "hybrid_neural_rrf",
        "dense_score": top_chunk["dense_score"] if top_chunk else 0.0,
        "sparse_score": top_chunk["sparse_score"] if top_chunk else 0.0,
        "rerank_confidence": top_chunk["rerank_confidence"] if top_chunk else 0.0,
        "citations": [
            {
                "source_type": c["source_type"],
                "source_id": c["source_id"],
                "title": c["title"],
                "rerank_confidence": c["rerank_confidence"],
            }
            for c in rag_res["results"]
        ],
    }


def generate_otc_trade_pitch(
    product: dict[str, Any],
    pharmacy_name: str,
) -> dict[str, Any]:
    """Generate a Retailer Trade Margin & Volume Slab Pitch (OTC)."""
    name = product.get("name", "OTC Product")
    mrp = float(product.get("mrp_inr") or 120.0)
    margin = float(product.get("retailer_margin_pct") or 20.0)
    ptr = round(mrp * (1.0 - margin / 100.0), 2)

    slabs = [
        {"tier": "Starter Slab (10+1)", "effective_margin_pct": round(margin + 4.5, 1)},
        {"tier": "Growth Slab (25+3)", "effective_margin_pct": round(margin + 7.5, 1)},
        {"tier": "Distributor Slab (50+8)", "effective_margin_pct": round(margin + 10.5, 1)},
    ]
    pitch = (
        f"Trade Pitch for {pharmacy_name}: {name} (MRP INR {mrp:.2f}, Base PTR INR {ptr:.2f}, "
        f"{margin:.1f}% base retailer margin). Fast-moving counter SKU with slab bonuses up to 50+8."
    )
    return {
        "mode": "OTC_Trade_Pitch",
        "product_name": name,
        "mrp_inr": mrp,
        "base_margin_pct": margin,
        "ptr_inr": ptr,
        "volume_slabs": slabs,
        "pitch_summary": pitch,
    }


def generate_objection_handling(
    product: dict[str, Any],
    objection: str,
    language: str = "en",
) -> dict[str, Any]:
    """Generate monograph-grounded objection handling in English, Kannada, or Hindi."""
    lang = language if language in _LANGUAGE_LABELS else "en"
    name = product.get("name", "Product")
    indications = product.get("approved_indications") or "CDSCO-approved indications"
    contra = product.get("contraindications") or "standard monograph precautions"

    templates = {
        "en": (
            f"Regarding '{objection}': {name} is strictly positioned for {indications}. "
            f"Clinical safety guidance highlights {contra}. Full monograph data is available for review."
        ),
        "kn": (
            f"'{objection}' ಬಗ್ಗೆ: {name} ಅನ್ನು ಕೇವಲ ಅನುಮೋದಿತ ಸೂಚನೆಗಳಿಗಾಗಿ ({indications}) ಮಾತ್ರ ಶಿಫಾರಸು ಮಾಡಲಾಗಿದೆ. "
            f"ಸುರಕ್ಷತಾ ಮಾಹಿತಿ: {contra}."
        ),
        "hi": (
            f"'{objection}' के संदर्भ में: {name} केवल अनुमोदित संकेत ({indications}) के लिए है। "
            f"सुरक्षा जानकारी: {contra}। विस्तृत मोनोग्राफ समीक्षा के लिए उपलब्ध है।"
        ),
    }

    llm_text = _call_llm_if_configured(
        f"Respond in {_LANGUAGE_LABELS[lang]} to doctor/retailer objection '{objection}' "
        f"for {name}. Approved indications: {indications}. Contraindications: {contra}."
    )
    return {
        "language": lang,
        "language_label": _LANGUAGE_LABELS[lang],
        "product_name": name,
        "response": llm_text or templates[lang],
    }


def answer_natural_language_bi(
    store: DualStore,
    tenant_id: str,
    question: str,
    org_id: str | None = None,
) -> dict[str, Any]:
    """Translate plain-English manager BI questions into live relational store + Hybrid RAG answers."""
    q = question.lower()
    leads = store._select_rows("leads", {"tenant_id": tenant_id})
    reps = store._select_rows("sales_reps", {"tenant_id": tenant_id})
    compliance = store._select_rows("compliance_logs", {"tenant_id": tenant_id})
    aes = store._select_rows("pharmacovigilance_ae", {"tenant_id": tenant_id})
    stockouts = store._select_rows("pharmacy_stockouts", {"tenant_id": tenant_id})

    resolved_org = org_id or (leads[0].get("org_id") if leads else "org_default_pharma")
    rag_res = get_hybrid_rag_engine().search(
        store,
        org_id=str(resolved_org),
        query=question,
        top_k=3,
        tenant_id=tenant_id,
    )
    top_hit = rag_res["results"][0] if rag_res["results"] else None

    hot_leads = [l for l in leads if l.get("priority") == "Hot"]
    sla_breached = [l for l in leads if l.get("sla_breached")]
    rx_count = sum(1 for l in leads if l.get("track_type") == "Rx")
    otc_count = sum(1 for l in leads if l.get("track_type") == "OTC")

    if "sla" in q or "breach" in q:
        answer = f"{len(sla_breached)} leads have breached the 2-hour SLA out of {len(leads)} total leads."
        sql_intent = "SELECT count(*) FROM leads WHERE tenant_id = :tenant_id AND sla_breached = TRUE"
    elif "hot" in q or "priority" in q:
        answer = f"There are {len(hot_leads)} Hot priority leads ({rx_count} Rx, {otc_count} OTC across {len(leads)} total leads)."
        sql_intent = "SELECT track_type, count(*) FROM leads WHERE priority = 'Hot' GROUP BY track_type"
    elif "compliance" in q or "ucpmp" in q or "blocked" in q:
        pending = sum(1 for c in compliance if c.get("approval_status") == "Pending_Human_Review")
        answer = f"{len(compliance)} compliance checks logged; {pending} are currently Pending_Human_Review."
        sql_intent = "SELECT approval_status, count(*) FROM compliance_logs GROUP BY approval_status"
    elif "adr" in q or "adverse" in q or "pharmacovigilance" in q:
        severe = sum(1 for a in aes if a.get("severity") == "Severe")
        answer = f"{len(aes)} pharmacovigilance ADR reports logged ({severe} Severe escalated to Medical Affairs)."
        sql_intent = "SELECT severity, count(*) FROM pharmacovigilance_ae GROUP BY severity"
    elif "stockout" in q or "pharmacy" in q:
        answer = f"{len(stockouts)} pharmacy stockout events reported across monitored city zones."
        sql_intent = "SELECT city_zone, count(*) FROM pharmacy_stockouts GROUP BY city_zone"
    elif top_hit and top_hit["sparse_score"] > 0.25:
        answer = (
            f"Hybrid RAG Match ({top_hit['title']}): {top_hit['content'][:220]} "
            f"| Pipeline: {len(leads)} leads ({rx_count} Rx, {otc_count} OTC)."
        )
        sql_intent = "SELECT * FROM rag_vectors WHERE org_id = :org_id ORDER BY rrf_score DESC"
    else:
        answer = (
            f"Pipeline Summary: {len(leads)} leads ({rx_count} Rx, {otc_count} OTC), "
            f"{len(hot_leads)} Hot, {len(sla_breached)} SLA breaches, {len(reps)} reps active, "
            f"{len(aes)} ADR events, and {len(stockouts)} stockouts."
        )
        sql_intent = "SELECT count(*) FROM leads; SELECT count(*) FROM sales_reps;"

    return {
        "question": question,
        "sql_intent": sql_intent,
        "answer": answer,
        "retrieval_mode": "hybrid_neural_rrf",
        "dense_score": top_hit["dense_score"] if top_hit else 0.0,
        "sparse_score": top_hit["sparse_score"] if top_hit else 0.0,
        "rerank_confidence": top_hit["rerank_confidence"] if top_hit else 0.0,
        "rag_citations": [
            {
                "source_type": c["source_type"],
                "source_id": c["source_id"],
                "title": c["title"],
                "dense_score": c["dense_score"],
                "sparse_score": c["sparse_score"],
                "rerank_confidence": c["rerank_confidence"],
            }
            for c in rag_res["results"]
        ],
        "metrics": {
            "total_leads": len(leads),
            "hot_leads": len(hot_leads),
            "sla_breached": len(sla_breached),
            "rx_leads": rx_count,
            "otc_leads": otc_count,
            "active_reps": sum(1 for r in reps if r.get("is_available", True)),
            "compliance_logs": len(compliance),
            "adr_events": len(aes),
            "stockouts": len(stockouts),
        },
    }
