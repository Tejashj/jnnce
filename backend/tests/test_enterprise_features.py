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


if __name__ == "__main__":
    unittest.main()
