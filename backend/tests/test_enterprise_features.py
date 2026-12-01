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
                "firebase_id_token": "dev:uid-beta-02:admin@betamedtech.in",
            },
        )
        self.assertEqual(signup_b.status_code, 200)
        org_b = signup_b.json()["org_id"]
        self.assertEqual(signup_b.json()["admin_email"], "admin@betamedtech.in")
        self.assertNotEqual(org_a, org_b)
        self.assertEqual(self.client.get("/api/reps", headers={"X-Org-ID": org_b}).json()["reps"], [])

        # Verify Firestore `organizations` mirror captured both orgs
        live_orgs = self.store.get_live_collection(DualStore.FIRESTORE_ORGANIZATIONS)
        self.assertIn(org_a, live_orgs)
        self.assertIn(org_b, live_orgs)

        # 2. Verify org-login via Firebase/Google token, 404 ORG_NOT_REGISTERED, and 401 when missing
        login_resp = self.client.post(
            "/api/auth/org-login",
            json={"firebase_id_token": "dev:uid-alpha-01:admin@alphabiopharma.in"},
        )
        self.assertEqual(login_resp.status_code, 200)
        self.assertEqual(login_resp.json()["org_id"], org_a)

        unregistered_login = self.client.post(
            "/api/auth/org-login",
            json={"firebase_id_token": "dev:uid-new-google-99:newdoctor@gmail.com"},
        )
        self.assertEqual(unregistered_login.status_code, 404)
        self.assertEqual(unregistered_login.json()["detail"], "ORG_NOT_REGISTERED")
        self.assertEqual(unregistered_login.json()["email"], "newdoctor@gmail.com")
        self.assertEqual(unregistered_login.json()["firebase_uid"], "uid-new-google-99")

        missing_token_login = self.client.post("/api/auth/org-login", json={})
        self.assertEqual(missing_token_login.status_code, 401)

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
                "firebase_id_token": "dev:uid-safety-03:qa@safetycheck.in",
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
                "firebase_id_token": "dev:uid-coldchain-04:supply@coldchainbio.in",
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
                "firebase_id_token": "dev:uid-clinical-05:medaffairs@clinicalpeer.in",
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

            unregistered_resp = mock.MagicMock()
            unregistered_resp.status_code = 200
            unregistered_resp.headers = {"content-type": "application/json; charset=utf-8"}
            unregistered_resp.json.return_value = {
                "users": [
                    {
                        "localId": "uid-unreg-google-77",
                        "email": "unregistered@gmail.com",
                        "emailVerified": True,
                    }
                ]
            }

            invalid_resp = mock.MagicMock()
            invalid_resp.status_code = 400
            invalid_resp.headers = {"content-type": "application/json"}
            invalid_resp.json.return_value = {"error": {"code": 400, "message": "INVALID_ID_TOKEN"}}

            with mock.patch(
                "backend.main.httpx.post",
                side_effect=[unregistered_resp, valid_resp, valid_resp, invalid_resp],
            ) as post_mock:
                # Google user valid in Firebase but without an organization -> 404 ORG_NOT_REGISTERED
                login_unreg = self.client.post(
                    "/api/auth/org-login",
                    json={"firebase_id_token": "eyJhbGciOiJSUzI1NiIsImtpZCI6InVuIn0.payload.sig"},
                )
                self.assertEqual(login_unreg.status_code, 404)
                self.assertEqual(login_unreg.json()["detail"], "ORG_NOT_REGISTERED")
                self.assertEqual(login_unreg.json()["email"], "unregistered@gmail.com")
                self.assertEqual(login_unreg.json()["firebase_uid"], "uid-unreg-google-77")

                # Email & UID are extracted directly from verified Firebase ID token (no email/password form fields)
                signup = self.client.post(
                    "/api/auth/org-signup",
                    json={
                        "name": "JNNCE Live Pharma",
                        "license_no": "DL-KA-2026-7788",
                        "firebase_id_token": "eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3QifQ.payload.sig",
                    },
                )
                self.assertEqual(signup.status_code, 200)
                self.assertEqual(signup.json()["auth_mode"], "firebase_auth")
                self.assertEqual(signup.json()["firebase_uid"], "uid-live-rest-01")
                self.assertEqual(signup.json()["admin_email"], "liveadmin@jnncepharma.in")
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

    def test_doctor_google_auth_quotas_adr_and_msl_desk(self) -> None:
        # 1. Google user not registered as a doctor returns 404 DOCTOR_NOT_REGISTERED
        unreg = self.client.post(
            "/api/auth/doctor-login",
            json={"firebase_id_token": "dev:uid-doc-new:dr.mehta@gmail.com"},
        )
        self.assertEqual(unreg.status_code, 404)
        self.assertEqual(unreg.json()["detail"], "DOCTOR_NOT_REGISTERED")
        self.assertEqual(unreg.json()["email"], "dr.mehta@gmail.com")
        self.assertEqual(unreg.json()["firebase_uid"], "uid-doc-new")

        # 2. Sign up an institutional org and register one safe Rx drug + one controlled drug
        org = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "JNNCE Clinical Institute",
                "license_no": "DL-KA-2026-9090",
                "firebase_id_token": "dev:uid-org-jnnce:admin@jnnceclinic.in",
            },
        ).json()
        org_id = org["org_id"]
        org_code = org["org_code"]
        headers = {"X-Org-ID": org_id}

        self.client.post(
            "/api/products/register",
            headers=headers,
            json={
                "sku_code": "RX-ATZ-20",
                "name": "CardioStat 20",
                "composition": "Atorvastatin 20mg",
                "track_type": "Rx",
                "rx_required": True,
                "target_age_groups": ["adult_18_64", "geriatric_65_plus"],
            },
        )
        self.client.post(
            "/api/products/register",
            headers=headers,
            json={
                "sku_code": "RX-SED-05",
                "name": "CalmRest 0.5",
                "composition": "Alprazolam 0.5mg",
                "track_type": "Rx",
                "rx_required": True,
                "is_controlled_sedative": True,
                "target_age_groups": ["adult_18_64"],
            },
        )
        prods = self.client.get("/api/products", headers=headers).json()["products"]
        safe_prod = next(p for p in prods if p["sku_code"] == "RX-ATZ-20")
        sed_prod = next(p for p in prods if p["sku_code"] == "RX-SED-05")

        # 3. Register doctor linked by org_code (PL-XXXXXX) and verify 200 login
        reg = self.client.post(
            "/api/auth/doctor-register",
            json={
                "firebase_id_token": "dev:uid-doc-new:dr.mehta@gmail.com",
                "doctor_name": "Dr. Kavita Mehta",
                "kmc_reg_no": "KMC-88412",
                "specialty": "Cardiology",
                "seniority": "Senior_KOL",
                "hospital_name": "JNNCE Heart Centre",
                "org_id": org_code,
            },
        )
        self.assertEqual(reg.status_code, 200)
        reg_json = reg.json()
        self.assertTrue(reg_json["authenticated"])
        self.assertEqual(reg_json["org_id"], org_id)
        doctor_id = reg_json["doctor_id"]

        login = self.client.post(
            "/api/auth/doctor-login",
            json={"firebase_id_token": "dev:uid-doc-new:dr.mehta@gmail.com"},
        )
        self.assertEqual(login.status_code, 200)
        self.assertEqual(login.json()["doctor_id"], doctor_id)

        # 4. Initial quotas & UCPMP 2024 12-pack/year + course + sedative guardrails
        q0 = self.client.get(
            "/api/doctor/sample-quotas",
            params={"doctor_id": doctor_id, "org_id": org_id},
        )
        self.assertEqual(q0.status_code, 200)
        self.assertEqual(len(q0.json()["quotas"]), 2)

        req_ok = self.client.post(
            "/api/doctor/sample-request",
            headers=headers,
            json={
                "doctor_id": doctor_id,
                "product_id": safe_prod["id"],
                "quantity_packs": 10,
                "patient_course_equiv": 2,
                "clinical_indication": "Dyslipidemia OPD",
            },
        )
        self.assertEqual(req_ok.status_code, 200)
        self.assertEqual(req_ok.json()["remaining_packs"], 2)

        # Exceeding 12 packs/year must return 422 UCPMP_2024 block
        req_cap = self.client.post(
            "/api/doctor/sample-request",
            headers=headers,
            json={
                "doctor_id": doctor_id,
                "product_id": safe_prod["id"],
                "quantity_packs": 3,
                "patient_course_equiv": 1,
            },
        )
        self.assertEqual(req_cap.status_code, 422)
        self.assertTrue(req_cap.json()["detail"]["blocked"])

        # Controlled sedative evaluation pack must be blocked under CDSCO/UCPMP
        req_sed = self.client.post(
            "/api/doctor/sample-request",
            headers=headers,
            json={
                "doctor_id": doctor_id,
                "product_id": sed_prod["id"],
                "quantity_packs": 1,
                "patient_course_equiv": 1,
            },
        )
        self.assertEqual(req_sed.status_code, 422)

        # 5. Severe ADR & MSL scientific inquiry persistence
        adr = self.client.post(
            "/api/safety/adr",
            headers=headers,
            json={
                "doctor_id": doctor_id,
                "product_id": safe_prod["id"],
                "product_name": "CardioStat 20",
                "reported_symptoms": "Acute myalgia with elevated CK",
                "severity": "Severe",
                "patient_age_group": "geriatric_65_plus",
                "case_notes": "Discontinued statin, CK 1800 U/L",
            },
        )
        self.assertEqual(adr.status_code, 200)
        self.assertTrue(adr.json()["adr_event"]["escalated_to_medical_affairs"])

        msl = self.client.post(
            "/api/doctor/msl-inquiry",
            headers=headers,
            json={
                "doctor_id": doctor_id,
                "doctor_name": "Dr. Kavita Mehta",
                "product_code": "RX-ATZ-20",
                "doctor_question": "Ezetimibe co-administration guidance in CKD stage 4?",
                "anonymized_case_notes": "Patient eGFR 24 mL/min, LDL 168 mg/dL",
                "attachment_filename": "ckd_lipid_case.txt",
            },
        )
        self.assertEqual(msl.status_code, 200)
        self.assertEqual(msl.json()["msl_sla_hours"], 4)

        quota_singular = self.client.get(
            "/api/doctor/sample-quota",
            params={"doctor_id": doctor_id, "org_id": org_id},
        )
        self.assertEqual(quota_singular.status_code, 200)
        self.assertEqual(len(quota_singular.json()["quotas"]), 2)

        msl_list = self.client.get(
            "/api/doctor/msl-inquiries",
            headers=headers,
            params={"doctor_id": doctor_id},
        )
        self.assertEqual(msl_list.status_code, 200)
        self.assertEqual(msl_list.json()["count"], 1)
        self.assertEqual(msl_list.json()["inquiries"][0]["product_code"], "RX-ATZ-20")

        events = self.client.get("/api/safety/events", headers=headers).json()
        self.assertGreaterEqual(len(events["adrs"]), 1)
        self.assertGreaterEqual(len(events["medical_inquiries"]), 1)

    def test_sales_rep_google_auth_login_and_registration(self) -> None:
        # 1. Unregistered Google user on Mobile gets 404 REP_NOT_REGISTERED
        unreg = self.client.post(
            "/api/auth/rep-login",
            json={"firebase_id_token": "dev:uid-rep-new:rohan.rep@gmail.com"},
        )
        self.assertEqual(unreg.status_code, 404)
        self.assertEqual(unreg.json()["detail"], "REP_NOT_REGISTERED")
        self.assertEqual(unreg.json()["email"], "rohan.rep@gmail.com")

        # 2. Create organization on Web and register rep via org_code
        org = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "FieldOps Pharma",
                "license_no": "DL-KA-2026-4455",
                "firebase_id_token": "dev:uid-org-fieldops:ops@fieldops.in",
            },
        ).json()
        org_id = org["org_id"]
        org_code = org["org_code"]

        reg = self.client.post(
            "/api/auth/rep-register",
            json={
                "firebase_id_token": "dev:uid-rep-new:rohan.rep@gmail.com",
                "name": "Rohan Deshmukh",
                "phone": "+91 98450 11223",
                "track": "Trade_OTC",
                "specialty": "OTC_Retail",
                "territory": "Bengaluru_South",
                "org_id": org_code,
            },
        )
        self.assertEqual(reg.status_code, 200)
        reg_json = reg.json()
        self.assertTrue(reg_json["authenticated"])
        self.assertEqual(reg_json["org_id"], org_id)
        self.assertEqual(reg_json["rep"]["role_type"], "Trade_OTC")

        # 3. Subsequent rep-login succeeds via UID
        login_ok = self.client.post(
            "/api/auth/rep-login",
            json={"firebase_id_token": "dev:uid-rep-new:rohan.rep@gmail.com"},
        )
        self.assertEqual(login_ok.status_code, 200)
        self.assertEqual(login_ok.json()["rep_id"], reg_json["rep_id"])

        # 4. Manager-precreated rep links seamlessly when signing in with Google email
        pre = self.client.post(
            "/api/reps",
            headers={"X-Org-ID": org_id},
            json={
                "name": "Ananya Iyer",
                "email": "ananya.rep@gmail.com",
                "phone": "+91 99001 22334",
                "track": "MR_Rx",
                "specialty": "Cardiology",
                "territory": "Bengaluru_Central",
            },
        )
        self.assertEqual(pre.status_code, 200)
        linked = self.client.post(
            "/api/auth/rep-login",
            json={"firebase_id_token": "dev:uid-rep-ananya:ananya.rep@gmail.com"},
        )
        self.assertEqual(linked.status_code, 200)
        self.assertEqual(linked.json()["rep_id"], pre.json()["rep"]["id"])
        self.assertEqual(linked.json()["firebase_uid"], "uid-rep-ananya")

    def test_hybrid_rag_dense_sparse_rrf_and_flashcard_bi_endpoints(self) -> None:
        org = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "RagNeural Pharma",
                "license_no": "DL-KA-2026-9901",
                "firebase_id_token": "dev:uid-rag-01:rag@neuralpharma.in",
            },
        ).json()
        headers = {"X-Org-ID": org["org_id"]}

        prod = self.client.post(
            "/api/products/register",
            headers=headers,
            json={
                "sku_code": "RX-ATOR-20",
                "name": "AtorvaShield 20mg",
                "composition": "Atorvastatin Calcium 20mg",
                "track_type": "Rx",
                "rx_required": True,
                "target_age_groups": ["adult_18_64", "geriatric_65_plus"],
                "approved_indications": "Primary hypercholesterolemia and ASCVD risk reduction",
            },
        )
        self.assertEqual(prod.status_code, 200)
        self.assertTrue(prod.json().get("rag_indexed"))

        lead_res = self.client.post(
            "/api/leads/ingest",
            headers=headers,
            json={
                "full_name": "Dr. Aravind Rao",
                "organization_name": "City Heart Care",
                "organization_type": "Hospital",
                "track_type": "Rx",
                "specialty": "Cardiology",
                "product_interest": "Atorvastatin 20mg",
            },
        ).json()
        lead_id = lead_res["lead"]["id"]

        bi_res = self.client.post(
            "/api/bi/ask",
            headers=headers,
            json={"question": "What are the indications for Atorvastatin RX-ATOR-20?"},
        )
        self.assertEqual(bi_res.status_code, 200)
        bi_body = bi_res.json()
        self.assertEqual(bi_body["retrieval_mode"], "hybrid_neural_rrf")
        self.assertIn("dense_score", bi_body)
        self.assertIn("sparse_score", bi_body)
        self.assertIn("rerank_confidence", bi_body)
        self.assertGreater(bi_body["sparse_score"], 0.0)

        fc_res = self.client.post(
            f"/api/leads/{lead_id}/flashcard",
            headers=headers,
            json={"language": "en"},
        )
        self.assertEqual(fc_res.status_code, 200)
        fc_body = fc_res.json()
        self.assertEqual(fc_body["retrieval_mode"], "hybrid_neural_rrf")
        self.assertIn("rerank_confidence", fc_body)

    def test_pytorch_xgboost_stacked_ensemble_and_retrain(self) -> None:
        health = self.client.get("/health").json()
        self.assertEqual(health["ml_ensemble"], "xgboost_pytorch_stacked")
        self.assertEqual(health["rag_mode"], "hybrid_neural_rrf")

        org = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "EnsembleML Biotech",
                "license_no": "DL-MH-2026-9902",
                "firebase_id_token": "dev:uid-ens-01:ens@biotech.in",
            },
        ).json()
        headers = {"X-Org-ID": org["org_id"]}

        ingest = self.client.post(
            "/api/leads/ingest",
            headers=headers,
            json={
                "full_name": "Dr. Meera Iyer",
                "organization_name": "Apollo Oncology Center",
                "organization_type": "Hospital",
                "track_type": "Rx",
                "specialty": "Oncology",
                "is_dept_head": True,
                "kol_connected": True,
                "requested_sample_or_scheme": True,
            },
        ).json()
        ev = ingest["evaluation"]
        self.assertIn("xgboost_score", ev)
        self.assertIn("neural_net_score", ev)
        self.assertIn("ensemble_confidence", ev)
        self.assertEqual(ev["ml_ensemble"], "xgboost_pytorch_stacked")

        lead_id = ingest["lead"]["id"]
        self.client.patch(
            f"/api/leads/{lead_id}/stage",
            headers=headers,
            json={"stage": "Closed_Won", "estimated_value_inr": 95000.0},
        )

        retrain = self.client.post("/api/ml/retrain", headers=headers, json={})
        self.assertEqual(retrain.status_code, 200)
        r_body = retrain.json()
        self.assertTrue(r_body["retrained"])
        self.assertGreater(r_body["roc_auc"], 0.65)
        self.assertLess(r_body["brier_score"], 0.30)
        self.assertGreaterEqual(r_body["sample_count"], 100)
        self.assertGreaterEqual(r_body["org_feedback_rows_used"], 1)

    def test_gru_inventory_forecaster_and_multilabel_safety_classifier(self) -> None:
        org = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "TemporalPV Pharma",
                "license_no": "DL-DL-2026-9903",
                "firebase_id_token": "dev:uid-tmp-01:tmp@pharma.in",
            },
        ).json()
        headers = {"X-Org-ID": org["org_id"]}
        today = datetime.now(timezone.utc).date()

        self.client.post(
            "/api/inventory/batches",
            headers=headers,
            json={
                "product_code": "RX-GRU-10",
                "batch_number": "GRU-B1",
                "stock_quantity": 25,
                "storage_condition": "2-8C Cold Chain",
                "max_storage_days": 180,
                "manufactured_date": (today - timedelta(days=90)).isoformat(),
                "expiry_date": (today + timedelta(days=90)).isoformat(),
                "daily_burn_rate": 5.0,
            },
        )
        inv = self.client.get("/api/inventory/status", headers=headers).json()
        batch = inv["batches"][0]
        self.assertEqual(batch["forecast_model"], "pytorch_gru_v1")
        self.assertIn("recommended_reorder_units", batch)
        self.assertGreater(batch["recommended_reorder_units"], 0)

        lead = self.client.post(
            "/api/leads/ingest",
            headers=headers,
            json={
                "full_name": "Dr. Nithin Gowda",
                "organization_name": "Bengaluru Neuro Clinic",
                "organization_type": "Clinic",
                "track_type": "Rx",
                "specialty": "Neurology",
            },
        ).json()["lead"]

        debrief = self.client.post(
            f"/api/leads/{lead['id']}/debrief",
            headers=headers,
            json={
                "transcript": "Doctor wants formulary empanelment but noted severe rash adverse reaction and off-label question.",
                "language": "en",
            },
        )
        self.assertEqual(debrief.status_code, 200)
        d_body = debrief.json()
        self.assertTrue(d_body["adr_detected"])
        self.assertIn("adr_safety_signal", d_body["detected_intents"])
        self.assertIn("formulary_intent", d_body["detected_intents"])

        redteam = self.client.post(
            "/api/compliance/redteam",
            headers=headers,
            json={
                "draft_text": "Guaranteed cure for diabetes with luxury hotel hospitality and free flight.",
                "track_type": "Rx",
            },
        )
        self.assertEqual(redteam.status_code, 200)
        self.assertTrue(redteam.json()["blocked"])
        self.assertIn("ucpmp_inducement", redteam.json()["detected_intents"])

    def test_kubernetes_manifests_and_helm_chart_validation(self) -> None:
        from pathlib import Path
        import yaml

        repo_root = Path(__file__).resolve().parents[2]
        k8s_dir = repo_root / "k8s"
        expected_k8s = [
            "namespace.yaml",
            "configmap.yaml",
            "secret.example.yaml",
            "redis.yaml",
            "backend.yaml",
            "worker.yaml",
            "discovery-agent-cronjob.yaml",
            "ingress.yaml",
        ]
        for fname in expected_k8s:
            fpath = k8s_dir / fname
            self.assertTrue(fpath.is_file(), f"Missing k8s manifest: {fname}")
            docs = list(yaml.safe_load_all(fpath.read_text(encoding="utf-8")))
            self.assertTrue(all(isinstance(d, dict) and "kind" in d for d in docs))

        helm_dir = repo_root / "helm" / "pharmalead-ai"
        chart = yaml.safe_load((helm_dir / "Chart.yaml").read_text(encoding="utf-8"))
        values = yaml.safe_load((helm_dir / "values.yaml").read_text(encoding="utf-8"))
        self.assertEqual(chart["name"], "pharmalead-ai")
        self.assertEqual(values["firebase"]["projectId"], "jnnce-785af")
        self.assertGreaterEqual(values["backend"]["autoscaling"]["maxReplicas"], 8)
        self.assertTrue((helm_dir / "templates" / "backend.yaml").is_file())
        self.assertTrue((helm_dir / "templates" / "cronjob-ingress.yaml").is_file())

    def test_patient_encounters_ddi_safety_and_prometheus_metrics(self) -> None:
        org = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "ClinicRx Hospital",
                "license_no": "DL-KA-2026-7788",
                "firebase_id_token": "dev:uid-clinic-01:admin@clinicrx.in",
            },
        ).json()
        org_id = org["org_id"]
        org_code = org["org_code"]
        headers = {"X-Org-ID": org_id}

        doc = self.client.post(
            "/api/auth/doctor-register",
            json={
                "firebase_id_token": "dev:uid-doc-rx:dr.sanjay@clinicrx.in",
                "name": "Dr. Sanjay Hegde",
                "kmc_reg_no": "KMC-71234",
                "specialty": "Cardiology",
                "seniority": "Senior_KOL",
                "hospital_name": "ClinicRx Heart Institute",
                "org_id": org_code,
            },
        ).json()
        doc_id = doc["doctor_id"]

        safe_prod = self.client.post(
            "/api/products/register",
            headers=headers,
            json={
                "sku_code": "RX-AML-5",
                "name": "AmloSafe 5mg",
                "composition": "Amlodipine Besilate 5mg",
                "track_type": "Rx",
                "rx_required": True,
                "target_age_groups": ["adult_18_64", "geriatric_65_plus"],
                "ucpcp_annual_sample_cap": 12,
            },
        ).json()["product"]

        statin_prod = self.client.post(
            "/api/products/register",
            headers=headers,
            json={
                "sku_code": "RX-ATOR-10",
                "name": "AtorvaPlus 10mg",
                "composition": "Atorvastatin Calcium 10mg",
                "track_type": "Rx",
                "rx_required": True,
                "target_age_groups": ["adult_18_64"],
            },
        ).json()["product"]

        # 1. Drug-drug interaction + duplicate ingredient + organ comorbidity check
        ddi = self.client.post(
            "/api/clinical/interaction-check",
            headers=headers,
            json={
                "medicines": [
                    safe_prod["id"],
                    "Ibuprofen 400mg",
                    "Warfarin 5mg",
                    "Ibuprofen 200mg",
                ],
                "age_group": "geriatric_65_plus",
                "comorbidities": ["Renal Impairment"],
            },
        )
        self.assertEqual(ddi.status_code, 200)
        ddi_json = ddi.json()
        self.assertTrue(ddi_json["has_critical_conflict"])
        alert_types = {a["type"] for a in ddi_json["alerts"]}
        self.assertIn("DDI", alert_types)
        self.assertIn("Duplicate_Ingredient", alert_types)
        self.assertIn("Comorbidity", alert_types)

        # 2. Encounter rejects pregnancy-contraindicated medicine (Atorvastatin)
        blocked_preg = self.client.post(
            "/api/doctor/encounters",
            headers=headers,
            json={
                "doctor_id": doc_id,
                "patient_ref": "PT-PREG-01",
                "patient_age": 29,
                "is_pregnant": True,
                "diagnosis": "Hyperlipidemia",
                "prescribed_items": [
                    {
                        "product_id": statin_prod["id"],
                        "sku_code": statin_prod["sku_code"],
                        "name": statin_prod["name"],
                    }
                ],
            },
        )
        self.assertEqual(blocked_preg.status_code, 422)

        # 3. Valid encounter with starter packs succeeds, then >12-pack cumulative cap blocks
        ok_enc = self.client.post(
            "/api/doctor/encounters",
            headers=headers,
            json={
                "doctor_id": doc_id,
                "patient_ref": "PT-CARDIO-99",
                "patient_age": 68,
                "comorbidities": ["Hypertension"],
                "vitals": {"bp": "152/94", "pulse": "78"},
                "chief_complaint": "Morning headache",
                "diagnosis": "Essential Hypertension",
                "ongoing_medications": ["Atenolol 50mg"],
                "prescribed_items": [
                    {
                        "product_id": safe_prod["id"],
                        "sku_code": safe_prod["sku_code"],
                        "name": safe_prod["name"],
                        "dose": "5mg",
                        "frequency": "Once daily",
                        "duration_days": 14,
                        "trial_pack_packs": 10,
                        "trial_pack_courses": 2,
                    }
                ],
                "status": "Signed",
            },
        )
        self.assertEqual(ok_enc.status_code, 200)
        enc_body = ok_enc.json()
        self.assertTrue(enc_body["saved"])
        self.assertEqual(enc_body["trial_packs_dispensed"][0]["remaining_packs"], 2)

        cap_exceed = self.client.post(
            "/api/doctor/encounters",
            headers=headers,
            json={
                "doctor_id": doc_id,
                "patient_ref": "PT-CARDIO-100",
                "patient_age": 55,
                "diagnosis": "Essential Hypertension",
                "prescribed_items": [
                    {
                        "product_id": safe_prod["id"],
                        "sku_code": safe_prod["sku_code"],
                        "name": safe_prod["name"],
                        "trial_pack_packs": 3,
                        "trial_pack_courses": 1,
                    }
                ],
            },
        )
        self.assertEqual(cap_exceed.status_code, 422)

        hist = self.client.get(
            "/api/doctor/encounters",
            headers=headers,
            params={"patient_ref": "PT-CARDIO-99"},
        )
        self.assertEqual(hist.status_code, 200)
        self.assertEqual(hist.json()["count"], 1)
        self.assertEqual(hist.json()["encounters"][0]["diagnosis"], "Essential Hypertension")

        metrics = self.client.get("/metrics")
        self.assertEqual(metrics.status_code, 200)
        self.assertIn("pharmalead_encounters_total", metrics.text)
        self.assertIn("pharmalead_ml_roc_auc", metrics.text)

    def test_external_six_agent_discovery_and_scraper_bridge(self) -> None:
        from unittest.mock import patch
        import httpx

        org = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "BridgeBio Pharma",
                "license_no": "DL-KA-2026-9911",
                "firebase_id_token": "dev:uid-bridge-01:ops@bridgebio.in",
            },
        ).json()
        org_id = org["org_id"]
        headers = {"X-Org-ID": org_id}

        # Register real active Rx & OTC reps for Agent 4 reconciliation
        rx_rep = self.client.post(
            "/api/reps",
            headers=headers,
            json={
                "name": "Vikram Malhotra",
                "email": "vikram@bridgebio.in",
                "track": "MR_Rx",
                "specialty": "Cardiology, Oncology",
                "territory": "Bengaluru, India",
                "latitude": 12.9716,
                "longitude": 77.5946,
                "max_capacity": 15,
            },
        ).json()["rep"]
        otc_rep = self.client.post(
            "/api/reps",
            headers=headers,
            json={
                "name": "Arjun Verma",
                "email": "arjun@bridgebio.in",
                "track": "Trade_OTC",
                "specialty": "Pharmacy, Distributor",
                "territory": "Bengaluru, India",
                "latitude": 12.9716,
                "longitude": 77.5946,
                "max_capacity": 18,
            },
        ).json()["rep"]

        full_six_agent_payload = {
            "status": "ok",
            "leads": [
                {
                    "organization_name": "Manipal Comprehensive Oncology",
                    "website": "https://www.manipalhospitals.com",
                    "location": "Bengaluru, India",
                    "public_contact_person": None,
                    "designation": None,
                    "business_email": None,
                    "business_phone": None,
                    "services": ["Radiation Oncology", "Clinical Trials"],
                    "departments": ["Oncology", "Cardiology"],
                    "network_connections": [
                        {"entity": "Manipal Academy", "relationship": "Academic Partner"}
                    ],
                    "source_urls": ["https://www.manipalhospitals.com/oncology"],
                    "data_completeness_score": 82.0,
                    "classification": {
                        "entity_type": "Hospital",
                        "confidence": 0.94,
                        "evidence": ["Tertiary oncology beds", "Clinical research unit"],
                    },
                    "potential": {
                        "overall_score": 88.0,
                        "direct_score": 84.0,
                        "network_score": 92.0,
                        "priority": "High",
                        "identified_opportunities": ["Biologics formulary addition"],
                        "recommended_approach": "Schedule Medical Affairs scientific briefing",
                    },
                    "assignment": {
                        "assigned_rep_name": "Unregistered Upstream Rep",
                        "match_score": 91.0,
                        "reasoning": ["Strong oncology overlap"],
                    },
                    "next_action": {
                        "action_type": "Schedule Meeting",
                        "urgency": "High",
                        "recommended_timing": "Within 4 hours",
                        "action_goal": "Present oncology cold-chain data",
                        "talking_point": "Zero temperature excursions verified by FEFO ledger.",
                        "research_tasks": ["Verify formulary committee schedule"],
                    },
                    "opportunity_prediction": {
                        "conversion_score": 86.0,
                        "conversion_category": "High Likelihood",
                        "loss_risk": "Low",
                        "positive_factors": ["High oncology patient volume"],
                        "risk_factors": ["Committee review takes 14 days"],
                        "recommended_sales_focus": "Emphasize peer clinical outcomes",
                        "explanation": "Strong alignment between tertiary oncology unit and portfolio.",
                    },
                },
                {
                    "organization_name": "MedPlus Wholesale Hub",
                    "website": "https://www.medplusmart.com",
                    "location": "Bengaluru, India",
                    "public_contact_person": "Ramesh Nair",
                    "designation": "Procurement Head",
                    "business_email": "buy@medplusmart.com",
                    "business_phone": "+919845000111",
                    "classification": {"entity_type": "Pharmacy", "confidence": 0.91},
                    "potential": {"overall_score": 72.0, "priority": "Medium"},
                    "assignment": {"assigned_rep_name": "Arjun Verma", "match_score": 89.0},
                    "next_action": {"action_type": "Call", "action_goal": "Pitch OTC stock slab"},
                    "opportunity_prediction": {"conversion_score": 74.0, "loss_risk": "Medium"},
                },
            ],
        }

        class _MockAsyncClient:
            def __init__(self, *args, **kwargs):
                pass

            async def __aenter__(self):
                return self

            async def __aexit__(self, exc_type, exc, tb):
                return False

            async def get(self, url, **kwargs):
                return httpx.Response(
                    200,
                    json={"status": "online", "llm_provider": "groq", "groq_active": True},
                )

            async def post(self, url, json=None, **kwargs):
                if url.endswith("/leads/discover"):
                    return httpx.Response(200, json=full_six_agent_payload)
                if url.endswith("/leads/scrape-url"):
                    target_url = (json or {}).get("url", "")
                    if "127.0.0.1" in target_url or "169.254" in target_url:
                        return httpx.Response(
                            400,
                            json={"detail": "SSRF blocked: private/loopback IP rejected."},
                        )
                    if "bad-url" in target_url:
                        return httpx.Response(
                            422,
                            json={"detail": "Invalid URL format provided to scraper."},
                        )
                    return httpx.Response(
                        200,
                        json={
                            "status": "degraded",
                            "message": "LLM quota exceeded; heuristic fallback used.",
                            "leads": [
                                {
                                    "organization_name": "St. John Clinic",
                                    "website": target_url,
                                    "location": "Bengaluru, India",
                                    "public_contact_person": None,
                                    "classification": {"entity_type": "Clinic"},
                                    "potential": {"overall_score": 60.0, "priority": "Low"},
                                    "next_action": {"action_type": "Research First"},
                                    "opportunity_prediction": {
                                        "conversion_score": 48.0,
                                        "loss_risk": "High",
                                    },
                                }
                            ],
                        },
                    )
                return httpx.Response(404, json={"detail": "Not found"})

        with patch("backend.services.external_discovery_bridge.httpx.AsyncClient", _MockAsyncClient):
            status_resp = self.client.get("/api/discovery/agent-status", headers=headers)
            self.assertEqual(status_resp.status_code, 200)
            self.assertTrue(status_resp.json()["online"])
            self.assertEqual(status_resp.json()["llm_provider"], "groq")

            ai_resp = self.client.post(
                "/api/discovery/ai-search",
                headers=headers,
                json={
                    "organization_type": "Hospitals",
                    "location": "Bengaluru, India",
                    "keywords": ["Oncology"],
                    "product_service_interest": "Biologics",
                    "desired_number_of_leads": 5,
                },
            )
            self.assertEqual(ai_resp.status_code, 200)
            ai_body = ai_resp.json()
            self.assertEqual(ai_body["count"], 2)

            hosp = ai_body["leads"][0]
            pharm = ai_body["leads"][1]
            self.assertEqual(hosp["track_type"], "Rx")
            self.assertEqual(hosp["priority"], "Hot")
            self.assertEqual(hosp["assigned_rep_id"], rx_rep["id"])
            self.assertIsNone(hosp["enrichment_json"]["public_contact_person"])
            self.assertEqual(
                hosp["enrichment_json"]["next_action"]["action_type"],
                "Schedule Meeting",
            )
            self.assertIn("blended_conversion_score", hosp["enrichment_json"]["opportunity_prediction"])

            self.assertEqual(pharm["track_type"], "OTC")
            self.assertEqual(pharm["priority"], "Warm")
            self.assertEqual(pharm["assigned_rep_id"], otc_rep["id"])

            # Verify persisted in DualStore list_leads
            listed = self.client.get("/api/leads", headers=headers).json()["leads"]
            self.assertGreaterEqual(len(listed), 2)
            self.assertTrue(any(l.get("enrichment_json", {}).get("next_action") for l in listed))

            # Degraded scrape response
            degraded = self.client.post(
                "/api/discovery/scrape-url",
                headers=headers,
                json={"url": "https://stjohns.in", "max_pages": 3, "focus_areas": ["contact"]},
            )
            self.assertEqual(degraded.status_code, 200)
            self.assertTrue(degraded.json()["degraded"])
            self.assertEqual(degraded.json()["leads"][0]["priority"], "Cold")

            # 400 SSRF forwarding
            ssrf = self.client.post(
                "/api/discovery/scrape-url",
                headers=headers,
                json={"url": "http://127.0.0.1:8000/admin", "max_pages": 1},
            )
            self.assertEqual(ssrf.status_code, 400)
            self.assertIn("SSRF", ssrf.json()["detail"])

            # 422 validation forwarding
            bad_url = self.client.post(
                "/api/discovery/scrape-url",
                headers=headers,
                json={"url": "http://bad-url.invalid", "max_pages": 1},
            )
            self.assertEqual(bad_url.status_code, 422)

    def test_workspace_populate_and_workforce_rebalance(self) -> None:
        org = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "PopulateHealth Labs",
                "license_no": "DL-KA-2026-4455",
                "firebase_id_token": "dev:uid-pop-01:admin@populatehealth.in",
            },
        ).json()
        org_id = org["org_id"]
        headers = {"X-Org-ID": org_id}

        pop1 = self.client.post("/api/workspace/populate", headers=headers, json={})
        self.assertEqual(pop1.status_code, 200)
        b1 = pop1.json()
        self.assertEqual(b1["reps_ready"], 7)
        self.assertEqual(b1["products_ready"], 8)
        self.assertEqual(b1["batches_added"], 6)
        self.assertEqual(b1["leads_total"], 12)
        self.assertEqual(b1["clinical_cases_added"], 6)
        self.assertEqual(b1["encounters_added"], 6)

        # Verify idempotency when triggered a second time
        pop2 = self.client.post("/api/workspace/populate", headers=headers, json={})
        self.assertEqual(pop2.status_code, 200)
        self.assertEqual(pop2.json()["batches_added"], 0)
        self.assertEqual(pop2.json()["encounters_added"], 0)

        # Verify 6-agent enrichment is attached on seeded leads
        leads = self.client.get("/api/leads", headers=headers).json()["leads"]
        self.assertEqual(len(leads), 12)
        self.assertTrue(all(bool(l.get("enrichment_json", {}).get("next_action")) for l in leads))

        # Rebalance should move leads away from Unavailable (Rohan Mehra) & full-cap (Ananya Roy)
        reb = self.client.post("/api/workforce/rebalance", headers=headers)
        self.assertEqual(reb.status_code, 200)
        reb_body = reb.json()
        self.assertGreaterEqual(reb_body["reassigned_count"], 2)
        from_names = {item["from_rep_name"] for item in reb_body["reassigned_leads"]}
        self.assertIn("Rohan Mehra", from_names)
        self.assertIn("Ananya Roy", from_names)

    def test_render_cloud_url_retry_dedup_and_tenant_isolation(self) -> None:
        from unittest.mock import AsyncMock, patch
        import os
        import httpx

        from backend.services.external_discovery_bridge import (
            _get_base_url,
            _normalize_base_url,
        )

        # 1. URL & /api/v1 normalization checks
        self.assertEqual(
            _normalize_base_url("https://jnnce-2qb1.onrender.com"),
            "https://jnnce-2qb1.onrender.com/api/v1",
        )
        self.assertEqual(
            _normalize_base_url("https://jnnce-2qb1.onrender.com/"),
            "https://jnnce-2qb1.onrender.com/api/v1",
        )
        self.assertEqual(
            _normalize_base_url("https://jnnce-2qb1.onrender.com/api/v1"),
            "https://jnnce-2qb1.onrender.com/api/v1",
        )
        with patch.dict(os.environ, {}, clear=False):
            os.environ.pop("PHARMALEAD_AI_BASE_URL", None)
            os.environ.pop("EXTERNAL_DISCOVERY_AGENT_URL", None)
            self.assertEqual(_get_base_url(), "https://jnnce-2qb1.onrender.com/api/v1")

        # 2. Missing / invalid X-Org-ID enforcement
        no_org = self.client.get("/api/discovery/agent-status")
        self.assertEqual(no_org.status_code, 403)
        bad_org = self.client.post(
            "/api/discovery/scrape-url",
            headers={"X-Org-ID": "org_does_not_exist_999"},
            json={"url": "https://bbh.org.in/", "max_pages": 2},
        )
        self.assertEqual(bad_org.status_code, 403)

        # Register two isolated tenants A & B
        org_a = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "TenantAlpha Care",
                "license_no": "DL-KA-2026-1001",
                "firebase_id_token": "dev:uid-alpha:ops@alpha.in",
            },
        ).json()["org_id"]
        org_b = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "TenantBeta Health",
                "license_no": "DL-MH-2026-2002",
                "firebase_id_token": "dev:uid-beta:ops@beta.in",
            },
        ).json()["org_id"]

        rep_a = self.client.post(
            "/api/reps",
            headers={"X-Org-ID": org_a},
            json={
                "name": "Rep Alpha",
                "email": "rep@alpha.in",
                "track": "MR_Rx",
                "specialty": "Cardiology, General_Medicine",
                "territory": "Bengaluru, Karnataka",
                "max_capacity": 10,
            },
        ).json()["rep"]

        call_state = {"post_calls": 0, "mode": "retry_then_succeed"}

        class _RetryMockClient:
            def __init__(self, *args, **kwargs):
                pass

            async def __aenter__(self):
                return self

            async def __aexit__(self, exc_type, exc, tb):
                return False

            async def get(self, url, **kwargs):
                return httpx.Response(
                    200,
                    json={"status": "healthy", "active_llm_provider": "groq"},
                )

            async def post(self, url, json=None, **kwargs):
                call_state["post_calls"] += 1
                mode = call_state["mode"]
                if mode == "always_timeout":
                    raise httpx.ReadTimeout("Simulated Render cold-start timeout")
                if mode == "retry_then_succeed" and call_state["post_calls"] == 1:
                    return httpx.Response(503, json={"detail": "Service warming up"})
                if mode == "empty_payload":
                    return httpx.Response(200, json={"success": True, "status": "completed", "leads": []})
                if mode == "incomplete_payload":
                    return httpx.Response(
                        200,
                        json={
                            "success": True,
                            "status": "completed",
                            "leads": [
                                {
                                    "organization_name": "Minimal Clinic",
                                    "organization_type": "Clinic",
                                    "city": "Bengaluru",
                                }
                            ],
                        },
                    )
                # Full Render contract response (with potential.network_connections & assignment.representative_name)
                return httpx.Response(
                    200,
                    json={
                        "success": True,
                        "status": "completed",
                        "leads": [
                            {
                                "organization_name": "Bangalore Baptist Hospital",
                                "organization_type": "Hospital",
                                "website": "https://www.bbh.org.in/",
                                "public_contact_person": None,
                                "business_email": "info@bbh.org.in",
                                "city": "Bengaluru",
                                "state": "Karnataka",
                                "country": "India",
                                "services": ["Cardiology", "Critical Care"],
                                "departments": ["Cardiology", "Oncology"],
                                "data_completeness_score": 0.86,
                                "classification": {
                                    "entity_type": "Hospital",
                                    "entity_subtype": "Multi-Specialty Hospital",
                                    "confidence": 0.95,
                                    "reason": "Hospital departments verified",
                                },
                                "potential": {
                                    "overall_score": 85,
                                    "priority": "High",
                                    "direct_potential_score": 82,
                                    "network_potential_score": 88,
                                    "network_connections": [
                                        {
                                            "entity_name": "CMC Vellore Network",
                                            "relationship_type": "Academic",
                                            "evidence": "Listed clinical training affiliation",
                                            "verified": True,
                                        }
                                    ],
                                    "recommended_approach": "Schedule Cardiology presentation",
                                },
                                "assignment": {
                                    "assigned": True,
                                    "representative_name": "Rep Alpha",
                                    "match_score": 90,
                                    "assignment_explanation": "Territory match Bengaluru",
                                },
                                "next_action": {
                                    "action_type": "Call",
                                    "urgency": "High",
                                    "recommended_timing": "Within 24 hours",
                                    "action_goal": "Connect with Cardiology HOD",
                                    "talking_point": "Share Cardiology adherence metrics",
                                },
                                "opportunity_prediction": {
                                    "conversion_score": 82,
                                    "conversion_category": "Likely to Convert",
                                    "loss_risk": "Low",
                                    "recommended_sales_focus": "Cardiology formulary",
                                    "explanation": "Strong fit across specialist departments.",
                                },
                            }
                        ],
                    },
                )

        with patch("backend.services.external_discovery_bridge.httpx.AsyncClient", _RetryMockClient), patch(
            "backend.services.external_discovery_bridge.asyncio.sleep", new=AsyncMock()
        ):
            # Render cold-start 503 retry -> succeeds on attempt 2
            res1 = self.client.post(
                "/api/discovery/scrape-url",
                headers={"X-Org-ID": org_a},
                json={"url": "https://bbh.org.in/", "max_pages": 2},
            )
            self.assertEqual(res1.status_code, 200)
            self.assertEqual(call_state["post_calls"], 2)
            lead1 = res1.json()["leads"][0]
            self.assertEqual(lead1["deduplication_action"], "created_new")
            self.assertEqual(lead1["assigned_rep_id"], rep_a["id"])
            self.assertEqual(lead1["enrichment_json"]["data_completeness_score"], 86.0)

            # Re-scraping same website in same org deduplicates & updates existing lead (same ID, no extra rep workload)
            call_state["mode"] = "succeed"
            res2 = self.client.post(
                "/api/discovery/scrape-url",
                headers={"X-Org-ID": org_a},
                json={"url": "https://bbh.org.in/cardiology", "max_pages": 2},
            )
            self.assertEqual(res2.status_code, 200)
            lead2 = res2.json()["leads"][0]
            self.assertEqual(lead2["deduplication_action"], "updated_existing")
            self.assertEqual(lead2["id"], lead1["id"])
            org_a_leads = self.client.get("/api/leads", headers={"X-Org-ID": org_a}).json()["leads"]
            self.assertEqual(len(org_a_leads), 1)

            # Tenant B scraping the same hospital creates its own isolated lead record
            res_b = self.client.post(
                "/api/discovery/scrape-url",
                headers={"X-Org-ID": org_b},
                json={"url": "https://bbh.org.in/", "max_pages": 2},
            )
            self.assertEqual(res_b.status_code, 200)
            self.assertEqual(res_b.json()["leads"][0]["deduplication_action"], "created_new")
            self.assertNotEqual(res_b.json()["leads"][0]["id"], lead1["id"])

            # Empty results handled cleanly
            call_state["mode"] = "empty_payload"
            empty_res = self.client.post(
                "/api/discovery/ai-search",
                headers={"X-Org-ID": org_a},
                json={"organization_type": "Hospitals", "location": "Bengaluru, India", "desired_number_of_leads": 3},
            )
            self.assertEqual(empty_res.status_code, 200)
            self.assertEqual(empty_res.json()["count"], 0)

            # Incomplete minimal LeadRecord handled cleanly without crashing
            call_state["mode"] = "incomplete_payload"
            inc_res = self.client.post(
                "/api/discovery/ai-search",
                headers={"X-Org-ID": org_a},
                json={"organization_type": "Clinics", "location": "Bengaluru, India", "desired_number_of_leads": 1},
            )
            self.assertEqual(inc_res.status_code, 200)
            self.assertEqual(inc_res.json()["count"], 1)

            # Double timeout returns clean 504 without crashing FastAPI
            call_state["mode"] = "always_timeout"
            to_res = self.client.post(
                "/api/discovery/scrape-url",
                headers={"X-Org-ID": org_a},
                json={"url": "https://slow-hospital.example.org", "max_pages": 2},
            )
            self.assertEqual(to_res.status_code, 504)


    def test_groq_429_fallback_to_url_scraping(self) -> None:
        """When Groq returns HTTP 429, discover_leads activates the DuckDuckGo URL-discovery
        fallback: collects candidate URLs and scrapes each via Render's heuristic engine,
        returning status='degraded' with real leads + a user-visible fallback_note."""
        from unittest.mock import AsyncMock, patch

        # ---- Arrange: sign up a fresh org with one rep ----
        org_id = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "FallbackTest Health",
                "license_no": "DL-KA-2026-9999",
                "firebase_id_token": "dev:uid-fallback:ops@fallback.in",
            },
        ).json()["org_id"]
        headers = {"X-Org-ID": org_id}
        self.client.post(
            "/api/reps",
            headers=headers,
            json={
                "name": "Rep Fallback",
                "email": "rep@fallback.in",
                "track": "MR_Rx",
                "specialty": "Hospital",
                "territory": "Bengaluru",
                "max_capacity": 10,
            },
        )

        post_calls: list[str] = []

        async def _mock_post(url: str, json: dict | None = None, **kwargs: object) -> httpx.Response:  # type: ignore[name-defined]
            post_calls.append(url)
            if "/leads/discover" in url:
                # Simulate Groq 429 — Render returns failed with 0 leads
                return httpx.Response(
                    200,
                    json={
                        "success": False,
                        "status": "failed",
                        "leads": [],
                        "errors": [
                            "Groq API rate limit exceeded (HTTP 429): Too Many Requests"
                        ],
                        "summary": {"mode": "autonomous", "leads_collected": 0},
                    },
                )
            # /leads/scrape-url — heuristic engine succeeds with a full LeadRecord
            return httpx.Response(
                200,
                json={
                    "success": True,
                    "status": "completed",
                    "leads": [
                        {
                            "organization_name": "Fallback Hospital",
                            "organization_type": "Hospital",
                            "city": "Bengaluru",
                            "state": "Karnataka",
                            "country": "India",
                            "website": "https://fallback-hospital.example.org",
                            "classification": {
                                "entity_type": "Hospital",
                                "confidence": 0.80,
                                "reason": "Heuristic",
                            },
                            "potential": {
                                "overall_score": 70,
                                "priority": "Medium",
                                "direct_potential_score": 68,
                                "network_potential_score": 72,
                                "network_connections": [],
                                "recommended_approach": "Call",
                            },
                            "assignment": {
                                "representative_name": "Rep Fallback",
                                "match_score": 85,
                            },
                            "next_action": {
                                "action_type": "Call",
                                "urgency": "Normal",
                                "recommended_timing": "Within 2 days",
                                "action_goal": "Intro call",
                                "talking_point": "Hospital formulary",
                            },
                            "opportunity_prediction": {
                                "conversion_score": 68,
                                "conversion_category": "Potential Opportunity",
                                "loss_risk": "Medium",
                                "recommended_sales_focus": "Formulary",
                                "explanation": "Good fit.",
                            },
                        }
                    ],
                    "summary": {"mode": "url_scraping", "leads_collected": 1},
                },
            )

        class _MockAsyncClient:
            def __init__(self, *args: object, **kwargs: object) -> None:
                pass

            async def __aenter__(self) -> "_MockAsyncClient":
                return self

            async def __aexit__(self, *args: object) -> None:
                pass

            async def get(self, *args: object, **kwargs: object) -> httpx.Response:
                return httpx.Response(200, json={"status": "healthy"})

            async def post(self, url: str, json: dict | None = None, **kwargs: object) -> httpx.Response:
                return await _mock_post(url, json=json)

        async def _mock_ddg(query: str, limit: int) -> list[str]:
            return ["https://fallback-hospital.example.org"]

        import httpx  # local import for Response construction above

        with (
            patch("backend.services.external_discovery_bridge.httpx.AsyncClient", _MockAsyncClient),
            patch("backend.services.external_discovery_bridge.asyncio.sleep", new=AsyncMock()),
            patch(
                "backend.services.external_discovery_bridge._ddg_search_candidate_urls",
                new=_mock_ddg,
            ),
        ):
            res = self.client.post(
                "/api/discovery/ai-search",
                headers=headers,
                json={
                    "organization_type": "Hospitals",
                    "location": "Bengaluru, India",
                    "desired_number_of_leads": 1,
                },
            )

        # ---- Assert ----
        self.assertEqual(res.status_code, 200)
        body = res.json()

        # Must be degraded (not failed) because fallback succeeded
        self.assertEqual(body["status"], "degraded", msg=f"Unexpected status: {body}")
        self.assertTrue(body["degraded"], msg="`degraded` flag should be True")

        # Must have exactly 1 fallback lead persisted into DualStore
        self.assertEqual(body["count"], 1, msg=f"Expected 1 lead, got: {body.get('count')}")
        self.assertEqual(body["leads"][0]["organization_name"], "Fallback Hospital")

        # fallback_note must mention 429
        fallback_note = body.get("fallback_note") or body.get("message") or ""
        self.assertIn("429", fallback_note, msg="fallback_note should mention 429 rate limit")

        # Confirm both /leads/discover AND /leads/scrape-url were called (429 triggered scrape)
        discover_calls = [u for u in post_calls if "/leads/discover" in u]
        scrape_calls = [u for u in post_calls if "/leads/scrape-url" in u]
        self.assertGreaterEqual(len(discover_calls), 1, "Should have called /leads/discover")
        self.assertGreaterEqual(len(scrape_calls), 1, "Should have called /leads/scrape-url as fallback")


    def test_five_layer_medicine_scrutiny_and_batch_register(self) -> None:
        """Verify 5-layer scrutiny preview, Schedule-H-on-OTC block, banned FDC warning,
        expired batch block, portfolio DDI cross-check, and batch-register persistence."""
        org_id = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "ScrutinyTest Pharma",
                "license_no": "DL-KA-2026-7777",
                "firebase_id_token": "dev:uid-scrutiny:ops@scrutiny.in",
            },
        ).json()["org_id"]
        headers = {"X-Org-ID": org_id}

        # 1. Register a Warfarin SKU first so portfolio DDI can detect it
        res_seed = self.client.post(
            "/api/products/batch-register",
            headers=headers,
            json={
                "items": [
                    {
                        "sku": "RX-WARF-5",
                        "name": "WarfGuard 5mg",
                        "composition": "Warfarin 5mg",
                        "track": "Rx",
                        "schedule": "Schedule H",
                        "indication": "Anticoagulant prophylaxis",
                        "batch_number": "BATCH-W01",
                        "units": 200,
                        "expiry_date": "2028-06-30",
                    }
                ]
            },
        )
        self.assertEqual(res_seed.status_code, 200)
        self.assertEqual(res_seed.json()["registered_count"], 1)

        # 2. Preview 5-layer scrutiny on a multi-medicine batch
        scrutiny_res = self.client.post(
            "/api/products/scrutinize",
            headers=headers,
            json={
                "items": [
                    # Item A: Banned FDC (Nimesulide + Paracetamol) -> Approved_With_Warnings
                    {
                        "sku": "RX-NIM-100",
                        "name": "NimePara",
                        "composition": "Nimesulide 100mg + Paracetamol 325mg",
                        "track": "Rx",
                        "schedule": "Schedule H",
                        "indication": "Acute pain",
                    },
                    # Item B: Schedule H registered as OTC -> Blocked
                    {
                        "sku": "OTC-BAD-1",
                        "name": "AmoxOTC",
                        "composition": "Amoxicillin 500mg",
                        "track": "OTC",
                        "schedule": "Schedule H",
                        "indication": "Bacterial infection",
                    },
                    # Item C: Expired batch -> Blocked
                    {
                        "sku": "RX-EXP-1",
                        "name": "AspirinCardio",
                        "composition": "Aspirin 75mg",
                        "track": "Rx",
                        "schedule": "Schedule H",
                        "indication": "Antiplatelet",
                        "batch_number": "BATCH-OLD",
                        "units": 100,
                        "expiry_date": "2020-01-01",
                    },
                ]
            },
        )
        self.assertEqual(scrutiny_res.status_code, 200)
        s_body = scrutiny_res.json()
        self.assertEqual(s_body["total"], 3)
        self.assertEqual(s_body["warnings_count"], 1)
        self.assertEqual(s_body["blocked_count"], 2)
        self.assertIn("5-layer scrutiny complete", s_body["voice_summary"])
        self.assertEqual(s_body["reports"][0]["verdict"], "Approved_With_Warnings")
        self.assertEqual(s_body["reports"][1]["verdict"], "Blocked")
        self.assertEqual(s_body["reports"][2]["verdict"], "Blocked")

        # 3. Batch-register the same 3 items: only Item A should persist
        reg_res = self.client.post(
            "/api/products/batch-register",
            headers=headers,
            json={
                "items": [
                    {
                        "sku": "RX-NIM-100",
                        "name": "NimePara",
                        "composition": "Nimesulide 100mg + Paracetamol 325mg",
                        "track": "Rx",
                        "schedule": "Schedule H",
                        "indication": "Acute pain",
                        "batch_number": "BATCH-N01",
                        "units": 120,
                        "expiry_date": "2028-01-01",
                    },
                    {
                        "sku": "OTC-BAD-1",
                        "name": "AmoxOTC",
                        "composition": "Amoxicillin 500mg",
                        "track": "OTC",
                        "schedule": "Schedule H",
                        "indication": "Bacterial infection",
                    },
                ]
            },
        )
        self.assertEqual(reg_res.status_code, 200)
        r_body = reg_res.json()
        self.assertEqual(r_body["registered_count"], 1)
        self.assertEqual(r_body["blocked_count"], 1)

        # Verify registered product is persisted in org catalog
        prods_res = self.client.get("/api/products", headers=headers)
        self.assertEqual(prods_res.status_code, 200)
        self.assertGreaterEqual(prods_res.json()["count"], 2)


    def test_deep_learning_graphrag_and_genai_critic(self) -> None:
        """Verify FT-Transformer + MC Dropout, GAT KOL influence, Temporal-Attention GRU,
        and GenAI UCPMP/DMRA Constitutional Critic rewrites."""
        org_id = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "DeepLab Pharma",
                "license_no": "DL-KA-2026-8888",
                "firebase_id_token": "dev:uid-deeplab:ops@deeplab.in",
            },
        ).json()["org_id"]
        headers = {"X-Org-ID": org_id}

        # 1. Deep Inference (FT-Transformer + MC Dropout + GAT + Conformal GRU)
        dl_res = self.client.post(
            "/api/ml/deep-inference",
            headers=headers,
            json={
                "lead": {
                    "organization_name": "Apex Heart Institute",
                    "track_type": "Rx",
                    "specialty": "Cardiology",
                    "rules_score": 82.0,
                    "kol_influence_score": 76.0,
                },
                "stock_quantity": 150,
                "daily_burn_rate": 5.0,
            },
        )
        self.assertEqual(dl_res.status_code, 200)
        dl_body = dl_res.json()
        self.assertIn("epistemic_uncertainty_pct", dl_body["tabular_dl"])
        self.assertEqual(dl_body["tabular_dl"]["mc_passes"], 20)
        self.assertIn("mean_cascade_lift", dl_body["gat_kol"])
        self.assertIn("days_to_stockout_p50", dl_body["conformal_gru"])

        # 2. GenAI Studio + UCPMP/DMRA Critic Rewrite
        genai_res = self.client.post(
            "/api/genai/generate",
            headers=headers,
            json={
                "mode": "opd_call_script",
                "raw_draft_override": "This product cures diabetes with a free vacation for top prescribers.",
            },
        )
        self.assertEqual(genai_res.status_code, 200)
        g_body = genai_res.json()
        self.assertEqual(g_body["compliance_badge"], "UCPMP & DMRA Verified")
        self.assertGreaterEqual(g_body["critic_rewrites_count"], 2)
        self.assertNotIn("cures diabetes", g_body["compliant_output"].lower())
        self.assertNotIn("free vacation", g_body["compliant_output"].lower())


    def test_duplicate_consolidation_email_draft_and_assignment_kpis(self) -> None:
        """Verify duplicate lead consolidation on /api/leads/ingest, GenAI email_draft mode,
        and leads_pending_assignment / avg_assignment_time_seconds KPIs."""
        org_id = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "AlignTest Pharma",
                "license_no": "DL-KA-2026-4444",
                "firebase_id_token": "dev:uid-align:ops@align.in",
            },
        ).json()["org_id"]
        headers = {"X-Org-ID": org_id}

        lead_payload = {
            "full_name": "Dr. Kavya Rao",
            "organization_name": "City Heart Center",
            "organization_type": "Hospital",
            "track_type": "Rx",
            "specialty": "Cardiology",
            "city_zone": "Bengaluru",
            "email": "kavya@cityheart.in",
            "consent_verified": True,
        }
        r1 = self.client.post("/api/leads/ingest", headers=headers, json=lead_payload)
        self.assertEqual(r1.status_code, 200)

        r2 = self.client.post("/api/leads/ingest", headers=headers, json=lead_payload)
        self.assertEqual(r2.status_code, 200)
        self.assertEqual(r2.json().get("deduplication_action"), "consolidated_duplicate")

        kpis = self.client.get("/api/telemetry/kpis", headers=headers).json()
        self.assertIn("leads_pending_assignment", kpis)
        self.assertIn("avg_assignment_time_seconds", kpis)

        email_res = self.client.post(
            "/api/genai/generate",
            headers=headers,
            json={"mode": "email_draft", "context": {"product_name": "CardioShield 10mg", "doctor_name": "Dr. Kavya Rao"}},
        )
        self.assertEqual(email_res.status_code, 200)
        self.assertIn("Subject:", email_res.json()["compliant_output"])


    def test_autonomous_mission_ucpmpd_dossier_and_notifications(self) -> None:
        """Verify /api/agents/run-mission, /api/agents/stream, UCMPMD device scrutiny,
        /api/compliance/audit-dossier, and /api/notifications."""
        org_id = self.client.post(
            "/api/auth/org-signup",
            json={
                "name": "MissionTest Pharma",
                "license_no": "DL-KA-2026-5555",
                "firebase_id_token": "dev:uid-mission:ops@mission.in",
            },
        ).json()["org_id"]
        headers = {"X-Org-ID": org_id}

        # 1. Run autonomous mission
        m_res = self.client.post(
            "/api/agents/run-mission",
            headers=headers,
            json={"mission_type": "stockout_to_pitch_rescue"},
        )
        self.assertEqual(m_res.status_code, 200)
        m_body = m_res.json()
        self.assertEqual(m_body["status"], "completed")
        self.assertGreaterEqual(len(m_body["trace_steps"]), 3)

        # 2. Stream SSE
        s_res = self.client.get("/api/agents/stream?mission_type=kol_ripple_expansion", headers=headers)
        self.assertEqual(s_res.status_code, 200)
        self.assertIn("data:", s_res.text)

        # 3. UCMPMD Medical Device scrutiny
        dev_res = self.client.post(
            "/api/products/scrutinize",
            headers=headers,
            json={
                "items": [
                    {
                        "sku": "DEV-STENT-01",
                        "name": "CoroStent Drug-Eluting",
                        "composition": "Sirolimus-eluting cobalt chromium",
                        "category": "Medical_Device",
                        "device_class": "Class C",
                        "indication": "Coronary artery stenosis",
                    }
                ]
            },
        )
        self.assertEqual(dev_res.status_code, 200)
        self.assertIn("UCMPMD", " ".join(dev_res.json()["reports"][0]["warnings"]))

        # 4. Audit dossier & notifications
        dossier = self.client.get("/api/compliance/audit-dossier", headers=headers)
        self.assertEqual(dossier.status_code, 200)
        self.assertIn("audit_hash", dossier.json())

        ntf = self.client.get("/api/notifications", headers=headers)
        self.assertEqual(ntf.status_code, 200)
        self.assertGreaterEqual(ntf.json()["unread_count"], 1)


if __name__ == "__main__":
    unittest.main()
