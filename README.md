# PharmaLead AI

Production-grade **Rx Clinical & OTC Preventive** pharmaceutical lead orchestration platform combining calibrated XGBoost + SHAP explainability, UCPMP 2024 / CDSCO / Schedule-J compliance guardrails, pharmacovigilance ADR escalation, and dual Supabase + Firebase persistence.

## Architecture

- **Containerized Services (`docker-compose.yml`, network `pharmalead-net`):**
  - `redis` (`redis:7-alpine`, port `6379`) — Async task queue broker
  - `backend` (`backend/Dockerfile`, port `8000`) — FastAPI API, XGBoost/SHAP scoring, UCPMP firewall, Supabase + Firebase dual-persistence (with automatic SQLite/in-memory fallback)
  - `worker` (`backend/worker.py`) — Redis/RQ async worker for batch enrichment, OCR processing, SLA breach checks, and ML PSI drift recalculation
  - `web-app` (`web-app/Dockerfile`, port `3000`) — Next.js 16 Manager Command Center UI
  - `discovery-agent` (`discovery-agent/Dockerfile`) — Scheduled autonomous directory discovery posting to `http://backend:8000/api/leads/ingest-batch`
- **Host-Native Clients:**
  - `desktop-app/` — Electron 45 Desktop Operations App (`chokidar` dropzone watcher + native OS alerts)
  - `mobile-app/` — Flutter Field Companion (`sqflite` offline queue, camera OCR, 15s voice debrief, TTS brief)

## Quick Start (Docker Compose)

1. Optional: copy environment templates before starting if connecting live Supabase/Firebase/LLM keys (leave empty for local SQLite + in-memory fallback; `docker-compose.yml` treats `backend/.env` as optional):
   ```bash
   cp .env.example .env
   cp backend/.env.example backend/.env
   ```

2. Build and start all 5 orchestrated services in a single command:
   ```bash
   docker compose up --build -d
   ```

3. Verify service health and endpoints:
   ```bash
   docker compose ps
   curl -f http://localhost:8000/health
   curl -I http://localhost:3000
   ```

### Service Port Mappings

| Service | Host Port | Purpose | Verification |
| :--- | :--- | :--- | :--- |
| `web-app` | `3000` | Manager Command Center (Next.js 16) | `http://localhost:3000` |
| `backend` | `8000` | FastAPI & Swagger OpenAPI Docs | `http://localhost:8000/docs` & `http://localhost:8000/health` |
| `redis` | `6379` | RQ Async Event Broker | `docker exec pharmalead-redis redis-cli ping` |
| `worker` | internal | Async Enrichment, OCR, SLA & Drift Worker | `docker compose logs -f worker` |
| `discovery-agent` | internal | Scheduled Lead Discovery (`backend:8000`) | `docker compose logs -f discovery-agent` |

## Host-Native Clients

- **Electron Desktop App (`desktop-app/`):**
  ```bash
  cd desktop-app
  npm install
  npm run dev
  ```
- **Flutter Mobile Companion (`mobile-app/`):**
  ```bash
  cd mobile-app
  flutter pub get
  flutter test
  flutter run
  ```
# jnnce
