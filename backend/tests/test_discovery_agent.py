"""Tests for PharmaLead AI Autonomous Lead Discovery Agent and batch ingestion."""

from __future__ import annotations

import importlib.util
import sys
import unittest
from pathlib import Path
from unittest import mock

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

        # Without live results, agent must return zero synthetic leads and skip push
        empty_res = agent.discover(
            city="Bengaluru",
            specialty="Oncology",
            track="Rx",
            limit=5,
            use_live_search=False,
        )
        self.assertEqual(empty_res["leads"], [])
        self.assertEqual(agent.push_to_backend(empty_res["leads"])["processed"], 0)

        mocked_hits = [
            {"title": "Manipal Expansion", "url": "https://www.manipalhospitals.com/oncology", "snippet": "..."},
        ]
        mocked_extracted = [
            {
                "full_name": "Dr. Arvind Kulkarni",
                "organization_name": "Manipal Hospital Comprehensive Care",
                "organization_type": "Hospital",
                "trigger_signal": "New Oncology Wing Expansion",
                "source_provenance_url": "https://www.manipalhospitals.com/oncology",
            },
            {
                "full_name": "Dr. OptOut Blocked",
                "organization_name": "OptOut Medical Centre",
                "organization_type": "Clinic",
                "trigger_signal": "Directory Listing",
                "source_provenance_url": "https://www.nmc.org.in/",
                "phone": "9845000000",
                "email": "optout@examplehospital.in",
            },
            {
                "full_name": "Dr. Missing Provenance",
                "organization_name": "Unverified Clinic",
                "organization_type": "Clinic",
                "trigger_signal": "OPD",
                "source_provenance_url": "",
            },
        ]

        with (
            mock.patch.object(discovery_agent, "search_duckduckgo_public", return_value=mocked_hits),
            mock.patch.object(discovery_agent, "_extract_leads_with_llm", return_value=mocked_extracted),
        ):
            result = agent.discover(
                city="Bengaluru",
                specialty="Oncology",
                track="Rx",
                limit=5,
                use_live_search=True,
            )

        self.assertEqual(len(result["leads"]), 1)
        self.assertEqual(len(result["suppressed_excluded"]), 1)
        lead = result["leads"][0]
        self.assertTrue(lead["source_provenance_url"].startswith("https://"))
        self.assertTrue(lead["discovered_at"])
        self.assertTrue(lead["trigger_signal"])
        self.assertEqual(lead["track_type"], "Rx")

        # Verify normalized JSON posts cleanly into FastAPI /api/leads/ingest-batch
        resp = self.client.post("/api/leads/ingest-batch", json={"leads": result["leads"]})
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.json()["processed"], len(result["leads"]))

    def test_discover_otc_leads(self) -> None:
        agent = discovery_agent.LeadDiscoveryAgent()
        mocked_hits = [{"title": "Mysuru Pharmacy", "url": "https://www.medplusmart.com/mysuru", "snippet": "..."}]
        mocked_extracted = [
            {
                "full_name": "MedPlus Mysuru Central",
                "organization_name": "MedPlus Pharmacy Chain",
                "organization_type": "Pharmacy",
                "trigger_signal": "24/7 Pharmacy Chain Opening",
                "source_provenance_url": "https://www.medplusmart.com/mysuru",
            }
        ]
        with (
            mock.patch.object(discovery_agent, "search_duckduckgo_public", return_value=mocked_hits),
            mock.patch.object(discovery_agent, "_extract_leads_with_llm", return_value=mocked_extracted),
        ):
            result = agent.discover(
                city="Mysuru",
                specialty="OTC_Retail",
                track="OTC",
                limit=3,
                use_live_search=True,
            )
        self.assertEqual(len(result["leads"]), 1)
        for lead in result["leads"]:
            self.assertEqual(lead["track_type"], "OTC")
            self.assertEqual(lead["city"], "Mysuru")
            self.assertTrue(lead["source_provenance_url"].startswith("https://"))


if __name__ == "__main__":
    unittest.main()
