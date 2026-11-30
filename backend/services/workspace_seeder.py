"""
PharmaLead AI - Comprehensive Workspace Data Seeder.

Explicitly triggered via `POST /api/workspace/populate` (never runs on app or
unit-test startup so `:memory:` unit tests remain 100% isolated). Populates rich,
interconnected commercial, clinical, inventory, safety, and 6-agent data scoped
to a specific `org_id` without duplicating existing entities.
"""

from __future__ import annotations

import uuid
from datetime import datetime, timedelta, timezone
from typing import Any

from backend.database.dual_store import DualStore
from backend.ml.hybrid_rag import get_hybrid_rag_engine
from backend.ml.inference_engine import evaluate_lead
from backend.services.drug_safety_engine import register_and_evaluate_product
from backend.services.inventory_engine import create_medicine_batch

DEFAULT_TENANT_ID = "11111111-1111-4111-8111-111111111111"


def _slug_org_prefix(org_id: str) -> str:
    clean = "".join(ch for ch in org_id.lower() if ch.isalnum())
    return clean[:12] or "org"


def seed_rich_workspace_data(
    store: DualStore,
    org_id: str,
    doctor_id: str | None = None,
    tenant_id: str | None = None,
) -> dict[str, Any]:
    """Populate 7 reps, 8 medicines, 6 FEFO batches, 12 6-agent leads, cases, encounters, and safety records."""
    org = store.get_organization(org_id)
    resolved_tenant = (
        tenant_id
        or (org.get("tenant_id") if org else None)
        or DEFAULT_TENANT_ID
    )
    if store._get_by_id("tenants", resolved_tenant) is None:
        store.upsert_tenant(
            {
                "id": resolved_tenant,
                "name": (org or {}).get("name") or f"Org {org_id}",
                "slug": _slug_org_prefix(org_id) + "-" + str(uuid.uuid4())[:6],
                "plan_tier": "enterprise",
                "is_active": True,
            }
        )

    prefix = _slug_org_prefix(org_id)
    now_dt = datetime.now(timezone.utc)
    now_iso = now_dt.isoformat()

    # 1. Seed 7 exact Sales Reps (idempotent by email)
    rep_specs = [
        {
            "name": "Vikram Malhotra",
            "email": f"vikram.malhotra.{prefix}@pharmalead.in",
            "phone": "+91 98450 11001",
            "role_type": "MR_Rx",
            "territory_zone": "Bengaluru, Karnataka, Mysuru, South India, Hyderabad",
            "specialty_tags": ["Hospital", "Quaternary Care", "Oncology", "Cardiology", "Clinical Trials"],
            "lat": 12.9716,
            "lng": 77.5946,
            "active_lead_count": 5,
            "max_capacity": 15,
            "is_available": True,
            "historical_win_rate": 0.46,
        },
        {
            "name": "Priya Sengupta",
            "email": f"priya.sengupta.{prefix}@pharmalead.in",
            "phone": "+91 98200 22002",
            "role_type": "MR_Rx",
            "territory_zone": "Mumbai, Maharashtra, Pune, West India, Gujarat",
            "specialty_tags": ["Diagnostic Laboratory", "Pathology", "Genomics", "Endocrinology", "Neurology"],
            "lat": 19.0760,
            "lng": 72.8777,
            "active_lead_count": 8,
            "max_capacity": 20,
            "is_available": True,
            "historical_win_rate": 0.51,
        },
        {
            "name": "Arjun Verma",
            "email": f"arjun.verma.{prefix}@pharmalead.in",
            "phone": "+91 98110 33003",
            "role_type": "Trade_OTC",
            "territory_zone": "New Delhi, Delhi, NCR, Noida, Gurugram, North India",
            "specialty_tags": ["Pharmaceutical Company", "Wholesaler", "Distributor", "OTC_Retail", "Pharmacy"],
            "lat": 28.6139,
            "lng": 77.2090,
            "active_lead_count": 6,
            "max_capacity": 18,
            "is_available": True,
            "historical_win_rate": 0.44,
        },
        {
            "name": "Dr. Sneha Kulkarni",
            "email": f"sneha.kulkarni.{prefix}@pharmalead.in",
            "phone": "+91 98400 44004",
            "role_type": "MR_Rx",
            "territory_zone": "Chennai, Tamil Nadu, Coimbatore, Kochi, Kerala",
            "specialty_tags": ["Medical College", "Research Institution/CRO", "Clinical Trials", "Pediatrics"],
            "lat": 13.0827,
            "lng": 80.2707,
            "active_lead_count": 3,
            "max_capacity": 12,
            "is_available": True,
            "historical_win_rate": 0.54,
        },
        {
            "name": "Rajesh Patel",
            "email": f"rajesh.patel.{prefix}@pharmalead.in",
            "phone": "+91 98250 55005",
            "role_type": "Trade_OTC",
            "territory_zone": "Ahmedabad, Gujarat, Vadodara, Surat, West India",
            "specialty_tags": ["Wholesaler", "Distributor", "Pharmacy", "Bulk Drug", "OTC_Retail"],
            "lat": 23.0225,
            "lng": 72.5714,
            "active_lead_count": 13,
            "max_capacity": 15,
            "is_available": True,
            "historical_win_rate": 0.49,
        },
        {
            "name": "Ananya Roy",
            "email": f"ananya.roy.{prefix}@pharmalead.in",
            "phone": "+91 98300 66006",
            "role_type": "MR_Rx",
            "territory_zone": "Kolkata, West Bengal, Bhubaneswar, East India",
            "specialty_tags": ["Hospital", "Clinic", "Doctor", "Diagnostic Laboratory", "General_Medicine"],
            "lat": 22.5726,
            "lng": 88.3639,
            "active_lead_count": 10,
            "max_capacity": 10,
            "is_available": True,
            "historical_win_rate": 0.42,
        },
        {
            "name": "Rohan Mehra",
            "email": f"rohan.mehra.{prefix}@pharmalead.in",
            "phone": "+91 98100 77007",
            "role_type": "MR_Rx",
            "territory_zone": "Delhi, NCR, Jaipur, Rajasthan, North India",
            "specialty_tags": ["Hospital", "Oncology", "Cardiology"],
            "lat": 26.9124,
            "lng": 75.7873,
            "active_lead_count": 2,
            "max_capacity": 15,
            "is_available": False,
            "historical_win_rate": 0.39,
        },
    ]

    existing_reps = store._select_rows("sales_reps", {"org_id": org_id})
    reps_by_email = {str(r.get("email") or "").lower(): r for r in existing_reps}
    reps_by_name = {str(r.get("name") or "").lower(): r for r in existing_reps}
    saved_reps: dict[str, dict[str, Any]] = {}

    for rspec in rep_specs:
        match = reps_by_email.get(rspec["email"].lower()) or reps_by_name.get(rspec["name"].lower())
        payload = {
            "tenant_id": resolved_tenant,
            "org_id": org_id,
            **rspec,
        }
        if match:
            payload["id"] = match["id"]
        saved = store.upsert_sales_rep(payload)
        saved_reps[rspec["name"]] = saved

    # 2. Seed 8 Evaluated Medicines (idempotent by sku_code in org_id)
    med_specs = [
        {
            "sku_code": "RX-ONCO-50",
            "name": "OncoShield 50mg",
            "composition": "Paclitaxel 50mg + Stabilized Albumin Carrier",
            "track_type": "Rx",
            "rx_required": True,
            "therapeutic_category": "Schedule H / Oncology",
            "approved_indications": "Metastatic breast and non-small cell lung carcinoma",
            "contraindications": "Baseline neutrophil count <1500/mm3, pregnancy, severe hepatic impairment",
            "target_age_groups": ["adult_18_64", "geriatric_65_plus"],
            "mrp_inr": 4850.0,
        },
        {
            "sku_code": "RX-CARD-10",
            "name": "CardioShield 10mg",
            "composition": "Amlodipine Besilate 10mg + Atorvastatin 20mg",
            "track_type": "Rx",
            "rx_required": True,
            "therapeutic_category": "Schedule H / Cardiology",
            "approved_indications": "Essential hypertension with concurrent dyslipidemia",
            "contraindications": "Active hepatic disease, pregnancy, severe hypotension",
            "target_age_groups": ["adult_18_64", "geriatric_65_plus"],
            "mrp_inr": 265.0,
        },
        {
            "sku_code": "RX-DIAB-500",
            "name": "GlucoBalance XR 500mg",
            "composition": "Metformin Hydrochloride SR 500mg",
            "track_type": "Rx",
            "rx_required": True,
            "therapeutic_category": "Schedule H / Endocrinology",
            "approved_indications": "Type 2 Diabetes Mellitus glycemic control",
            "contraindications": "eGFR <30 mL/min, metabolic acidosis",
            "target_age_groups": ["adult_18_64", "geriatric_65_plus"],
            "mrp_inr": 195.0,
        },
        {
            "sku_code": "RX-NEUR-05",
            "name": "NeuroCalm 0.5mg",
            "composition": "Alprazolam 0.5mg",
            "track_type": "Rx",
            "rx_required": True,
            "therapeutic_category": "Schedule H1 / Neurology",
            "approved_indications": "Short-term anxiety and panic disorder under specialist supervision",
            "contraindications": "Myasthenia gravis, severe respiratory insufficiency, pregnancy",
            "target_age_groups": ["adult_18_64"],
            "mrp_inr": 140.0,
        },
        {
            "sku_code": "RX-RENL-25",
            "name": "NephroGuard 25mg",
            "composition": "Empagliflozin 25mg",
            "track_type": "Rx",
            "rx_required": True,
            "therapeutic_category": "Schedule H / Cardiorenal",
            "approved_indications": "CKD progression reduction and heart failure hospitalization risk",
            "contraindications": "Type 1 diabetes, recurrent diabetic ketoacidosis",
            "target_age_groups": ["adult_18_64", "geriatric_65_plus"],
            "mrp_inr": 540.0,
        },
        {
            "sku_code": "OTC-PAIN-50",
            "name": "FlexiGel Relief 50g",
            "composition": "Diclofenac Diethylamine 1.16% + Menthol Topical Gel",
            "track_type": "OTC",
            "rx_required": False,
            "therapeutic_category": "OTC / Musculoskeletal",
            "approved_indications": "Localized sprains, joint stiffness, mild musculoskeletal pain",
            "contraindications": "Open skin wounds, known NSAID hypersensitivity",
            "target_age_groups": ["adolescent_13_17", "adult_18_64"],
            "mrp_inr": 145.0,
        },
        {
            "sku_code": "OTC-ORSL-200",
            "name": "HydraLite ORS 200ml",
            "composition": "Sodium Chloride + Potassium Chloride + Dextrose WHO Formula",
            "track_type": "OTC",
            "rx_required": False,
            "therapeutic_category": "OTC / Electrolyte Rehydration",
            "approved_indications": "Pediatric and adult oral rehydration during dehydration",
            "contraindications": "Severe hyperkalemia or persistent vomiting requiring IV fluids",
            "target_age_groups": ["pediatric_0_12", "adolescent_13_17", "adult_18_64", "geriatric_65_plus", "pregnancy"],
            "mrp_inr": 42.0,
        },
        {
            "sku_code": "OTC-DERM-15",
            "name": "DermaSoothe Cream 15g",
            "composition": "Calamine 8% + Aloe Vera + Pramoxine Topical",
            "track_type": "OTC",
            "rx_required": False,
            "therapeutic_category": "OTC / Dermatology",
            "approved_indications": "Mild pruritus, insect bites, minor contact irritation",
            "contraindications": "Superinfected deep dermal ulcers",
            "target_age_groups": ["pediatric_0_12", "adolescent_13_17", "adult_18_64"],
            "mrp_inr": 115.0,
        },
    ]

    existing_prods = store._select_rows("product_catalog", {"org_id": org_id})
    prods_by_sku = {p["sku_code"]: p for p in existing_prods}
    saved_prods: dict[str, dict[str, Any]] = {}

    for m in med_specs:
        if m["sku_code"] in prods_by_sku:
            saved_prods[m["sku_code"]] = prods_by_sku[m["sku_code"]]
        else:
            res = register_and_evaluate_product(
                store=store,
                org_id=org_id,
                tenant_id=resolved_tenant,
                payload=m,
            )
            saved_prods[m["sku_code"]] = res["product"]

    # 3. Seed 6 FEFO Batches (idempotent by batch_number in org_id)
    today_d = now_dt.date()
    batch_specs = [
        {
            "product_code": "RX-CARD-10",
            "batch_number": f"B-CARD-{prefix[:4].upper()}01",
            "stock_quantity": 2400,
            "storage_condition": "Room Temp (<25°C)",
            "manufactured_date": (today_d - timedelta(days=90)).isoformat(),
            "expiry_date": (today_d + timedelta(days=240)).isoformat(),
            "daily_burn_rate": 16.0,
        },
        {
            "product_code": "RX-DIAB-500",
            "batch_number": f"B-DIAB-{prefix[:4].upper()}34",
            "stock_quantity": 680,
            "storage_condition": "Cool & Dry (15–25°C)",
            "manufactured_date": (today_d - timedelta(days=330)).isoformat(),
            "expiry_date": (today_d + timedelta(days=34)).isoformat(),
            "daily_burn_rate": 18.0,
        },
        {
            "product_code": "RX-ONCO-50",
            "batch_number": f"B-ONCO-{prefix[:4].upper()}CC",
            "stock_quantity": 320,
            "storage_condition": "Cold Chain (2–8°C)",
            "manufactured_date": (today_d - timedelta(days=60)).isoformat(),
            "expiry_date": (today_d + timedelta(days=150)).isoformat(),
            "daily_burn_rate": 8.0,
        },
        {
            "product_code": "RX-RENL-25",
            "batch_number": f"B-RENL-{prefix[:4].upper()}LW",
            "stock_quantity": 18,
            "storage_condition": "Room Temp (<25°C)",
            "manufactured_date": (today_d - timedelta(days=120)).isoformat(),
            "expiry_date": (today_d + timedelta(days=200)).isoformat(),
            "daily_burn_rate": 6.0,
        },
        {
            "product_code": "OTC-PAIN-50",
            "batch_number": f"B-PAIN-{prefix[:4].upper()}EX",
            "stock_quantity": 140,
            "storage_condition": "Room Temp (<25°C)",
            "manufactured_date": (today_d - timedelta(days=400)).isoformat(),
            "expiry_date": (today_d - timedelta(days=12)).isoformat(),
            "daily_burn_rate": 0.0,
        },
        {
            "product_code": "OTC-ORSL-200",
            "batch_number": f"B-ORSL-{prefix[:4].upper()}HT",
            "stock_quantity": 4200,
            "storage_condition": "Room Temp (<25°C)",
            "manufactured_date": (today_d - timedelta(days=30)).isoformat(),
            "expiry_date": (today_d + timedelta(days=310)).isoformat(),
            "daily_burn_rate": 45.0,
        },
    ]

    existing_batches = store._select_rows("medicine_batches", {"org_id": org_id})
    existing_batch_nos = {b["batch_number"] for b in existing_batches}
    batches_added = 0
    for b in batch_specs:
        if b["batch_number"] not in existing_batch_nos:
            create_medicine_batch(store, org_id, resolved_tenant, b)
            batches_added += 1

    # 4. Seed 12 Healthcare Institution Leads (8 Rx, 4 OTC) with rich Agent 1-6 enrichment_json
    lead_specs = [
        ("Dr. Arvind Rao", "Manipal Comprehensive Oncology", "Hospital", "Rx", "Oncology", "Bengaluru, India", 12.9592, 77.6480, "RX-ONCO-50", "Vikram Malhotra", "Hot", 91.0, "Schedule Meeting", "High", "Within 4 hours", "Low", "Present NABH oncology biologics cold-chain data", "Zero temperature excursions across FEFO cold chain.", "https://www.manipalhospitals.com"),
        ("Dr. Kavita Mehta", "Narayana Cardiac Institute", "Hospital", "Rx", "Cardiology", "Bengaluru, India", 12.8950, 77.5960, "RX-CARD-10", "Vikram Malhotra", "Hot", 88.0, "Call", "High", "Today", "Low", "Discuss dual antihypertensive-statin adherence", "Fixed-dose combo cuts pill burden in elderly HTN patients.", "https://www.narayanahealth.org"),
        ("Dr. Sanjay Deshmukh", "Kokilaben Endocrine Center", "Hospital", "Rx", "Endocrinology", "Mumbai, India", 19.1310, 72.8258, "RX-DIAB-500", "Priya Sengupta", "Hot", 84.0, "Schedule Meeting", "Medium", "Within 24h", "Low", "Share CKD-safe glycemic SR monograph", "Stable Metformin XR curve without GI peaks.", "https://www.kokilabenhospital.com"),
        ("Dr. Meera Subramanian", "Apollo Specialty Hospital", "Hospital", "Rx", "Cardiology", "Chennai, India", 13.0630, 80.2518, "RX-RENL-25", "Dr. Sneha Kulkarni", "Hot", 87.0, "Schedule Meeting", "High", "Tomorrow Morning", "Low", "Review Empagliflozin CKD trial outcomes", "28% reduction in heart-failure hospitalizations.", "https://www.apollohospitals.com"),
        ("Dr. Farhan Qureshi", "AIG Hospitals Gastroenterology & Renal", "Hospital", "Rx", "Cardiology", "Hyderabad, India", 17.4416, 78.3610, "RX-RENL-25", "Vikram Malhotra", "Warm", 76.0, "Follow Up", "Medium", "In 2 days", "Medium", "Confirm formulary P&T committee docket", "Provide renal eGFR titration pocket guide.", "https://www.aighospitals.com"),
        ("Dr. Nidhi Chatterjee", "AMRI Medical Diagnostics & Clinics", "Diagnostic_Lab", "Rx", "Neurology", "Kolkata, India", 22.5133, 88.3649, "RX-NEUR-05", "Ananya Roy", "Warm", 71.0, "Call", "Medium", "This week", "Medium", "Verify Schedule H1 compliance protocol", "Strict digital prescription audit trail ready.", "https://www.amrihospitals.in"),
        ("Dr. Rajeshwari Iyer", "Ruby Hall Clinical Research Unit", "Clinic", "Rx", "Endocrinology", "Pune, India", 18.5333, 73.8769, "RX-DIAB-500", "Priya Sengupta", "Warm", 69.0, "Email", "Low", "In 3 days", "Low", "Share PEER-reviewed clinical dossier", "Backed by 3-year Indian real-world cohort metrics.", "https://www.rubyhall.com"),
        ("Dr. Vikramaditya Rathore", "SMS Fortis Critical Care", "Hospital", "Rx", "Oncology", "Jaipur, India", 26.8906, 75.8157, "RX-ONCO-50", "Rohan Mehra", "Cold", 54.0, "Research First", "Low", "Next week", "High", "Map oncology ward procurement lead", "Verify tender cycle before scheduling oncology demo.", "https://www.fortishealthcare.com"),
        ("MedPlus Wellness Mega Hub", "MedPlus Health Services", "Pharmacy", "OTC", "OTC_Retail", "Delhi NCR", 28.6289, 77.2194, "OTC-ORSL-200", "Arjun Verma", "Hot", 86.0, "Call", "High", "Today", "Low", "Lock summer dehydration trade bundle slab", "12% trade margin + 4 bonus cases on 25-box orders.", "https://www.medplusmart.com"),
        ("Apollo Pharmacy Flagship Chain", "Apollo Retail Pharmacies", "Distributor", "OTC", "OTC_Retail", "Ahmedabad, India", 23.0300, 72.5650, "OTC-PAIN-50", "Rajesh Patel", "Hot", 83.0, "Schedule Meeting", "High", "Within 24h", "Low", "Pitch topical analgesic counter-display kit", "Zero oral GI risk makes FlexiGel top counter recommendation.", "https://www.apollopharmacy.in"),
        ("Zydus Trade Distributors", "Zydus Wholesale Depot", "Distributor", "OTC", "OTC_Retail", "Mumbai, India", 19.0820, 72.8900, "OTC-DERM-15", "Arjun Verma", "Warm", 73.0, "Follow Up", "Medium", "In 2 days", "Medium", "Renew monthly dermatology counter replenishment", "Guaranteed 48h stock fill rate from regional hub.", "https://www.zyduslife.com"),
        (" Wellness Forever Pharmacy Network", "Wellness Forever Retail", "Pharmacy", "OTC", "OTC_Retail", "Bengaluru, India", 12.9750, 77.6050, "OTC-ORSL-200", "Rajesh Patel", "Warm", 67.0, "Email", "Low", "This week", "Medium", "Introduce pediatric & adult ORS family pack", "WHO-compliant osmolarity with high summer turnover.", "https://www.wellnessforever.com"),
    ]

    existing_leads = store._select_rows("leads", {"org_id": org_id})
    existing_lead_keys = {
        (str(l.get("full_name") or "").strip().lower(), str(l.get("organization_name") or "").strip().lower())
        for l in existing_leads
    }

    seeded_leads: list[dict[str, Any]] = list(existing_leads)
    for spec in lead_specs:
        (
            full_name,
            org_name,
            db_org_type,
            track_type,
            specialty,
            location,
            lat,
            lng,
            sku,
            rep_name,
            priority,
            conv_score,
            action_type,
            urgency,
            timing,
            loss_risk,
            action_goal,
            talking_point,
            website,
        ) = spec
        key = (full_name.strip().lower(), org_name.strip().lower())
        if key in existing_lead_keys:
            continue

        rep_obj = saved_reps.get(rep_name)
        rep_id = rep_obj["id"] if rep_obj else None
        eval_res = evaluate_lead(
            {
                "track_type": track_type,
                "organization_type": db_org_type,
                "specialty": specialty,
                "city": location.split(",")[0].strip(),
                "city_zone": location,
                "consent_verified": True,
                "requested_sample_or_scheme": True,
                "kol_connected": priority == "Hot",
            }
        )
        enrichment_json = {
            "agent_source": "Workspace_6Agent_Profiled",
            "agent_status": "ok",
            "public_contact_person": full_name if track_type == "Rx" else None,
            "designation": f"Senior Consultant — {specialty}" if track_type == "Rx" else "Procurement Manager",
            "business_email": f"desk@{org_name.lower().replace(' ', '')[:14]}.in",
            "business_phone": "+91 98450 90123" if priority == "Hot" else None,
            "website": website,
            "location": location,
            "services": [specialty, "Formulary Care" if track_type == "Rx" else "Retail Distribution"],
            "departments": [specialty, "Pharmacology"] if track_type == "Rx" else ["Retail Pharmacy"],
            "network_connections": [
                {"entity": f"{location.split(',')[0]} Clinical Cluster", "relationship": "Referral Partner"}
            ],
            "source_urls": [website],
            "data_completeness_score": 88.0 if priority == "Hot" else 76.0,
            "classification": {
                "entity_type": "Hospital" if db_org_type == "Hospital" else ("Pharmacy" if db_org_type == "Pharmacy" else "Distributor"),
                "confidence": 0.94,
                "evidence": [f"Verified {specialty} clinical/commercial footprint in {location}"],
            },
            "potential": {
                "overall_score": conv_score,
                "direct_score": conv_score - 3.0,
                "network_score": min(98.0, conv_score + 4.0),
                "priority": "High" if priority == "Hot" else ("Medium" if priority == "Warm" else "Low"),
                "identified_opportunities": [f"Empanel {sku} across {location} account"],
                "recommended_approach": action_goal,
            },
            "assignment": {
                "assigned_rep_id": rep_id,
                "assigned_rep_name": rep_name,
                "match_score": 92.0,
                "workload": f"{(rep_obj or {}).get('active_lead_count', 5)} / {(rep_obj or {}).get('max_capacity', 15)}",
                "reasoning": [f"Territory alignment with {location}", f"Track match ({track_type})"],
            },
            "next_action": {
                "action_type": action_type,
                "urgency": urgency,
                "recommended_timing": timing,
                "action_goal": action_goal,
                "talking_point": talking_point,
                "research_tasks": [f"Review {sku} formulary coverage and recent orders"],
            },
            "opportunity_prediction": {
                "conversion_score": conv_score,
                "conversion_category": "High Likelihood" if conv_score >= 80 else "Moderate",
                "loss_risk": loss_risk,
                "positive_factors": ["Active therapeutic alignment", "Verified clinical interest"],
                "risk_factors": ["Quarterly procurement cycle"] if loss_risk != "Low" else [],
                "recommended_sales_focus": action_goal,
                "explanation": f"Account scores {conv_score:.0f}/100 based on {specialty} demand in {location}.",
            },
        }

        lead_saved = store.create_or_update_lead(
            {
                "tenant_id": resolved_tenant,
                "org_id": org_id,
                "full_name": full_name.strip(),
                "email": enrichment_json["business_email"],
                "phone": enrichment_json["business_phone"],
                "organization_name": org_name.strip(),
                "organization_type": db_org_type,
                "track_type": track_type,
                "specialty": specialty,
                "city_zone": location,
                "lat": lat,
                "lng": lng,
                "product_interest": sku,
                "source": "Workspace_6Agent_Seed",
                "source_provenance_url": website,
                "consent_verified": True,
                "suppression_blocked": False,
                "status": "Qualified",
                "rules_score": float(eval_res["rules_score"]),
                "ml_score": float(conv_score),
                "ai_confidence": 0.91,
                "priority": priority,
                "kol_influence_score": 82.0 if priority == "Hot" else 45.0,
                "assigned_rep_id": rep_id,
                "sla_deadline_at": (now_dt + timedelta(hours=2)).isoformat(),
                "enrichment_json": enrichment_json,
            }
        )
        store.upsert_opportunity(
            {
                "tenant_id": resolved_tenant,
                "lead_id": lead_saved["id"],
                "stage": "Sample_Or_Scheme_Eval" if priority == "Hot" else "Discovery_Meeting",
                "estimated_value_inr": 120000.0 if track_type == "Rx" else 65000.0,
                "conversion_probability": round(conv_score / 100.0, 4),
                "stall_risk": loss_risk,
                "next_best_action": f"{action_type}: {action_goal}",
                "counterfactual_tip": talking_point,
                "last_interaction_at": now_iso,
            }
        )
        seeded_leads.append(lead_saved)

    # Restore exact user capacity counts on reps while preserving Rohan/Ananya rebalance readiness
    for rspec in rep_specs:
        rep_row = saved_reps.get(rspec["name"])
        if rep_row:
            store._update_row(
                "sales_reps",
                rep_row["id"],
                {
                    "active_lead_count": rspec["active_lead_count"],
                    "max_capacity": rspec["max_capacity"],
                    "is_available": rspec["is_available"],
                    "territory_zone": rspec["territory_zone"],
                },
            )

    # 5. Seed 6 Senior KOL Clinical Peer Cases
    case_specs = [
        ("Dr. Arvind Rao", "Senior_KOL", "Manipal Comprehensive Oncology", "Oncology", "RX-ONCO-50", "adult_18_64", "Stage IIIB NSCLC receiving weekly albumin-stabilized paclitaxel with zero infusion hypersensitivity.", ["Hypersensitivity_Risk", "Neutropenia_Watch"]),
        ("Dr. Kavita Mehta", "Senior_KOL", "Narayana Cardiac Institute", "Cardiology", "RX-CARD-10", "geriatric_65_plus", "Elderly patient with isolated systolic hypertension and hyperlipidemia stabilized on evening dosing.", ["Geriatric_65_Plus", "Hypertension"]),
        ("Dr. Sanjay Deshmukh", "Senior_KOL", "Kokilaben Endocrine Center", "Endocrinology", "RX-DIAB-500", "adult_18_64", "Newly diagnosed T2DM with GI intolerance on immediate release resolved after Metformin SR transition.", ["Type_2_Diabetes", "GI_Intolerance"]),
        ("Dr. Meera Subramanian", "Senior_KOL", "Apollo Specialty Hospital", "Cardiology", "RX-RENL-25", "adult_18_64", "Heart failure with preserved ejection fraction and Stage 2 CKD started on Empagliflozin 25mg.", ["Renal_Impairment", "HFpEF"]),
        ("Dr. Sneha Menon", "Consultant", "Rainbow Children Care", "Pediatrics", "OTC-ORSL-200", "pediatric_0_12", "Acute viral gastroenteritis managed with weight-guided WHO low-osmolarity ORS hydration.", ["Pediatric_0_12", "Dehydration"]),
        ("Dr. Anjali Kapoor", "Senior_KOL", "Cloudnine Maternal Care", "General_Medicine", "OTC-ORSL-200", "pregnancy", "Second-trimester pregnancy hyperemesis supported safely with electrolyte rehydration protocol.", ["Pregnancy", "Electrolyte_Support"]),
    ]
    existing_cases = store._select_rows("clinical_case_prescriptions", {"org_id": org_id})
    existing_case_keys = {
        (c.get("prescribed_product_code"), c.get("hospital_name"))
        for c in existing_cases
    }
    cases_added = 0
    for dname, seniority, hosp, spec, sku, age_grp, summary, flags in case_specs:
        if (sku, hosp) in existing_case_keys:
            continue
        store.log_clinical_case(
            {
                "case_id": str(uuid.uuid4()),
                "tenant_id": resolved_tenant,
                "org_id": org_id,
                "doctor_id": doctor_id or "doc_kol_seed",
                "doctor_name": dname,
                "doctor_seniority": seniority,
                "hospital_name": hosp,
                "specialty": spec,
                "case_summary": summary,
                "peculiar_flags": flags,
                "prescribed_product_code": sku,
                "patient_age_group": age_grp,
                "outcome_notes": "Peer-reviewed positive clinical resolution with full safety clearance.",
            }
        )
        cases_added += 1

    # 6. Seed 6 Signed Patient Encounters + Starter Pack Quotas (Pediatric, Adult, Geriatric, Pregnancy)
    resolved_doc_id = doctor_id
    if not resolved_doc_id:
        docs = store._select_rows("doctors", {"org_id": org_id})
        if docs:
            resolved_doc_id = docs[0]["doctor_id"]
        else:
            seeded_doc = store.upsert_doctor(
                {
                    "doctor_id": f"doc_seed_{prefix}",
                    "tenant_id": resolved_tenant,
                    "org_id": org_id,
                    "firebase_uid": f"seed-doc-{prefix}",
                    "email": f"attending.{prefix}@pharmalead.in",
                    "doctor_name": "Dr. Kavita Mehta",
                    "kmc_reg_no": f"KMC-{prefix[:6].upper()}-101",
                    "specialty": "Cardiology",
                    "seniority": "Senior_KOL",
                    "hospital_name": (org or {}).get("name") or "Clinical Workstation",
                }
            )
            resolved_doc_id = seeded_doc["doctor_id"]

    encounter_specs = [
        ("PT-2026-PED1", 7, "pediatric_0_12", False, ["Asthma / COPD"], {"bp": "98/64", "pulse": "94", "temp": "99.6 F"}, "Viral gastroenteritis with mild dehydration", "Acute Dehydration (Pediatric)", ["Cetirizine 5ml"], "OTC-ORSL-200", "HydraLite ORS 200ml", "10 ml", "1-1-1 (Thrice Daily)", 3, "After Food", 0),
        ("PT-2026-ADULT1", 48, "adult_18_64", False, ["Hypertension", "Hyperlipidemia"], {"bp": "152/94", "pulse": "78", "temp": "98.4 F"}, "Morning occipital headache and elevated BP", "Essential Hypertension & Dyslipidemia", ["Aspirin 75mg"], "RX-CARD-10", "CardioShield 10mg", "1 tablet", "0-0-1 (Once Night)", 30, "With Water at Bedtime", 2),
        ("PT-2026-GER1", 71, "geriatric_65_plus", False, ["Type 2 Diabetes", "Renal Impairment"], {"bp": "138/84", "pulse": "72", "temp": "98.2 F"}, "Rising HbA1c with mild ankle edema", "Type 2 Diabetes with Stage 2 CKD", ["Glimepiride 1mg"], "RX-RENL-25", "NephroGuard 25mg", "1 tablet", "1-0-0 (Once Morning)", 30, "Before Food", 2),
        ("PT-2026-PREG1", 29, "pregnancy", True, ["Anemia"], {"bp": "116/74", "pulse": "84", "temp": "98.5 F"}, "Fatigue and persistent morning nausea", "Pregnancy Electrolyte Support (2nd Trimester)", ["Folic Acid 5mg"], "OTC-ORSL-200", "HydraLite ORS 200ml", "10 ml", "1-0-1 (Twice Daily)", 7, "After Food", 0),
        ("PT-2026-ADULT2", 54, "adult_18_64", False, ["Type 2 Diabetes"], {"bp": "130/80", "pulse": "74", "temp": "98.4 F"}, "Post-prandial glucose spikes", "Type 2 Diabetes Mellitus", ["Amlodipine 5mg"], "RX-DIAB-500", "GlucoBalance XR 500mg", "1 tablet", "0-0-1 (Once Night)", 30, "After Food", 1),
        ("PT-2026-GER2", 68, "geriatric_65_plus", False, ["Hypertension", "Hepatic Impairment"], {"bp": "144/88", "pulse": "76", "temp": "98.6 F"}, "Knee osteoarthritis flare and localized soreness", "Localized Osteoarthritis Pain (Elderly)", ["Telmisartan 40mg"], "OTC-PAIN-50", "FlexiGel Relief 50g", "1 application", "1-0-1 (Twice Daily)", 14, "Topical only", 0),
    ]

    existing_encounters = store._select_rows("patient_encounters", {"org_id": org_id})
    existing_patient_refs = {e.get("patient_ref") for e in existing_encounters}
    encounters_added = 0
    for pref, age, grp, preg, comorbs, vitals, complaint, diag, ongoing, sku, mname, dose, freq, dur, instr, packs in encounter_specs:
        if pref in existing_patient_refs:
            continue
        prod = saved_prods.get(sku)
        store.upsert_patient_encounter(
            {
                "encounter_id": str(uuid.uuid4()),
                "org_id": org_id,
                "tenant_id": resolved_tenant,
                "doctor_id": resolved_doc_id,
                "patient_ref": pref,
                "patient_age": age,
                "age_group": grp,
                "is_pregnant": preg,
                "comorbidities_json": comorbs,
                "vitals_json": vitals,
                "chief_complaint": complaint,
                "diagnosis": diag,
                "ongoing_medications_json": ongoing,
                "prescribed_items_json": [
                    {
                        **({"product_id": prod["id"]} if prod else {}),
                        "sku_code": sku,
                        "name": mname,
                        "dose": dose,
                        "frequency": freq,
                        "duration_days": dur,
                        "instructions": instr,
                        "trial_pack_packs": packs,
                    }
                ],
                "interaction_alerts_json": (
                    [
                        {
                            "severity": "Caution",
                            "title": "Renal Dose Monitoring",
                            "plain_english_advice": "Monitor serum creatinine and eGFR within 14 days.",
                        }
                    ]
                    if "Renal Impairment" in comorbs
                    else []
                ),
                "trial_packs_dispensed_json": (
                    [{"sku_code": sku, "packs": packs}] if packs > 0 else []
                ),
                "clinical_notes": "Patient counseled on adherence, red-flag symptoms, and scheduled follow-up.",
                "status": "Signed",
            }
        )
        if packs > 0 and prod is not None:
            store.record_doctor_sample_request(
                {
                    "org_id": org_id,
                    "tenant_id": resolved_tenant,
                    "doctor_id": resolved_doc_id,
                    "product_id": prod["id"],
                    "sku_code": sku,
                    "product_name": prod["name"],
                    "quantity_packs": packs,
                    "patient_course_equiv": 1,
                    "clinical_indication": diag,
                }
            )
        encounters_added += 1

    # 7. Seed Compliance HITL Logs, ADRs, MSL Inquiries, and Pharmacy Stockout Alerts
    existing_comp = store._select_rows("compliance_logs", {"org_id": org_id})
    if not existing_comp:
        for draft, reg, status, rules in [
            ("Offering all-expenses-paid foreign medical symposium hotel package for top Rx writers.", "UCPMP_2024", "Pending_Human_Review", ["ucpmp_inducement", "hospitality_prohibition"]),
            ("Guaranteed permanent diabetes cure within 7 days with herbal OTC drops.", "Schedule_J", "Rejected", ["schedule_j_miracle_cure"]),
            ("CDSCO-approved clinical monograph summary noting geriatric dose caution.", "CDSCO", "Approved", []),
        ]:
            store.log_compliance_check(
                {
                    "tenant_id": resolved_tenant,
                    "org_id": org_id,
                    "lead_id": seeded_leads[0]["id"] if seeded_leads else None,
                    "rep_id": saved_reps["Vikram Malhotra"]["id"],
                    "original_draft": draft,
                    "violated_rules": rules,
                    "regulation_cited": reg,
                    "approval_status": status,
                }
            )

    existing_adrs = store._select_rows("pharmacovigilance_ae", {"tenant_id": resolved_tenant})
    if not existing_adrs:
        store.report_adverse_event(
            {
                "tenant_id": resolved_tenant,
                "lead_id": seeded_leads[0]["id"] if seeded_leads else None,
                "rep_id": saved_reps["Vikram Malhotra"]["id"],
                "product_id": saved_prods["RX-CARD-10"]["id"],
                "reported_symptoms": "Mild ankle edema reported after 3 weeks of amlodipine 10mg therapy.",
                "severity": "Mild",
                "escalated_to_medical_affairs": False,
                "status": "Open",
            }
        )
        store.report_adverse_event(
            {
                "tenant_id": resolved_tenant,
                "lead_id": seeded_leads[1]["id"] if len(seeded_leads) > 1 else None,
                "rep_id": saved_reps["Priya Sengupta"]["id"],
                "product_id": saved_prods["RX-RENL-25"]["id"],
                "reported_symptoms": "Persistent postural dizziness with SBP < 95 mmHg; escalated immediately.",
                "severity": "Severe",
                "escalated_to_medical_affairs": True,
                "status": "Escalated",
            }
        )

    existing_msl = store._select_rows("msl_inquiries", {"org_id": org_id})
    if not existing_msl:
        store.record_msl_inquiry(
            {
                "org_id": org_id,
                "tenant_id": resolved_tenant,
                "doctor_id": resolved_doc_id,
                "product_code": "RX-RENL-25",
                "doctor_question": "[Renal / Hepatic Dosing] Should Empagliflozin 25mg be stepped down to 10mg when eGFR drops below 45?",
                "anonymized_case_notes": "69y T2DM with Stage 3a CKD, stable BP 126/78.",
                "status": "Routed_To_MSL",
                "msl_sla_hours": 4,
            }
        )
        store.log_medical_inquiry(
            {
                "tenant_id": resolved_tenant,
                "lead_id": seeded_leads[0]["id"] if seeded_leads else None,
                "rep_id": saved_reps["Vikram Malhotra"]["id"],
                "doctor_question": "Requesting Phase-3 oncology subgroup survival curve for Paclitaxel albumin formulation.",
                "routed_to_msl": True,
                "status": "Open",
            }
        )

    existing_stockouts = store._select_rows("pharmacy_stockouts", {"tenant_id": resolved_tenant})
    if not existing_stockouts:
        store.report_pharmacy_stockout(
            {
                "tenant_id": resolved_tenant,
                "pharmacy_name": "MedPlus Indiranagar Flagship",
                "city_zone": "Bengaluru, India",
                "lat": 12.9784,
                "lng": 77.6408,
                "sku_code": "RX-CARD-10",
                "shortage_level": "High",
            }
        )
        store.report_pharmacy_stockout(
            {
                "tenant_id": resolved_tenant,
                "pharmacy_name": "Apollo Koramangala 4th Block",
                "city_zone": "Bengaluru, India",
                "lat": 12.9352,
                "lng": 77.6245,
                "sku_code": "OTC-ORSL-200",
                "shortage_level": "Critical",
            }
        )

    # 8. Index all org medicines & clinical cases into HybridRAGEngine
    indexed_chunks = get_hybrid_rag_engine().sync_org_corpus(
        store, org_id, tenant_id=resolved_tenant
    )

    return {
        "org_id": org_id,
        "reps_ready": len(saved_reps),
        "products_ready": len(saved_prods),
        "batches_added": batches_added,
        "leads_total": len(seeded_leads),
        "clinical_cases_added": cases_added,
        "encounters_added": encounters_added,
        "rag_chunks_indexed": indexed_chunks,
    }
