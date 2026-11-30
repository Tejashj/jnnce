

from __future__ import annotations

import argparse
import json
import os
import shutil
import sys
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import httpx

try:
    from supabase import create_client as create_supabase_client
except ImportError:  # pragma: no cover - optional in minimal local env
    create_supabase_client = None

try:
    import firebase_admin
    from firebase_admin import credentials as firebase_credentials
    from firebase_admin import firestore as firebase_firestore
except ImportError:  # pragma: no cover - optional in minimal local env
    firebase_admin = None
    firebase_credentials = None
    firebase_firestore = None

REPO_ROOT = Path(__file__).resolve().parents[1]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))


@dataclass
class CheckResult:
    component: str
    status: str  # PASS | WARN | FAIL
    detail: str


def parse_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if not path.exists():
        return values
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        values[k.strip()] = v.strip().strip('"').strip("'")
    return values


def upsert_env_file(path: Path, updates: dict[str, str]) -> None:
    """Update keys in an existing .env file while preserving comments and formatting."""
    path.parent.mkdir(parents=True, exist_ok=True)
    lines = path.read_text(encoding="utf-8").splitlines() if path.exists() else []
    remaining = dict(updates)
    new_lines: list[str] = []

    for line in lines:
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or "=" not in line:
            new_lines.append(line)
            continue
        key, _ = line.split("=", 1)
        clean_key = key.strip()
        if clean_key in remaining:
            new_lines.append(f"{clean_key}={remaining.pop(clean_key)}")
        else:
            new_lines.append(line)

    for key, val in remaining.items():
        new_lines.append(f"{key}={val}")

    path.write_text("\n".join(new_lines) + "\n", encoding="utf-8")


def ensure_env_files(repo_root: Path = REPO_ROOT) -> list[Path]:
    """Create `.env`, `backend/.env`, and `web-app/.env.local` from examples if missing."""
    mappings = [
        (repo_root / ".env.example", repo_root / ".env"),
        (repo_root / "backend" / ".env.example", repo_root / "backend" / ".env"),
        (repo_root / "web-app" / ".env.example", repo_root / "web-app" / ".env.local"),
    ]
    created: list[Path] = []
    for src, dst in mappings:
        if not dst.exists():
            dst.parent.mkdir(parents=True, exist_ok=True)
            if src.exists():
                shutil.copyfile(src, dst)
            else:
                dst.write_text("", encoding="utf-8")
            created.append(dst)

    # Ensure required web-app defaults exist
    web_env_path = repo_root / "web-app" / ".env.local"
    web_vals = parse_env_file(web_env_path)
    if not web_vals.get("NEXT_PUBLIC_API_URL"):
        upsert_env_file(web_env_path, {"NEXT_PUBLIC_API_URL": "http://localhost:8000"})

    return created


def _parse_web_config(raw: str | None) -> dict[str, str]:
    if not raw:
        return {}
    candidate = Path(raw)
    data = json.loads(candidate.read_text(encoding="utf-8")) if candidate.is_file() else json.loads(raw)
    mapping = {
        "apiKey": "NEXT_PUBLIC_FIREBASE_API_KEY",
        "authDomain": "NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN",
        "projectId": "NEXT_PUBLIC_FIREBASE_PROJECT_ID",
        "storageBucket": "NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET",
        "messagingSenderId": "NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID",
        "appId": "NEXT_PUBLIC_FIREBASE_APP_ID",
    }
    return {env_k: str(data[json_k]) for json_k, env_k in mapping.items() if data.get(json_k)}


