"""
PharmaLead AI - Realistic Indian Pharmaceutical Dataset & Rep Seed Generator.

Generates:
1. `backend/ml/pharma_leads_training.csv` (2,500 correlated Rx & OTC leads across
   Bengaluru, Mysuru, Mangaluru, and Hubballi with hospital KOL networks and
   domain-driven ground-truth conversion labels).
2. `backend/ml/seed_reps.json` (20 MR_Rx and Trade_OTC field representatives).
"""

from __future__ import annotations

import json
import uuid
from pathlib import Path
from typing import Any

import numpy as np
import pandas as pd

SEED = 42
ML_DIR = Path(__file__).resolve().parent

CITIES: dict[str, dict[str, Any]] = {
    "Bengaluru": {"lat": 12.9716, "lng": 77.5946, "weight": 0.48, "zones": ["Bengaluru_Central", "Bengaluru_East", "Bengaluru_South"]},
    "Mysuru": {"lat": 12.2958, "lng": 76.6394, "weight": 0.20, "zones": ["Mysuru_North", "Mysuru_South"]},
    "Mangaluru": {"lat": 12.9141, "lng": 74.8560, "weight": 0.17, "zones": ["Mangaluru_Coastal", "Mangaluru_Central"]},
    "Hubballi": {"lat": 15.3647, "lng": 75.1240, "weight": 0.15, "zones": ["Hubballi_Central", "Hubballi_Dharwad"]},
}

HOSPITALS: list[dict[str, str]] = [
    {"name": "Manipal Hospital", "tier": "Tier_1"},
    {"name": "Aster CMI Hospital", "tier": "Tier_1"},
    {"name": "Narayana Health", "tier": "Tier_1"},
    {"name": "Apollo Hospitals", "tier": "Tier_1"},
    {"name": "Fortis Hospital", "tier": "Tier_1"},
    {"name": "KMC Hospital", "tier": "Tier_2"},
    {"name": "SDM Medical Centre", "tier": "Tier_2"},
]

RX_SPECIALTIES = ["Cardiology", "Oncology", "Neurology", "Diabetology", "General_Medicine"]
RX_ORG_TYPES = ["Hospital", "Clinic", "Diagnostic_Lab"]
OTC_ORG_TYPES = ["Pharmacy", "Distributor", "General_Store"]
LEAD_SOURCES = ["Medical_Directory", "Field_Discovery", "Card_OCR", "Invoice_OCR", "Inbound_Portal"]

FIRST_NAMES = [
    "Aarav", "Aditi", "Ananya", "Arjun", "Deepak", "Divya", "Gautam", "Harsha",
    "Ishaan", "Kavya", "Kiran", "Lakshmi", "Manoj", "Meera", "Nandini", "Nikhil",
    "Pranav", "Priya", "Rahul", "Ramesh", "Rohan", "Sanjana", "Siddharth", "Sneha",
    "Suresh", "Tanvi", "Varun", "Vidya", "Vikram", "Vivek",
]
LAST_NAMES = [
    "Bhat", "Desai", "Gowda", "Hegde", "Iyer", "Joshi", "Kamath", "Kulkarni",
    "Menon", "Murthy", "Nair", "Pai", "Patil", "Rao", "Reddy", "Shenoy", "Shetty",
]
PHARMACY_PREFIXES = [
    "MedPlus", "Apollo Pharmacy", "Sri Sai Medicals", "Wellness Forever",
    "Jan Aushadhi Kendra", "Shree Ganesh Pharma", "Karnataka Drug House",
    "Surya Distributors", "Metro Chemist & Druggists", "Namma Pharma Mart",
]


def generate_seed_reps(rng: np.random.Generator) -> list[dict[str, Any]]:
    """Generate 20 realistic MR_Rx and Trade_OTC sales representatives."""
    reps: list[dict[str, Any]] = []
    city_names = list(CITIES.keys())

    for idx in range(20):
        city = city_names[idx % len(city_names)]
        city_meta = CITIES[city]
        zone = city_meta["zones"][idx % len(city_meta["zones"])]
        role_type = "MR_Rx" if idx < 12 else "Trade_OTC"
        if role_type == "MR_Rx":
            tags = list(rng.choice(RX_SPECIALTIES, size=2, replace=False))
        else:
            tags = ["OTC_Retail", "Chemist_Chain"]

        first = FIRST_NAMES[(idx * 3) % len(FIRST_NAMES)]
        last = LAST_NAMES[(idx * 5) % len(LAST_NAMES)]
        reps.append(
            {
                "id": str(uuid.uuid5(uuid.NAMESPACE_DNS, f"pharmalead-rep-{idx:02d}")),
                "name": f"{first} {last}",
                "email": f"{first.lower()}.{last.lower()}.{idx + 1}@pharmalead.in",
                "role_type": role_type,
                "specialty_tags": tags,
                "territory_zone": zone,
                "city": city,
                "lat": round(float(city_meta["lat"] + rng.normal(0, 0.025)), 6),
                "lng": round(float(city_meta["lng"] + rng.normal(0, 0.025)), 6),
                "active_lead_count": int(rng.integers(5, 22)),
                "max_capacity": 45 if role_type == "MR_Rx" else 60,
                "is_available": True,
                "historical_win_rate": round(float(rng.uniform(0.28, 0.62)), 3),
                "sla_compliance_rate": round(float(rng.uniform(0.84, 0.99)), 3),
            }
        )
    return reps


