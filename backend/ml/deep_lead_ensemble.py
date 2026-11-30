"""
PharmaLead AI - PyTorch + XGBoost Stacked Lead Conversion Ensemble.

Combines:
1. `LeadConversionNet` (PyTorch MLP with LayerNorm + SiLU + Dropout) saved as `deep_lead_net.pt`.
2. Stacked conversion probability blending XGBoost (`0.65`) and PyTorch (`0.35`).
3. Live `retrain_stacked_ensemble(...)` triggered via `POST /api/ml/retrain` using base data +
   real organization feedback and closed lead outcomes (`Closed_Won` / `Closed_Lost`).
"""

from __future__ import annotations

from datetime import datetime, timezone
import json
from pathlib import Path
from typing import Any

import joblib
import numpy as np
import pandas as pd
import shap
from sklearn.calibration import CalibratedClassifierCV
from sklearn.metrics import (
    brier_score_loss,
    f1_score,
    precision_score,
    recall_score,
    roc_auc_score,
)
from sklearn.model_selection import train_test_split
from sklearn.pipeline import Pipeline
import torch
import torch.nn as nn
from torch.utils.data import DataLoader, TensorDataset
from xgboost import XGBClassifier

ML_DIR = Path(__file__).resolve().parent
DATASET_PATH = ML_DIR / "pharma_leads_training.csv"
MODEL_PATH = ML_DIR / "lead_scoring_model.joblib"
SHAP_EXPLAINER_PATH = ML_DIR / "shap_explainer.joblib"
DEEP_NET_PATH = ML_DIR / "deep_lead_net.pt"
METADATA_PATH = ML_DIR / "model_metadata.json"

XGB_WEIGHT = 0.65
PYTORCH_WEIGHT = 0.35