def run_init(
    args: argparse.Namespace,
    repo_root: Path = REPO_ROOT,
) -> dict[str, Any]:
    ensure_env_files(repo_root)
    root_env_path = repo_root / ".env"
    backend_env_path = repo_root / "backend" / ".env"
    web_env_path = repo_root / "web-app" / ".env.local"

    current_root = parse_env_file(root_env_path)
    current_web = parse_env_file(web_env_path)

    def _ask(label: str, current: str) -> str:
        if args.non_interactive:
            return current
        masked = f"{current[:6]}..." if len(current) > 10 else current
        prompt = f"{label} [{masked or 'empty — Enter to skip'}]: "
        entered = input(prompt).strip()
        return entered if entered else current

    supa_url = args.supabase_url if args.supabase_url is not None else _ask("SUPABASE_URL", current_root.get("SUPABASE_URL", ""))
    supa_key = args.supabase_key if args.supabase_key is not None else _ask("SUPABASE_SERVICE_ROLE_KEY", current_root.get("SUPABASE_SERVICE_ROLE_KEY", ""))
    groq_key = args.groq_key if args.groq_key is not None else _ask("GROQ_API_KEY", current_root.get("GROQ_API_KEY", ""))
    gemini_key = args.gemini_key if args.gemini_key is not None else _ask("GEMINI_API_KEY", current_root.get("GEMINI_API_KEY", ""))

    fb_json_src = args.firebase_json if args.firebase_json is not None else _ask(
        "Path to Firebase serviceAccountKey.json",
        current_root.get("FIREBASE_CREDENTIALS_PATH", ""),
    )

    root_fb_path = current_root.get("FIREBASE_CREDENTIALS_PATH", "")
    backend_fb_path = current_root.get("FIREBASE_CREDENTIALS_PATH", "")

    if fb_json_src:
        src_path = Path(fb_json_src)
        dest_path = repo_root / "backend" / "serviceAccountKey.json"
        if src_path.is_file():
            if src_path.resolve() != dest_path.resolve():
                shutil.copyfile(src_path, dest_path)
            root_fb_path = "./backend/serviceAccountKey.json"
            backend_fb_path = "./serviceAccountKey.json"
        else:
            root_fb_path = fb_json_src
            backend_fb_path = fb_json_src

    upsert_env_file(
        root_env_path,
        {
            "SUPABASE_URL": supa_url,
            "SUPABASE_SERVICE_ROLE_KEY": supa_key,
            "FIREBASE_CREDENTIALS_PATH": root_fb_path,
            "GROQ_API_KEY": groq_key,
            "GEMINI_API_KEY": gemini_key,
        },
    )
    upsert_env_file(
        backend_env_path,
        {
            "SUPABASE_URL": supa_url,
            "SUPABASE_SERVICE_ROLE_KEY": supa_key,
            "FIREBASE_CREDENTIALS_PATH": backend_fb_path,
            "GROQ_API_KEY": groq_key,
            "GEMINI_API_KEY": gemini_key,
        },
    )

    web_updates: dict[str, str] = {"NEXT_PUBLIC_API_URL": current_web.get("NEXT_PUBLIC_API_URL") or "http://localhost:8000"}
    if args.firebase_web_config:
        web_updates.update(_parse_web_config(args.firebase_web_config))
    elif not args.non_interactive:
        fb_api_key = _ask("NEXT_PUBLIC_FIREBASE_API_KEY", current_web.get("NEXT_PUBLIC_FIREBASE_API_KEY", ""))
        fb_proj_id = _ask("NEXT_PUBLIC_FIREBASE_PROJECT_ID", current_web.get("NEXT_PUBLIC_FIREBASE_PROJECT_ID", ""))
        fb_auth_dom = _ask(
            "NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN",
            current_web.get("NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN", f"{fb_proj_id}.firebaseapp.com" if fb_proj_id else ""),
        )
        web_updates.update(
            {
                "NEXT_PUBLIC_FIREBASE_API_KEY": fb_api_key,
                "NEXT_PUBLIC_FIREBASE_PROJECT_ID": fb_proj_id,
                "NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN": fb_auth_dom,
            }
        )

    upsert_env_file(web_env_path, web_updates)
    return {"root_env": str(root_env_path), "backend_env": str(backend_env_path), "web_env": str(web_env_path)}


