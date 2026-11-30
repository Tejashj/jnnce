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
from unittest import mock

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
        self.assertEqual(data_a["initial_reps_created"], 0)

        # Fresh organization must start completely clean (empty collections & zeroed KPIs)
        self.assertEqual(self.client.get("/api/reps", headers={"X-Org-ID": org_a}).json()["reps"], [])
        self.assertEqual(self.client.get("/api/leads", headers={"X-Org-ID": org_a}).json()["leads"], [])
        self.assertEqual(self.client.get("/api/products", headers={"X-Org-ID": org_a}).json()["products"], [])
        self.assertEqual(self.client.get("/api/inventory/status", headers={"X-Org-ID": org_a}).json()["batches"], [])
        self.assertEqual(self.client.get("/api/clinical/cases", headers={"X-Org-ID": org_a}).json()["cases"], [])
        self.assertEqual(self.client.get("/api/compliance/logs", headers={"X-Org-ID": org_a}).json()["logs"], [])
        empty_kpis = self.client.get("/api/telemetry/kpis", headers={"X-Org-ID": org_a}).json()
        self.assertEqual(empty_kpis["total_leads"], 0)
        self.assertEqual(empty_kpis["total_reps"], 0)
        self.assertEqual(empty_kpis["avg_assignment_speed_sec"], 0.0)
        self.assertEqual(empty_kpis["revenue_funnel"], [])

        # Onboard a real Rx sales rep into org_a via POST /api/reps
        rep_resp = self.client.post(
            "/api/reps",
            headers={"X-Org-ID": org_a},
            json={
                "name": "Meera Nair",
                "email": "meera.nair@alphabiopharma.in",
                "phone": "9845112233",
                "track": "MR_Rx",
                "specialty": "Cardiology, General_Medicine",
                "territory": "Mumbai_South",
                "latitude": 19.0760,
                "longitude": 72.8777,
                "max_capacity": 40,
            },
        )
        self.assertEqual(rep_resp.status_code, 200)
        self.assertTrue(rep_resp.json()["created"])
        self.assertEqual(rep_resp.json()["rep"]["phone"], "9845112233")
        self.assertEqual(len(self.client.get("/api/reps", headers={"X-Org-ID": org_a}).json()["reps"]), 1)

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
        self.assertEqual(self.client.get("/api/reps", headers={"X-Org-ID": org_b}).json()["reps"], [])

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
        otc_rep = self.client.post(
            "/api/reps",
            headers=headers,
            json={
                "name": "SafetyCheck OTC Rep",
                "email": "otc.rep@safetycheck.in",
                "track": "Trade_OTC",
                "specialty": "OTC_Retail",
                "territory": "Bengaluru_Central",
            },
        ).json()["rep"]
        lead = self.client.post(
            "/api/leads/ingest",
            headers=headers,
            json={"full_name": "City Chemist", "organization_type": "Pharmacy", "track_type": "OTC"},
        ).json()["lead"]
        dispatch_resp = self.client.post(
            "/api/samples-schemes/dispatch",
            headers=headers,
            json={
                "lead_id": lead["id"],
                "rep_id": otc_rep["id"],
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

    def test_keyless_firebase_project_id_init_and_firestore_fallback(self) -> None:
        mock_admin = mock.MagicMock()
        mock_admin._apps = {}
        mock_app = mock.MagicMock(project_id="jnnce-785af")
        mock_admin.initialize_app.return_value = mock_app

        mock_firestore_mod = mock.MagicMock()
        mock_firestore_client = mock.MagicMock()
        mock_firestore_client.collection.return_value.document.return_value.set.side_effect = PermissionError(
            "403 Missing or insufficient permissions"
        )
        mock_firestore_client.collection.return_value.stream.side_effect = PermissionError(
            "403 Missing or insufficient permissions"
        )
        mock_firestore_mod.client.return_value = mock_firestore_client

        with (
            mock.patch("backend.database.dual_store.firebase_admin", mock_admin),
            mock.patch("backend.database.dual_store.firebase_firestore", mock_firestore_mod),
        ):
            keyless_store = DualStore(
                supabase_url="",
                supabase_key="",
                firebase_credentials_path="",
                local_db_path=":memory:",
                firebase_project_id="jnnce-785af",
                firebase_web_api_key="test-web-api-key",
            )
            try:
                self.assertTrue(keyless_store.is_firebase_live)
                self.assertTrue(keyless_store.is_firestore_live)
                self.assertEqual(keyless_store.firebase_auth_mode, "adc_keyless")
                mock_admin.initialize_app.assert_called_once_with(options={"projectId": "jnnce-785af"})

                # Writing and reading should circuit-break cleanly to local memory mirror if Firestore RPC raises 403
                keyless_store.upsert_tenant(
                    {
                        "id": "22222222-2222-4222-8222-222222222222",
                        "name": "Keyless Demo Pharma",
                        "slug": "org_keyless_demo",
                    }
                )
                keyless_store.upsert_organization(
                    {
                        "org_id": "org_keyless_demo",
                        "tenant_id": "22222222-2222-4222-8222-222222222222",
                        "name": "Keyless Demo Pharma",
                        "license_no": "DL-KA-2026-9090",
                        "admin_email": "keyless@demo.in",
                        "firebase_uid": "uid-keyless-demo",
                        "org_code": "PL-KEYLES",
                    }
                )
                self.assertFalse(keyless_store.is_firestore_live)
                live_orgs = keyless_store.get_live_collection(DualStore.FIRESTORE_ORGANIZATIONS)
                self.assertIn("org_keyless_demo", live_orgs)
            finally:
                keyless_store.close()

    def test_identity_toolkit_rest_token_verification(self) -> None:
        orig_project = self.store.firebase_project_id
        orig_key = self.store.firebase_web_api_key
        orig_mode = self.store.firebase_auth_mode
        try:
            self.store.firebase_project_id = "jnnce-785af"
            self.store.firebase_web_api_key = "fake-web-api-key"
            self.store.firebase_auth_mode = "identity_toolkit_rest"

            health = self.client.get("/health").json()
            self.assertEqual(health["firebase_project_id"], "jnnce-785af")
            self.assertTrue(health["firebase_auth_rest_active"])

            valid_resp = mock.MagicMock()
            valid_resp.status_code = 200
            valid_resp.headers = {"content-type": "application/json; charset=utf-8"}
            valid_resp.json.return_value = {
                "users": [
                    {
                        "localId": "uid-live-rest-01",
                        "email": "liveadmin@jnncepharma.in",
                        "emailVerified": True,
                    }
                ]
            }

            invalid_resp = mock.MagicMock()
            invalid_resp.status_code = 400
            invalid_resp.headers = {"content-type": "application/json"}
            invalid_resp.json.return_value = {"error": {"code": 400, "message": "INVALID_ID_TOKEN"}}

            with mock.patch("backend.main.httpx.post", side_effect=[valid_resp, valid_resp, invalid_resp]) as post_mock:
                signup = self.client.post(
                    "/api/auth/org-signup",
                    json={
                        "name": "JNNCE Live Pharma",
                        "license_no": "DL-KA-2026-7788",
                        "admin_email": "liveadmin@jnncepharma.in",
                        "firebase_id_token": "eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3QifQ.payload.sig",
                    },
                )
                self.assertEqual(signup.status_code, 200)
                self.assertEqual(signup.json()["auth_mode"], "firebase_auth")
                self.assertEqual(signup.json()["firebase_uid"], "uid-live-rest-01")
                self.assertIn("key=fake-web-api-key", post_mock.call_args_list[0].args[0])

                login_ok = self.client.post(
                    "/api/auth/org-login",
                    json={"firebase_id_token": "eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3QifQ.payload.sig"},
                )
                self.assertEqual(login_ok.status_code, 200)
                self.assertEqual(login_ok.json()["auth_mode"], "firebase_auth")
                self.assertEqual(login_ok.json()["firebase_uid"], "uid-live-rest-01")

                login_bad = self.client.post(
                    "/api/auth/org-login",
                    json={"firebase_id_token": "invalid.jwt.token"},
                )
                self.assertEqual(login_bad.status_code, 401)
                self.assertIn("INVALID_ID_TOKEN", login_bad.json()["detail"])

                # "dev:" fallback token keeps working cleanly even when Identity Toolkit is configured
                dev_login = self.client.post(
                    "/api/auth/org-login",
                    json={"firebase_id_token": "dev:uid-live-rest-01:liveadmin@jnncepharma.in"},
                )
                self.assertEqual(dev_login.status_code, 200)
                self.assertEqual(dev_login.json()["auth_mode"], "firebase_fallback_auth")
        finally:
            self.store.firebase_project_id = orig_project
            self.store.firebase_web_api_key = orig_key
            self.store.firebase_auth_mode = orig_mode


if __name__ == "__main__":
    unittest.main()
