# PharmaLead AI — UI Teammate Handoff Guide

Everything needed to run, restyle, and polish the **unified cross-platform Flutter client** (`mobile-app/`) across **Web (Chrome)**, **Windows Desktop**, and **Android/iOS** without breaking the FastAPI backend, ML scoring, SHAP charts, UCPMP guardrails, or offline SQLite sync.

---

## 1. Quick Start (2 Commands)

**1) Start the Dockerized Backend (`:8000`) & Seed Demo Data:**
```powershell
docker compose up -d && docker compose exec backend python -u backend/seed_db.py
```
> **First build or after `Dockerfile` changes:** run `docker compose up --build -d` first so Linux-native `.joblib` XGBoost/SHAP models compile inside the container. Verify all services with `docker compose ps` and `curl.exe -f http://localhost:8000/health`.

**2) Launch the Unified Flutter App (`mobile-app/`):**
```powershell
cd mobile-app
flutter pub get

# Web Command Center (>=840px rail + desktop layout):
flutter run -d chrome

# Windows Desktop App (requires nuget.exe on PATH for flutter_tts):
flutter run -d windows

# Android / iOS Field Companion (<840px bottom nav + drawer):
flutter run
```
> **API Endpoint Toggle:** Use the sliders icon (`Icons.tune`) in the top `AppBar` to switch between `http://localhost:8000` (Web/Windows), `http://10.0.2.2:8000` (Android Emulator), or a custom LAN IP for physical phones.

---

## 2. Design System & Theme Entrypoint

The visual shell, palette, and Material 3 `ThemeData` live in:
- **`mobile-app/lib/main.dart`** (`PharmaLeadUnifiedApp` & `AdaptiveShellScreen`)

### Current Theme & Color Tokens
Defined in `ThemeData` (`main.dart`) and inline card `BoxDecoration`s across views:
| Token | Hex | Current Usage |
| :--- | :--- | :--- |
| Scaffold Background | `#06090F` (`0xFF06090F`) | Main canvas, inner pill chips |
| Surface / Card / Rail | `#0D131E` (`0xFF0D131E`) | `AppBar`, `NavigationRail`, `NavigationBar`, `Drawer`, primary cards |
| Elevated Nested Surface | `#141C2B` (`0xFF141C2B`) | Extracted OCR cards, SHAP/counterfactual sub-panels, quota tiles |
| Border / Divider | `#1F2A3C` (`0xFF1F2A3C`) | Card outlines and `VerticalDivider` |
| Primary Accent (Rx Teal) | `#14B8A6` (`0xFF14B8A6`) | Primary actions, active tabs, positive SHAP bars (`#2DD4BF` / `#5EEAD4` highlights) |
| Secondary Accent (OTC Amber) | `#F59E0B` (`0xFFF59E0B`) | Warm priority, offline queue badge, voice debrief headers, counterfactual card accent |
| Info / Field Accent (Sky) | `#38BDF8` (`0xFF38BDF8`) | Cold priority badges, Field Rep navigation icons |
| Alert / Error (Rose) | `#FB7185` (`0xFFFB7185`) | Hot priority, negative SHAP bars, SLA breaches, ADR escalation dialogs |
| Muted Text | `#94A3B8` / `#CBD5E1` | Section kickers, secondary metadata |

### Safe Places to Upgrade Visual Polish
- Centralize typography (`textTheme`, custom fonts), `cardTheme`, `inputDecorationTheme`, and button styles inside `PharmaLeadUnifiedApp` in `mobile-app/lib/main.dart`.
- Extract repeated `Container(decoration: BoxDecoration(...))` panels across `lib/screens/` into reusable themed/glassmorphic card widgets inside `lib/widgets/` (for example using `BackdropFilter`, gradients, or subtle border glow) without altering child data bindings.
- **Responsive Breakpoints (`main.dart`):**
  - **Authentication Entry (`AuthScreen`):** Launches in `mobile-app/lib/screens/auth_screen.dart` for Organization Sign In / Registration (`X-Org-ID` tenant scoping + Firebase Auth fallback), with 1-tap `Apex Pharma India` demo bypass.
  - `< 840px`: Compact Field Rep bottom `NavigationBar` (`My Territory`, `Capture Hub`, `Sync & Quotas`) + `Drawer` to jump into Manager screens & Switch Organization.
  - `>= 840px`: Expanded `NavigationRail` (`extended: true` at `>= 1120px`) hosting all **7 Manager views (`0..6`)** and **3 Field views (`7..9`)**.

---

## 3. Screen-by-Screen UI Map (Safe to Restyle)

You can freely redesign layouts, spacing, cards, animations, typography, and chart cosmetics inside any of the screen files below.

### Auth & Shared Reusable Components
| File | Class | UI Sections & Live Capabilities |
| :--- | :--- | :--- |
| `mobile-app/lib/screens/auth_screen.dart` | `AuthScreen` | Multi-tenant pharma Organization Sign In & Registration (`POST /api/auth/org-signup` / `org-login`, Firebase Auth optional), endpoint switcher, 1-tap demo org entry. |
| `mobile-app/lib/widgets/clinical_peer_card.dart` | `ClinicalPeerCard` | Senior KOL → Junior peculiar-case treatment recommendation card (TF-IDF + NetworkX hierarchy + Age-Group Safety verification); embedded in both `KolStockoutView` and `ActionDrawerScreen`. |