def verify_environment(repo_root: Path = REPO_ROOT) -> list[CheckResult]:
    ensure_env_files(repo_root)
    env_vals = {
        **parse_env_file(repo_root / ".env"),
        **{k: v for k, v in parse_env_file(repo_root / "backend" / ".env").items() if v},
    }
    web_vals = parse_env_file(repo_root / "web-app" / ".env.local")
    results: list[CheckResult] = []

    # 1. Supabase PostgreSQL Check
    supa_url = env_vals.get("SUPABASE_URL") or os.getenv("SUPABASE_URL", "")
    supa_key = env_vals.get("SUPABASE_SERVICE_ROLE_KEY") or os.getenv("SUPABASE_SERVICE_ROLE_KEY", "")
    if not supa_url or not supa_key:
        results.append(
            CheckResult(
                "Supabase PostgreSQL",
                "WARN",
                "Credentials empty — running in local_sqlite fallback mode.",
            )
        )
    elif create_supabase_client is None:
        results.append(
            CheckResult(
                "Supabase PostgreSQL",
                "FAIL",
                "Missing 'supabase' package. Install backend dependencies: pip install -r backend/requirements.txt",
            )
        )
    else:
        try:
            client = create_supabase_client(supa_url, supa_key)
            missing_tables = []
            for tbl in ("leads", "sales_reps"):
                try:
                    client.table(tbl).select("id").limit(1).execute()
                except Exception:
                    missing_tables.append(tbl)
            if missing_tables:
                results.append(
                    CheckResult(
                        "Supabase PostgreSQL",
                        "WARN",
                        f"Connected, but missing tables {missing_tables}. Paste backend/database/schema.sql into the Supabase SQL Editor.",
                    )
                )
            else:
                results.append(
                    CheckResult("Supabase PostgreSQL", "PASS", "Connected; 'leads' and 'sales_reps' tables verified.")
                )
        except Exception as exc:
            results.append(CheckResult("Supabase PostgreSQL", "FAIL", f"Connection error: {exc}"))

    # 2. Firebase Admin & Firestore Check
    raw_fb_path = env_vals.get("FIREBASE_CREDENTIALS_PATH") or os.getenv("FIREBASE_CREDENTIALS_PATH", "")
    fb_candidates = [
        Path(raw_fb_path) if raw_fb_path else None,
        repo_root / raw_fb_path if raw_fb_path else None,
        repo_root / "backend" / raw_fb_path if raw_fb_path else None,
        repo_root / "backend" / "serviceAccountKey.json",
    ]
    sa_path = next((p for p in fb_candidates if p is not None and p.is_file()), None)
    sa_project_id: str | None = None

    if sa_path is None:
        results.append(
            CheckResult(
                "Firebase Admin & Firestore",
                "WARN",
                "serviceAccountKey.json not found — running in local_memory_bus fallback mode.",
            )
        )
    else:
        try:
            sa_data = json.loads(sa_path.read_text(encoding="utf-8"))
            req_keys = {"type", "project_id", "private_key", "client_email"}
            missing_keys = sorted(req_keys - set(sa_data.keys()))
            sa_project_id = sa_data.get("project_id")
            if missing_keys:
                results.append(
                    CheckResult(
                        "Firebase Admin & Firestore",
                        "FAIL",
                        f"{sa_path.name} missing required fields: {missing_keys}",
                    )
                )
            elif firebase_admin is None or firebase_credentials is None or firebase_firestore is None:
                results.append(
                    CheckResult(
                        "Firebase Admin & Firestore",
                        "FAIL",
                        "Missing 'firebase-admin' package. Install backend dependencies: pip install -r backend/requirements.txt",
                    )
                )
            else:
                app_name = "setup-cloud-verify"
                if app_name in firebase_admin._apps:
                    fb_app = firebase_admin.get_app(app_name)
                else:
                    fb_app = firebase_admin.initialize_app(firebase_credentials.Certificate(str(sa_path)), name=app_name)
                db = firebase_firestore.client(app=fb_app)
                ping_ref = db.collection("_healthcheck").document("ping")
                now_iso = datetime.now(timezone.utc).isoformat()
                ping_ref.set({"status": "ok", "checked_at": now_iso}, merge=True)
                snap = ping_ref.get()
                if snap.exists:
                    results.append(
                        CheckResult(
                            "Firebase Admin & Firestore",
                            "PASS",
                            f"Verified {sa_path.name} (project={sa_project_id}) & Firestore _healthcheck/ping read/write.",
                        )
                    )
                else:
                    results.append(
                        CheckResult("Firebase Admin & Firestore", "FAIL", "Firestore write succeeded but read returned empty.")
                    )
        except Exception as exc:
            results.append(CheckResult("Firebase Admin & Firestore", "FAIL", f"Firestore check failed: {exc}"))

    # 3. Groq & Gemini API Checks
    groq_key = env_vals.get("GROQ_API_KEY") or os.getenv("GROQ_API_KEY", "")
    if not groq_key:
        results.append(CheckResult("Groq API", "WARN", "GROQ_API_KEY empty — using grounded monograph template fallback."))
    elif not groq_key.startswith("gsk_"):
        results.append(CheckResult("Groq API", "WARN", "GROQ_API_KEY does not start with expected 'gsk_' prefix."))
    else:
        try:
            resp = httpx.post(
                "https://api.groq.com/openai/v1/chat/completions",
                headers={"Authorization": f"Bearer {groq_key}"},
                json={"model": "llama-3.1-8b-instant", "messages": [{"role": "user", "content": "ping"}], "max_tokens": 1},
                timeout=6.0,
            )
            if resp.status_code == 200:
                results.append(CheckResult("Groq API", "PASS", "Authenticated completion ping succeeded."))
            else:
                results.append(CheckResult("Groq API", "FAIL", f"HTTP {resp.status_code}: {resp.text[:120]}"))
        except Exception as exc:
            results.append(CheckResult("Groq API", "FAIL", f"Ping error: {exc}"))

    gemini_key = env_vals.get("GEMINI_API_KEY") or os.getenv("GEMINI_API_KEY", "")
    if not gemini_key:
        results.append(CheckResult("Gemini API", "WARN", "GEMINI_API_KEY empty — using deterministic OCR fallback."))
    elif not gemini_key.startswith("AIza"):
        results.append(CheckResult("Gemini API", "WARN", "GEMINI_API_KEY does not start with expected 'AIza' prefix."))
    else:
        try:
            resp = httpx.post(
                f"https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key={gemini_key}",
                json={"contents": [{"parts": [{"text": "ping"}]}]},
                timeout=6.0,
            )
            if resp.status_code == 200:
                results.append(CheckResult("Gemini API", "PASS", "Authenticated Gemini Flash ping succeeded."))
            else:
                results.append(CheckResult("Gemini API", "FAIL", f"HTTP {resp.status_code}: {resp.text[:120]}"))
        except Exception as exc:
            results.append(CheckResult("Gemini API", "FAIL", f"Ping error: {exc}"))

    # 4. Web App Config Consistency Check
    web_api_key = web_vals.get("NEXT_PUBLIC_FIREBASE_API_KEY", "")
    web_proj_id = web_vals.get("NEXT_PUBLIC_FIREBASE_PROJECT_ID", "")
    if not web_api_key or not web_proj_id:
        results.append(
            CheckResult(
                "Web App Config (web-app/.env.local)",
                "WARN",
                "NEXT_PUBLIC_FIREBASE_* keys blank — Web Command Center using 15s REST polling fallback.",
            )
        )
    elif sa_project_id and web_proj_id != sa_project_id:
        results.append(
            CheckResult(
                "Web App Config (web-app/.env.local)",
                "FAIL",
                f"Project mismatch: web NEXT_PUBLIC_FIREBASE_PROJECT_ID='{web_proj_id}' != serviceAccountKey project_id='{sa_project_id}'.",
            )
        )
    else:
        results.append(
            CheckResult(
                "Web App Config (web-app/.env.local)",
                "PASS",
                f"Firebase Web config present (project={web_proj_id}) and aligned.",
            )
        )

    return results