class LeadConversionNet(nn.Module):
    """Deep tabular neural classifier with LayerNorm, SiLU activations, and Dropout."""

    def __init__(self, input_dim: int, hidden_dim: int = 64, dropout: float = 0.15) -> None:
        super().__init__()
        self.net = nn.Sequential(
            nn.Linear(input_dim, hidden_dim),
            nn.LayerNorm(hidden_dim),
            nn.SiLU(),
            nn.Dropout(dropout),
            nn.Linear(hidden_dim, hidden_dim // 2),
            nn.LayerNorm(hidden_dim // 2),
            nn.SiLU(),
            nn.Dropout(dropout * 0.65),
            nn.Linear(hidden_dim // 2, 1),
        )

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.net(x).squeeze(-1)


def train_pytorch_lead_net(
    X_train: np.ndarray,
    y_train: np.ndarray,
    X_val: np.ndarray | None = None,
    y_val: np.ndarray | None = None,
    feature_names: list[str] | None = None,
    epochs: int = 24,
    lr: float = 2e-3,
    save_path: Path = DEEP_NET_PATH,
) -> tuple[LeadConversionNet, dict[str, Any]]:
    """Train `LeadConversionNet` on preprocessed tabular lead features and persist `deep_lead_net.pt`."""
    torch.manual_seed(42)
    input_dim = int(X_train.shape[1])
    model = LeadConversionNet(input_dim=input_dim)
    optimizer = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=1e-4)
    criterion = nn.BCEWithLogitsLoss()

    X_t = torch.tensor(np.asarray(X_train, dtype=np.float32))
    y_t = torch.tensor(np.asarray(y_train, dtype=np.float32))
    loader = DataLoader(TensorDataset(X_t, y_t), batch_size=min(64, max(8, len(X_train))), shuffle=True)

    model.train()
    last_loss = 0.0
    for _ in range(epochs):
        for bx, by in loader:
            optimizer.zero_grad()
            logits = model(bx)
            loss = criterion(logits, by)
            loss.backward()
            optimizer.step()
            last_loss = float(loss.item())

    model.eval()
    val_auc = None
    if X_val is not None and y_val is not None and len(np.unique(y_val)) > 1:
        with torch.no_grad():
            probs = torch.sigmoid(model(torch.tensor(np.asarray(X_val, dtype=np.float32)))).cpu().numpy()
        val_auc = round(float(roc_auc_score(y_val, probs)), 4)

    checkpoint = {
        "state_dict": model.state_dict(),
        "input_dim": input_dim,
        "feature_names": feature_names or [],
        "final_loss": round(last_loss, 5),
        "val_roc_auc": val_auc,
        "trained_at": datetime.now(timezone.utc).isoformat(),
    }
    save_path.parent.mkdir(parents=True, exist_ok=True)
    torch.save(checkpoint, save_path)
    return model, checkpoint


def load_pytorch_lead_net(
    expected_dim: int,
    checkpoint_path: Path = DEEP_NET_PATH,
) -> LeadConversionNet | None:
    """Load persisted PyTorch `LeadConversionNet` when dimensions match."""
    if not checkpoint_path.exists():
        return None
    try:
        ckpt = torch.load(checkpoint_path, map_location="cpu", weights_only=False)
        if int(ckpt.get("input_dim", -1)) != expected_dim:
            return None
        model = LeadConversionNet(input_dim=expected_dim)
        model.load_state_dict(ckpt["state_dict"])
        model.eval()
        return model
    except Exception:
        return None


@torch.no_grad()
def predict_pytorch_prob(model: LeadConversionNet | None, X_proc: np.ndarray) -> float | None:
    """Run forward inference through `LeadConversionNet` for one preprocessed feature row."""
    if model is None:
        return None
    model.eval()
    t = torch.tensor(np.asarray(X_proc, dtype=np.float32))
    prob = float(torch.sigmoid(model(t)).reshape(-1)[0].item())
    return float(np.clip(prob, 0.0, 1.0))


def blend_ensemble_prob(xgb_prob: float, nn_prob: float | None) -> float:
    """Stack calibrated XGBoost and PyTorch neural probabilities."""
    if nn_prob is None:
        return float(np.clip(xgb_prob, 0.0, 1.0))
    return float(np.clip(XGB_WEIGHT * xgb_prob + PYTORCH_WEIGHT * nn_prob, 0.0, 1.0))


def retrain_stacked_ensemble(
    extra_rows: list[dict[str, Any]] | None = None,
    dataset_path: Path = DATASET_PATH,
) -> dict[str, Any]:
    """
    Retrain both calibrated XGBoost and PyTorch `LeadConversionNet` using base dataset
    augmented with real organization feedback & closed lead outcomes.
    """
    from backend.ml.train_models import (
        ALL_FEATURES,
        CATEGORICAL_FEATURES,
        NUMERIC_FEATURES,
        build_preprocessor,
    )

    if not dataset_path.exists():
        raise FileNotFoundError(f"Base dataset not found at {dataset_path}")

    base_df = pd.read_csv(dataset_path)
    extra_count = len(extra_rows or [])
    if extra_rows:
        extra_df = pd.DataFrame(extra_rows)
        for col in ALL_FEATURES:
            if col not in extra_df.columns:
                extra_df[col] = base_df[col].iloc[0]
        if "converted" not in extra_df.columns:
            extra_df["converted"] = 1
        combined_df = pd.concat([base_df[ALL_FEATURES + ["converted"]], extra_df[ALL_FEATURES + ["converted"]]], ignore_index=True)
    else:
        combined_df = base_df[ALL_FEATURES + ["converted"]].copy()

    X = combined_df[ALL_FEATURES].copy()
    y = combined_df["converted"].astype(int).values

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
    calibrated_clf = CalibratedClassifierCV(
        estimator=XGBClassifier(**xgb_params),
        method="isotonic",
        cv=5,
    )
    calibrated_clf.fit(X_train_proc, y_train)

    xgb_for_shap = XGBClassifier(**xgb_params)
    xgb_for_shap.fit(X_train_proc, y_train)
    explainer = shap.TreeExplainer(xgb_for_shap)

    nn_model, nn_ckpt = train_pytorch_lead_net(
        X_train=X_train_proc,
        y_train=y_train,
        X_val=X_test_proc,
        y_val=y_test,
        feature_names=feature_names,
    )

    xgb_probs = calibrated_clf.predict_proba(X_test_proc)[:, 1]
    with torch.no_grad():
        nn_probs = torch.sigmoid(
            nn_model(torch.tensor(np.asarray(X_test_proc, dtype=np.float32)))
        ).cpu().numpy()

    stacked_probs = XGB_WEIGHT * xgb_probs + PYTORCH_WEIGHT * nn_probs
    y_pred = (stacked_probs >= 0.50).astype(int)

    precision = round(float(precision_score(y_test, y_pred, zero_division=0)), 4)
    recall = round(float(recall_score(y_test, y_pred, zero_division=0)), 4)
    f1 = round(float(f1_score(y_test, y_pred, zero_division=0)), 4)
    roc_auc = round(float(roc_auc_score(y_test, stacked_probs)), 4)
    brier = round(float(brier_score_loss(y_test, stacked_probs)), 4)

    calibrated_pipeline = Pipeline(
        steps=[("preprocessor", preprocessor), ("classifier", calibrated_clf)]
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
        "model_version": "xgb-pytorch-stacked-v2.0.0",
        "ml_ensemble": "xgboost_pytorch_stacked",
        "trained_at": datetime.now(timezone.utc).isoformat(),
        "dataset_rows": int(len(combined_df)),
        "org_feedback_rows_used": extra_count,
        "train_rows": int(len(X_train)),
        "test_rows": int(len(X_test)),
        "positive_rate": round(float(y.mean()), 4),
        "metrics": {
            "precision_score": precision,
            "recall_score": recall,
            "f1_score": f1,
            "roc_auc": roc_auc,
            "brier_score": brier,
            "pytorch_val_roc_auc": nn_ckpt.get("val_roc_auc"),
        },
        "baseline_scores": [round(float(p * 100.0), 2) for p in stacked_probs[:150]],
    }
    METADATA_PATH.write_text(json.dumps(metadata, indent=2), encoding="utf-8")

    return {
        "retrained": True,
        "model_version": metadata["model_version"],
        "ml_ensemble": metadata["ml_ensemble"],
        "sample_count": int(len(combined_df)),
        "org_feedback_rows_used": extra_count,
        "roc_auc": roc_auc,
        "brier_score": brier,
        "metrics": metadata["metrics"],
    }
