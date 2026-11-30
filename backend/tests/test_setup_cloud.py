"""Unit tests for backend/setup_cloud.py env scaffolding, init, and pre-flight verification."""

from __future__ import annotations

import argparse
import json
import shutil
import tempfile
import unittest
from pathlib import Path

from backend.setup_cloud import ensure_env_files, parse_env_file, run_init, verify_environment


class TestCloudSetup(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp_dir = Path(tempfile.mkdtemp(prefix="pharmalead_cloud_"))
        (self.tmp_dir / "backend").mkdir()
        (self.tmp_dir / "web-app").mkdir()
        (self.tmp_dir / ".env.example").write_text(
            "SUPABASE_URL=\nSUPABASE_SERVICE_ROLE_KEY=\nFIREBASE_CREDENTIALS_PATH=\nGROQ_API_KEY=\nGEMINI_API_KEY=\n",
            encoding="utf-8",
        )
        (self.tmp_dir / "backend" / ".env.example").write_text(
            "SUPABASE_URL=\nSUPABASE_SERVICE_ROLE_KEY=\nFIREBASE_CREDENTIALS_PATH=\nGROQ_API_KEY=\nGEMINI_API_KEY=\n",
            encoding="utf-8",
        )
        (self.tmp_dir / "web-app" / ".env.example").write_text(
            "NEXT_PUBLIC_API_URL=http://localhost:8000\nNEXT_PUBLIC_FIREBASE_API_KEY=\nNEXT_PUBLIC_FIREBASE_PROJECT_ID=\n",
            encoding="utf-8",
        )

    def tearDown(self) -> None:
        shutil.rmtree(self.tmp_dir, ignore_errors=True)

    def test_scaffold_and_init_flags_and_verify_mismatch(self) -> None:
        created = ensure_env_files(self.tmp_dir)
        self.assertEqual(len(created), 3)
        self.assertTrue((self.tmp_dir / ".env").is_file())
        self.assertTrue((self.tmp_dir / "backend" / ".env").is_file())
        self.assertTrue((self.tmp_dir / "web-app" / ".env.local").is_file())

        # Create a dummy service account file and run --init non-interactively
        sa_src = self.tmp_dir / "downloaded_sa.json"
        sa_src.write_text(
            json.dumps(
                {
                    "type": "service_account",
                    "project_id": "pharmalead-prod",
                    "private_key": "dummy-key",
                    "client_email": "bot@pharmalead-prod.iam.gserviceaccount.com",
                }
            ),
            encoding="utf-8",
        )
        web_cfg = json.dumps(
            {
                "apiKey": "AIzaWebDummyKey",
                "authDomain": "pharmalead-prod.firebaseapp.com",
                "projectId": "pharmalead-prod",
            }
        )
        args = argparse.Namespace(
            non_interactive=True,
            supabase_url="",
            supabase_key="",
            firebase_json=str(sa_src),
            groq_key="",
            gemini_key="",
            firebase_web_config=web_cfg,
        )
        run_init(args, repo_root=self.tmp_dir)

        self.assertTrue((self.tmp_dir / "backend" / "serviceAccountKey.json").is_file())
        root_vals = parse_env_file(self.tmp_dir / ".env")
        self.assertEqual(root_vals["FIREBASE_CREDENTIALS_PATH"], "./backend/serviceAccountKey.json")
        web_vals = parse_env_file(self.tmp_dir / "web-app" / ".env.local")
        self.assertEqual(web_vals["NEXT_PUBLIC_FIREBASE_PROJECT_ID"], "pharmalead-prod")

        results = verify_environment(self.tmp_dir)
        by_name = {r.component: r for r in results}
        self.assertEqual(by_name["Supabase PostgreSQL"].status, "WARN")
        self.assertEqual(by_name["Web App Config (web-app/.env.local)"].status, "PASS")


if __name__ == "__main__":
    unittest.main()
