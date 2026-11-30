# PharmaLead AI — UI Teammate Handoff Guide

Everything needed to run, restyle, and polish the **three independent Flutter applications** sharing one FastAPI + Firebase (`jnnce-785af`) backend with **Google Sign-In Only** and zero mock/seeded data:

1. **`institution-web-app/`** (`pharmalead_institution_web`) — **Website (Chrome)** for Pharma Institutions & Ops Managers.
2. **`doctor-desktop-app/`** (`pharmalead_doctor_desktop`) — **Windows Desktop** Clinical Workstation for Doctors & KOLs.
3. **`sales-mobile-app/`** (`pharmalead_sales_mobile`) — **Android / iOS** Field Sales Rep Companion.

---

## 1. Quick Start

### 1) Start the Dockerized Backend (`:8000`)
```powershell
docker compose up -d --build --force-recreate backend worker
docker compose ps
curl.exe -f http://localhost:8000/health
```
> Note: The backend starts completely clean with **zero pre-seeded dummy organizations, leads, reps, or doctors**.

### 2) Launch Each Platform App Independently

#### A. Institution Command Center — Web (`institution-web-app/`)
```powershell
cd institution-web-app
flutter pub get
flutter run -d chrome
```
- **Google Auth Flow:** `signInWithPopup` $\rightarrow$ `POST /api/auth/org-login` $\rightarrow$ on `404 ORG_NOT_REGISTERED`, prompts for **Organization Name** & **Drug License Number** (`POST /api/auth/org-signup`).

#### B. Doctor Clinical Workstation — Windows Desktop (`doctor-desktop-app/`)
```powershell
cd doctor-desktop-app
flutter pub get
flutter run -d windows
```
- **Google Auth Flow:** Localhost browser loopback (`google_desktop_auth_io.dart`) $\rightarrow$ `POST /api/auth/doctor-login` $\rightarrow$ on `404 DOCTOR_NOT_REGISTERED`, prompts for **Doctor Name**, **KMC Registration No.**, **Specialty**, **Seniority** (`Senior_KOL` | `Consultant` | `Junior_Resident`), **Hospital Name**, and optional **Institution Org ID / Code** (`POST /api/auth/doctor-register`).

#### C. Field Sales Rep Companion — Android / iOS (`sales-mobile-app/`)
```powershell
cd sales-mobile-app
flutter pub get
flutter run
```
- **API Endpoint:** Defaults to `http://10.0.2.2:8000` on Android Emulator (use the top-right `Icons.tune` gear icon to set a LAN IP for physical devices).
- **Google Auth Flow:** `signInWithProvider(GoogleAuthProvider())` $\rightarrow$ `POST /api/auth/rep-login` $\rightarrow$ on `404 REP_NOT_REGISTERED`, prompts for **Full Name**, **Phone**, **Field Track** (`MR_Rx` | `Trade_OTC`), **Specialty**, **Assigned Territory**, and optional **Institution Org ID / Code** (`POST /api/auth/rep-register`).

---

## 2. Design System & Theme Tokens

All three apps share a unified Material 3 dark palette configured in each app's `lib/main.dart`:

| Token | Hex | Usage |
| :--- | :--- | :--- |
| Scaffold Background | `#06090F` | Canvas background |
| Surface / Rail / Bar | `#0D131E` | `AppBar`, `NavigationRail`, `NavigationBar`, cards |
| Elevated Nested Card | `#141C2B` | SHAP panels, OCR output, quota cards |
| Border / Divider | `#1F2A3C` | Card strokes and `VerticalDivider` |
| Primary Accent (Rx Teal) | `#14B8A6` | Primary CTAs, active tabs, safety pass badges |
| Secondary Accent (OTC Amber) | `#F59E0B` | Warnings, offline queue badges, UCPMP quota alerts |
| Info / Clinical Sky | `#38BDF8` | Peer recommendations & MSL desk highlights |
| Alert / Rose | `#FB7185` | Safety blocks, SLA breaches, severe ADR alerts |

---

## 3. Folder-by-Folder Screen & State Architecture

