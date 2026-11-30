"""
PharmaLead AI - Explainable ML Inference Engine, KOL Graph & Drift Monitor.

Provides:
1. `evaluate_lead(lead_dict, custom_weights=None)`:
   - Transparent Configurable Rules Score (0-100)
   - Calibrated XGBoost Conversion Probability (0-100%) & ML Score (0-100)
   - Top 4 SHAP feature attributions formatted as human-readable strings
   - AI Confidence Score (flagging <70% confidence for Human-in-the-Loop review)
   - Single-feature perturbation Counterfactual Recommendations
2. `compute_kol_graph(leads_list)`:
   - Directed institutional NetworkX graph linking hospital Dept Heads (KOLs)
     with specialists, returning `kol_influence_score` and nodes/edges JSON.
3. `detect_model_drift(recent_scores, baseline_scores=None)`:
   - Population Stability Index (PSI) calculation to detect score distribution drift.
"""

from __future__ import annotations

import json
from functools import lru_cache
from pathlib import Path
from typing import Any

import joblib
import networkx as nx
import numpy as np
import pandas as pd

from backend.ml.deep_lead_ensemble import (
    blend_ensemble_prob,
    load_pytorch_lead_net,
    predict_pytorch_prob,
)

ML_DIR = Path(__file__).resolve().parent
MODEL_PATH = ML_DIR / "lead_scoring_model.joblib"
SHAP_EXPLAINER_PATH = ML_DIR / "shap_explainer.joblib"
METADATA_PATH = ML_DIR / "model_metadata.json"

DEFAULT_RULE_WEIGHTS: dict[str, float] = {
    "specialty_alignment": 22.0,
    "hospital_tier": 14.0,
    "sample_or_scheme": 16.0,
    "kol_status": 15.0,
    "fast_response": 13.0,
    "stockout_proximity": 10.0,
    "interaction_frequency": 10.0,
}

_DEFAULTS: dict[str, Any] = {
    "track_type": "Rx",
    "organization_type": "Clinic",
    "hospital_tier": "Independent",
    "specialty": "General_Medicine",
    "city": "Bengaluru",
    "source": "Field_Discovery",
    "specialty_alignment_score": 0.65,
    "requested_sample_or_scheme": 0,
    "is_dept_head": 0,
    "kol_connected": 0,
    "response_time_hours": 4.0,
    "pharmacy_stockout_distance_km": 5.0,
    "interaction_count": 1,
    "consent_verified": 1,
}


@lru_cache(maxsize=1)
def _load_artifacts() -> tuple[dict[str, Any], Any, Any]:
    if not MODEL_PATH.exists() or not SHAP_EXPLAINER_PATH.exists():
        raise FileNotFoundError(
            "Trained model artifacts not found. Run `python backend/ml/train_models.py` first."
        )
    artifact = joblib.load(MODEL_PATH)
    explainer = joblib.load(SHAP_EXPLAINER_PATH)
    expected_dim = len(artifact.get("feature_names") or [])
    nn_model = load_pytorch_lead_net(expected_dim) if expected_dim > 0 else None
    return artifact, explainer, nn_model


def reload_model_artifacts() -> None:
    """Clear LRU cache after online XGBoost + PyTorch retraining."""
    _load_artifacts.cache_clear()


def _normalize_lead(lead_dict: dict[str, Any]) -> dict[str, Any]:
    normalized = dict(_DEFAULTS)
    for key, val in lead_dict.items():
        if val is not None and val != "":
            normalized[key] = val

    # Coerce numeric/boolean flags cleanly
    for bool_col in ("requested_sample_or_scheme", "is_dept_head", "kol_connected", "consent_verified"):
        normalized[bool_col] = int(bool(normalized[bool_col]))
    normalized["specialty_alignment_score"] = float(np.clip(float(normalized["specialty_alignment_score"]), 0.0, 1.0))
    normalized["response_time_hours"] = float(max(0.05, float(normalized["response_time_hours"])))
    normalized["pharmacy_stockout_distance_km"] = float(max(0.05, float(normalized["pharmacy_stockout_distance_km"])))
    normalized["interaction_count"] = int(max(0, int(normalized["interaction_count"])))
    return normalized


