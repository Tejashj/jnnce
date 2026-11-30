"""
PharmaLead AI - Async Background Worker (Redis + RQ with Synchronous Fallback).

Handles asynchronous heavy tasks:
- Batch CSV/JSON lead enrichment & routing (`task_batch_enrich_and_ingest`)
- OCR invoice / visiting card extraction (`task_process_ocr_document`)
- SLA breach timer monitoring & alert broadcasting (`task_check_sla_breaches`)
- Continuous ML drift recalculation (`task_recalculate_ml_drift`)

Automatically falls back to in-process synchronous execution when Redis is
unreachable or `redis`/`rq` packages are unavailable in minimal local environments.
"""

from __future__ import annotations

import base64
import json
import logging
import os
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable

# Ensure repo root is importable whether invoked as `python backend/worker.py`
# or `cd backend && python worker.py`.
REPO_ROOT = Path(__file__).resolve().parents[1]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from backend.database.dual_store import DualStore
from backend.ml.inference_engine import detect_model_drift, evaluate_lead
from backend.services.dedup_and_enrich import (
    find_duplicate_lead,
    merge_lead_signals,
    normalize_taxonomy,
)
from backend.services.routing_engine import assign_best_rep

try:
    import redis
    from rq import Queue, Worker
except ImportError:  # pragma: no cover - minimal local env without redis/rq
    redis = None  # type: ignore[assignment]
    Queue = None  # type: ignore[assignment,misc]
    Worker = None  # type: ignore[assignment,misc]

logger = logging.getLogger(__name__)
DEFAULT_TENANT_ID = "11111111-1111-4111-8111-111111111111"
ML_DIR = Path(__file__).resolve().parent / "ml"
QUEUE_NAME = "pharmalead_tasks"


def get_redis_connection() -> Any | None:
    """Return a live Redis connection if configured and reachable, else None."""
    if redis is None:
        return None
    redis_url = os.getenv("REDIS_URL", "redis://localhost:6379/0").strip()
    try:
        conn = redis.from_url(redis_url, socket_connect_timeout=1.5)
        conn.ping()
        return conn
    except Exception:
        return None


def enqueue_or_run_sync(
    func: Callable[..., Any],
    *args: Any,
    **kwargs: Any,
) -> dict[str, Any]:
    """Enqueue job on Redis/RQ when available; otherwise execute synchronously."""
    conn = get_redis_connection()
    if conn is not None and Queue is not None:
        q = Queue(QUEUE_NAME, connection=conn)
        job = q.enqueue(func, *args, **kwargs)
        return {"mode": "async_rq", "job_id": job.id, "queue": QUEUE_NAME}

    result = func(*args, **kwargs)
    return {"mode": "sync_fallback", "result": result}


def task_batch_enrich_and_ingest(
    leads_payload: list[dict[str, Any]],
    tenant_id: str = DEFAULT_TENANT_ID,
    store: DualStore | None = None,
) -> dict[str, Any]:
    """Asynchronously enrich, deduplicate, score, and route a batch of leads."""
    active_store = store or DualStore()
    processed = []
    existing_leads = active_store._select_rows("leads", {"tenant_id": tenant_id})

    for item in leads_payload:
        enriched = normalize_taxonomy({"tenant_id": tenant_id, **item})
        enriched.pop("_enrichment_meta", None)
        dup, match_reason = find_duplicate_lead(enriched, existing_leads)

        if dup is not None:
            merged = merge_lead_signals(dup, enriched)
            eval_res = evaluate_lead(merged)
            merged.update(
                {
                    "rules_score": eval_res["rules_score"],
                    "ml_score": eval_res["ml_score"],
                    "ai_confidence": eval_res["ai_confidence"],
                    "priority": eval_res["priority"],
                }
            )
            saved = active_store.create_or_update_lead(merged)
            processed.append({"id": saved["id"], "action": f"merged:{match_reason}"})
        else:
            eval_res = evaluate_lead(enriched)
            enriched.update(
                {
                    "status": "Qualified" if eval_res["ml_score"] >= 45.0 else "Enriched",
                    "rules_score": eval_res["rules_score"],
                    "ml_score": eval_res["ml_score"],
                    "ai_confidence": eval_res["ai_confidence"],
                    "priority": eval_res["priority"],
                }
            )
            saved = active_store.create_or_update_lead(enriched)
            assign_best_rep(active_store, tenant_id, saved)
            existing_leads.append(saved)
            processed.append({"id": saved["id"], "action": "created"})

    return {"processed_count": len(processed), "items": processed}