def generate_leads_dataset(n_leads: int = 2500, seed: int = SEED) -> pd.DataFrame:
    """Generate 2,500 correlated Rx and OTC pharmaceutical leads with KOL networks."""
    rng = np.random.default_rng(seed)
    city_names = list(CITIES.keys())
    city_weights = [CITIES[c]["weight"] for c in city_names]

    # Pre-create senior Department Heads (KOLs) for each (city, hospital, specialty)
    kol_registry: dict[tuple[str, str, str], dict[str, Any]] = {}
    rows: list[dict[str, Any]] = []

    for city in city_names:
        city_meta = CITIES[city]
        for hosp in HOSPITALS:
            # 2-3 key specialties per hospital have a Dept Head KOL
            chosen_specs = rng.choice(RX_SPECIALTIES, size=3, replace=False)
            for spec in chosen_specs:
                kol_id = str(uuid.uuid4())
                first = str(rng.choice(FIRST_NAMES))
                last = str(rng.choice(LAST_NAMES))
                lat = round(float(city_meta["lat"] + rng.normal(0, 0.03)), 6)
                lng = round(float(city_meta["lng"] + rng.normal(0, 0.03)), 6)
                zone = str(rng.choice(city_meta["zones"]))

                kol_record = _build_lead_row(
                    rng=rng,
                    lead_id=kol_id,
                    full_name=f"Dr. {first} {last}",
                    track_type="Rx",
                    organization_type="Hospital",
                    organization_name=f"{hosp['name']} {city}",
                    hospital_affiliation=hosp["name"],
                    hospital_tier=hosp["tier"],
                    specialty=str(spec),
                    city=city,
                    city_zone=zone,
                    lat=lat,
                    lng=lng,
                    is_dept_head=1,
                    kol_connected=1,
                    kol_supervisor_id="",
                )
                kol_registry[(city, hosp["name"], str(spec))] = kol_record
                rows.append(kol_record)

    remaining = n_leads - len(rows)
    for _ in range(remaining):
        city = str(rng.choice(city_names, p=city_weights))
        city_meta = CITIES[city]
        zone = str(rng.choice(city_meta["zones"]))
        lat = round(float(city_meta["lat"] + rng.normal(0, 0.045)), 6)
        lng = round(float(city_meta["lng"] + rng.normal(0, 0.045)), 6)

        track_type = "Rx" if rng.random() < 0.62 else "OTC"
        lead_id = str(uuid.uuid4())

        if track_type == "Rx":
            org_type = str(rng.choice(RX_ORG_TYPES, p=[0.52, 0.36, 0.12]))
            specialty = str(rng.choice(RX_SPECIALTIES))
            first = str(rng.choice(FIRST_NAMES))
            last = str(rng.choice(LAST_NAMES))
            full_name = f"Dr. {first} {last}"

            if org_type == "Hospital":
                hosp = HOSPITALS[int(rng.integers(0, len(HOSPITALS)))]
                hospital_affiliation = hosp["name"]
                hospital_tier = hosp["tier"]
                org_name = f"{hosp['name']} {city}"
                kol_match = kol_registry.get((city, hosp["name"], specialty))
                kol_supervisor_id = kol_match["lead_id"] if kol_match else ""
                kol_connected = 1 if kol_match else 0
            else:
                hospital_affiliation = "Independent"
                hospital_tier = "Independent"
                org_name = f"{last} {specialty} {'Clinic' if org_type == 'Clinic' else 'Diagnostics'}"
                kol_supervisor_id = ""
                kol_connected = 1 if rng.random() < 0.12 else 0

            row = _build_lead_row(
                rng=rng,
                lead_id=lead_id,
                full_name=full_name,
                track_type="Rx",
                organization_type=org_type,
                organization_name=org_name,
                hospital_affiliation=hospital_affiliation,
                hospital_tier=hospital_tier,
                specialty=specialty,
                city=city,
                city_zone=zone,
                lat=lat,
                lng=lng,
                is_dept_head=0,
                kol_connected=kol_connected,
                kol_supervisor_id=kol_supervisor_id,
            )
        else:
            org_type = str(rng.choice(OTC_ORG_TYPES, p=[0.55, 0.25, 0.20]))
            prefix = str(rng.choice(PHARMACY_PREFIXES))
            is_chain = prefix in {"MedPlus", "Apollo Pharmacy", "Wellness Forever"} or org_type == "Distributor"
            hospital_tier = "Retail_Chain" if is_chain else "Independent"
            org_name = f"{prefix} - {zone.split('_')[-1]}"

            row = _build_lead_row(
                rng=rng,
                lead_id=lead_id,
                full_name=org_name,
                track_type="OTC",
                organization_type=org_type,
                organization_name=org_name,
                hospital_affiliation="None",
                hospital_tier=hospital_tier,
                specialty="OTC_Retail",
                city=city,
                city_zone=zone,
                lat=lat,
                lng=lng,
                is_dept_head=0,
                kol_connected=0,
                kol_supervisor_id="",
            )

        rows.append(row)

    df = pd.DataFrame(rows)
    return df


