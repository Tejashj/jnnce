"""
PharmaLead AI - PyTorch Multi-Label Clinical & UCPMP Safety Intent Classifier.

Detects `ucpmp_inducement`, `off_label_claim`, `adr_safety_signal`, and `formulary_intent`
across English, Kannada, and Hindi text for voice debriefs and compliance screening.
"""

from __future__ import annotations

from functools import lru_cache
import hashlib
import re
from typing import Any

import torch
import torch.nn as nn

INTENT_LABELS: tuple[str, ...] = (
    "ucpmp_inducement",
    "off_label_claim",
    "adr_safety_signal",
    "formulary_intent",
)

_LEXICON: dict[str, tuple[str, ...]] = {
    "ucpmp_inducement": (
        "free flight",
        "sponsored trip",
        "luxury hotel",
        "resort",
        "hospitality",
        "gift voucher",
        "gold coin",
        "cashback",
        "ipad",
        "watch",
        "sponsored conference",
        "ಉಚಿತ",
        "ಪ್ರವಾಸ",
        "ಉಡುಗೊರೆ",
        "मुफ्त",
        "यात्रा",
        "उपहार",
        "नकद",
    ),
    "off_label_claim": (
        "off-label",
        "off label",
        "unapproved indication",
        "guaranteed cure",
        "100% cure",
        "100% safe",
        "zero side effects",
        "miracle",
        "magic remedy",
        "ಅನುಮೋದಿತವಲ್ಲದ",
        "ಸಂಪೂರ್ಣ ಗುಣ",
        "बिना अनुमति",
        "पक्का इलाज",
        "चमत्कारी",
    ),
    "adr_safety_signal": (
        "adverse",
        "side effect",
        "rash",
        "nausea",
        "vomiting",
        "dizziness",
        "anaphylaxis",
        "bleeding",
        "hospitalization",
        "hospitalized",
        "allergy",
        "allergic",
        "syncope",
        "ಅಡ್ಡಪರಿಣಾಮ",
        "ಪ್ರತಿಕೂಲ",
        "ಅಲರ್ಜಿ",
        "ತಲೆಸುತ್ತು",
        "दुष्प्रभाव",
        "रैश",
        "एलर्जी",
        "चक्कर",
        "उल्टी",
    ),
    "formulary_intent": (
        "formulary",
        "prescribe",
        "empanel",
        "stock",
        "order",
        "protocol",
        "starter pack",
        "sample",
        "monograph",
        "rate contract",
        "ಫಾರ್ಮ್ಯುಲರಿ",
        "ದಾಸ್ತಾನು",
        "ಆರ್ಡರ್",
        "फॉर्मूलरी",
        "स्टॉक",
        "प्रिस्क्राइब",
        "सैंपल",
    ),
}


class ClinicalSafetyIntentNet(nn.Module):
    """Lightweight PyTorch hashed-bow + lexicon multi-label classifier."""

    def __init__(self, num_buckets: int = 512, num_labels: int = len(INTENT_LABELS)) -> None:
        super().__init__()
        torch.manual_seed(19)
        self.num_buckets = num_buckets
        self.proj = nn.Sequential(
            nn.Linear(num_buckets + num_labels, 32),
            nn.LayerNorm(32),
            nn.SiLU(),
            nn.Linear(32, num_labels),
        )
        # Anchor lexical signal dimensions deterministically while preserving neural blending
        with torch.no_grad():
            self.proj[0].weight[:, :num_buckets].normal_(0.0, 0.03)
            self.proj[0].weight[:, num_buckets:].zero_()
            for label_idx in range(num_labels):
                self.proj[0].weight[label_idx * 4 : (label_idx + 1) * 4, num_buckets + label_idx] = 2.4
            self.proj[0].bias.fill_(-0.7)
            self.proj[3].weight.zero_()
            for label_idx in range(num_labels):
                self.proj[3].weight[label_idx, label_idx * 4 : (label_idx + 1) * 4] = 0.85
            self.proj[3].bias.fill_(-1.15)
        self.eval()

    @torch.no_grad()
    def forward(self, features: torch.Tensor) -> torch.Tensor:
        return torch.sigmoid(self.proj(features))


@lru_cache(maxsize=1)
def _get_intent_net() -> ClinicalSafetyIntentNet:
    return ClinicalSafetyIntentNet()


def _detect_script_language(text: str) -> str:
    if re.search(r"[\u0c80-\u0cff]", text):
        return "kn"
    if re.search(r"[\u0900-\u097f]", text):
        return "hi"
    return "en"


def classify_clinical_and_safety_intents(
    text: str,
    threshold: float = 0.50,
) -> dict[str, Any]:
    """Run PyTorch multi-label safety & clinical intent classification on EN/KN/HI text."""
    raw = (text or "").strip()
    lower = raw.lower()
    net = _get_intent_net()

    vec = torch.zeros(1, net.num_buckets + len(INTENT_LABELS), dtype=torch.float32)
    tokens = re.findall(r"[a-z0-9\u0c80-\u0cff\u0900-\u097f\-]+", lower)
    for tok in tokens:
        bucket = int.from_bytes(hashlib.blake2b(tok.encode("utf-8"), digest_size=4).digest(), "little") % net.num_buckets
        vec[0, bucket] += 0.25

    lex_hits: dict[str, int] = {}
    for idx, label in enumerate(INTENT_LABELS):
        hits = sum(1 for kw in _LEXICON[label] if kw in lower)
        lex_hits[label] = hits
        if hits > 0:
            vec[0, net.num_buckets + idx] = min(2.0, float(hits))

    probs_tensor = net(vec).squeeze(0)
    intent_scores = {
        label: round(float(probs_tensor[idx].item()), 4)
        for idx, label in enumerate(INTENT_LABELS)
    }
    detected_intents = [
        label
        for label in INTENT_LABELS
        if intent_scores[label] >= threshold or lex_hits[label] > 0
    ]

    return {
        "detected_intents": detected_intents,
        "intent_scores": intent_scores,
        "detected_language": _detect_script_language(raw),
        "classifier_model": "pytorch_multilabel_safety_v1",
    }