### Project 1: `institution-web-app/` (`pharmalead_institution_web`)
- **Auth & State:** `lib/auth/institution_auth_screen.dart`, `lib/auth/institution_auth_provider.dart` (`institutionAppProvider`, `apiClientProvider`), `lib/services/api_client.dart`, `lib/services/firebase_client.dart`.
- **Feature Screens (`lib/features/`):**
  - `command_center/command_center_view.dart`: Executive KPIs, `fl_chart` `Rx`/`OTC` analytics, natural-language BI Copilot (`POST /api/bi/ask`).
  - `command_center/kol_stockout_view.dart`: 2 km pharmacy stockout radar trigger (`reportStockout`), KOL hierarchy viewer, embedded `ClinicalPeerCard`.
  - `pipeline/pipeline_manager_view.dart`: Searchable lead lifecycle table + Customer 360 drawer with SHAP `BarChart` and counterfactual What-If guidance.
  - `safety_inventory/product_inventory_view.dart`: Medicine registration + CDSCO/age-group safety evaluation (`POST /api/products/register`) + FEFO batch stock & shelf-life ledger (`POST /api/inventory/batches`).
  - `workforce/workforce_failover_view.dart`: Rep onboarding (`POST /api/reps`) + live availability / cascading failover toggle.
  - `compliance_ml/compliance_redteam_view.dart`: UCPMP 2024 & Schedule-J red-team sandbox, HITL review queue, ADR/MSL feed.
  - `compliance_ml/model_governance_view.dart`: XGBoost holdout metrics, PSI drift gauge, Web `FilePicker` bulk CSV importer (`POST /api/leads/ingest-batch`).

### Project 2: `doctor-desktop-app/` (`pharmalead_doctor_desktop`)
- **Auth & State:** `lib/auth/doctor_auth_screen.dart`, `lib/auth/doctor_auth_provider.dart` (`doctorAppProvider`, `apiClientProvider`), `lib/services/google_desktop_auth_io.dart`, `lib/services/firebase_client.dart`.
- **Feature Screens (`lib/features/`):**
  - `peer_cases/doctor_peer_cases_view.dart`: Senior KOL complex case publisher (`POST /api/clinical/cases`) + Junior Doctor peculiar-case XAI recommendations (`POST /api/clinical/recommend-for-junior`).
  - `drug_safety/doctor_drug_safety_view.dart`: Searchable formulary composition, Schedule H/H1/X badge, pediatric/geriatric/pregnancy safety matrices (`GET /api/products`).
  - `samples/doctor_samples_view.dart`: Annual UCPMP 2024 sample quota progress (`GET /api/doctor/sample-quota`) + request form (`POST /api/doctor/sample-request`).
  - `pharmacovigilance/doctor_safety_msl_view.dart`: Suspected ADR reporter (`POST /api/safety/adr`), MSL inquiry router (`POST /api/doctor/msl-inquiry`, `GET /api/doctor/msl-inquiries`), and local anonymized `.txt`/`.csv` attachment via `FilePicker`.

### Project 3: `sales-mobile-app/` (`pharmalead_sales_mobile`)
- **Auth & State:** `lib/auth/rep_auth_screen.dart`, `lib/auth/rep_auth_provider.dart` (`repAppProvider`, `apiClientProvider`), `lib/services/offline_db.dart` (`sqflite`), `lib/services/ucpmp_guard.dart`.
- **Feature Screens (`lib/features/`):**
  - `territory/territory_screen.dart`: Prioritized `Rx` / `OTC` queue, `geolocator` GPS check-in, 2 km stockout banner.
  - `capture/capture_hub_screen.dart`: `ImagePicker` Camera/Gallery OCR scanner + 15s EN/KN/HI voice debrief (`record`) + 1-tap ADR quick trigger.
  - `detailing/action_drawer_screen.dart`: 60s OPD flashcard + 15s `flutter_tts` audio brief (`Rx`), volume-slab margin calculator (`OTC`), EN/KN/HI objections, UCPMP 12-pack hard-lock, ADR escalation, consent-gated WhatsApp/Email launch.
  - `offline/sync_quotas_screen.dart`: `sqflite` offline queue & manual/auto sync + per-doctor sample quota bars.

---

## 4. Verification Commands for UI Edits

Run inside the app folder you modified:
```powershell
flutter pub get
flutter analyze
flutter test
```