def _build_lead_row(
    *,
    rng: np.random.Generator,
    lead_id: str,
    full_name: str,
    track_type: str,
    organization_type: str,
    organization_name: str,
    hospital_affiliation: str,
    hospital_tier: str,
    specialty: str,
    city: str,
    city_zone: str,
    lat: float,
    lng: float,
    is_dept_head: int,
    kol_connected: int,
    kol_supervisor_id: str,
) -> dict[str, Any]:
    specialty_alignment_score = round(
        float(np.clip(rng.normal(0.76 if track_type == "Rx" else 0.70, 0.18), 0.1, 1.0)),
        3,
    )
    requested_sample_or_scheme = int(rng.random() < (0.48 if is_dept_head else 0.36))
    response_time_hours = round(float(np.clip(rng.exponential(3.2), 0.2, 24.0)), 2)
    pharmacy_stockout_distance_km = round(float(np.clip(rng.exponential(3.8), 0.15, 20.0)), 2)
    interaction_count = int(np.clip(rng.poisson(3.2 if is_dept_head else 2.2), 0, 12))
    consent_verified = int(rng.random() < 0.88)
    source = str(rng.choice(LEAD_SOURCES, p=[0.28, 0.25, 0.18, 0.14, 0.15]))

    # Domain-driven log-odds for ground-truth conversion
    logit = -2.35
    logit += 1.65 * (specialty_alignment_score - 0.5)
    if hospital_tier == "Tier_1":
        logit += 0.65
    elif hospital_tier in ("Tier_2", "Retail_Chain"):
        logit += 0.35
    if requested_sample_or_scheme == 1:
        logit += 0.95
    if is_dept_head == 1:
        logit += 0.85
    elif kol_connected == 1:
        logit += 0.45
    if response_time_hours < 2.0:
        logit += 0.80
    elif response_time_hours > 8.0:
        logit -= 0.75
    if pharmacy_stockout_distance_km < 2.0:
        logit += 0.70
    logit += 0.22 * min(interaction_count, 6)
    if consent_verified == 0:
        logit -= 1.40

    # Add realistic stochastic noise
    logit += float(rng.normal(0.0, 0.45))
    prob = 1.0 / (1.0 + np.exp(-logit))
    converted = int(rng.random() < prob)

    return {
        "lead_id": lead_id,
        "full_name": full_name,
        "track_type": track_type,
        "organization_type": organization_type,
        "organization_name": organization_name,
        "hospital_affiliation": hospital_affiliation,
        "hospital_tier": hospital_tier,
        "specialty": specialty,
        "city": city,
        "city_zone": city_zone,
        "lat": lat,
        "lng": lng,
        "source": source,
        "specialty_alignment_score": specialty_alignment_score,
        "requested_sample_or_scheme": requested_sample_or_scheme,
        "is_dept_head": is_dept_head,
        "kol_connected": kol_connected,
        "kol_supervisor_id": kol_supervisor_id,
        "response_time_hours": response_time_hours,
        "pharmacy_stockout_distance_km": pharmacy_stockout_distance_km,
        "interaction_count": interaction_count,
        "consent_verified": consent_verified,
        "converted": converted,
    }


def main() -> None:
    rng = np.random.default_rng(SEED)
    df = generate_leads_dataset(n_leads=2500, seed=SEED)
    csv_path = ML_DIR / "pharma_leads_training.csv"
    df.to_csv(csv_path, index=False)

    reps = generate_seed_reps(rng)
    reps_path = ML_DIR / "seed_reps.json"
    reps_path.write_text(json.dumps(reps, indent=2), encoding="utf-8")

    conv_rate = df["converted"].mean() * 100.0
    print(f"Generated {len(df)} leads -> {csv_path} (conversion rate: {conv_rate:.2f}%)")
    print(f"Generated {len(reps)} sales reps -> {reps_path}")


if __name__ == "__main__":
    main()