def compute_rules_score(
    lead: dict[str, Any],
    custom_weights: dict[str, float] | None = None,
) -> float:
    """Compute transparent configurable rules score (0-100) for cold-start or manager overrides."""
    w = {**DEFAULT_RULE_WEIGHTS, **(custom_weights or {})}
    total_weight = sum(w.values()) or 100.0

    score = 0.0
    score += w["specialty_alignment"] * float(lead["specialty_alignment_score"])

    tier = lead.get("hospital_tier", "Independent")
    if tier == "Tier_1":
        score += w["hospital_tier"] * 1.0
    elif tier in ("Tier_2", "Retail_Chain"):
        score += w["hospital_tier"] * 0.65
    else:
        score += w["hospital_tier"] * 0.25

    if lead["requested_sample_or_scheme"]:
        score += w["sample_or_scheme"]

    if lead["is_dept_head"]:
        score += w["kol_status"] * 1.0
    elif lead["kol_connected"]:
        score += w["kol_status"] * 0.6

    rt = float(lead["response_time_hours"])
    if rt < 2.0:
        score += w["fast_response"] * 1.0
    elif rt <= 6.0:
        score += w["fast_response"] * 0.5

    dist = float(lead["pharmacy_stockout_distance_km"])
    if dist < 2.0:
        score += w["stockout_proximity"] * 1.0
    elif dist <= 5.0:
        score += w["stockout_proximity"] * 0.45

    interactions = int(lead["interaction_count"])
    score += w["interaction_frequency"] * min(interactions / 5.0, 1.0)

    normalized_score = (score / total_weight) * 100.0
    if not lead["consent_verified"]:
        normalized_score *= 0.55

    return round(float(np.clip(normalized_score, 0.0, 100.0)), 2)


def _format_shap_label(feature_name: str, shap_val: float, lead: dict[str, Any]) -> str:
    """Convert raw SHAP feature name + value into a human-readable attribution string."""
    points = int(round(shap_val * 28.0))
    if points == 0:
        points = 1 if shap_val > 0 else -1
    sign = f"+{points}" if points > 0 else f"{points}"

    clean = feature_name.replace("num__", "").replace("cat__", "")
    spec = str(lead.get("specialty", "Specialty")).replace("_", " ")

    if clean == "is_dept_head":
        desc = f"{spec} Dept Head" if lead["is_dept_head"] else "Non-Dept Head"
    elif clean == "kol_connected":
        desc = "KOL Network Link" if lead["kol_connected"] else "No KOL Link"
    elif clean == "pharmacy_stockout_distance_km":
        dist = float(lead["pharmacy_stockout_distance_km"])
        desc = "Pharmacy Stockout <2km" if dist < 2.0 else f"Stockout Distance ({dist:.1f}km)"
    elif clean == "response_time_hours":
        rt = float(lead["response_time_hours"])
        desc = "Fast Response (<2h)" if rt < 2.0 else "High Response Latency"
    elif clean == "requested_sample_or_scheme":
        desc = (
            "Sample/Scheme Requested"
            if lead["requested_sample_or_scheme"]
            else "No Sample/Scheme Request"
        )
    elif clean == "specialty_alignment_score":
        desc = f"{spec} Alignment"
    elif clean == "interaction_count":
        desc = f"Interaction Cadence ({lead['interaction_count']}x)"
    elif clean == "consent_verified":
        desc = "Consent Verified" if lead["consent_verified"] else "Consent Unverified"
    else:
        # One-hot categorical e.g. hospital_tier_Tier_1 -> Hospital Tier: Tier 1
        desc = clean.replace("_", " ").title()

    return f"{sign} {desc}"


def _predict_ml_prob(
    artifact: dict[str, Any],
    lead: dict[str, Any],
    nn_model: Any = None,
) -> tuple[float, float, float | None, np.ndarray]:
    feature_cols = artifact["numeric_features"] + artifact["categorical_features"]
    df_row = pd.DataFrame([{col: lead[col] for col in feature_cols}])
    X_proc = artifact["preprocessor"].transform(df_row)
    xgb_prob = float(artifact["calibrated_model"].predict_proba(X_proc)[0, 1])
    nn_prob = predict_pytorch_prob(nn_model, X_proc)
    stacked_prob = blend_ensemble_prob(xgb_prob, nn_prob)
    return stacked_prob, xgb_prob, nn_prob, X_proc


