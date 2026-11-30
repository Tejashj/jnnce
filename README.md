# PharmaLead AI

Production-grade **Rx Clinical & OTC Preventive** pharmaceutical lead orchestration platform combining calibrated XGBoost + SHAP explainability, UCPMP 2024 / CDSCO / Schedule-J compliance guardrails, pharmacovigilance ADR escalation, dual Supabase + Firebase persistence, and a **single unified cross-platform Flutter client** (Mobile, Web, and Desktop).

## Architecture

- **Backend & Orchestration (`backend/` + `discovery-agent/` + `docker-compose.yml`):**
  - `redis` (`redis:7-alpine`, port `6379`) — Async task queue broker
  - `backend` (`backend/Dockerfile`, port `8000`) — FastAPI API, XGBoost/SHAP scoring, UCPMP firewall, Supabase + Firebase dual-persistence (with automatic SQLite/in-memory fallback)
  - `worker` (`backend/worker.py`) — Redis/RQ async worker for batch enrichment, OCR processing, SLA breach checks, and ML PSI drift recalculation
  - `discovery-agent` (`discovery-agent/Dockerfile`) — Scheduled autonomous directory discovery posting to `http://backend:8000/api/leads/ingest-batch`
- **Three Dedicated Platform Clients (Google Sign-In Only + Zero Mock Data):**
  - **Website (`institution-web-app/`):** Institution Command Center (`NavigationRail` telemetry, pipeline SHAP 360, medicine safety registration & FEFO batches, workforce failover, UCPMP red-team & CSV importer)
  - **Windows Desktop (`doctor-desktop-app/`):** Doctor Clinical Workstation (Senior-to-Junior peer cases, drug composition & age-group safety matrix, UCPMP 12-pack quotas, ADR & MSL desk)
  - **Mobile (`sales-mobile-app/`):** Field Sales Rep Companion (`Rx`/`OTC` territory queue, `ImagePicker` OCR, 15s multilingual debrief, `flutter_tts` flashcard, OTC margin slab, `sqflite` offline queue)

## Quick Start

### 1. Start Backend Services

**Option A — Docker Compose:**
```powershell
docker compose up --build -d
curl.exe -f http://localhost:8000/health
```

**Option B — Host-Native Python:**
```powershell
.\.venv\Scripts\python.exe -m uvicorn backend.main:app --host 0.0.0.0 --port 8000 --reload
```

### 2. Launch Any of the 3 Platform Apps

```powershell
# Website — Institution Command Center
cd institution-web-app && flutter pub get && flutter run -d chrome

# Windows Desktop — Doctor Clinical Workstation
cd doctor-desktop-app && flutter pub get && flutter run -d windows

# Android / iOS — Field Sales Rep Companion
cd sales-mobile-app && flutter pub get && flutter run
```
