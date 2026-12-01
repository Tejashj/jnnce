# PharmaLead AI — Datasets, Regulatory Rulesets & Attributions

## 1. Synthetic Clinical & Commercial Seeding (`backend/services/workspace_seeder.py`)
Every newly provisioned organization can be populated idempotently via `POST /api/workspace/populate` (or automatically on sign-in outside unit tests) with:
- **Sales Representatives (`sales_reps`):** 7–10 `MR_Rx` and `Trade_OTC` reps across Bengaluru, Mumbai, Delhi NCR, Chennai, Hyderabad, Pune, Ahmedabad, and Kolkata (including `Available`, `10/10` / `15/15` Full Capacity, and `Unavailable` / `On Leave` states).
- **Medicines & FEFO Batches (`product_catalog`, `inventory_batches`):** `Rx` and `OTC` SKUs spanning `Cold Chain (2-8°C)`, `Healthy`, `FEFO_Priority_Dispatch`, `Low_Stock_Reorder`, and `Expired_Blocked` batches.
- **Healthcare Leads (`leads`, `opportunities`):** `Rx` (hospitals, oncology/cardiology centers) and `OTC` (pharmacy chains, distributors) with full 6-Agent `enrichment_json`.
- **Clinical Cases & Encounters (`clinical_cases`, `patient_encounters`):** Pediatric, Adult, Geriatric (Beers Criteria), and Pregnancy encounters with vitals, DDI checks, and UCPMP sample quotas.

## 2. Regulatory Rulesets
- **UCPMP 2024:** Enforces annual free-sample caps (`12` for `Rx`, `0` for `Schedule X` / `OTC`) and blocks prohibited inducements.
- **DMRA (Drugs and Magic Remedies Act):** Scans product indications and GenAI drafts for prohibited disease-cure claims.
- **CDSCO Schedule H / H1 / X:** Prevents prescription-only schedules from being registered under `OTC`.

## 3. Open-Source Models & Libraries
- **PyTorch (`FTTransformer`, `GraphAttentionNetwork`, `TemporalAttentionGRU`)**
- **XGBoost & Scikit-learn** (`XGBClassifier`, calibrated logistic meta-stacker, TF-IDF)
- **NetworkX** (KOL referral graph & DDI knowledge graph)
- **FastAPI, Redis + RQ, SQLite, Firebase Auth & Cloud Firestore, Flutter**