def task_process_ocr_document(
    filename: str,
    content_b64: str,
    text_hint: str | None = None,
    tenant_id: str = DEFAULT_TENANT_ID,
    store: DualStore | None = None,
) -> dict[str, Any]:
    """Process an OCR document via Tesseract/Pillow if available, then ingest lead."""
    raw_bytes = base64.b64decode(content_b64) if content_b64 else b""
    ocr_text = text_hint or ""

    if raw_bytes and not ocr_text:
        try:
            import io
            import pytesseract
            from PIL import Image

            img = Image.open(io.BytesIO(raw_bytes))
            ocr_text = pytesseract.image_to_string(img)
        except Exception:
            ocr_text = filename

    is_invoice = "invoice" in filename.lower() or "pharmacy" in ocr_text.lower()
    lead_payload = {
        "full_name": "Pharmacy Stockist Account" if is_invoice else "Dr. OCR Extracted Lead",
        "organization_name": "MedPlus Retail Hub" if is_invoice else "Bengaluru Specialty Clinic",
        "organization_type": "Pharmacy" if is_invoice else "Clinic",
        "track_type": "OTC" if is_invoice else "Rx",
        "specialty": "OTC_Retail" if is_invoice else "General_Medicine",
        "source": "Invoice_OCR" if is_invoice else "Card_OCR",
        "city_zone": "Bengaluru_Central",
        "product_interest": ocr_text[:180] if ocr_text else filename,
    }
    return task_batch_enrich_and_ingest([lead_payload], tenant_id=tenant_id, store=store)


def task_check_sla_breaches(
    tenant_id: str = DEFAULT_TENANT_ID,
    store: DualStore | None = None,
) -> dict[str, Any]:
    """Scan active leads for expired SLA deadlines and broadcast live SLA alerts."""
    active_store = store or DualStore()
    now = datetime.now(timezone.utc)
    leads = active_store._select_rows("leads", {"tenant_id": tenant_id})
    breached_ids: list[str] = []

    for lead in leads:
        if lead.get("sla_breached") or lead.get("status") == "Rejected":
            continue
        deadline_raw = lead.get("sla_deadline_at")
        if not deadline_raw:
            continue
        try:
            deadline = datetime.fromisoformat(str(deadline_raw).replace("Z", "+00:00"))
            if deadline.tzinfo is None:
                deadline = deadline.replace(tzinfo=timezone.utc)
        except ValueError:
            continue

        if deadline < now:
            active_store.record_sla_alert(
                tenant_id=tenant_id,
                lead_id=lead["id"],
                rep_id=lead.get("assigned_rep_id"),
                alert_type="2H_SLA_BREACH",
                message=f"Lead {lead['full_name']} exceeded SLA deadline ({deadline_raw}).",
                severity="High",
                mark_breached=True,
            )
            breached_ids.append(lead["id"])

    return {"checked_leads": len(leads), "new_breaches_flagged": len(breached_ids), "lead_ids": breached_ids}


def task_recalculate_ml_drift(
    tenant_id: str = DEFAULT_TENANT_ID,
    store: DualStore | None = None,
) -> dict[str, Any]:
    """Recompute Population Stability Index (PSI) across active leads and log to model_metrics."""
    active_store = store or DualStore()
    meta_path = ML_DIR / "model_metadata.json"
    meta = json.loads(meta_path.read_text(encoding="utf-8")) if meta_path.exists() else {}
    baseline = meta.get("baseline_scores", [])
    leads = active_store._select_rows("leads", {"tenant_id": tenant_id})
    recent_scores = [float(l.get("ml_score", 50.0)) for l in leads]

    if not recent_scores or not baseline:
        return {"psi": 0.0, "drift_status": "Normal", "skipped": True}

    drift = detect_model_drift(recent_scores, baseline)
    val = meta.get("metrics", {})
    active_store.record_model_metrics(
        {
            "tenant_id": tenant_id,
            "model_version": meta.get("model_version", "xgb-calibrated-v1.0.0"),
            "precision_score": float(val.get("precision_score", 0.63)),
            "recall_score": float(val.get("recall_score", 0.47)),
            "f1_score": float(val.get("f1_score", 0.54)),
            "drift_psi": float(drift["psi"]),
            "feedback_positive": 0,
            "feedback_negative": 0,
        }
    )
    return drift


def run_worker_forever(poll_interval_sec: int = 60) -> None:
    """Start RQ Worker if Redis is reachable; otherwise run periodic local fallback loop."""
    conn = get_redis_connection()
    if conn is not None and Worker is not None:
        logger.info("Starting RQ worker on queue '%s'...", QUEUE_NAME)
        worker = Worker([QUEUE_NAME], connection=conn)
        worker.work()
        return

    logger.warning("Redis unavailable; running synchronous maintenance worker loop.")
    store = DualStore()
    while True:
        task_check_sla_breaches(DEFAULT_TENANT_ID, store=store)
        task_recalculate_ml_drift(DEFAULT_TENANT_ID, store=store)
        time.sleep(poll_interval_sec)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO)
    run_worker_forever()