### Mobile Field Companion (`< 840px` + Field Rail Tabs `7..9`)
| File | Class | UI Sections & Live Capabilities |
| :--- | :--- | :--- |
| `mobile-app/lib/screens/territory_screen.dart` | `TerritoryScreen` | `Clinical MR (Rx)` / `Trade Rep (OTC)` profile switcher, nearby `<= 2 km` pharmacy stockout radar cards, prioritized lead cards with SLA countdown timers, tap-to-open `ActionDrawerScreen`. |
| `mobile-app/lib/screens/capture_hub_screen.dart` | `CaptureHubScreen` | Visiting-card / invoice camera & image picker OCR uploader (`ImagePicker` on mobile, `FilePicker` on Web/Desktop), 15s multilingual audio recorder (`Record`) + EN/KN/HI quick presets (including ADR trigger phrase), GPS check-in & debrief submission. |
| `mobile-app/lib/screens/action_drawer_screen.dart` | `ActionDrawerScreen` | 60s OPD waiting-room flashcard (`live rag` + offline fallback) with `flutter_tts` audio playback, EN/KN/HI objection scripts, embedded `ClinicalPeerCard`, UCPMP 2024 sample dispatch stepper (12 packs/yr & `<= 3` patient course lock) or OTC margin slab calculator, ADR escalation modal, consent-gated WhatsApp/Email launch. |
| `mobile-app/lib/screens/sync_quotas_screen.dart` | `SyncQuotasScreen` | Offline SQLite/memory pending action queue viewer, manual "Sync Now" trigger, and per-doctor Rx UCPMP annual sample cap progress bars. |

### Web & Desktop Admin Console (`>= 840px` Rail Tabs `0..6` + Mobile Drawer)
| File | Class | UI Sections & Live Capabilities |
| :--- | :--- | :--- |
| `mobile-app/lib/screens/manager/command_center_view.dart` | `CommandCenterView` | Dual-track switcher (`All` / `Rx` / `OTC`), natural-language BI Copilot input, "Simulate Conference Surge" button, KPI tiles, and `fl_chart` telemetry charts (source attribution, funnel, territory performance). |
| `mobile-app/lib/screens/manager/pipeline_manager_view.dart` | `PipelineManagerView`, `_LeadDetail360Sheet` | Searchable + priority-filtered lead table; tapping a row opens `_LeadDetail360Sheet` containing `fl_chart` SHAP `BarChart`, counterfactual What-If tips, stage chips, audited rep reassignment form, and UCPMP quota bar. |
| `mobile-app/lib/screens/manager/product_inventory_view.dart` | `ProductInventoryView` | Medicine Composition & Age-Group Safety Evaluator (`pediatric_0_12` through `pregnancy` XAI matrix + Unprescribed-Sale Alert banner) + Predictive Batch Stock, Storage & FEFO Shelf-Life Ledger. |
| `mobile-app/lib/screens/manager/kol_stockout_view.dart` | `KolStockoutView` | 2 km pharmacy stockout alert simulator (`reportStockout`), KOL supervisor-to-mentee influence network viewer, and embedded `ClinicalPeerCard`. |
| `mobile-app/lib/screens/manager/workforce_failover_view.dart` | `WorkforceFailoverView` | Grouped `MR_Rx` & `Trade_OTC` rep workload cards with live availability / leave toggles that cascade active leads to backup reps. |
| `mobile-app/lib/screens/manager/compliance_redteam_view.dart` | `ComplianceRedTeamView` | Interactive UCPMP 2024 & Schedule-J red-team firewall sandbox, pending compliance log review actions (approve/reject), and ADR / MSL escalation feed. |
| `mobile-app/lib/screens/manager/model_governance_view.dart` | `ModelGovernanceView` | Calibrated XGBoost holdout metrics (`Precision`, `Recall`, `F1-Score`, `ROC-AUC`, `Brier Score`), PSI drift status, RLHF feedback counts, cross-platform CSV Dropzone (`FilePicker` + sample CSV seeder + malformed row quarantine log). |

---

## 4. Golden Rules for UI Edits

1. **Preserve Riverpod Bindings:** Keep `ref.watch(fieldAppProvider)`, `ref.read(fieldAppProvider.notifier)`, and `ref.read(apiClientProvider)` calls and parameters unchanged inside widgets so live polling, offline fallback queueing, and state refreshes keep working.
2. **Do Not Modify Core Logic/Contracts Without Syncing Backend:**
   - `mobile-app/lib/providers/app_providers.dart` (`FieldAppState`, `FieldAppNotifier`, `fieldAppProvider`, `apiClientProvider`)
   - `mobile-app/lib/services/api_client.dart` (`PharmaApiClient`, `resolveDefaultApiBaseUrl`)
   - `mobile-app/lib/models/lead_model.dart` (`LeadItem`, `ProductItem`, `StockoutAlert`, `RepRoleProfile`)
   - `mobile-app/lib/services/ucpmp_guard.dart`, `offline_db.dart`, `csv_dropzone_parser.dart`, `dropzone_watcher_*.dart`, `sqflite_init_*.dart`
3. **Keep Cross-Platform Guards:** Never import `dart:io` directly inside screens/widgets or drop `kIsWeb` / `_isMobileDevice` checks around `flutter_tts`, `record`, `geolocator`, `sqflite`, or `dart:io` directory watchers (breaks Flutter Web compilation).
4. **Verify Before Committing UI Work:**
   ```powershell
   cd mobile-app
   dart format --output=none lib test
   dart run --enable-asserts test/ucpmp_logic_check.dart
   flutter analyze
   flutter test
   ```
