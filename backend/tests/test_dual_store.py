"""Unit tests for PharmaLead AI DualStore and PostgreSQL schema parity."""

from __future__ import annotations

import re
import unittest
from pathlib import Path

from backend.database.dual_store import DualStore


class TestDualStoreFallback(unittest.TestCase):
    def setUp(self) -> None:
        self.store = DualStore(
            supabase_url="",
            supabase_key="",
            firebase_credentials_path="",
            local_db_path=":memory:",
        )
        self.tenant = self.store.upsert_tenant({"name": "Apex Pharma India", "slug": "apex-pharma"})
        self.tenant_id = self.tenant["id"]

        self.rep = self.store.upsert_sales_rep(
            {
                "tenant_id": self.tenant_id,
                "name": "Aarav Sharma",
                "email": "aarav.sharma@apexpharma.in",
                "role_type": "MR_Rx",
                "specialty_tags": ["Cardiology", "Diabetology"],
                "territory_zone": "Mumbai_South",
                "lat": 18.9388,
                "lng": 72.8354,
                "fcm_token": "fcm-device-token-001",
            }
        )
        self.product = self.store.upsert_product(
            {
                "tenant_id": self.tenant_id,
                "sku_code": "RX-CARD-10",
                "name": "CardioShield 10mg",
                "track_type": "Rx",
                "therapeutic_category": "Cardiovascular",
                "ucpcp_annual_sample_cap": 12,
                "mrp_inr": 245.50,
            }
        )

    def tearDown(self) -> None:
        self.store.close()

    def test_fallback_mode_flags(self) -> None:
        self.assertFalse(self.store.is_supabase_live)
        self.assertFalse(self.store.is_firebase_live)

    def test_schema_sql_contains_all_13_tables(self) -> None:
        schema_path = Path(__file__).resolve().parents[1] / "database" / "schema.sql"
        sql_text = schema_path.read_text(encoding="utf-8")
        expected_tables = [
            "tenants",
            "sales_reps",
            "leads",
            "opportunities",
            "ownership_history",
            "interactions",
            "product_catalog",
            "sample_and_scheme_ledger",
            "compliance_logs",
            "pharmacovigilance_ae",
            "medical_inquiries",
            "pharmacy_stockouts",
            "model_metrics",
            "doctors",
            "doctor_sample_requests",
            "msl_inquiries",
        ]
        found_tables = re.findall(r"CREATE TABLE IF NOT EXISTS\s+(\w+)", sql_text)
        for tbl in expected_tables:
            self.assertIn(tbl, found_tables)

    def test_lead_lifecycle_assignment_and_live_mirror(self) -> None:
        lead = self.store.create_or_update_lead(
            {
                "tenant_id": self.tenant_id,
                "full_name": "Dr. Meera Nair",
                "organization_name": "Breach Candy Heart Clinic",
                "organization_type": "Clinic",
                "track_type": "Rx",
                "specialty": "Cardiology",
                "city_zone": "Mumbai_South",
                "status": "Qualified",
                "priority": "Hot",
                "consent_verified": True,
                "rules_score": 88.0,
                "ml_score": 0.91,
                "ai_confidence": 0.94,
            }
        )
        live_leads = self.store.get_live_collection(DualStore.FIRESTORE_LIVE_LEADS)
        self.assertIn(lead["id"], live_leads)
        self.assertEqual(live_leads[lead["id"]]["priority"], "Hot")

        result = self.store.assign_lead_to_rep(
            tenant_id=self.tenant_id,
            lead_id=lead["id"],
            new_rep_id=self.rep["id"],
            change_reason="Territory + Cardiology specialty match",
            sla_deadline_at="2026-12-01T12:00:00+00:00",
        )
        self.assertEqual(result["lead"]["assigned_rep_id"], self.rep["id"])
        self.assertEqual(result["ownership_history"]["new_rep_id"], self.rep["id"])

        updated_rep = self.store._get_by_id("sales_reps", self.rep["id"])
        self.assertIsNotNone(updated_rep)
        self.assertEqual(updated_rep["active_lead_count"], 1)

        rep_assignments = self.store.get_live_collection(DualStore.FIRESTORE_REP_ASSIGNMENTS)
        self.assertIn(f"{self.rep['id']}_{lead['id']}", rep_assignments)
        self.assertEqual(len(self.store._local_fcm_outbox), 1)

    def test_sla_alert_and_adr_escalation(self) -> None:
        lead = self.store.create_or_update_lead(
            {
                "tenant_id": self.tenant_id,
                "full_name": "City Care Pharmacy",
                "organization_name": "City Care Pharmacy",
                "organization_type": "Pharmacy",
                "track_type": "OTC",
                "city_zone": "Mumbai_West",
                "status": "Qualified",
                "priority": "Hot",
            }
        )
        self.store.record_sla_alert(
            tenant_id=self.tenant_id,
            lead_id=lead["id"],
            rep_id=self.rep["id"],
            alert_type="4H_HOT_LEAD_BREACH",
            message="Hot lead exceeded 4-hour first-touch SLA.",
        )
        refreshed = self.store._get_by_id("leads", lead["id"])
        self.assertTrue(refreshed["sla_breached"])

        ae = self.store.report_adverse_event(
            {
                "tenant_id": self.tenant_id,
                "lead_id": lead["id"],
                "rep_id": self.rep["id"],
                "product_id": self.product["id"],
                "reported_symptoms": "Severe dizziness and hypotension post-dose",
                "severity": "Severe",
            }
        )
        self.assertTrue(ae["escalated_to_medical_affairs"])

        alerts = self.store.get_live_collection(DualStore.FIRESTORE_LIVE_ALERTS)
        categories = {doc["alert_category"] for doc in alerts.values()}
        self.assertIn("SLA_ALERT", categories)
        self.assertIn("ADR_ESCALATION", categories)

    def test_compliance_audit_hash_and_auth_fallback(self) -> None:
        comp = self.store.log_compliance_check(
            {
                "tenant_id": self.tenant_id,
                "rep_id": self.rep["id"],
                "original_draft": "Guaranteed 100% cure for hypertension!",
                "sanitized_draft": "Clinically evaluated for blood pressure management.",
                "violated_rules": ["unsubstantiated_cure_claim"],
                "regulation_cited": "DMRA_1954",
                "approval_status": "Pending_Human_Review",
            }
        )
        self.assertEqual(len(comp["audit_hash"]), 64)

        claims = self.store.verify_firebase_token("dev:uid_123:rep@apex.in")
        self.assertEqual(claims["uid"], "uid_123")
        with self.assertRaises(ValueError):
            self.store.verify_firebase_token("")


if __name__ == "__main__":
    unittest.main()
