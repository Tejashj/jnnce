# PharmaLead AI — Multi-Tenant Clinical, Commercial & Regulatory Intelligence

PharmaLead AI is an enterprise pharma & healthcare operations platform built for the JNNCE IEEE Hackathon, uniting **3 Flutter applications** (`institution-web-app/`, `doctor-desktop-app/`, `sales-mobile-app/`), a **FastAPI + PyTorch/XGBoost backend** (`backend/`), **3-Way Hybrid GraphRAG**, **Guardrailed GenAI Studio**, and a live **6-Agent Discovery & Scraping Service** (`https://jnnce-2qb1.onrender.com`).

## End-to-End Architecture
```
[Institution Web (Firebase)]   [Doctor Desktop (Windows)]   [Sales Mobile (Android/iOS)]
            \                              |                              /
             +-----------------------------+-----------------------------+
                                           |
                           FastAPI Backend (Docker / K8s)
             +-----------------------------+-----------------------------+
             |                             |                             |
     DualStore (SQLite +          PyTorch Deep Learning &       External 6-Agent
     Cloud Firestore)             3-Way Hybrid GraphRAG         Discovery (Render)
```

## Compliance Architecture
- **UCPMP 2024:** Annual sample caps (`12` Rx, `0` Schedule X/OTC) + inducement blocking.
- **DMRA:** Automated scanning & rewriting of prohibited disease-cure claims.
- **CDSCO Schedule H / H1 / X:** 5-Layer Medicine & Stock Scrutiny Engine (`POST /api/products/scrutinize`, `POST /api/products/batch-register`).

## Local Setup
1. Copy `.env.example` to `.env` (and `backend/.env.example` to `backend/.env`).
2. Start backend & Redis worker: `docker compose up -d --build`
3. Run unit tests: `.\.venv\Scripts\python.exe -m unittest discover -s backend/tests -v`
4. Run Flutter Web: `cd institution-web-app && flutter run -d chrome`

## Key API Endpoints
- **Auth:** `POST /api/auth/org-signup`, `POST /api/auth/org-login`, `POST /api/auth/doctor-login`, `POST /api/auth/rep-login`
- **Leads & Discovery:** `POST /api/leads/ingest`, `POST /api/leads/ingest-batch`, `POST /api/discovery/ai-search`, `POST /api/discovery/scrape-url`
- **Scrutiny & Inventory:** `POST /api/products/scrutinize`, `POST /api/products/batch-register`, `GET /api/inventory/status`
- **AI & GenAI:** `POST /api/ml/deep-inference`, `POST /api/genai/generate`, `GET /api/telemetry/kpis`

## Screenshots
Place submission screenshots in `docs/screenshots/`.

## Team & License
Built for the JNNCE IEEE Hackathon. See `DATASETS.md` for dataset and open-source attributions.
