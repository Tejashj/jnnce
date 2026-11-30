# PharmaLead AI — Unified Live Demo Runbook

Complete startup and live demonstration script covering the dual-track (**Rx Clinical** & **OTC Preventive**) backend and the **single unified cross-platform Flutter application** (`mobile-app/`) running across **Web, Windows Desktop, and Android/iOS**.

---

## 1. Environment Setup (Optional Cloud Keys)

The platform runs **out of the box** in local SQLite + in-memory Firestore/FCM + deterministic AI fallback mode. To connect live Supabase, Firebase, Groq, or Gemini, run:

```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai
.\.venv\Scripts\python.exe backend\setup_cloud.py --init
.\.venv\Scripts\python.exe backend\setup_cloud.py --verify
```

---

## 2. Startup Options

### Option A — Docker Compose (Backend Stack) + Native Flutter Client

```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai
docker compose up --build -d
docker compose ps
curl.exe -f http://localhost:8000/health
```

Then launch the unified Flutter app on your chosen platform:
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai\mobile-app
flutter pub get
flutter run -d chrome      # Web Manager Command Center
# OR: flutter run -d windows   # Native Windows Desktop App
# OR: flutter run              # Android / iOS Field Companion
```

### Option B — Host-Native PowerShell

**Terminal 1 — Seed Database & Start FastAPI Backend (`:8000`):**
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai
.\.venv\Scripts\python.exe backend\seed_db.py
.\.venv\Scripts\python.exe -m uvicorn backend.main:app --host 0.0.0.0 --port 8000 --reload
```

**Terminal 2 — Start Async Background Worker:**
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai
.\.venv\Scripts\python.exe backend\worker.py
```

**Terminal 3 — Launch Unified Flutter Client (`mobile-app/`):**
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai\mobile-app
flutter pub get
flutter run -d windows     # or -d chrome / Android emulator
```

**Terminal 4 — Run Autonomous Discovery Agent (Optional On-Demand):**
```powershell
cd C:\Users\tejas\.gemini\antigravity\scratch\pharmalead-ai
.\.venv\Scripts\python.exe discovery-agent\agent.py --city Bengaluru --specialty Oncology --track Rx --limit 3
```

---

## 3. Step-by-Step Live Demo Walkthrough (6 Scenes)

### Scene 1 — Multi-Channel Ingestion & Dropzone CSV Importer
1. Open the unified Flutter app on Desktop/Web (`>=840px` expanded `NavigationRail` mode).
2. On **Command Center**, click **"Simulate Conference Surge"** to inject 5 multi-channel `Rx` and `OTC` leads live (`POST /api/demo/simulate-surge`).
3. Open **Model & Dropzone**, click **"Seed Demo Dropzone CSVs"** (or pick any CSV via `file_picker`, or drop CSVs into `~/PharmaLead_Dropzone` watched via `Directory.watch()` on Desktop) to upload `bengaluru_cardiology_conference.csv`, `indiranagar_pharmacy_stockouts.csv`, and `secondary_sales_erp_export.csv` while inspecting malformed rows in the reconciliation drawer.

### Scene 2 — Dual-Track `Rx` vs. `OTC` Scoring, SHAP & "What-If" Counterfactuals
1. Open **Pipeline Manager** and filter by `Rx` / `OTC` / `Hot` / `Warm` / `Cold`.
2. Click any lead row to open the **Customer 360 Detail Sheet**:
   - Inspect the `fl_chart` **SHAP attribution** bars, AI Confidence % (`<70%` HITL flag), and **Counterfactual "What-If"** tips.
   - Progress the **Opportunity Stage**, test a **Manual Rep Override** with mandatory audit reason, and check the **UCPMP 12-pack quota bar**.

### Scene 3 — KOL Domino Influence Graph & 2 km Pharmacy Stockout Radar
1. Open **KOL & Stockout Radar**.
2. Inspect senior hospital **KOL Dept Heads** and their influence multipliers (`kol_influence_score`).
3. Submit **"Report Pharmacy Stockout (2 km Dispatch)"** -> `POST /api/stockouts/report` boosts leads within 2 km to `Hot` and dispatches nearby reps.

### Scene 4 — Live UCPMP 2024 & Schedule-J Red-Team Firewall
1. Open **Compliance & Red-Team**.
2. Click preset test buttons (**Off-Label Claim**, **Foreign Travel Gift**, **Schedule-J Cure Claim**) and run the **Deterministic Policy Firewall** (`POST /api/compliance/red-team-test`).
3. Approve or Reject queued violations in the **Human-in-the-Loop Compliance Queue** and inspect **Pharmacovigilance (ADR)** tickets.

### Scene 5 — Dynamic Rep Leave & Cascading Failover Routing
1. Open **Workforce & Failover**.
2. Toggle an active `MR_Rx` or `Trade_OTC` rep from **Available** to **On Leave**.
3. Observe active leads automatically cascading to backup territory reps.

### Scene 6 — Field Rep Mobile Mode (Voice Debrief, 15s OPD Brief & Offline SQLite Sync)
1. Resize below `840px` (or run `flutter run` on Android/iOS) to enter compact **Field Rep Mode**.
2. Switch between `Clinical MR (Rx)` and `Trade Rep (OTC)` on **My Territory** and observe the **2 km Stockout Alert** banner.
3. Open a doctor card -> tap **"Play 15s Audio Brief"** (`flutter_tts`) and inspect `X / 12 Packs Used This Year`.
4. Switch to **Capture Hub** -> use **KN: Kannada Debrief**, **HI: Hindi Debrief**, or **ADR Safety Alert Test** presets -> verify offline `sqflite` / `sqflite_common_ffi` queuing and auto-sync.
