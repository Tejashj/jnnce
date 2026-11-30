# PharmaLead AI — Live Demo Runbook

Complete startup and live demonstration script covering the dual-track (**Rx Clinical** & **OTC Preventive**) lead orchestration engine, explainable XGBoost/SHAP + What-If Counterfactuals, KOL Influence Graph, 2 km Pharmacy Stockout Radar, UCPMP 2024 & Schedule-J Compliance Firewall, Electron Desktop Dropzone, and Flutter Offline-First Field Companion.

---

## 1. Environment Setup (Optional Cloud Keys)

The platform runs **out of the box** in local SQLite + in-memory Firestore/FCM + deterministic AI/search fallback mode with zero cloud keys required. To connect live Supabase, Firebase, Groq, or Gemini:

```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai
Copy-Item .env.example .env
Copy-Item backend\.env.example backend\.env
```

---

## 2. Startup Options

### Option A — Docker Compose (5-Service Containerized Stack)

Starts `redis`, `backend` (`:8000`), `worker`, `web-app` (`:3000`), and `discovery-agent` on `pharmalead-net`:

```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai
docker compose up --build -d
```

Verify health:
```powershell
docker compose ps
curl.exe -f http://localhost:8000/health
curl.exe -I http://localhost:3000
```

> **Note:** `desktop-app/` and `mobile-app/` run natively on the host and connect to `http://localhost:8000` (`http://10.0.2.2:8000` on Android Emulator).

### Option B — Host-Native PowerShell (Recommended for Live Coding / Local Demo)

**Terminal 1 — Seed Database & Start FastAPI Backend (`:8000`):**
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai
.\.venv\Scripts\python.exe backend\seed_db.py
.\.venv\Scripts\python.exe -m uvicorn backend.main:app --host 0.0.0.0 --port 8000 --reload
```

**Terminal 2 — Start Async Background Worker (Optional if Redis is running; runs local SLA/drift loop otherwise):**
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai
.\.venv\Scripts\python.exe backend\worker.py
```

**Terminal 3 — Start Next.js 16 Manager Command Center (`:3000`):**
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai\web-app
npm install   # first time only
npm run dev
```
Open **`http://localhost:3000`** (Swagger API Docs at **`http://localhost:8000/docs`**).

**Terminal 4 — Start Electron 45 Desktop Operations App (First-time `npm install` required):**
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai\desktop-app
npm install   # first time only
npm run dev
```

**Terminal 5 — Run Autonomous Discovery Agent (Optional On-Demand Trigger):**
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai
.\.venv\Scripts\python.exe discovery-agent\agent.py --city Bengaluru --specialty Oncology --track Rx --limit 3
```

**Terminal 6 — Flutter Field Companion (First-time native scaffolding + `pub get`):**
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai\mobile-app
flutter pub get
flutter run
```

---

## 3. Step-by-Step Live Demo Walkthrough (6 Scenes)

### Scene 1 — Multi-Channel Ingestion & Electron Dropzone Watcher
1. In the **Web Command Center (`http://localhost:3000`)**, click **"Simulate Conference Surge"** in the top-right header to inject 5 multi-channel `Rx` and `OTC` leads live.
2. In the **Electron Desktop Operations Console** (`operations.html` or Reconciliation Window), click **"Seed Sample Files to Dropzone"** to copy:
   - `bengaluru_cardiology_conference.csv` (10 `Rx` cardiologists with KMC numbers)
   - `indiranagar_pharmacy_stockouts.csv` (8 `OTC` pharmacy accounts)
   - `secondary_sales_erp_export.csv` (4 clean distributors + **1 intentionally malformed row**)
3. Point out Chokidar auto-uploading clean rows to `POST /api/leads/ingest-batch` while quarantining row #6 in the **Desktop Reconciliation Drawer** and firing a native Windows notification.

