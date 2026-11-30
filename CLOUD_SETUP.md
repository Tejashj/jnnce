# PharmaLead AI — Live Cloud Integration Setup

PharmaLead AI runs locally with zero cloud credentials (`local_sqlite`, `local_memory_bus`, and `grounded_monograph_templates`). Follow these steps to switch any or all subsystems to live cloud infrastructure and verify via the **Infrastructure Status Pill** in the Web Command Center header.

---

## 1. Supabase (PostgreSQL Relational Store)

1. Create a free project at [supabase.com](https://supabase.com).
2. Open **SQL Editor -> New query**, paste the contents of `backend/database/schema.sql`, and click **Run** to create all 13 relational tables, constraints, triggers, and indexes.
3. Navigate to **Project Settings -> API** and copy your credentials into root `.env` (and `backend/.env` if running Docker Compose):
   ```env
   SUPABASE_URL=https://your-project-ref.supabase.co
   SUPABASE_SERVICE_ROLE_KEY=your-service-role-key
   ```
4. Seed initial reps, products, and 80 leads into Supabase:
   ```powershell
   .\.venv\Scripts\python.exe backend\seed_db.py
   ```

---

## 2. Firebase (Firestore Real-Time Sync, Auth & FCM Push Alerts)

1. Open the [Firebase Console](https://console.firebase.google.com) and create/select your project.
2. Enable **Firestore Database** (Production or Test mode) and **Cloud Messaging (FCM)**.
3. **Backend Admin SDK:** Go to **Project Settings -> Service accounts -> Generate new private key**, save the downloaded JSON as `backend/serviceAccountKey.json` (gitignored), and set in `.env`:
   ```env
   FIREBASE_CREDENTIALS_PATH=./backend/serviceAccountKey.json
   ```
4. **Web App Client Listener (`web-app/.env.local`):** In Firebase **Project Settings -> General -> Your apps (Web)**, copy the SDK config values into `web-app/.env.local`:
   ```env
   NEXT_PUBLIC_API_URL=http://localhost:8000
   NEXT_PUBLIC_FIREBASE_API_KEY=...
   NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN=...
   NEXT_PUBLIC_FIREBASE_PROJECT_ID=...
   NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET=...
   NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID=...
   NEXT_PUBLIC_FIREBASE_APP_ID=...
   ```
   When populated, `web-app/src/lib/firebase.ts` automatically listens via Firestore `onSnapshot` on `live_leads` and `live_alerts`.

---

## 3. Groq & Google Gemini (LLM Copilot & Vision OCR)

Add your API keys to `.env` (and `backend/.env` for Docker):
```env
GROQ_API_KEY=gsk_...
GEMINI_API_KEY=AIza...
```
- `GROQ_API_KEY` accelerates RAG copilot flashcards, multilingual EN/KN/HI objection scripts, and `discovery-agent` web extraction.
- `GEMINI_API_KEY` enables multimodal Vision OCR extraction for visiting cards, distributor invoices, and OTC shelves on `POST /api/leads/ingest-ocr`.

---

## 4. Verify Live Connections

Start the backend and web app, then inspect `GET http://localhost:8000/health` or the header **Infrastructure Status Pill** (`DB: Supabase`, `Sync: Firestore`, `AI: Groq/Gemini`).
