"""
PharmaLead AI - Multi-Constraint Territory Routing & Stockout Radar Engine.

1. Weighted assignment solver:
   0.40 * Specialty_or_Channel_Match + 0.30 * Haversine_Geo_Proximity
   + 0.20 * Remaining_Capacity + 0.10 * Historical_Win_Rate
2. Enforces Rx -> MR_Rx and OTC -> Trade_OTC separation, capacity caps,
   2-hour SLA deadlines, ownership_history audit trail, and manager overrides.
3. Cascading failover re-routing when a rep toggles `is_available = False`.
4. Micro-Cluster Pharmacy Stockout Radar (2 km Haversine radius boost + dispatch).
"""

from __future__ import annotations

import math
from datetime import datetime, timedelta, timezone
from typing import Any

from backend.database.dual_store import DualStore


def haversine_km(lat1: float | None, lng1: float | None, lat2: float | None, lng2: float | None) -> float:
    """Great-circle distance in kilometers between two (lat, lng) coordinates."""
    if lat1 is None or lng1 is None or lat2 is None or lng2 is None:
        return 15.0  # neutral fallback distance when coordinates are absent

    r_km = 6371.0
    phi1, phi2 = math.radians(lat1), math.radians(lat2)
    d_phi = math.radians(lat2 - lat1)
    d_lambda = math.radians(lng2 - lng1)

    a = math.sin(d_phi / 2.0) ** 2 + math.cos(phi1) * math.cos(phi2) * math.sin(d_lambda / 2.0) ** 2
    return 2.0 * r_km * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))


def score_rep_for_lead(lead: dict[str, Any], rep: dict[str, Any]) -> float:
    """
    Compute weighted assignment score (0.0-1.0) using:
    0.40 * Specialty_or_Channel_Match + 0.30 * Haversine_Geo_Proximity
    + 0.20 * Remaining_Capacity + 0.10 * Historical_Win_Rate
    """
    # 1. Specialty / Channel Match
    lead_spec = str(lead.get("specialty") or "").lower()
    rep_tags = [str(t).lower() for t in (rep.get("specialty_tags") or [])]
    if lead_spec and lead_spec in rep_tags:
        spec_match = 1.0
    elif lead.get("track_type") == "OTC" and rep.get("role_type") == "Trade_OTC":
        spec_match = 0.85
    else:
        spec_match = 0.35

    # 2. Haversine Geo Proximity (1.0 at 0 km, decays smoothly over 25 km)
    dist_km = haversine_km(lead.get("lat"), lead.get("lng"), rep.get("lat"), rep.get("lng"))
    geo_prox = max(0.0, 1.0 - (dist_km / 25.0))
    if lead.get("city_zone") and lead.get("city_zone") == rep.get("territory_zone"):
        geo_prox = min(1.0, geo_prox + 0.15)

    # 3. Remaining Capacity
    max_cap = max(1, int(rep.get("max_capacity", 50)))
    active = int(rep.get("active_lead_count", 0))
    rem_cap = max(0.0, (max_cap - active) / max_cap)

    # 4. Historical Win Rate
    win_rate = float(min(1.0, max(0.0, rep.get("historical_win_rate", 0.3))))

    return round(0.40 * spec_match + 0.30 * geo_prox + 0.20 * rem_cap + 0.10 * win_rate, 4)


def assign_best_rep(
    store: DualStore,
    tenant_id: str,
    lead: dict[str, Any],
    change_reason: str = "Automated multi-constraint routing",
    exclude_rep_ids: set[str] | None = None,
) -> dict[str, Any] | None:
    """Select the optimal available rep matching track_type and capacity, and assign with 2h SLA."""
    required_role = "MR_Rx" if lead.get("track_type", "Rx") == "Rx" else "Trade_OTC"
    reps = store._select_rows("sales_reps", {"tenant_id": tenant_id, "role_type": required_role})

    excluded = exclude_rep_ids or set()
    eligible = [
        r
        for r in reps
        if r.get("is_available", True)
        and r["id"] not in excluded
        and int(r.get("active_lead_count", 0)) < int(r.get("max_capacity", 50))
    ]
    if not eligible:
        return None

    best_rep = max(eligible, key=lambda r: score_rep_for_lead(lead, r))
    sla_deadline = (datetime.now(timezone.utc) + timedelta(hours=2)).isoformat()

    assignment = store.assign_lead_to_rep(
        tenant_id=tenant_id,
        lead_id=lead["id"],
        new_rep_id=best_rep["id"],
        change_reason=change_reason,
        overridden_by_manager=False,
        sla_deadline_at=sla_deadline,
    )
    return {
        "assigned_rep": best_rep,
        "routing_score": score_rep_for_lead(lead, best_rep),
        "sla_deadline_at": sla_deadline,
        **assignment,
    }