def _compute_counterfactuals(
    artifact: dict[str, Any],
    lead: dict[str, Any],
    current_ml_score: float,
    nn_model: Any = None,
) -> list[dict[str, Any]]:
    """Test single-feature perturbations to find exact actions that boost lead score."""
    candidates: list[tuple[str, dict[str, Any]]] = []

    if not lead["requested_sample_or_scheme"]:
        candidates.append(
            (
                "Deliver compliant Rx sample pack or OTC trade scheme offer",
                {"requested_sample_or_scheme": 1},
            )
        )
    if float(lead["response_time_hours"]) >= 2.0:
        candidates.append(
            (
                "Reduce first-touch response time under 2 hours",
                {"response_time_hours": 1.0},
            )
        )
    if int(lead["interaction_count"]) < 5:
        candidates.append(
            (
                "Log 2 structured follow-ups (clinical monograph / pharmacy visit)",
                {"interaction_count": int(lead["interaction_count"]) + 2},
            )
        )
    if not lead["kol_connected"] and lead.get("track_type") == "Rx":
        candidates.append(
            (
                "Link via hospital Department Head (KOL) warm introduction",
                {"kol_connected": 1},
            )
        )
    if not lead["consent_verified"]:
        candidates.append(
            (
                "Capture verified digital consent",
                {"consent_verified": 1},
            )
        )

    recommendations: list[dict[str, Any]] = []
    for action_desc, patch in candidates:
        perturbed = {**lead, **patch}
        new_prob, _, _, _ = _predict_ml_prob(artifact, perturbed, nn_model=nn_model)
        new_score = round(new_prob * 100.0, 2)
        delta = round(new_score - current_ml_score, 2)
        if delta > 0:
            recommendations.append(
                {
                    "action": action_desc,
                    "projected_ml_score": new_score,
                    "score_delta": round(delta, 2),
                    "pushes_above_80": new_score >= 80.0,
                }
            )

    recommendations.sort(key=lambda r: r["projected_ml_score"], reverse=True)
    return recommendations[:3]


def evaluate_lead(
    lead_dict: dict[str, Any],
    custom_weights: dict[str, float] | None = None,
) -> dict[str, Any]:
    """
    Evaluate a single lead with Configurable Rules Score, Stacked XGBoost + PyTorch Score,
    top 4 SHAP attributions, AI/ensemble confidence (<70% HITL flag), and counterfactuals.
    """
    artifact, explainer, nn_model = _load_artifacts()
    lead = _normalize_lead(lead_dict)

    rules_score = compute_rules_score(lead, custom_weights=custom_weights)
    ml_prob, xgb_prob, nn_prob, X_proc = _predict_ml_prob(artifact, lead, nn_model=nn_model)
    ml_score = round(ml_prob * 100.0, 2)
    xgb_score = round(xgb_prob * 100.0, 2)
    nn_score = round((nn_prob if nn_prob is not None else xgb_prob) * 100.0, 2)

    # SHAP attributions
    shap_values = explainer.shap_values(X_proc)
    if isinstance(shap_values, list):
        sv = np.asarray(shap_values[1] if len(shap_values) > 1 else shap_values[0])[0]
    else:
        sv = np.asarray(shap_values)[0]

    feature_names = artifact["feature_names"]
    top_indices = np.argsort(np.abs(sv))[::-1][:4]
    top_shap_reasons = [
        _format_shap_label(feature_names[idx], float(sv[idx]), lead)
        for idx in top_indices
    ]

    # AI Confidence: combines decision margin from 0.5, rules-vs-ML agreement, and XGB-vs-NN agreement
    margin_conf = abs(ml_prob - 0.5) * 2.0
    agreement = 1.0 - abs((rules_score / 100.0) - ml_prob)
    model_agreement = 1.0 - abs(xgb_prob - (nn_prob if nn_prob is not None else xgb_prob))
    ai_confidence = round(float(np.clip(0.55 * margin_conf + 0.45 * agreement, 0.0, 1.0)), 4)
    ensemble_confidence = round(
        float(np.clip(0.45 * margin_conf + 0.30 * agreement + 0.25 * model_agreement, 0.0, 1.0)),
        4,
    )
    requires_human_review = ai_confidence < 0.70

    counterfactuals = _compute_counterfactuals(artifact, lead, ml_score, nn_model=nn_model)

    if ml_score >= 75.0:
        priority = "Hot"
    elif ml_score >= 45.0:
        priority = "Warm"
    else:
        priority = "Cold"

    return {
        "rules_score": rules_score,
        "ml_score": ml_score,
        "xgboost_score": xgb_score,
        "neural_net_score": nn_score,
        "ensemble_confidence": ensemble_confidence,
        "ml_ensemble": "xgboost_pytorch_stacked" if nn_prob is not None else "xgboost_calibrated",
        "conversion_probability": round(ml_prob, 4),
        "priority": priority,
        "ai_confidence": ai_confidence,
        "requires_human_review": requires_human_review,
        "shap_attributions": top_shap_reasons,
        "counterfactual_recommendations": counterfactuals,
    }


