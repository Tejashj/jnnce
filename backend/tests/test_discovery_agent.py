"""Tests for PharmaLead AI Autonomous Lead Discovery Agent and batch ingestion."""

from __future__ import annotations

import importlib.util
import sys
import unittest
from pathlib import Path

from fastapi.testclient import TestClient

from backend.database.dual_store import DualStore
from backend.main import app
from backend.seed_db import seed_database

AGENT_PATH = Path(__file__).resolve().parents[2] / "discovery-agent" / "agent.py"
spec = importlib.util.spec_from_file_location("discovery_agent", AGENT_PATH)
assert spec is not None and spec.loader is not None
discovery_agent = importlib.util.module_from_spec(spec)
sys.modules["discovery_agent"] = discovery_agent
spec.loader.exec_module(discovery_agent)


class TestDiscoveryAgent(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.store = DualStore(
            supabase_url="",
            supabase_key="",
            firebase_credentials_path="",
            local_db_path=":memory:",
        )
        app.state.store = cls.store
        seed_database(cls.store, lead_limit=10)
        cls.client = TestClient(app)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.store.close()

    def test_discover_rx_enforces_provenance_triggers_and_suppression(self) -> None:
        agent = discovery_agent.LeadDiscoveryAgent()
        result = agent.discover(
            city="Bengaluru",
            specialty="Oncology",
            track="Rx",
            limit=5,
            use_live_search=False,
        )
        self.assertGreaterEqual(len(result["leads"]), 3)
        self.assertGreaterEqual(len(result["suppressed_excluded"]), 1)

        for lead in result["leads"]:
            self.assertTrue(lead["source_provenance_url"].startswith("https://"))
            self.assertTrue(lead["discovered_at"])
            self.assertTrue(lead["trigger_signal"])
            self.assertEqual(lead["track_type"], "Rx")
            self.assertNotEqual(lead["organization_name"], "OptOut Medical Centre")

        # Verify normalized JSON posts cleanly into FastAPI /api/leads/ingest-batch
        resp = self.client.post("/api/leads/ingest-batch", json={"leads": result["leads"]})
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.json()["processed"], len(result["leads"]))

    def test_discover_otc_leads(self) -> None:
        agent = discovery_agent.LeadDiscoveryAgent()
        result = agent.discover(
            city="Mysuru",
            specialty="OTC_Retail",
            track="OTC",
            limit=3,
            use_live_search=False,
        )
        self.assertEqual(len(result["leads"]), 3)
        for lead in result["leads"]:
            self.assertEqual(lead["track_type"], "OTC")
            self.assertEqual(lead["city"], "Mysuru")
            self.assertTrue(lead["source_provenance_url"].startswith("https://"))


if __name__ == "__main__":
    unittest.main()