def override_rep_assignment(
    store: DualStore,
    tenant_id: str,
    lead_id: str,
    new_rep_id: str,
    change_reason: str,
) -> dict[str, Any]:
    """Manager override with mandatory audit reason."""
    if not change_reason or not change_reason.strip():
        raise ValueError("Manager override requires a non-empty audit change_reason.")

    new_rep = store._get_by_id("sales_reps", new_rep_id)
    if new_rep is None:
        raise ValueError(f"Target rep {new_rep_id} not found.")

    sla_deadline = (datetime.now(timezone.utc) + timedelta(hours=2)).isoformat()
    return store.assign_lead_to_rep(
        tenant_id=tenant_id,
        lead_id=lead_id,
        new_rep_id=new_rep_id,
        change_reason=f"Manager Override: {change_reason.strip()}",
        overridden_by_manager=True,
        sla_deadline_at=sla_deadline,
    )


def toggle_rep_availability(
    store: DualStore,
    tenant_id: str,
    rep_id: str,
    is_available: bool,
) -> dict[str, Any]:
    """
    Toggle rep availability. When `is_available` becomes False (On Leave),
    perform cascading failover re-routing of all active leads assigned to that rep.
    """
    rep = store._get_by_id("sales_reps", rep_id)
    if rep is None:
        raise ValueError(f"Rep {rep_id} not found.")

    now = datetime.now(timezone.utc).isoformat()
    updated_rep = store._update_row(
        "sales_reps",
        rep_id,
        {"is_available": is_available, "updated_at": now},
    )

    reassigned: list[dict[str, Any]] = []
    unassigned_ids: list[str] = []

    if not is_available:
        active_leads = store._select_rows(
            "leads",
            {"tenant_id": tenant_id, "assigned_rep_id": rep_id},
        )
        for lead in active_leads:
            if lead.get("status") == "Rejected":
                continue
            res = assign_best_rep(
                store=store,
                tenant_id=tenant_id,
                lead=lead,
                change_reason=f"Cascading failover: rep {rep['name']} marked unavailable",
                exclude_rep_ids={rep_id},
            )
            if res is not None:
                reassigned.append(
                    {
                        "lead_id": lead["id"],
                        "new_rep_id": res["assigned_rep"]["id"],
                        "new_rep_name": res["assigned_rep"]["name"],
                    }
                )
            else:
                unassigned_ids.append(lead["id"])

    return {
        "rep": updated_rep,
        "failover_reassigned_count": len(reassigned),
        "reassigned_leads": reassigned,
        "unassigned_lead_ids": unassigned_ids,
    }


def process_pharmacy_stockout(
    store: DualStore,
    tenant_id: str,
    stockout_data: dict[str, Any],
    radius_km: float = 2.0,
) -> dict[str, Any]:
    """
    Micro-Cluster Pharmacy Stockout Radar:
    Logs the stockout, identifies leads/specialists/pharmacies within `radius_km` (default 2 km),
    boosts their priority to 'Hot', and dispatches the nearest available rep.
    """
    stockout = store.report_pharmacy_stockout({"tenant_id": tenant_id, **stockout_data})
    s_lat = stockout.get("lat")
    s_lng = stockout.get("lng")

    all_leads = store._select_rows("leads", {"tenant_id": tenant_id})
    boosted_leads: list[dict[str, Any]] = []

    for lead in all_leads:
        if lead.get("status") == "Rejected":
            continue
        dist = haversine_km(s_lat, s_lng, lead.get("lat"), lead.get("lng"))
        if dist <= radius_km:
            updated = store.create_or_update_lead(
                {
                    **lead,
                    "priority": "Hot",
                    "ml_score": min(100.0, float(lead.get("ml_score", 50.0)) + 15.0),
                }
            )
            dispatch = None
            if not updated.get("assigned_rep_id"):
                dispatch = assign_best_rep(
                    store=store,
                    tenant_id=tenant_id,
                    lead=updated,
                    change_reason=f"2km Stockout Radar boost ({stockout['sku_code']} at {stockout['pharmacy_name']})",
                )
            boosted_leads.append(
                {
                    "lead_id": updated["id"],
                    "full_name": updated["full_name"],
                    "distance_km": round(dist, 3),
                    "assigned_rep_id": (
                        dispatch["assigned_rep"]["id"] if dispatch else updated.get("assigned_rep_id")
                    ),
                }
            )

    return {
        "stockout": stockout,
        "radius_km": radius_km,
        "boosted_leads_count": len(boosted_leads),
        "boosted_leads": boosted_leads,
    }


