
from __future__ import annotations

from datetime import datetime, timedelta, timezone
import json
import sys
import uuid
from pathlib import Path
from typing import Any

import pandas as pd

REPO_ROOT = Path(__file__).resolve().parents[1]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from backend.database.dual_store import DualStore
from backend.ml.inference_engine import evaluate_lead
from backend.services.compliance_firewall import screen_promotional_draft
from backend.services.drug_safety_engine import evaluate_medicine_safety
from backend.services.inventory_engine import create_medicine_batch
from backend.services.routing_engine import assign_best_rep

DEFAULT_TENANT_ID = "11111111-1111-4111-8111-111111111111"
DEFAULT_ORG_ID = "org_default_pharma"
ML_DIR = Path(__file__).resolve().parent / "ml"

SEED_PRODUCTS: list[dict[str, Any]] = [
    {"sku_code": "RX-CARD-10", "name": "CardioShield 10mg", "track_type": "Rx", "therapeutic_category": "Cardiology", "composition": "Amlodipine Besilate 10mg", "rx_required": True, "approved_indications": "Essential hypertension and chronic stable angina", "contraindications": "Severe hypotension, cardiogenic shock", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 12, "mrp_inr": 245.0, "retailer_margin_pct": 16.0},
    {"sku_code": "RX-CARD-20", "name": "LipidStat 20mg", "track_type": "Rx", "therapeutic_category": "Cardiology", "composition": "Atorvastatin Calcium 20mg", "rx_required": True, "approved_indications": "Primary hypercholesterolemia", "contraindications": "Active liver disease, pregnancy", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 12, "mrp_inr": 310.0, "retailer_margin_pct": 16.0},
    {"sku_code": "RX-ONCO-50", "name": "OncoVax Targeted 50mg", "track_type": "Rx", "therapeutic_category": "Oncology", "composition": "Osimertinib 50mg", "rx_required": True, "approved_indications": "Adjuvant solid tumor protocol", "contraindications": "Severe neutropenia, pregnancy", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 6, "mrp_inr": 4850.0, "retailer_margin_pct": 12.0},
    {"sku_code": "RX-NEUR-05", "name": "NeuroCalm 5mg (Controlled)", "track_type": "Rx", "therapeutic_category": "Neurology", "composition": "Clonazepam 5mg", "rx_required": True, "approved_indications": "Acute refractory seizure episodes", "contraindications": "Respiratory depression", "is_controlled_sedative": True, "ucpcp_annual_sample_cap": 0, "mrp_inr": 195.0, "retailer_margin_pct": 14.0},
    {"sku_code": "RX-NEUR-25", "name": "Cogniva 25mg", "track_type": "Rx", "therapeutic_category": "Neurology", "composition": "Pregabalin 25mg", "rx_required": True, "approved_indications": "Neuropathic pain management", "contraindications": "Renal clearance < 30 mL/min", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 12, "mrp_inr": 380.0, "retailer_margin_pct": 16.0},
    {"sku_code": "RX-DIAB-500", "name": "GlycoNorm XR 500mg", "track_type": "Rx", "therapeutic_category": "Diabetology", "composition": "Metformin Hydrochloride 500mg", "rx_required": True, "approved_indications": "Type 2 Diabetes Mellitus glycemic control", "contraindications": "Diabetic ketoacidosis", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 12, "mrp_inr": 165.0, "retailer_margin_pct": 18.0},
    {"sku_code": "RX-DIAB-100", "name": "InsuGlide 100mg", "track_type": "Rx", "therapeutic_category": "Diabetology", "composition": "Sitagliptin 100mg", "rx_required": True, "approved_indications": "Post-prandial glycemic control", "contraindications": "Type 1 diabetes", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 12, "mrp_inr": 420.0, "retailer_margin_pct": 16.0},
    {"sku_code": "RX-GENM-625", "name": "BioClav 625mg", "track_type": "Rx", "therapeutic_category": "General_Medicine", "composition": "Amoxicillin 500mg + Clavulanic Acid 125mg", "rx_required": True, "approved_indications": "Community-acquired bacterial infections", "contraindications": "Penicillin hypersensitivity", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 12, "mrp_inr": 215.0, "retailer_margin_pct": 18.0},
    {"sku_code": "RX-GENM-40", "name": "GastroGuard 40mg", "track_type": "Rx", "therapeutic_category": "General_Medicine", "composition": "Pantoprazole 40mg", "rx_required": True, "approved_indications": "GERD and erosive esophagitis", "contraindications": "Known PPI hypersensitivity", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 12, "mrp_inr": 140.0, "retailer_margin_pct": 20.0},
    {"sku_code": "OTC-PAIN-50", "name": "QuickFlex Pain Gel 50g", "track_type": "OTC", "therapeutic_category": "OTC_Retail", "composition": "Menthol 5% + Methyl Salicylate Topical Base", "rx_required": False, "approved_indications": "Topical relief for muscular sprains", "contraindications": "Do not apply on broken skin", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 0, "mrp_inr": 135.0, "retailer_margin_pct": 24.0},
    {"sku_code": "OTC-COUG-100", "name": "HerbaEase Cough Syrup 100ml", "track_type": "OTC", "therapeutic_category": "OTC_Retail", "composition": "Tulsi + Honey + Ginger Herbal Extract", "rx_required": False, "approved_indications": "Soothing relief for dry cough", "contraindications": "Children under 2 years", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 0, "mrp_inr": 115.0, "retailer_margin_pct": 25.0},
    {"sku_code": "OTC-VITA-200", "name": "VitaBoost Daily Syrup 200ml", "track_type": "OTC", "therapeutic_category": "OTC_Retail", "composition": "Multivitamin + Zinc 20mg", "rx_required": False, "approved_indications": "Daily micronutrient supplementation", "contraindications": "Hypervitaminosis", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 0, "mrp_inr": 195.0, "retailer_margin_pct": 22.0},
    {"sku_code": "OTC-DERM-30", "name": "DermaRelief Soothing Cream 30g", "track_type": "OTC", "therapeutic_category": "OTC_Retail", "composition": "Calamine + Aloe Botanical Emollient", "rx_required": False, "approved_indications": "Minor skin irritation and dryness", "contraindications": "External use only", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 0, "mrp_inr": 160.0, "retailer_margin_pct": 26.0},
    {"sku_code": "OTC-ORSL-200", "name": "HydroElectrolyte Tetra 200ml", "track_type": "OTC", "therapeutic_category": "OTC_Retail", "composition": "Oral Rehydration Salts + Dextrose + Electrolyte", "rx_required": False, "approved_indications": "Oral rehydration and electrolyte balance", "contraindications": "Severe renal anuria", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 0, "mrp_inr": 42.0, "retailer_margin_pct": 28.0},
    {"sku_code": "OTC-DIGE-15", "name": "DigestFast Antacid Sachet", "track_type": "OTC", "therapeutic_category": "OTC_Retail", "composition": "Magnesium Hydroxide + Simethicone", "rx_required": False, "approved_indications": "Occasional acidity and heartburn", "contraindications": "Severe abdominal pain of unknown origin", "is_controlled_sedative": False, "ucpcp_annual_sample_cap": 0, "mrp_inr": 12.0, "retailer_margin_pct": 30.0},
]