def print_verification_table(results: list[CheckResult]) -> None:
    print("\n=== PharmaLead AI Cloud Pre-Flight Verification ===")
    print(f"{'Component':<38} | {'Status':<6} | Detail")
    print("-" * 96)
    for r in results:
        print(f"{r.component:<38} | {r.status:<6} | {r.detail}")
    print("-" * 96)


def main() -> None:
    parser = argparse.ArgumentParser(description="PharmaLead AI Cloud Configurator & Pre-Flight Validator")
    parser.add_argument("--init", action="store_true", help="Configure .env, backend/.env, and web-app/.env.local")
    parser.add_argument("--verify", action="store_true", help="Run live pre-flight checks against configured services")
    parser.add_argument("--non-interactive", action="store_true", help="Skip interactive prompts during --init")
    parser.add_argument("--supabase-url", default=None)
    parser.add_argument("--supabase-key", default=None)
    parser.add_argument("--firebase-json", default=None)
    parser.add_argument("--groq-key", default=None)
    parser.add_argument("--gemini-key", default=None)
    parser.add_argument("--firebase-web-config", default=None, help="JSON string or path to Firebase Web config JSON")
    args = parser.parse_args()

    if not args.init and not args.verify:
        args.verify = True

    if args.init:
        paths = run_init(args)
        print(f"Updated environment files: {json.dumps(paths)}")

    if args.verify:
        results = verify_environment()
        print_verification_table(results)


if __name__ == "__main__":
    main()
