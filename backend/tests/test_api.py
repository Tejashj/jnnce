"""End-to-end integration tests for PharmaLead AI FastAPI application and seeder."""

from __future__ import annotations

import unittest

from fastapi.testclient import TestClient

from backend.database.dual_store import DualStore
from backend.main import DEFAULT_TENANT_ID, app
from backend.seed_db import seed_database


class TestPharmaLeadAPI(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.store = DualStore(
            supabase_url="",
            supabase_key="",
            firebase_credentials_path="",
            local_db_path=":memory:",
        )
        app.state.store = cls.store
        cls.seed_summary = seed_database(cls.store, lead_limit=20)
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.store.close()

    def test_seed_summary_and_openapi_docs(self) -> None:
        self.assertEqual(self.seed_summary["reps"], 20)
        self.assertEqual(self.seed_summary["products"], 15)
        self.assertEqual(self.seed_summary["leads"], 20)

        docs_resp = self.client.get("/docs")
        self.assertEqual(docs_resp.status_code, 200)
        health_resp = self.client.get("/health")
        self.assertEqual(health_resp.status_code, 200)
        health_json = health_resp.json()
        self.assertEqual(health_json["status"], "ok")
        self.assertEqual(health_json["database_mode"], "local_sqlite")
        self.assertEqual(health_json["realtime_bus"], "local_memory_bus")
        self.assertIn("llm_provider", health_json)
        self.assertIn("redis_connected", health_json)

    def test_ingest_dedup_stage_override_and_reject(self) -> None:
        ingest_resp = self.client.post(
            "/api/leads/ingest",
            json={
                "full_name": "Dr. Ananya Deshmukh",
                "phone": "+91 98450 99887",
                "email": "Ananya.Deshmukh@manipal.org",
                "organization_name": "Manipal Heart Institute",
                "specialty": "heart specialist",
                "city": "Bengaluru",
                "city_zone": "Bengaluru_Central",
                "lat": 12.9592,
                "lng": 77.6480,
                "product_interest": "CardioShield 10mg",
            },
        )
        self.assertEqual(ingest_resp.status_code, 200)
        data = ingest_resp.json()
        self.assertEqual(data["action"], "created")
        self.assertEqual(data["lead"]["specialty"], "Cardiology")
        self.assertEqual(data["lead"]["track_type"], "Rx")
        lead_id = data["lead"]["id"]

        # Duplicate phone should merge, not duplicate
        dup_resp = self.client.post(
            "/api/leads/ingest",
            json={
                "full_name": "Dr. Ananya Deshmukh",
                "phone": "09845099887",
                "product_interest": "LipidStat 20mg",
            },
        )
        self.assertEqual(dup_resp.status_code, 200)
        self.assertEqual(dup_resp.json()["action"], "merged_duplicate")
        self.assertIn("LipidStat 20mg", dup_resp.json()["lead"]["product_interest"])

        # Detail, stage update, override, and reject
        detail = self.client.get(f"/api/leads/{lead_id}")
        self.assertEqual(detail.status_code, 200)
        self.assertIn("explainability", detail.json())

        stage_resp = self.client.patch(
            f"/api/leads/{lead_id}/stage",
            json={"stage": "Negotiation", "estimated_value_inr": 120000.0, "stall_risk": "Low"},
        )
        self.assertEqual(stage_resp.status_code, 200)
        self.assertEqual(stage_resp.json()["opportunity"]["stage"], "Negotiation")

        reps = self.store._select_rows("sales_reps", {"tenant_id": DEFAULT_TENANT_ID, "role_type": "MR_Rx"})
        target_rep_id = reps[-1]["id"]
        override_resp = self.client.post(
            f"/api/leads/{lead_id}/override-rep",
            json={"new_rep_id": target_rep_id, "change_reason": "Senior KOL relationship"},
        )
        self.assertEqual(override_resp.status_code, 200)
        self.assertTrue(override_resp.json()["ownership_history"]["overridden_by_manager"])

        # Toggle availability -> cascading failover
        failover_resp = self.client.post(
            f"/api/reps/{target_rep_id}/toggle-availability",
            json={"is_available": False},
        )
        self.assertEqual(failover_resp.status_code, 200)
        self.assertGreaterEqual(failover_resp.json()["failover_reassigned_count"], 1)

        # Re-enable rep
        self.client.post(
            f"/api/reps/{target_rep_id}/toggle-availability",
            json={"is_available": True},
        )

        reject_resp = self.client.post(
            f"/api/leads/{lead_id}/reject",
            json={"rejection_reason": "Retired from practice"},
        )
        self.assertEqual(reject_resp.status_code, 200)
        self.assertEqual(reject_resp.json()["lead"]["status"], "Rejected")

    def test_ocr_and_batch_ingest(self) -> None:
        ocr_resp = self.client.post(
            "/api/leads/ingest-ocr",
            data={"tenant_id": DEFAULT_TENANT_ID, "text_hint": "Dr. Vikram Joshi 9880112233"},
            files={"file": ("visiting_card.jpg", b"fake-image-bytes", "image/jpeg")},
        )
        self.assertEqual(ocr_resp.status_code, 200)
        self.assertIn("ocr_extracted", ocr_resp.json())

        batch_resp = self.client.post(
            "/api/leads/ingest-batch",
            json={
                "leads": [
                    {"full_name": "Namma Chemist", "organization_type": "Pharmacy", "track_type": "OTC"},
                    {"full_name": "Dr. Sneha Pai", "organization_type": "Clinic", "track_type": "Rx", "specialty": "Diabetology"},
                ]
            },
        )
        self.assertEqual(batch_resp.status_code, 200)
        self.assertEqual(batch_resp.json()["processed"], 2)

    def test_ucpmp_sample_hard_locks_and_compliance_firewall(self) -> None:
        rx_leads = self.store._select_rows("leads", {"tenant_id": DEFAULT_TENANT_ID, "track_type": "Rx"})
        otc_leads = self.store._select_rows("leads", {"tenant_id": DEFAULT_TENANT_ID, "track_type": "OTC"})
        reps = self.store._select_rows("sales_reps", {"tenant_id": DEFAULT_TENANT_ID, "role_type": "MR_Rx"})
        products = self.store._select_rows("product_catalog", {"tenant_id": DEFAULT_TENANT_ID})

        normal_rx = next(p for p in products if p["track_type"] == "Rx" and not p["is_controlled_sedative"])
        sedative_rx = next(p for p in products if p["is_controlled_sedative"])

        # 1. Valid Rx sample (4 packs, 2 patient courses) -> OK
        ok_resp = self.client.post(
            "/api/samples-schemes/dispatch",
            json={
                "lead_id": rx_leads[0]["id"],
                "rep_id": reps[0]["id"],
                "product_id": normal_rx["id"],
                "entry_type": "Rx_Sample",
                "quantity_packs": 4,
                "patient_course_equiv": 2,
            },
        )
        self.assertEqual(ok_resp.status_code, 200)

        # 2. Exceeding 12 packs/year -> 422 UCPMP block
        cap_resp = self.client.post(
            "/api/samples-schemes/dispatch",
            json={
                "lead_id": rx_leads[0]["id"],
                "rep_id": reps[0]["id"],
                "product_id": normal_rx["id"],
                "entry_type": "Rx_Sample",
                "quantity_packs": 10,
                "patient_course_equiv": 2,
            },
        )
        self.assertEqual(cap_resp.status_code, 422)
        self.assertIn("ucpmp_12_pack_annual_cap", cap_resp.json()["detail"]["violated_rules"])

        # 3. Non-prescriber Rx sample -> 422 UCPMP block
        non_presc_resp = self.client.post(
            "/api/samples-schemes/dispatch",
            json={
                "lead_id": otc_leads[0]["id"],
                "rep_id": reps[0]["id"],
                "product_id": normal_rx["id"],
                "entry_type": "Rx_Sample",
                "quantity_packs": 1,
                "patient_course_equiv": 1,
            },
        )
        self.assertEqual(non_presc_resp.status_code, 422)

        # 4. Controlled sedative Rx sample -> 422 UCPMP block
        sed_resp = self.client.post(
            "/api/samples-schemes/dispatch",
            json={
                "lead_id": rx_leads[0]["id"],
                "rep_id": reps[0]["id"],
                "product_id": sedative_rx["id"],
                "entry_type": "Rx_Sample",
                "quantity_packs": 1,
                "patient_course_equiv": 1,
            },
        )
        self.assertEqual(sed_resp.status_code, 422)

        # 5. Red-team compliance & review
        red_resp = self.client.post(
            "/api/compliance/red-team-test",
            json={"draft_text": "100% safe guaranteed cure for diabetes with free flight!"},
        )
        self.assertEqual(red_resp.status_code, 200)
        self.assertTrue(red_resp.json()["blocked"])
        log_id = red_resp.json()["compliance_log"]["id"]

        rev_resp = self.client.post(
            f"/api/compliance/{log_id}/review",
            json={"approval_status": "Rejected", "reviewer_id": reps[0]["id"]},
        )
        self.assertEqual(rev_resp.status_code, 200)
        self.assertEqual(rev_resp.json()["compliance_log"]["approval_status"], "Rejected")

    def test_voice_debrief_stockout_radar_telemetry_and_demo(self) -> None:
        rx_leads = self.store._select_rows("leads", {"tenant_id": DEFAULT_TENANT_ID, "track_type": "Rx"})
        reps = self.store._select_rows("sales_reps", {"tenant_id": DEFAULT_TENANT_ID, "role_type": "MR_Rx"})

        # Voice debrief triggering Severe ADR + MSL inquiry
        debrief_resp = self.client.post(
            "/api/interactions/voice-debrief",
            json={
                "lead_id": rx_leads[0]["id"],
                "rep_id": reps[0]["id"],
                "transcript": "Doctor asked about off-label pediatric dosing and reported severe rash with hospitalization.",
                "language": "en",
            },
        )
        self.assertEqual(debrief_resp.status_code, 200)
        self.assertTrue(debrief_resp.json()["adr_detected"])
        self.assertTrue(debrief_resp.json()["msl_inquiry_detected"])

        # Stockout 2km radar
        stockout_resp = self.client.post(
            "/api/stockouts/report",
            json={
                "pharmacy_name": "Apollo Pharmacy Indiranagar",
                "city_zone": "Bengaluru_Central",
                "lat": rx_leads[0]["lat"] or 12.9716,
                "lng": rx_leads[0]["lng"] or 77.5946,
                "sku_code": "RX-CARD-10",
                "shortage_level": "Critical",
            },
        )
        self.assertEqual(stockout_resp.status_code, 200)
        self.assertGreaterEqual(stockout_resp.json()["boosted_leads_count"], 1)

        # Telemetry, list endpoints, KOL graph, ML metrics, BI ask, batch ingest
        self.assertEqual(self.client.get("/api/dashboard/telemetry").status_code, 200)
        self.assertEqual(self.client.get("/api/telemetry/kpis").status_code, 200)
        self.assertEqual(self.client.get("/api/reps").status_code, 200)
        self.assertEqual(self.client.get("/api/products").status_code, 200)
        self.assertEqual(self.client.get("/api/compliance/logs").status_code, 200)
        self.assertEqual(self.client.get("/api/safety/events").status_code, 200)
        self.assertEqual(self.client.get("/api/stockouts").status_code, 200)
        self.assertEqual(self.client.get("/api/graph/kol-network").status_code, 200)
        self.assertEqual(self.client.get("/api/ml/metrics").status_code, 200)
        self.assertEqual(
            self.client.post("/api/ml/feedback", json={"lead_id": rx_leads[0]["id"], "is_positive": True}).status_code,
            200,
        )
        bi_resp = self.client.post("/api/bi/ask", json={"question": "How many hot leads and ADRs?"})
        self.assertEqual(bi_resp.status_code, 200)
        self.assertIn("answer", bi_resp.json())

        # Demo surge endpoint has been retired in favor of real lead ingestion
        self.assertEqual(self.client.post("/api/demo/simulate-surge").status_code, 404)

    def test_seed_idempotency_and_live_telemetry_updates(self) -> None:
        # Running seed_database twice on the same store must not duplicate rows
        before_leads = len(self.store._select_rows("leads", {"tenant_id": DEFAULT_TENANT_ID}))
        before_opps = len(self.store._select_rows("opportunities", {"tenant_id": DEFAULT_TENANT_ID}))
        before_ledger = len(self.store._select_rows("sample_and_scheme_ledger", {"tenant_id": DEFAULT_TENANT_ID}))
        before_comp = len(self.store._select_rows("compliance_logs", {"tenant_id": DEFAULT_TENANT_ID}))

        seed_database(self.store, lead_limit=20)

        self.assertEqual(len(self.store._select_rows("leads", {"tenant_id": DEFAULT_TENANT_ID})), before_leads)
        self.assertEqual(len(self.store._select_rows("opportunities", {"tenant_id": DEFAULT_TENANT_ID})), before_opps)
        self.assertEqual(len(self.store._select_rows("sample_and_scheme_ledger", {"tenant_id": DEFAULT_TENANT_ID})), before_ledger)
        self.assertEqual(len(self.store._select_rows("compliance_logs", {"tenant_id": DEFAULT_TENANT_ID})), before_comp)

        # Verify batch ingestion updates live telemetry immediately
        t0 = self.client.get("/api/telemetry/kpis").json()

        batch_resp = self.client.post(
            "/api/leads/ingest-batch",
            json={
                "leads": [
                    {
                        "full_name": "Dr. Telemetry Check 1",
                        "organization_type": "Hospital",
                        "track_type": "Rx",
                        "specialty": "Cardiology",
                    },
                    {
                        "full_name": "Telemetry Pharmacy Check 2",
                        "organization_type": "Pharmacy",
                        "track_type": "OTC",
                    },
                ]
            },
        )
        self.assertEqual(batch_resp.status_code, 200)
        t1 = self.client.get("/api/telemetry/kpis").json()
        self.assertEqual(t1["total_leads"], t0["total_leads"] + 2)

        comp_resp = self.client.post(
            "/api/compliance/red-team-test",
            json={"draft_text": "Guaranteed cure for hypertension with free flight!"},
        )
        self.assertEqual(comp_resp.status_code, 200)
        t2 = self.client.get("/api/dashboard/telemetry").json()
        self.assertEqual(t2["pending_compliance_reviews"], t1["pending_compliance_reviews"] + 1)

        rx_leads = self.store._select_rows("leads", {"tenant_id": DEFAULT_TENANT_ID, "track_type": "Rx"})
        reps = self.store._select_rows("sales_reps", {"tenant_id": DEFAULT_TENANT_ID, "role_type": "MR_Rx"})
        products = self.store._select_rows("product_catalog", {"tenant_id": DEFAULT_TENANT_ID})
        safe_rx = next(p for p in products if p["track_type"] == "Rx" and not p["is_controlled_sedative"])

        dispatch_resp = self.client.post(
            "/api/samples-schemes/dispatch",
            json={
                "lead_id": rx_leads[-1]["id"],
                "rep_id": reps[0]["id"],
                "product_id": safe_rx["id"],
                "entry_type": "Rx_Sample",
                "quantity_packs": 2,
                "patient_course_equiv": 1,
            },
        )
        self.assertEqual(dispatch_resp.status_code, 200)

        stockout_resp = self.client.post(
            "/api/stockouts/report",
            json={
                "pharmacy_name": "MedPlus Live Demo Check",
                "city_zone": "Bengaluru_Central",
                "lat": 12.9592,
                "lng": 77.6480,
                "sku_code": "RX-CARD-10",
                "shortage_level": "Critical",
            },
        )
        self.assertEqual(stockout_resp.status_code, 200)
        t3 = self.client.get("/api/dashboard/telemetry").json()
        self.assertGreater(t3["live_alerts_count"], t1["live_alerts_count"])


if __name__ == "__main__":
    unittest.main()