### Scene 2 — Dual-Track `Rx` vs. `OTC` Scoring, SHAP & "What-If" Counterfactuals
1. Switch the top header toggle between **`All Tracks`**, **`Rx Clinical`**, and **`OTC Preventive`**.
2. Open **Dual-Track Pipeline** and click any `Warm` or `Hot` lead to open the **Customer 360 Slide-Over Drawer**:
   - Inspect **XAI & What-If**: point out the calibrated XGBoost score vs. Rules score, the top 4 **SHAP attributions** (`+Dept Head`, `+Stockout <2km`, etc.), the `<70%` AI Confidence HITL indicator, and the **What-If Counterfactual** showing the exact action that pushes a Warm lead higher.
   - Switch to **GenAI Copilot** to show the 60-sec OPD Brief (`Rx`) or Trade Margin Slab (`OTC`) + English/Kannada/Hindi objection scripts.

### Scene 3 — KOL Domino Influence Graph & 2 km Pharmacy Stockout Radar
1. Navigate to **KOL & Stockout Radar**.
2. Show senior hospital Department Heads (`KOL Dept Head`) and their **Domino Influence** multipliers (`kol_influence_score`) across Manipal, Aster CMI, Narayana, Apollo, and Fortis.
3. In the right panel, keep `MedPlus Indiranagar Flagship` (`RX-CARD-10`, `Bengaluru_Central`) and click **"Report Pharmacy Stockout (2 km Dispatch)"** -> `POST /api/stockouts/report` boosts all leads within 2 km to `Hot` and auto-dispatches nearest available reps.

### Scene 4 — Live UCPMP 2024 & Schedule-J Red-Team Firewall + 12-Pack Hard-Lock
1. Navigate to **Compliance & Safety**.
2. In the **UCPMP 2024 & Schedule-J Red-Team Sandbox**, click preset **"Schedule-J Cure Claim"** or **"Foreign Travel Gift"** and run **Deterministic Policy Firewall**:
   - Observe immediate hard-block (`Pending_Human_Review`), statutory citation (`DMRA_1954` / `UCPMP_2024`), and SHA-256 tamper-evident hash chain.
3. Approve or Reject the queued item in the **Human-in-the-Loop Compliance Queue**.
4. Show the **12-pack annual UCPMP cap** & controlled-sedative / non-prescriber hard-lock in the Lead Drawer's **Quota & Consent** tab (or via Swagger `/docs` -> `POST /api/samples-schemes/dispatch`).

### Scene 5 — Dynamic Rep Leave & Cascading Failover Routing
1. Navigate to **Workforce & Failover**.
2. Toggle an active `MR_Rx` or `Trade_OTC` representative from **Available** to **On Leave**.
3. Observe the live toast showing exact count of active leads automatically re-routed (`cascading failover`) to backup territory reps with updated `ownership_history` audit records.

### Scene 6 — Flutter Offline-First Mobile App (Voice Debrief, ADR & 15s OPD Audio Brief)
1. Open the **Flutter Field Companion** (`mobile-app`):
   - Use the **Role Switcher** on **My Territory** to flip between `Clinical MR (Rx)` and `Trade Rep (OTC)`, observing the **2 km Micro-Cluster Stockout Alert** banner.
   - Open an `Rx` doctor card -> tap **"Play 15s Audio Brief"** (`flutter_tts`) and preview the `X / 12 Packs Used This Year` UCPMP bar.
   - Switch to **Capture Hub** -> tap **"KN: Kannada Debrief"** or **"HI: Hindi Debrief"** preset -> submit to `POST /api/interactions/voice-debrief`.
   - Tap **"ADR Safety Alert Test"** preset -> submit -> switch back to Web **Compliance & Safety** -> **Pharmacovigilance (ADR) & MSL Inquiry Desk** to show the Severe ADR immediately escalated to Medical Affairs.
   - Toggle Airplane Mode on the phone/emulator -> submit a debrief -> confirm **"Offline Queue (1 pending)"** badge appears and auto-syncs upon reconnect.