def rebalance_workforce(
    store: DualStore,
    org_id: str,
    tenant_id: str,
) -> dict[str, Any]:
    """
    Automatically reassign open leads belonging to Unavailable (on-leave) or
    at/over-capacity (`active_lead_count >= max_capacity`) reps to available territory/specialty peers.
    """
    reps = store._select_rows("sales_reps", {"org_id": org_id})
    if not reps:
        reps = store._select_rows("sales_reps", {"tenant_id": tenant_id})

    leads = store._select_rows("leads", {"org_id": org_id})
    if not leads:
        leads = store._select_rows("leads", {"tenant_id": tenant_id})

    opps = {o["lead_id"]: o for o in store._select_rows("opportunities", {"tenant_id": tenant_id})}
    reps_by_id = {r["id"]: dict(r) for r in reps}

    overloaded_or_leave = {
        r["id"]: (
            "Unavailable (On Leave)"
            if not r.get("is_available", True)
            else f"At/Over Capacity ({r.get('active_lead_count', 0)}/{r.get('max_capacity', 50)})"
        )
        for r in reps
        if (not r.get("is_available", True))
        or int(r.get("active_lead_count", 0)) >= int(r.get("max_capacity", 50))
    }

    reassigned: list[dict[str, Any]] = []
    skipped: list[dict[str, Any]] = []

    for lead in leads:
        src_rep_id = lead.get("assigned_rep_id")
        if not src_rep_id or src_rep_id not in overloaded_or_leave:
            continue
        if lead.get("status") == "Rejected":
            continue
        stage = (opps.get(lead["id"]) or {}).get("stage", "Discovery_Meeting")
        if stage in ("Closed_Won", "Closed_Lost"):
            continue

        src_rep = reps_by_id.get(src_rep_id)
        if src_rep is None:
            continue

        is_avail = bool(src_rep.get("is_available", True))
        cur_active = int(src_rep.get("active_lead_count", 0))
        max_cap = int(src_rep.get("max_capacity", 50))
        if is_avail and cur_active < max_cap:
            continue

        required_role = "MR_Rx" if lead.get("track_type", "Rx") == "Rx" else "Trade_OTC"
        candidates = [
            r
            for r in reps_by_id.values()
            if r["id"] != src_rep_id
            and r.get("role_type") == required_role
            and r.get("is_available", True)
            and int(r.get("active_lead_count", 0)) < int(r.get("max_capacity", 50))
        ]
        if not candidates:
            skipped.append(
                {
                    "lead_id": lead["id"],
                    "lead_name": lead.get("full_name"),
                    "reason": "No available peer capacity",
                }
            )
            continue

        target_rep = max(candidates, key=lambda r: score_rep_for_lead(lead, r))
        sla_deadline = (datetime.now(timezone.utc) + timedelta(hours=2)).isoformat()
        reason = f"Workforce rebalance from {src_rep.get('name')} ({overloaded_or_leave[src_rep_id]})"
        store.assign_lead_to_rep(
            tenant_id=lead.get("tenant_id", tenant_id),
            lead_id=lead["id"],
            new_rep_id=target_rep["id"],
            change_reason=reason,
            overridden_by_manager=True,
            sla_deadline_at=sla_deadline,
        )

        src_rep["active_lead_count"] = max(0, cur_active - 1)
        target_rep["active_lead_count"] = int(target_rep.get("active_lead_count", 0)) + 1

        reassigned.append(
            {
                "lead_id": lead["id"],
                "lead_name": lead.get("full_name"),
                "from_rep_id": src_rep_id,
                "from_rep_name": src_rep.get("name"),
                "to_rep_id": target_rep["id"],
                "to_rep_name": target_rep.get("name"),
                "reason": overloaded_or_leave[src_rep_id],
            }
        )

    return {
        "org_id": org_id,
        "reassigned_count": len(reassigned),
        "skipped_count": len(skipped),
        "reassigned_leads": reassigned,
        "skipped_leads": skipped,
        "message": (
            f"Reassigned {len(reassigned)} open lead(s) away from on-leave or overloaded reps."
            if reassigned
            else "No open leads required rebalancing across active reps."
        ),
    }
