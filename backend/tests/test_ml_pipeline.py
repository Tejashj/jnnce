"""End-to-end tests for PharmaLead AI ML training, inference, KOL graph, and drift."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

import numpy as np
import pandas as pd

from backend.ml.inference_engine import (
    compute_kol_graph,
    detect_model_drift,
    evaluate_lead,
)

ML_DIR = Path(__file__).resolve().parents[1] / "ml"


class TestMLPipeline(unittest.TestCase):
    def test_generated_dataset_and_reps(self) -> None:
        df = pd.read_csv(ML_DIR / "pharma_leads_training.csv")
        self.assertEqual(len(df), 2500)
        self.assertTrue({"Rx", "OTC"}.issubset(set(df["track_type"].unique())))
        self.assertTrue(
            {"Bengaluru", "Mysuru", "Mangaluru", "Hubballi"}.issubset(set(df["city"].unique()))
        )

        reps = json.loads((ML_DIR / "seed_reps.json").read_text(encoding="utf-8"))
        self.assertEqual(len(reps), 20)
        self.assertTrue({"MR_Rx", "Trade_OTC"}.issubset({r["role_type"] for r in reps}))

    def test_model_artifacts_and_metadata(self) -> None:
        self.assertTrue((ML_DIR / "lead_scoring_model.joblib").is_file())
        self.assertTrue((ML_DIR / "shap_explainer.joblib").is_file())
        meta = json.loads((ML_DIR / "model_metadata.json").read_text(encoding="utf-8"))
        metrics = meta["metrics"]
        self.assertGreater(metrics["roc_auc"], 0.70)
        self.assertGreater(metrics["f1_score"], 0.50)
        self.assertLess(metrics["brier_score"], 0.25)

    def test_evaluate_lead_with_shap_and_counterfactuals(self) -> None:
        warm_lead = {
            "track_type": "Rx",
            "organization_type": "Hospital",
            "hospital_tier": "Tier_1",
            "specialty": "Oncology",
            "city": "Bengaluru",
            "source": "Card_OCR",
            "specialty_alignment_score": 0.85,
            "requested_sample_or_scheme": 0,
            "is_dept_head": 0,
            "kol_connected": 0,
            "response_time_hours": 5.5,
            "pharmacy_stockout_distance_km": 1.2,
            "interaction_count": 1,
            "consent_verified": 1,
        }
        result = evaluate_lead(warm_lead)
        self.assertGreaterEqual(result["rules_score"], 0.0)
        self.assertLessEqual(result["rules_score"], 100.0)
        self.assertGreaterEqual(result["ml_score"], 0.0)
        self.assertLessEqual(result["ml_score"], 100.0)
        self.assertEqual(len(result["shap_attributions"]), 4)
        self.assertIsInstance(result["requires_human_review"], bool)
        self.assertGreater(len(result["counterfactual_recommendations"]), 0)

    def test_compute_kol_graph(self) -> None:
        df = pd.read_csv(ML_DIR / "pharma_leads_training.csv")
        sample_leads = df[df["track_type"] == "Rx"].head(120).to_dict(orient="records")
        kol_graph = compute_kol_graph(sample_leads)
        self.assertGreater(len(kol_graph["nodes"]), 0)
        self.assertIn("edges", kol_graph)
        self.assertEqual(len(kol_graph["scores_by_lead_id"]), len(kol_graph["nodes"]))

    def test_detect_model_drift(self) -> None:
        meta = json.loads((ML_DIR / "model_metadata.json").read_text(encoding="utf-8"))
        baseline = meta["baseline_scores"]

        normal = detect_model_drift(baseline, baseline)
        self.assertEqual(normal["drift_status"], "Normal")
        self.assertFalse(normal["retraining_recommended"])

        shifted = np.full(200, 95.0)
        drifted = detect_model_drift(shifted, baseline)
        self.assertEqual(drifted["drift_status"], "Significant_Drift")
        self.assertTrue(drifted["retraining_recommended"])


if __name__ == "__main__":
    unittest.main()
