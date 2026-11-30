"""
PharmaLead AI - Medicine Batch Stock, Cold-Chain Storage & Shelf-Life Predictive Ledger.

Tracks batch inventory per organization (`org_id`), calculates days until expiry,
remaining shelf-life percentage, predicted stockout days, and recommends
First-Expired, First-Out (FEFO) redistribution actions.
"""

from __future__ import annotations

import uuid
from datetime import date, datetime, timezone
from typing import Any

from backend.database.dual_store import DualStore
from backend.ml.temporal_inventory import forecast_batch_depletion


def _parse_date(raw: str) -> date:
    clean = str(raw).strip()[:10]
    return date.fromisoformat(clean)


def analyze_batch(
    batch: dict[str, Any],
    reference_date: date | None = None,
) -> dict[str, Any]:
    """Compute shelf-life, expiry, and burn-rate stockout predictions for a batch."""
    today = reference_date or datetime.now(timezone.utc).date()
    mfg_date = _parse_date(batch["manufactured_date"])
    exp_date = _parse_date(batch["expiry_date"])

    days_until_expiry = (exp_date - today).days
    total_shelf_life_days = max(1, (exp_date - mfg_date).days)
    max_storage_days = max(1, int(batch.get("max_storage_days") or total_shelf_life_days))
    shelf_life_remaining_pct = round(
        max(0.0, min(100.0, (days_until_expiry / total_shelf_life_days) * 100.0)),
        1,
    )

    stock_qty = max(0, int(batch.get("stock_quantity", 0)))
    burn_rate = float(batch.get("daily_burn_rate") or 0.0)
    storage_cond = str(batch.get("storage_condition") or "Room Temp <25C")
    gru_forecast = forecast_batch_depletion(
        stock_quantity=stock_qty,
        daily_burn_rate=burn_rate,
        days_until_expiry=days_until_expiry,
        total_shelf_life_days=total_shelf_life_days,
        storage_condition=storage_cond,
    )
    predicted_stockout_days = float(gru_forecast["predicted_stockout_days"])
    recommended_reorder_units = int(gru_forecast["recommended_reorder_units"])

    flags: list[str] = []
    if days_until_expiry <= 0:
        flags.append("EXPIRED_BLOCKED")
    elif days_until_expiry < 60:
        flags.append("EXPIRING_SOON")

    if stock_qty <= 20 or (burn_rate > 0 and predicted_stockout_days <= 14.0):
        flags.append("LOW_STOCK")

    primary_status = flags[0] if flags else "HEALTHY"

    if "EXPIRED_BLOCKED" in flags:
        action = f"BLOCK & QUARANTINE: Expired {abs(days_until_expiry)}d ago. Halt dispatch under CDSCO rules."
    elif "EXPIRING_SOON" in flags:
        action = (
            f"FEFO PRIORITY DISPATCH: Expires in {days_until_expiry}d "
            f"({storage_cond}). Redistribute to high-burn territories immediately."
        )
    elif "LOW_STOCK" in flags:
        action = (
            f"REPLENISH BATCH: Only {stock_qty} units left (~{predicted_stockout_days}d cover; reorder ~{recommended_reorder_units} units)."
        )
    elif total_shelf_life_days > max_storage_days:
        action = (
            f"STORAGE CAP WATCH: Observe max {max_storage_days}d shelf limit for '{storage_cond}'."
        )
    else:
        action = f"HEALTHY BUFFER: {days_until_expiry}d shelf life remaining; ~{predicted_stockout_days}d stock cover."

    return {
        **batch,
        "days_until_expiry": days_until_expiry,
        "total_shelf_life_days": total_shelf_life_days,
        "shelf_life_remaining_pct": shelf_life_remaining_pct,
        "predicted_stockout_days": predicted_stockout_days,
        "recommended_reorder_units": recommended_reorder_units,
        "forecast_model": gru_forecast["forecast_model"],
        "status_flags": flags,
        "batch_status": primary_status,
        "dispatch_allowed": "EXPIRED_BLOCKED" not in flags and stock_qty > 0,
        "recommended_fefo_action": action,
    }


def create_medicine_batch(
    store: DualStore,
    org_id: str,
    tenant_id: str,
    payload: dict[str, Any],
) -> dict[str, Any]:
    """Register a medicine batch and broadcast real-time expiry alerts when critical."""
    batch_id = str(
        payload.get("batch_id")
        or uuid.uuid5(uuid.NAMESPACE_DNS, f"{org_id}:{payload['product_code']}:{payload['batch_number']}")
    )
    saved = store.upsert_medicine_batch(
        {
            "batch_id": batch_id,
            "tenant_id": tenant_id,
            "org_id": org_id,
            "product_code": str(payload["product_code"]).strip(),
            "batch_number": str(payload["batch_number"]).strip(),
            "stock_quantity": int(payload["stock_quantity"]),
            "storage_condition": str(payload.get("storage_condition") or "Room Temp <25C"),
            "max_storage_days": int(payload.get("max_storage_days") or 730),
            "manufactured_date": _parse_date(str(payload["manufactured_date"])).isoformat(),
            "expiry_date": _parse_date(str(payload["expiry_date"])).isoformat(),
            "daily_burn_rate": float(payload.get("daily_burn_rate", 1.0)),
        }
    )
    analyzed = analyze_batch(saved)

    if analyzed["batch_status"] in ("EXPIRED_BLOCKED", "EXPIRING_SOON"):
        alert_id = f"batch_{saved['batch_id']}"
        store._mirror_to_firestore(
            DualStore.FIRESTORE_LIVE_ALERTS,
            alert_id,
            {
                "alert_id": alert_id,
                "alert_category": "BATCH_EXPIRY_ALERT",
                "tenant_id": tenant_id,
                "org_id": org_id,
                "batch_id": saved["batch_id"],
                "product_code": saved["product_code"],
                "batch_number": saved["batch_number"],
                "severity": "Critical" if analyzed["batch_status"] == "EXPIRED_BLOCKED" else "High",
                "message": analyzed["recommended_fefo_action"],
                "created_at": datetime.now(timezone.utc).isoformat(),
            },
        )
    return analyzed


def get_inventory_status(
    store: DualStore,
    org_id: str,
    product_code: str | None = None,
    reference_date: date | None = None,
) -> dict[str, Any]:
    """Return FEFO-sorted batch predictions and org-scoped summary telemetry."""
    filters: dict[str, Any] = {"org_id": org_id}
    if product_code:
        filters["product_code"] = product_code

    raw_batches = store._select_rows("medicine_batches", filters)
    analyzed = [analyze_batch(b, reference_date=reference_date) for b in raw_batches]
    # First-Expired, First-Out (FEFO) order
    analyzed.sort(key=lambda b: (b["days_until_expiry"], -int(b.get("stock_quantity", 0))))

    for idx, item in enumerate(analyzed, start=1):
        item["fefo_priority_rank"] = idx

    return {
        "org_id": org_id,
        "count": len(analyzed),
        "summary": {
            "total_batches": len(analyzed),
            "total_units": sum(int(b.get("stock_quantity", 0)) for b in analyzed),
            "expiring_soon_count": sum(1 for b in analyzed if "EXPIRING_SOON" in b["status_flags"]),
            "expired_blocked_count": sum(1 for b in analyzed if "EXPIRED_BLOCKED" in b["status_flags"]),
            "low_stock_count": sum(1 for b in analyzed if "LOW_STOCK" in b["status_flags"]),
        },
        "batches": analyzed,
    }
