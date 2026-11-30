# PharmaLead AI

Production-grade **Rx Clinical & OTC Preventive** pharmaceutical lead orchestration platform combining calibrated XGBoost + SHAP explainability, UCPMP 2024 / CDSCO / Schedule-J compliance guardrails, pharmacovigilance ADR escalation, dual Supabase + Firebase persistence, and a **single unified cross-platform Flutter client** (Mobile, Web, and Desktop).

## Architecture

- **Backend & Orchestration (`backend/` + `discovery-agent/` + `docker-compose.yml`):**
  - `redis` (`redis:7-alpine`, port `6379`) — Async task queue broker
  - `backend` (`backend/Dockerfile`, port `8000`) — FastAPI API, XGBoost/SHAP scoring, UCPMP firewall, Supabase + Firebase dual-persistence (with automatic SQLite/in-memory fallback)
  - `worker` (`backend/worker.py`) — Redis/RQ async worker for batch enrichment, OCR processing, SLA breach checks, and ML PSI drift recalculation
  - `discovery-agent` (`discovery-agent/Dockerfile`) — Scheduled autonomous directory discovery posting to `http://backend:8000/api/leads/ingest-batch`
- **Unified Multi-Platform Flutter App (`mobile-app/`):**
  - **Responsive Shell:** Compact bottom-tab **Field Rep Mode** (`<840px` Mobile) & persistent `NavigationRail` **Manager Command Center + Field Mode** (`>=840px` Web/Desktop)
  - **Cross-Platform Persistence:** `sqflite` on Android/iOS, `sqflite_common_ffi` on Windows/macOS/Linux Desktop, and in-memory fallback on Flutter Web (`kIsWeb`)

## Quick Start

### 1. Start Backend Services

**Option A — Docker Compose:**
```powershell
docker compose up --build -d
curl.exe -f http://localhost:8000/health
```

**Option B — Host-Native Python:**
```powershell
.\.venv\Scripts\python.exe backend\seed_db.py
.\.venv\Scripts\python.exe -m uvicorn backend.main:app --host 0.0.0.0 --port 8000 --reload
```

### 2. Launch Unified Flutter Client (Web, Desktop, or Mobile)

```powershell
cd mobile-app
flutter pub get

# Web Command Center (Chrome)
flutter run -d chrome

# Desktop Operations & Command Center (Windows)
flutter run -d windows

# Field Companion (Android / iOS)
flutter run
```