def seed_database(store: DualStore | None = None, lead_limit: int = 80) -> dict[str, int]:
    """Idempotently populate relational store & Firestore live collections."""
    store = store or DualStore()
    store.upsert_tenant({"id": DEFAULT_TENANT_ID, "name": "Apex Pharma India", "slug": "apex-pharma-india"})
    store.upsert_organization(
        {
            "org_id": DEFAULT_ORG_ID,
            "tenant_id": DEFAULT_TENANT_ID,
            "name": "Apex Pharma India",
            "license_no": "DL-KA-2024-0001",
            "admin_email": "admin@apexpharma.in",
            "firebase_uid": "firebase-apex-admin",
            "org_code": "PL-APEX01",
        }
    )

    # 1. Seed 20 reps (preserve active_lead_count if rep already exists)
    reps_data = json.loads((ML_DIR / "seed_reps.json").read_text(encoding="utf-8"))
    seeded_reps = []
    for rep in reps_data:
        rep_payload = {k: v for k, v in rep.items() if k != "city"}
        rep_payload["tenant_id"] = DEFAULT_TENANT_ID
        rep_payload["org_id"] = DEFAULT_ORG_ID
        existing_rep = store._get_by_id("sales_reps", rep_payload["id"])
        if existing_rep is not None:
            rep_payload["active_lead_count"] = existing_rep["active_lead_count"]
        seeded_reps.append(store.upsert_sales_rep(rep_payload))

    # 2. Seed 15 products with composition & age-group suitability matrices
    seeded_products = []
    for prod in SEED_PRODUCTS:
        pid = str(uuid.uuid5(uuid.NAMESPACE_DNS, f"pharmalead-sku-{prod['sku_code']}"))
        eval_res = evaluate_medicine_safety(
            composition=prod["composition"],
            target_age_groups=["adult_18_64"] if prod["track_type"] == "Rx" else ["pediatric_0_12", "adult_18_64", "geriatric_65_plus"],
            rx_required=bool(prod["rx_required"]),
            track_type=prod["track_type"],
            name=prod["name"],
        )
        seeded_products.append(
            store.upsert_product(
                {
                    "id": pid,
                    "tenant_id": DEFAULT_TENANT_ID,
                    "org_id": DEFAULT_ORG_ID,
                    "age_group_suitability": eval_res["age_group_suitability"],
                    "safety_score": eval_res["safety_score"],
                    "safety_verdict": "Restricted" if prod["is_controlled_sedative"] else eval_res["safety_verdict"],
                    "xai_safety_rationale": eval_res["xai_safety_rationale"],
                    **prod,
                }
            )
        )

    rx_products = [p for p in seeded_products if p["track_type"] == "Rx" and not p["is_controlled_sedative"]]
    otc_products = [p for p in seeded_products if p["track_type"] == "OTC"]

    # 3. Seed 80 leads + deterministic opportunities
    df = pd.read_csv(ML_DIR / "pharma_leads_training.csv").head(lead_limit)
    seeded_leads = []
    stages = ["Discovery_Meeting", "Sample_Or_Scheme_Eval", "Negotiation", "Closed_Won"]

    for idx, row in df.iterrows():
        lead_dict = row.to_dict()
        existing_lead = store._get_by_id("leads", lead_dict["lead_id"])
        eval_res = evaluate_lead(lead_dict)

        lead_payload = {
            "id": lead_dict["lead_id"],
            "tenant_id": DEFAULT_TENANT_ID,
            "org_id": DEFAULT_ORG_ID,
            "full_name": lead_dict["full_name"],
            "organization_name": lead_dict["organization_name"],
            "organization_type": lead_dict["organization_type"],
            "track_type": lead_dict["track_type"],
            "specialty": lead_dict["specialty"],
            "city_zone": lead_dict["city_zone"],
            "lat": float(lead_dict["lat"]),
            "lng": float(lead_dict["lng"]),
            "source": lead_dict["source"],
            "consent_verified": bool(lead_dict["consent_verified"]),
            "status": "Qualified" if eval_res["ml_score"] >= 45.0 else "Enriched",
            "rules_score": eval_res["rules_score"],
            "ml_score": eval_res["ml_score"],
            "ai_confidence": eval_res["ai_confidence"],
            "priority": eval_res["priority"],
            "kol_influence_score": 82.0 if lead_dict["is_dept_head"] else 30.0,
        }
        if existing_lead and existing_lead.get("assigned_rep_id"):
            lead_payload["assigned_rep_id"] = existing_lead["assigned_rep_id"]
            lead_payload["sla_deadline_at"] = existing_lead.get("sla_deadline_at")
            lead_payload["sla_breached"] = existing_lead.get("sla_breached", False)

        saved_lead = store.create_or_update_lead(lead_payload)

        if not saved_lead.get("assigned_rep_id"):
            assign_best_rep(
                store,
                DEFAULT_TENANT_ID,
                saved_lead,
                change_reason="Initial seed territory routing",
            )

        opp_id = str(uuid.uuid5(uuid.NAMESPACE_DNS, f"pharmalead-opp-{saved_lead['id']}"))
        store.upsert_opportunity(
            {
                "id": opp_id,
                "tenant_id": DEFAULT_TENANT_ID,
                "lead_id": saved_lead["id"],
                "stage": stages[idx % len(stages)],
                "estimated_value_inr": 85000.0 if saved_lead["track_type"] == "Rx" else 42000.0,
                "conversion_probability": eval_res["conversion_probability"],
                "stall_risk": "High" if idx % 9 == 0 else "Low",
                "next_best_action": (
                    eval_res["counterfactual_recommendations"][0]["action"]
                    if eval_res["counterfactual_recommendations"]
                    else "Follow up with monograph"
                ),
            }
        )
        seeded_leads.append(saved_lead)

    # 4. Idempotent sample/scheme ledger & compliance logs
    for idx in range(min(5, len(seeded_leads))):
        lead = seeded_leads[idx]
        rep_id = seeded_reps[idx % len(seeded_reps)]["id"]
        ledger_id = str(uuid.uuid5(uuid.NAMESPACE_DNS, f"pharmalead-seed-ledger-{lead['id']}"))
        if store._get_by_id("sample_and_scheme_ledger", ledger_id) is None:
            if lead["track_type"] == "Rx":
                store.record_sample_or_scheme(
                    {
                        "id": ledger_id,
                        "tenant_id": DEFAULT_TENANT_ID,
                        "lead_id": lead["id"],
                        "rep_id": rep_id,
                        "product_id": rx_products[idx % len(rx_products)]["id"],
                        "entry_type": "Rx_Sample",
                        "quantity_packs": 2,
                        "patient_course_equiv": 1,
                    }
                )
            else:
                store.record_sample_or_scheme(
                    {
                        "id": ledger_id,
                        "tenant_id": DEFAULT_TENANT_ID,
                        "lead_id": lead["id"],
                        "rep_id": rep_id,
                        "product_id": otc_products[idx % len(otc_products)]["id"],
                        "entry_type": "OTC_Trade_Scheme",
                        "quantity_packs": 10,
                        "patient_course_equiv": 0,
                    }
                )

    existing_comp = store._select_rows("compliance_logs", {"tenant_id": DEFAULT_TENANT_ID})
    if len(existing_comp) == 0 and len(seeded_leads) >= 2:
        screen_promotional_draft(
            store,
            DEFAULT_TENANT_ID,
            "CardioShield 10mg is indicated for essential hypertension per CDSCO monograph.",
            lead_id=seeded_leads[0]["id"],
            rep_id=seeded_reps[0]["id"],
            org_id=DEFAULT_ORG_ID,
        )
        screen_promotional_draft(
            store,
            DEFAULT_TENANT_ID,
            "Guaranteed cure for diabetes with zero side effects plus free flight to Goa!",
            lead_id=seeded_leads[1]["id"],
            rep_id=seeded_reps[1]["id"],
            org_id=DEFAULT_ORG_ID,
        )

    # 5. Idempotent Medicine Batch Stock & Shelf-Life Ledger
    today = datetime.now(timezone.utc).date()
    seed_batches = [
        {
            "product_code": "RX-CARD-10",
            "batch_number": "CS-2026-A1",
            "stock_quantity": 420,
            "storage_condition": "Room Temp <25C",
            "max_storage_days": 730,
            "manufactured_date": (today - timedelta(days=180)).isoformat(),
            "expiry_date": (today + timedelta(days=365)).isoformat(),
            "daily_burn_rate": 6.5,
        },
        {
            "product_code": "RX-ONCO-50",
            "batch_number": "OV-2026-COLD2",
            "stock_quantity": 64,
            "storage_condition": "2-8C Cold Chain",
            "max_storage_days": 180,
            "manufactured_date": (today - timedelta(days=145)).isoformat(),
            "expiry_date": (today + timedelta(days=34)).isoformat(),
            "daily_burn_rate": 2.4,
        },
        {
            "product_code": "RX-DIAB-500",
            "batch_number": "GN-2026-LOW9",
            "stock_quantity": 18,
            "storage_condition": "Room Temp <25C",
            "max_storage_days": 730,
            "manufactured_date": (today - timedelta(days=120)).isoformat(),
            "expiry_date": (today + timedelta(days=280)).isoformat(),
            "daily_burn_rate": 3.0,
        },
        {
            "product_code": "OTC-PAIN-50",
            "batch_number": "QF-2026-B4",
            "stock_quantity": 950,
            "storage_condition": "Cool Dry <30C",
            "max_storage_days": 900,
            "manufactured_date": (today - timedelta(days=90)).isoformat(),
            "expiry_date": (today + timedelta(days=520)).isoformat(),
            "daily_burn_rate": 14.0,
        },
        {
            "product_code": "OTC-ORSL-200",
            "batch_number": "HY-2026-Q1",
            "stock_quantity": 140,
            "storage_condition": "Cool Dry <30C",
            "max_storage_days": 365,
            "manufactured_date": (today - timedelta(days=370)).isoformat(),
            "expiry_date": (today - timedelta(days=5)).isoformat(),
            "daily_burn_rate": 12.0,
        },
    ]
    for b in seed_batches:
        bid = str(uuid.uuid5(uuid.NAMESPACE_DNS, f"{DEFAULT_ORG_ID}:{b['product_code']}:{b['batch_number']}"))
        if store._get_by_id("medicine_batches", bid) is None:
            create_medicine_batch(store, DEFAULT_ORG_ID, DEFAULT_TENANT_ID, {"batch_id": bid, **b})

    # 6. Idempotent Senior KOL -> Junior Peculiar Clinical Cases
    seed_cases = [
        {
            "case_id": str(uuid.uuid5(uuid.NAMESPACE_DNS, "pharmalead-case-cardio-01")),
            "doctor_id": seeded_leads[0]["id"] if seeded_leads else None,
            "doctor_name": "Dr. Rajesh Kulkarni (HOD Cardiology)",
            "doctor_seniority": "Senior_KOL",
            "hospital_name": "Manipal Hospital",
            "specialty": "Cardiology",
            "case_summary": "Elderly hypertensive patient with refractory exertional angina and mild diabetic nephropathy responding poorly to beta-blocker monotherapy.",
            "peculiar_flags": ["Refractory Angina", "CKD Stage 2", "Elderly Polypharmacy"],
            "prescribed_product_code": "RX-CARD-10",
            "patient_age_group": "geriatric_65_plus",
            "outcome_notes": "BP stabilized at 128/78 mmHg within 10 days with zero pedal edema.",
        },
        {
            "case_id": str(uuid.uuid5(uuid.NAMESPACE_DNS, "pharmalead-case-onco-02")),
            "doctor_id": None,
            "doctor_name": "Dr. Nandini Iyer (Director Oncology)",
            "doctor_seniority": "Senior_KOL",
            "hospital_name": "Aster CMI Hospital",
            "specialty": "Oncology",
            "case_summary": "Post-resection solid tumor adult patient showing transient fatigue and elevated inflammatory markers requiring targeted adjuvant maintenance.",
            "peculiar_flags": ["Adjuvant Solid Tumor", "Biomarker Positive"],
            "prescribed_product_code": "RX-ONCO-50",
            "patient_age_group": "adult_18_64",
            "outcome_notes": "Progression-free marker stability at 12-week review.",
        },
        {
            "case_id": str(uuid.uuid5(uuid.NAMESPACE_DNS, "pharmalead-case-peds-03")),
            "doctor_id": None,
            "doctor_name": "Dr. Kavita Shetty (Senior Pediatrician)",
            "doctor_seniority": "Senior_KOL",
            "hospital_name": "Apollo Hospitals",
            "specialty": "General_Medicine",
            "case_summary": "Pediatric acute post-viral dehydration with recurrent emesis and poor oral intake needing rapid hypotonic electrolyte restoration.",
            "peculiar_flags": ["Pediatric Dehydration", "Post-Viral Emesis"],
            "prescribed_product_code": "OTC-ORSL-200",
            "patient_age_group": "pediatric_0_12",
            "outcome_notes": "Full hydration recovery within 8 hours without IV admission.",
        },
        {
            "case_id": str(uuid.uuid5(uuid.NAMESPACE_DNS, "pharmalead-case-diab-04")),
            "doctor_id": None,
            "doctor_name": "Dr. Suresh Menon (Chief Endocrinologist)",
            "doctor_seniority": "Consultant",
            "hospital_name": "Fortis Hospital",
            "specialty": "Diabetology",
            "case_summary": "Post-prandial glycemic spikes in adult Type 2 diabetes patient intolerant to immediate-release sulfonylureas.",
            "peculiar_flags": ["Post-Prandial Spike", "Sulfonylurea Intolerance"],
            "prescribed_product_code": "RX-DIAB-100",
            "patient_age_group": "adult_18_64",
            "outcome_notes": "HbA1c dropped 0.9% over 90 days without hypoglycemia.",
        },
    ]
    for case in seed_cases:
        if store._get_by_id("clinical_case_prescriptions", case["case_id"]) is None:
            store.log_clinical_case({"tenant_id": DEFAULT_TENANT_ID, "org_id": DEFAULT_ORG_ID, **case})

    return {
        "reps": len(seeded_reps),
        "products": len(seeded_products),
        "leads": len(seeded_leads),
    }


if __name__ == "__main__":
    summary = seed_database()
    print(f"Seeded PharmaLead AI database: {json.dumps(summary)}")
