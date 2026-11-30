"""
Enterprise SaaS Integration Tests for PharmaLead AI:
1. Multi-Tenant Organization Auth (`org-signup`, `org-login`, Firestore sync) & Tenant Isolation
2. Medicine Composition & Age-Group Safety Evaluator + Unprescribed OTC Sale Blocking
3. Medicine Batch Stock, Storage & Shelf-Life Predictive FEFO Ledger
4. Senior-to-Junior Doctor Peculiar-Case Treatment Recommendations (TF-IDF + NetworkX + Safety)
"""

from __future__ import annotations

import unittest
from datetime import datetime, timedelta, timezone

from fastapi.testclient import TestClient

from backend.database.dual_store import DualStore
from backend.main import app
from backend.seed_db import seed_database


class TestEnterpriseFeatures(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.store = DualStore(
            supabase_url="",
            supabase_key="",
            firebase_credentials_path="",
            local_db_path=":memory:",
        )
        app.state.store = cls.store
        seed_database(cls.store, lead_limit=15)
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.store.close()

    def test_multi_tenant_org_signup_login_and_isolation(self) -> None:
        # 1. Sign up two independent pharma organizations
        signup_a = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "Alpha BioPharma",
                "license_no": "DL-MH-2026-1001",
                "admin_email": "admin@alphabiopharma.in",
                "firebase_id_token": "dev:uid-alpha-01:admin@alphabiopharma.in",
            },
        )
        self.assertEqual(signup_a.status_code, 200)
        data_a = signup_a.json()
        org_a = data_a["org_id"]
        self.assertTrue(data_a["authenticated"])
        self.assertEqual(data_a["firebase_uid"], "uid-alpha-01")
        self.assertEqual(data_a["initial_reps_created"], 2)

        signup_b = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "Beta MedTech",
                "license_no": "DL-DL-2026-2002",
                "admin_email": "admin@betamedtech.in",
            },
        )
        self.assertEqual(signup_b.status_code, 200)
        org_b = signup_b.json()["org_id"]
        self.assertNotEqual(org_a, org_b)

        # Verify Firestore `organizations` mirror captured both orgs
        live_orgs = self.store.get_live_collection(DualStore.FIRESTORE_ORGANIZATIONS)
        self.assertIn(org_a, live_orgs)
        self.assertIn(org_b, live_orgs)

        # 2. Verify org-login via Firebase fallback token and org_code
        login_resp = self.client.post(
            "/api/auth/org-login",
            json={
                "admin_email": "admin@alphabiopharma.in",
                "org_code": data_a["org_code"],
            },
        )
        self.assertEqual(login_resp.status_code, 200)
        self.assertEqual(login_resp.json()["org_id"], org_a)

        bad_login = self.client.post(
            "/api/auth/org-login",
            json={"admin_email": "unknown@nope.in", "org_code": "PL-WRONG"},
        )
        self.assertEqual(bad_login.status_code, 401)

        # 3. Verify strict tenant isolation across leads & products via X-Org-ID
        ingest_a = self.client.post(
            "/api/leads/ingest",
            headers={"X-Org-ID": org_a},
            json={
                "full_name": "Dr. Alpha Cardiologist",
                "organization_name": "Apollo Mumbai",
                "organization_type": "Hospital",
                "track_type": "Rx",
                "specialty": "Cardiology",
            },
        )
        self.assertEqual(ingest_a.status_code, 200)

        leads_a = self.client.get("/api/leads", headers={"X-Org-ID": org_a}).json()
        leads_b = self.client.get("/api/leads", headers={"X-Org-ID": org_b}).json()
        self.assertEqual(leads_a["count"], 1)
        self.assertEqual(leads_b["count"], 0)

        prods_b = self.client.get("/api/products", headers={"X-Org-ID": org_b}).json()
        self.assertEqual(prods_b["count"], 0)

    def test_drug_safety_evaluation_and_unprescribed_otc_blocking(self) -> None:
        signup = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "SafetyCheck Pharma",
                "license_no": "DL-KA-2026-3003",
                "admin_email": "qa@safetycheck.in",
            },
        ).json()
        org_id = signup["org_id"]
        headers = {"X-Org-ID": org_id}

        # 1. Safe Adult Rx drug
        safe_resp = self.client.post(
            "/api/products/register",
            headers=headers,
            json={
                "sku_code": "RX-AML-10",
                "name": "Vasoguard 10mg",
                "composition": "Amlodipine Besilate 10mg",
                "track_type": "Rx",
                "rx_required": True,
                "target_age_groups": ["adult_18_64"],
            },
        )
        self.assertEqual(safe_resp.status_code, 200)
        safe_json = safe_resp.json()
        self.assertTrue(safe_json["registered"])
        self.assertFalse(safe_json["blocked"])
        self.assertIn("adult_18_64", safe_json["evaluation"]["age_group_suitability"])

        # 2. Unsafe: Schedule-H / Banned FDC pushed on OTC for pediatric_0_12 -> Alert + Block
        unsafe_resp = self.client.post(
            "/api/products/register",
            headers=headers,
            json={
                "sku_code": "OTC-UNSAFE-01",
                "name": "KiddoFast Cipro-Nime",
                "composition": "Nimesulide 100mg + Ciprofloxacin 500mg",
                "track_type": "OTC",
                "rx_required": False,
                "target_age_groups": ["pediatric_0_12"],
            },
        )
        self.assertEqual(unsafe_resp.status_code, 200)
        unsafe_json = unsafe_resp.json()
        self.assertTrue(unsafe_json["blocked"])
        self.assertTrue(unsafe_json["alert_triggered"])
        self.assertEqual(unsafe_json["safety_verdict"], "Blocked_Unsafe")
        self.assertTrue(unsafe_json["evaluation"]["unprescribed_sale_alert"])
        self.assertIsNotNone(unsafe_json["compliance_log"])
        self.assertEqual(unsafe_json["live_alert"]["severity"], "Critical")

        # Compliance Queue + Live Alerts immediately reflect violation
        comp_logs = self.client.get("/api/compliance/logs", headers=headers).json()["logs"]
        self.assertGreaterEqual(len(comp_logs), 1)
        self.assertEqual(comp_logs[0]["regulation_cited"], "CDSCO")

        # Attempting sample/scheme dispatch for Blocked_Unsafe product returns 422
        lead = self.client.post(
            "/api/leads/ingest",
            headers=headers,
            json={"full_name": "City Chemist", "organization_type": "Pharmacy", "track_type": "OTC"},
        ).json()["lead"]
        reps = self.client.get("/api/reps", headers=headers).json()["reps"]
        dispatch_resp = self.client.post(
            "/api/samples-schemes/dispatch",
            headers=headers,
            json={
                "lead_id": lead["id"],
                "rep_id": reps[0]["id"],
                "product_id": unsafe_json["product"]["id"],
                "entry_type": "OTC_Trade_Scheme",
                "quantity_packs": 5,
            },
        )
        self.assertEqual(dispatch_resp.status_code, 422)

    def test_batch_inventory_expiry_and_stockout_prediction(self) -> None:
        signup = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "ColdChain Bio",
                "license_no": "DL-TN-2026-4004",
                "admin_email": "supply@coldchainbio.in",
            },
        ).json()
        headers = {"X-Org-ID": signup["org_id"]}
        today = datetime.now(timezone.utc).date()

        # Expiring soon (<60 days) + low stock batch
        soon_resp = self.client.post(
            "/api/inventory/batches",
            headers=headers,
            json={
                "product_code": "RX-ONCO-50",
                "batch_number": "COLD-EXP-30",
                "stock_quantity": 30,
                "storage_condition": "2-8C Cold Chain",
                "max_storage_days": 180,
                "manufactured_date": (today - timedelta(days=150)).isoformat(),
                "expiry_date": (today + timedelta(days=25)).isoformat(),
                "daily_burn_rate": 3.0,
            },
        )
        self.assertEqual(soon_resp.status_code, 200)
        b_soon = soon_resp.json()["batch"]
        self.assertEqual(b_soon["days_until_expiry"], 25)
        self.assertEqual(b_soon["predicted_stockout_days"], 10.0)
        self.assertIn("EXPIRING_SOON", b_soon["status_flags"])
        self.assertIn("LOW_STOCK", b_soon["status_flags"])

        # Expired batch -> EXPIRED_BLOCKED
        exp_resp = self.client.post(
            "/api/inventory/batches",
            headers=headers,
            json={
                "product_code": "RX-CARD-10",
                "batch_number": "EXPIRED-01",
                "stock_quantity": 50,
                "storage_condition": "Room Temp <25C",
                "max_storage_days": 365,
                "manufactured_date": (today - timedelta(days=375)).isoformat(),
                "expiry_date": (today - timedelta(days=10)).isoformat(),
                "daily_burn_rate": 2.0,
            },
        )
        self.assertEqual(exp_resp.status_code, 200)
        self.assertFalse(exp_resp.json()["batch"]["dispatch_allowed"])

        status = self.client.get("/api/inventory/status", headers=headers).json()
        self.assertEqual(status["count"], 2)
        self.assertEqual(status["summary"]["expired_blocked_count"], 1)
        self.assertEqual(status["summary"]["expiring_soon_count"], 1)
        # FEFO order places earliest expiry first
        self.assertEqual(status["batches"][0]["batch_number"], "EXPIRED-01")
        self.assertEqual(status["batches"][1]["fefo_priority_rank"], 2)

    def test_senior_to_junior_peculiar_case_recommendations(self) -> None:
        signup = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "ClinicalPeer Org",
                "license_no": "DL-KA-2026-5005",
                "admin_email": "medaffairs@clinicalpeer.in",
            },
        ).json()
        headers = {"X-Org-ID": signup["org_id"]}

        # Register 1 geriatric-friendly cardiac drug & 1 pediatric-contraindicated fluoroquinolone
        self.client.post(
            "/api/products/register",
            headers=headers,
            json={
                "sku_code": "RX-CARD-SAFE",
                "name": "AmloGuard 5mg",
                "composition": "Amlodipine 5mg",
                "track_type": "Rx",
                "rx_required": True,
                "target_age_groups": ["adult_18_64", "geriatric_65_plus"],
            },
        )
        self.client.post(
            "/api/products/register",
            headers=headers,
            json={
                "sku_code": "RX-CIPRO-ADULT",
                "name": "CiproMax 500mg",
                "composition": "Ciprofloxacin 500mg",
                "track_type": "Rx",
                "rx_required": True,
                "target_age_groups": ["adult_18_64"],
            },
        )

        # Unsafe pediatric case logging must be blocked (422)
        bad_case = self.client.post(
            "/api/clinical/cases",
            headers=headers,
            json={
                "doctor_seniority": "Senior_KOL",
                "hospital_name": "Manipal Hospital",
                "specialty": "General_Medicine",
                "case_summary": "Febrile urinary infection in 7-year-old child.",
                "peculiar_flags": ["Pediatric UTI"],
                "prescribed_product_code": "RX-CIPRO-ADULT",
                "patient_age_group": "pediatric_0_12",
            },
        )
        self.assertEqual(bad_case.status_code, 422)

        # Valid adult fluoroquinolone & senior KOL geriatric cardiology case
        self.client.post(
            "/api/clinical/cases",
            headers=headers,
            json={
                "doctor_name": "Dr. Rajesh Kulkarni",
                "doctor_seniority": "Senior_KOL",
                "hospital_name": "Manipal Hospital",
                "specialty": "Cardiology",
                "case_summary": "Elderly persistent hypertension with angina and renal dysfunction.",
                "peculiar_flags": ["Refractory Angina", "CKD"],
                "prescribed_product_code": "RX-CARD-SAFE",
                "patient_age_group": "geriatric_65_plus",
                "outcome_notes": "Smooth BP control without edema.",
            },
        )
        self.client.post(
            "/api/clinical/cases",
            headers=headers,
            json={
                "doctor_name": "Dr. Vikram Verma",
                "doctor_seniority": "Consultant",
                "hospital_name": "Apollo Hospitals",
                "specialty": "General_Medicine",
                "case_summary": "Adult complicated UTI with high inflammatory markers.",
                "peculiar_flags": ["Adult UTI"],
                "prescribed_product_code": "RX-CIPRO-ADULT",
                "patient_age_group": "adult_18_64",
            },
        )

        # Junior resident at Manipal Hospital asks for geriatric cardiology case -> gets RX-CARD-SAFE
        rec_resp = self.client.post(
            "/api/clinical/recommend-for-junior",
            headers=headers,
            json={
                "junior_hospital": "Manipal Hospital",
                "specialty": "Cardiology",
                "patient_age_group": "geriatric_65_plus",
                "case_description": "Senior patient presenting with angina, high BP and chronic renal impairment.",
            },
        )
        self.assertEqual(rec_resp.status_code, 200)
        rec_json = rec_resp.json()
        self.assertGreaterEqual(len(rec_json["recommendations"]), 1)
        top = rec_json["recommendations"][0]
        self.assertEqual(top["prescribed_product_code"], "RX-CARD-SAFE")
        self.assertTrue(top["age_group_safety_verified"])
        self.assertTrue(top["same_hospital"])
        self.assertIn("Manipal Hospital", top["hospital_link"])

        # Junior asks for pediatric_0_12 case -> Ciprofloxacin MUST be filtered out safely
        ped_rec = self.client.post(
            "/api/clinical/recommend-for-junior",
            headers=headers,
            json={
                "junior_hospital": "Apollo Hospitals",
                "specialty": "General_Medicine",
                "patient_age_group": "pediatric_0_12",
                "case_description": "7-year-old with febrile urinary tract infection and nausea.",
            },
        ).json()
        skus = [r["prescribed_product_code"] for r in ped_rec["recommendations"]]
        self.assertNotIn("RX-CIPRO-ADULT", skus)
        self.assertGreaterEqual(ped_rec["filtered_unsafe_count"], 1)


if __name__ == "__main__":
    unittest.main()