def compute_kol_graph(leads_list: list[dict[str, Any]]) -> dict[str, Any]:
    """
    Build a directed institutional NetworkX graph connecting doctors within the same
    hospital and specialty, compute `kol_influence_score` (0-100), and return
    nodes/edges JSON for frontend visualization.
    """
    graph = nx.DiGraph()
    dept_heads_by_group: dict[tuple[str, str], list[str]] = {}

    for lead in leads_list:
        lid = str(lead.get("lead_id") or lead.get("id") or "")
        if not lid:
            continue
        hosp = str(lead.get("hospital_affiliation") or lead.get("organization_name") or "Independent")
        spec = str(lead.get("specialty") or "General")
        is_head = bool(lead.get("is_dept_head", 0))

        graph.add_node(
            lid,
            label=lead.get("full_name", lid),
            hospital=hosp,
            specialty=spec,
            city=lead.get("city", ""),
            is_dept_head=is_head,
            track_type=lead.get("track_type", "Rx"),
        )
        if is_head and hosp not in ("Independent", "None", ""):
            dept_heads_by_group.setdefault((hosp, spec), []).append(lid)

    # Connect Dept Heads -> specialists in the same (hospital, specialty)
    for lead in leads_list:
        lid = str(lead.get("lead_id") or lead.get("id") or "")
        if not lid:
            continue
        supervisor = str(lead.get("kol_supervisor_id") or "")
        if supervisor and supervisor in graph and supervisor != lid:
            graph.add_edge(supervisor, lid, relation="supervises", weight=1.0)
            continue

        hosp = str(lead.get("hospital_affiliation") or lead.get("organization_name") or "Independent")
        spec = str(lead.get("specialty") or "General")
        is_head = bool(lead.get("is_dept_head", 0))
        if not is_head:
            for head_id in dept_heads_by_group.get((hosp, spec), []):
                if head_id != lid:
                    graph.add_edge(head_id, lid, relation="institutional_kol", weight=0.85)

    if len(graph.nodes) == 0:
        return {"nodes": [], "edges": [], "scores_by_lead_id": {}}

    # Out-degree centrality + reversed PageRank (influence flows from KOLs outward)
    pagerank = nx.pagerank(graph.reverse(copy=True), alpha=0.85)
    max_pr = max(pagerank.values()) or 1.0

    scores_by_id: dict[str, float] = {}
    nodes_json: list[dict[str, Any]] = []
    for node_id, attrs in graph.nodes(data=True):
        out_deg = graph.out_degree(node_id)
        pr_norm = (pagerank.get(node_id, 0.0) / max_pr) * 60.0
        head_bonus = 25.0 if attrs.get("is_dept_head") else 0.0
        deg_bonus = min(out_deg * 5.0, 15.0)
        influence_score = round(float(np.clip(pr_norm + head_bonus + deg_bonus, 0.0, 100.0)), 2)
        scores_by_id[node_id] = influence_score
        nodes_json.append(
            {
                "id": node_id,
                **attrs,
                "out_degree": out_deg,
                "kol_influence_score": influence_score,
            }
        )

    edges_json = [
        {
            "source": u,
            "target": v,
            "relation": data.get("relation", "institutional_kol"),
            "weight": data.get("weight", 1.0),
        }
        for u, v, data in graph.edges(data=True)
    ]

    return {
        "nodes": nodes_json,
        "edges": edges_json,
        "scores_by_lead_id": scores_by_id,
    }


def detect_model_drift(
    recent_scores: list[float] | np.ndarray,
    baseline_scores: list[float] | np.ndarray | None = None,
    n_bins: int = 10,
) -> dict[str, Any]:
    """
    Compute Population Stability Index (PSI) between recent prediction scores
    and baseline holdout scores to flag distribution drift.
    """
    if baseline_scores is None:
        if not METADATA_PATH.exists():
            raise FileNotFoundError("model_metadata.json not found for baseline_scores.")
        meta = json.loads(METADATA_PATH.read_text(encoding="utf-8"))
        baseline_scores = meta.get("baseline_scores", [])

    recent_arr = np.asarray(recent_scores, dtype=float)
    base_arr = np.asarray(baseline_scores, dtype=float)
    if recent_arr.size == 0 or base_arr.size == 0:
        raise ValueError("Both recent_scores and baseline_scores must be non-empty.")

    bin_edges = np.linspace(0.0, 100.0, n_bins + 1)
    base_counts, _ = np.histogram(np.clip(base_arr, 0.0, 100.0), bins=bin_edges)
    recent_counts, _ = np.histogram(np.clip(recent_arr, 0.0, 100.0), bins=bin_edges)

    eps = 1e-6
    base_pct = np.maximum(base_counts / base_arr.size, eps)
    recent_pct = np.maximum(recent_counts / recent_arr.size, eps)

    psi_values = (recent_pct - base_pct) * np.log(recent_pct / base_pct)
    total_psi = round(float(np.sum(psi_values)), 4)

    if total_psi >= 0.25:
        status = "Significant_Drift"
    elif total_psi >= 0.10:
        status = "Moderate_Drift"
    else:
        status = "Normal"

    return {
        "psi": total_psi,
        "drift_status": status,
        "retraining_recommended": total_psi >= 0.25,
        "sample_size_recent": int(recent_arr.size),
        "sample_size_baseline": int(base_arr.size),
    }
