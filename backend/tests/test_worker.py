"""Tests for PharmaLead AI async/sync fallback background worker."""

from __future__ import annotations

import unittest
from datetime import datetime, timedelta, timezone

from backend.database.dual_store import DualStore
from backend.main import DEFAULT_TENANT_ID
from backend.seed_db import seed_database
from backend.worker import (
    enqueue_or_run_sync,
    task_batch_enrich_and_ingest,
    task_check_sla_breaches,
    task_recalculate_ml_drift,
)


class TestBackgroundWorker(unittest.TestCase):
    def setUp(self) -> None:
        self.store = DualStore(
            supabase_url="",
            supabase_key="",
            firebase_credentials_path="",
            local_db_path=":memory:",
        )
        seed_database(self.store, lead_limit=10)

    def tearDown(self) -> None:
        self.store.close()

    def test_sync_fallback_and_batch_enrichment(self) -> None:
        res = enqueue_or_run_sync(
            task_batch_enrich_and_ingest,
            [
                {
                    "full_name": "Dr. Worker Test",
                    "organization_name": "Fortis Hospital",
                    "specialty": "oncology",
                    "city_zone": "Bengaluru_Central",
                }
            ],
            DEFAULT_TENANT_ID,
            self.store,
        )
        self.assertEqual(res["mode"], "sync_fallback")
        self.assertEqual(res["result"]["processed_count"], 1)

    def test_sla_breach_check_and_drift_recalc(self) -> None:
        past_deadline = (datetime.now(timezone.utc) - timedelta(hours=1)).isoformat()
        lead = self.store.create_or_update_lead(
            {
                "tenant_id": DEFAULT_TENANT_ID,
                "full_name": "Dr. Overdue SLA",
                "organization_type": "Clinic",
                "track_type": "Rx",
                "sla_deadline_at": past_deadline,
                "sla_breached": False,
            }
        )
        sla_res = task_check_sla_breaches(DEFAULT_TENANT_ID, store=self.store)
        self.assertIn(lead["id"], sla_res["lead_ids"])
        refreshed = self.store._get_by_id("leads", lead["id"])
        self.assertTrue(refreshed["sla_breached"])

        drift_res = task_recalculate_ml_drift(DEFAULT_TENANT_ID, store=self.store)
        self.assertIn("psi", drift_res)


if __name__ == "__main__":
    unittest.main()
