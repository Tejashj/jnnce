"""
PharmaLead AI - Model Training & Calibration Pipeline.

Trains a calibrated XGBoost classifier (`CalibratedClassifierCV` + `XGBClassifier`)
on `pharma_leads_training.csv`, evaluates real holdout validation metrics (Precision,
Recall, F1, ROC-AUC, Brier Score), initializes a `shap.TreeExplainer`, and persists
artifacts to `lead_scoring_model.joblib` and `model_metadata.json`.
"""

from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import joblib
import numpy as np
import pandas as pd
import shap
from sklearn.calibration import CalibratedClassifierCV
from sklearn.compose import ColumnTransformer
from sklearn.metrics import (
    brier_score_loss,
    f1_score,
    precision_score,
    recall_score,
    roc_auc_score,
)
from sklearn.model_selection import train_test_split
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import OneHotEncoder, StandardScaler
from xgboost import XGBClassifier

ML_DIR = Path(__file__).resolve().parent
DATASET_PATH = ML_DIR / "pharma_leads_training.csv"
MODEL_PATH = ML_DIR / "lead_scoring_model.joblib"
SHAP_EXPLAINER_PATH = ML_DIR / "shap_explainer.joblib"
METADATA_PATH = ML_DIR / "model_metadata.json"

NUMERIC_FEATURES = [
    "specialty_alignment_score",
    "requested_sample_or_scheme",
    "is_dept_head",
    "kol_connected",
    "response_time_hours",
    "pharmacy_stockout_distance_km",
    "interaction_count",
    "consent_verified",
]

CATEGORICAL_FEATURES = [
    "track_type",
    "organization_type",
    "hospital_tier",
    "specialty",
    "city",
    "source",
]

ALL_FEATURES = NUMERIC_FEATURES + CATEGORICAL_FEATURES


def build_preprocessor() -> ColumnTransformer:
    return ColumnTransformer(
        transformers=[
            ("num", StandardScaler(), NUMERIC_FEATURES),
            (
                "cat",
                OneHotEncoder(handle_unknown="ignore", sparse_output=False),
                CATEGORICAL_FEATURES,
            ),
        ],
        remainder="drop",
    )


def train_and_evaluate(dataset_path: Path = DATASET_PATH) -> dict[str, Any]:
    if not dataset_path.exists():
        raise FileNotFoundError(
            f"Training dataset not found at {dataset_path}. Run generate_dataset.py first."
        )

    df = pd.read_csv(dataset_path)
    X = df[ALL_FEATURES].copy()
    y = df["converted"].astype(int).values

    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=0.20, random_state=42, stratify=y
    )

    preprocessor = build_preprocessor()
    X_train_proc = preprocessor.fit_transform(X_train)
    X_test_proc = preprocessor.transform(X_test)
    feature_names = list(preprocessor.get_feature_names_out())

    xgb_params = dict(
        n_estimators=180,
        max_depth=4,
        learning_rate=0.06,
        subsample=0.85,
        colsample_bytree=0.85,
        reg_lambda=1.5,
        eval_metric="logloss",
        random_state=42,
    )

    # Calibrated XGBoost pipeline for accurate conversion probability (0-100%)
    base_xgb = XGBClassifier(**xgb_params)
    calibrated_clf = CalibratedClassifierCV(
        estimator=base_xgb,
        method="isotonic",
        cv=5,
    )
    calibrated_clf.fit(X_train_proc, y_train)

    # Full-train XGBClassifier for SHAP TreeExplainer attributions
    xgb_for_shap = XGBClassifier(**xgb_params)
    xgb_for_shap.fit(X_train_proc, y_train)
    explainer = shap.TreeExplainer(xgb_for_shap)

    # Evaluate on 20% stratified holdout test set
    y_prob = calibrated_clf.predict_proba(X_test_proc)[:, 1]
    y_pred = (y_prob >= 0.50).astype(int)

    precision = float(precision_score(y_test, y_pred, zero_division=0))
    recall = float(recall_score(y_test, y_pred, zero_division=0))
    f1 = float(f1_score(y_test, y_pred, zero_division=0))
    roc_auc = float(roc_auc_score(y_test, y_prob))
    brier = float(brier_score_loss(y_test, y_prob))

    # Build a single scikit-learn Pipeline wrapper for standard inference
    calibrated_pipeline = Pipeline(
        steps=[
            ("preprocessor", preprocessor),
            ("classifier", calibrated_clf),
        ]
    )

    artifact = {
        "pipeline": calibrated_pipeline,
        "preprocessor": preprocessor,
        "calibrated_model": calibrated_clf,
        "xgb_model": xgb_for_shap,
        "feature_names": feature_names,
        "numeric_features": NUMERIC_FEATURES,
        "categorical_features": CATEGORICAL_FEATURES,
    }
    joblib.dump(artifact, MODEL_PATH)
    joblib.dump(explainer, SHAP_EXPLAINER_PATH)

    metadata = {
        "model_version": "xgb-calibrated-v1.0.0",
        "trained_at": datetime.now(timezone.utc).isoformat(),
        "dataset_rows": int(len(df)),
        "train_rows": int(len(X_train)),
        "test_rows": int(len(X_test)),
        "positive_rate": round(float(y.mean()), 4),
        "metrics": {
            "precision_score": round(precision, 4),
            "recall_score": round(recall, 4),
            "f1_score": round(f1, 4),
            "roc_auc": round(roc_auc, 4),
            "brier_score": round(brier, 4),
        },
        "baseline_scores": [round(float(p * 100.0), 2) for p in y_prob],
    }
    METADATA_PATH.write_text(json.dumps(metadata, indent=2), encoding="utf-8")

    print(f"Saved calibrated model pipeline -> {MODEL_PATH}")
    print(f"Saved SHAP TreeExplainer -> {SHAP_EXPLAINER_PATH}")
    print(f"Saved validation metadata -> {METADATA_PATH}")
    print("Holdout Test Metrics:", json.dumps(metadata["metrics"], indent=2))
    return metadata


if __name__ == "__main__":
    train_and_evaluate()
