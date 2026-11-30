-- ============================================================================
-- PharmaLead AI - Unified Supabase (PostgreSQL) Relational Schema
-- Multi-tenant ACID schema for Rx & OTC lead orchestration, UCPMP 2024
-- compliance, pharmacovigilance, sample/scheme ledgers, and ML telemetry.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- Automatic updated_at trigger helper
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
CREATE TABLE IF NOT EXISTS tenants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    slug TEXT NOT NULL UNIQUE,
    plan_tier TEXT NOT NULL DEFAULT 'enterprise',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TRIGGER trg_tenants_updated_at
    BEFORE UPDATE ON tenants
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TABLE IF NOT EXISTS organizations (
    org_id TEXT PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    license_no TEXT NOT NULL,
    admin_email TEXT NOT NULL,
    firebase_uid TEXT,
    org_code TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (admin_email)
);

CREATE INDEX IF NOT EXISTS idx_organizations_tenant ON organizations (tenant_id, admin_email);

CREATE TRIGGER trg_organizations_updated_at
    BEFORE UPDATE ON organizations
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TABLE IF NOT EXISTS sales_reps (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    firebase_uid TEXT,
    name TEXT NOT NULL,
    email TEXT NOT NULL,
    phone TEXT,
    role_type TEXT NOT NULL CHECK (role_type IN ('MR_Rx', 'Trade_OTC')),
    specialty_tags TEXT[] NOT NULL DEFAULT '{}',
    territory_zone TEXT NOT NULL,
    lat DOUBLE PRECISION,
    lng DOUBLE PRECISION,
    active_lead_count INTEGER NOT NULL DEFAULT 0 CHECK (active_lead_count >= 0),
    max_capacity INTEGER NOT NULL DEFAULT 50 CHECK (max_capacity > 0),
    is_available BOOLEAN NOT NULL DEFAULT TRUE,
    historical_win_rate DOUBLE PRECISION NOT NULL DEFAULT 0.0 CHECK (historical_win_rate >= 0.0 AND historical_win_rate <= 1.0),
    sla_compliance_rate DOUBLE PRECISION NOT NULL DEFAULT 1.0 CHECK (sla_compliance_rate >= 0.0 AND sla_compliance_rate <= 1.0),
    fcm_token TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, email)
);

CREATE INDEX IF NOT EXISTS idx_sales_reps_tenant_role ON sales_reps (tenant_id, role_type, is_available);
CREATE INDEX IF NOT EXISTS idx_sales_reps_org ON sales_reps (org_id, role_type, is_available);
CREATE INDEX IF NOT EXISTS idx_sales_reps_territory ON sales_reps (tenant_id, territory_zone);
CREATE INDEX IF NOT EXISTS idx_sales_reps_specialty_tags ON sales_reps USING GIN (specialty_tags);

CREATE TRIGGER trg_sales_reps_updated_at
    BEFORE UPDATE ON sales_reps
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ----------------------------------------------------------------------------
-- 3. leads (HCPs, Hospitals, Pharmacies, Distributors)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS leads (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    full_name TEXT NOT NULL,
    email TEXT,
    phone TEXT,
    medical_reg_no TEXT,
    gst_drug_license TEXT,
    organization_name TEXT,
    organization_type TEXT NOT NULL CHECK (
        organization_type IN ('Hospital', 'Clinic', 'Diagnostic_Lab', 'Pharmacy', 'Distributor', 'General_Store')
    ),
    track_type TEXT NOT NULL CHECK (track_type IN ('Rx', 'OTC')),
    specialty TEXT,
    city_zone TEXT,
    lat DOUBLE PRECISION,
    lng DOUBLE PRECISION,
    product_interest TEXT,
    source TEXT,
    source_provenance_url TEXT,
    consent_verified BOOLEAN NOT NULL DEFAULT FALSE,
    suppression_blocked BOOLEAN NOT NULL DEFAULT FALSE,
    status TEXT NOT NULL DEFAULT 'Discovered' CHECK (
        status IN ('Discovered', 'Enriched', 'Qualified', 'Rejected')
    ),
    rejection_reason TEXT,
    rules_score DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    ml_score DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    ai_confidence DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    priority TEXT NOT NULL DEFAULT 'Warm' CHECK (priority IN ('Hot', 'Warm', 'Cold')),
    kol_influence_score DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    assigned_rep_id UUID REFERENCES sales_reps(id) ON DELETE SET NULL,
    sla_deadline_at TIMESTAMPTZ,
    sla_breached BOOLEAN NOT NULL DEFAULT FALSE,
    enrichment_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_leads_tenant_status ON leads (tenant_id, status, priority);
CREATE INDEX IF NOT EXISTS idx_leads_org ON leads (org_id, track_type, priority);
CREATE INDEX IF NOT EXISTS idx_leads_assigned_rep ON leads (tenant_id, assigned_rep_id);
CREATE INDEX IF NOT EXISTS idx_leads_sla_monitor ON leads (tenant_id, sla_breached, sla_deadline_at)
    WHERE sla_breached = FALSE AND sla_deadline_at IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_leads_track_zone ON leads (tenant_id, track_type, city_zone);
CREATE INDEX IF NOT EXISTS idx_leads_created_at ON leads (tenant_id, created_at DESC);

CREATE TRIGGER trg_leads_updated_at
    BEFORE UPDATE ON leads
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ----------------------------------------------------------------------------
-- 4. opportunities (Pipeline stages & AI counterfactual guidance)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS opportunities (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id UUID NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
    stage TEXT NOT NULL DEFAULT 'Discovery_Meeting' CHECK (
        stage IN ('Discovery_Meeting', 'Sample_Or_Scheme_Eval', 'Negotiation', 'Closed_Won', 'Closed_Lost')
    ),
    estimated_value_inr NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    conversion_probability DOUBLE PRECISION NOT NULL DEFAULT 0.0 CHECK (
        conversion_probability >= 0.0 AND conversion_probability <= 1.0
    ),
    stall_risk TEXT NOT NULL DEFAULT 'Low' CHECK (stall_risk IN ('Low', 'Medium', 'High')),
    counterfactual_tip TEXT,
    next_best_action TEXT,
    last_interaction_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_opportunities_tenant_stage ON opportunities (tenant_id, stage, stall_risk);
CREATE INDEX IF NOT EXISTS idx_opportunities_lead_id ON opportunities (lead_id);

CREATE TRIGGER trg_opportunities_updated_at
    BEFORE UPDATE ON opportunities
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ----------------------------------------------------------------------------
-- 5. ownership_history (Immutable rep assignment & manager override audit)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ownership_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id UUID NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
    previous_rep_id UUID REFERENCES sales_reps(id) ON DELETE SET NULL,
    new_rep_id UUID REFERENCES sales_reps(id) ON DELETE SET NULL,
    change_reason TEXT NOT NULL,
    overridden_by_manager BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_ownership_history_lead ON ownership_history (tenant_id, lead_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- 6. interactions (Omnichannel field visits, voice debriefs, OCR captures)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS interactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id UUID NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
    rep_id UUID REFERENCES sales_reps(id) ON DELETE SET NULL,
    channel TEXT NOT NULL CHECK (
        channel IN ('Clinic_Visit', 'Pharmacy_Visit', 'Voice_Debrief', 'WhatsApp', 'Email', 'Card_OCR', 'Invoice_OCR')
    ),
    raw_notes TEXT,
    ai_summary TEXT,
    language TEXT NOT NULL DEFAULT 'en',
    gps_lat DOUBLE PRECISION,
    gps_lng DOUBLE PRECISION,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_interactions_lead_created ON interactions (tenant_id, lead_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_interactions_rep_created ON interactions (tenant_id, rep_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- 7. product_catalog (Rx & OTC SKUs with UCPMP caps & margin metadata)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS product_catalog (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    sku_code TEXT NOT NULL,
    name TEXT NOT NULL,
    track_type TEXT NOT NULL CHECK (track_type IN ('Rx', 'OTC')),
    therapeutic_category TEXT NOT NULL,
    composition TEXT NOT NULL DEFAULT '',
    rx_required BOOLEAN NOT NULL DEFAULT TRUE,
    age_group_suitability JSONB NOT NULL DEFAULT '{}'::jsonb,
    safety_score DOUBLE PRECISION NOT NULL DEFAULT 85.0,
    safety_verdict TEXT NOT NULL DEFAULT 'Approved' CHECK (safety_verdict IN ('Approved', 'Restricted', 'Blocked_Unsafe')),
    xai_safety_rationale TEXT NOT NULL DEFAULT '',
    approved_indications TEXT,
    contraindications TEXT,
    is_controlled_sedative BOOLEAN NOT NULL DEFAULT FALSE,
    ucpcp_annual_sample_cap INTEGER NOT NULL DEFAULT 0 CHECK (ucpcp_annual_sample_cap >= 0),
    mrp_inr NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
    retailer_margin_pct NUMERIC(5, 2) NOT NULL DEFAULT 0.00,
    stock_status TEXT NOT NULL DEFAULT 'In_Stock',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (org_id, sku_code)
);

CREATE INDEX IF NOT EXISTS idx_product_catalog_tenant_track ON product_catalog (tenant_id, track_type, stock_status);
CREATE INDEX IF NOT EXISTS idx_product_catalog_org ON product_catalog (org_id, track_type, safety_verdict);

CREATE TRIGGER trg_product_catalog_updated_at
    BEFORE UPDATE ON product_catalog
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ----------------------------------------------------------------------------
-- 8. sample_and_scheme_ledger (UCPMP sample & OTC trade scheme audit ledger)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS sample_and_scheme_ledger (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id UUID NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
    rep_id UUID NOT NULL REFERENCES sales_reps(id) ON DELETE RESTRICT,
    product_id UUID NOT NULL REFERENCES product_catalog(id) ON DELETE RESTRICT,
    entry_type TEXT NOT NULL CHECK (entry_type IN ('Rx_Sample', 'OTC_Trade_Scheme')),
    quantity_packs INTEGER NOT NULL CHECK (quantity_packs > 0),
    patient_course_equiv INTEGER NOT NULL DEFAULT 0 CHECK (patient_course_equiv >= 0),
    acknowledged_signature_url TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_sample_ledger_lead_product ON sample_and_scheme_ledger (tenant_id, lead_id, product_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_sample_ledger_rep ON sample_and_scheme_ledger (tenant_id, rep_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- 9. compliance_logs (Regulatory guardrail audit trail with SHA-256 hash)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS compliance_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    lead_id UUID REFERENCES leads(id) ON DELETE SET NULL,
    rep_id UUID REFERENCES sales_reps(id) ON DELETE SET NULL,
    original_draft TEXT NOT NULL,
    sanitized_draft TEXT,
    violated_rules TEXT[] NOT NULL DEFAULT '{}',
    regulation_cited TEXT NOT NULL CHECK (
        regulation_cited IN ('UCPMP_2024', 'CDSCO', 'Schedule_J', 'DMRA_1954')
    ),
    approval_status TEXT NOT NULL DEFAULT 'Pending_Human_Review' CHECK (
        approval_status IN ('Approved', 'Pending_Human_Review', 'Rejected')
    ),
    reviewer_id UUID REFERENCES sales_reps(id) ON DELETE SET NULL,
    audit_hash TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_compliance_logs_status ON compliance_logs (tenant_id, approval_status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_compliance_logs_org ON compliance_logs (org_id, approval_status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_compliance_logs_audit_hash ON compliance_logs (audit_hash);

-- ----------------------------------------------------------------------------
-- 10. pharmacovigilance_ae (Adverse Event / ADR reporting & escalation)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS pharmacovigilance_ae (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id UUID REFERENCES leads(id) ON DELETE SET NULL,
    rep_id UUID REFERENCES sales_reps(id) ON DELETE SET NULL,
    product_id UUID REFERENCES product_catalog(id) ON DELETE SET NULL,
    reported_symptoms TEXT NOT NULL,
    severity TEXT NOT NULL CHECK (severity IN ('Mild', 'Moderate', 'Severe')),
    escalated_to_medical_affairs BOOLEAN NOT NULL DEFAULT FALSE,
    status TEXT NOT NULL DEFAULT 'Open',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_pv_ae_severity_status ON pharmacovigilance_ae (tenant_id, severity, status, created_at DESC);

CREATE TRIGGER trg_pv_ae_updated_at
    BEFORE UPDATE ON pharmacovigilance_ae
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ----------------------------------------------------------------------------
-- 11. medical_inquiries (Off-label / scientific queries routed to MSL)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS medical_inquiries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    lead_id UUID REFERENCES leads(id) ON DELETE SET NULL,
    rep_id UUID REFERENCES sales_reps(id) ON DELETE SET NULL,
    doctor_question TEXT NOT NULL,
    routed_to_msl BOOLEAN NOT NULL DEFAULT FALSE,
    status TEXT NOT NULL DEFAULT 'Open',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_medical_inquiries_status ON medical_inquiries (tenant_id, routed_to_msl, status, created_at DESC);

CREATE TRIGGER trg_medical_inquiries_updated_at
    BEFORE UPDATE ON medical_inquiries
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ----------------------------------------------------------------------------
-- 12. pharmacy_stockouts (Retail stockout heatmap & trade dispatch signals)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS pharmacy_stockouts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    pharmacy_name TEXT NOT NULL,
    city_zone TEXT NOT NULL,
    lat DOUBLE PRECISION,
    lng DOUBLE PRECISION,
    sku_code TEXT NOT NULL,
    shortage_level TEXT NOT NULL DEFAULT 'Moderate',
    reported_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_pharmacy_stockouts_zone_sku ON pharmacy_stockouts (tenant_id, city_zone, sku_code, reported_at DESC);

-- ----------------------------------------------------------------------------
-- 13. model_metrics (ML lead scoring precision, drift PSI, & RLHF feedback)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS model_metrics (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID REFERENCES tenants(id) ON DELETE CASCADE,
    model_version TEXT NOT NULL,
    precision_score DOUBLE PRECISION NOT NULL,
    recall_score DOUBLE PRECISION NOT NULL,
    f1_score DOUBLE PRECISION NOT NULL,
    drift_psi DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    feedback_positive INTEGER NOT NULL DEFAULT 0,
    feedback_negative INTEGER NOT NULL DEFAULT 0,
    trained_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_model_metrics_version ON model_metrics (model_version, trained_at DESC);

-- ----------------------------------------------------------------------------
-- 14. medicine_batches (Batch Stock, Cold-Chain Storage & Shelf-Life Ledger)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS medicine_batches (
    batch_id TEXT PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    product_code TEXT NOT NULL,
    batch_number TEXT NOT NULL,
    stock_quantity INTEGER NOT NULL DEFAULT 0 CHECK (stock_quantity >= 0),
    storage_condition TEXT NOT NULL DEFAULT 'Room Temp <25C',
    max_storage_days INTEGER NOT NULL DEFAULT 730 CHECK (max_storage_days > 0),
    manufactured_date DATE NOT NULL,
    expiry_date DATE NOT NULL,
    daily_burn_rate DOUBLE PRECISION NOT NULL DEFAULT 1.0 CHECK (daily_burn_rate >= 0.0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_medicine_batches_org ON medicine_batches (org_id, product_code, expiry_date ASC);

CREATE TRIGGER trg_medicine_batches_updated_at
    BEFORE UPDATE ON medicine_batches
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ----------------------------------------------------------------------------
-- 15. clinical_case_prescriptions (Senior KOL -> Junior Peculiar-Case Ledger)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS clinical_case_prescriptions (
    case_id TEXT PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    doctor_id TEXT,
    doctor_name TEXT,
    doctor_seniority TEXT NOT NULL CHECK (
        doctor_seniority IN ('Senior_KOL', 'Consultant', 'Junior_Resident')
    ),
    hospital_name TEXT NOT NULL,
    specialty TEXT NOT NULL,
    case_summary TEXT NOT NULL,
    peculiar_flags JSONB NOT NULL DEFAULT '[]'::jsonb,
    prescribed_product_code TEXT NOT NULL,
    patient_age_group TEXT NOT NULL,
    outcome_notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_clinical_cases_org ON clinical_case_prescriptions (org_id, specialty, doctor_seniority, created_at DESC);

-- ----------------------------------------------------------------------------
-- 16. doctors (Google-authenticated Clinical Workstation profiles)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS doctors (
    doctor_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    firebase_uid TEXT NOT NULL UNIQUE,
    email TEXT NOT NULL UNIQUE,
    doctor_name TEXT NOT NULL,
    kmc_reg_no TEXT NOT NULL,
    specialty TEXT NOT NULL,
    seniority TEXT NOT NULL CHECK (seniority IN ('Senior_KOL', 'Consultant', 'Junior_Resident')),
    hospital_name TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_doctors_org ON doctors (org_id, seniority, specialty);

CREATE TRIGGER trg_doctors_updated_at
    BEFORE UPDATE ON doctors
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ----------------------------------------------------------------------------
-- 17. doctor_sample_requests (UCPMP 2024 Doctor Digital Sample Quota Ledger)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS doctor_sample_requests (
    request_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    doctor_id UUID NOT NULL REFERENCES doctors(doctor_id) ON DELETE CASCADE,
    product_id UUID NOT NULL REFERENCES product_catalog(id) ON DELETE RESTRICT,
    sku_code TEXT NOT NULL,
    product_name TEXT NOT NULL,
    quantity_packs INTEGER NOT NULL CHECK (quantity_packs > 0),
    patient_course_equiv INTEGER NOT NULL DEFAULT 1 CHECK (patient_course_equiv >= 1),
    clinical_indication TEXT,
    status TEXT NOT NULL DEFAULT 'Approved_Quota',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_doctor_sample_requests_quota ON doctor_sample_requests (org_id, doctor_id, product_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- 18. msl_inquiries (Doctor -> Medical Science Liaison scientific requests)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS msl_inquiries (
    inquiry_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    doctor_id UUID REFERENCES doctors(doctor_id) ON DELETE SET NULL,
    doctor_name TEXT,
    product_code TEXT,
    doctor_question TEXT NOT NULL,
    anonymized_case_notes TEXT,
    attachment_filename TEXT,
    status TEXT NOT NULL DEFAULT 'Routed_To_MSL',
    msl_sla_hours INTEGER NOT NULL DEFAULT 4,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_msl_inquiries_org ON msl_inquiries (org_id, doctor_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- 19. rag_vectors (Org-scoped Dense Neural Embeddings for Hybrid RAG)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS rag_vectors (
    vector_id TEXT PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    source_type TEXT NOT NULL,
    source_id TEXT NOT NULL,
    title TEXT NOT NULL DEFAULT '',
    content TEXT NOT NULL,
    embedding_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    metadata_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    embedding_dim INTEGER NOT NULL DEFAULT 128,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_rag_vectors_org ON rag_vectors (org_id, source_type);

-- ----------------------------------------------------------------------------
-- 20. patient_encounters (Doctor Patient Consultations & Smart E-Prescriptions)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS patient_encounters (
    encounter_id TEXT PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    org_id TEXT NOT NULL DEFAULT 'org_default_pharma',
    doctor_id TEXT NOT NULL,
    patient_ref TEXT NOT NULL,
    patient_age INTEGER NOT NULL DEFAULT 40,
    age_group TEXT NOT NULL DEFAULT 'adult_18_64',
    is_pregnant BOOLEAN NOT NULL DEFAULT FALSE,
    comorbidities_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    vitals_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    chief_complaint TEXT NOT NULL DEFAULT '',
    diagnosis TEXT NOT NULL DEFAULT '',
    ongoing_medications_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    prescribed_items_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    interaction_alerts_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    trial_packs_dispensed_json JSONB NOT NULL DEFAULT '[]'::jsonb,
    clinical_notes TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'Signed' CHECK (status IN ('Draft', 'Signed', 'Follow_Up_Logged')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_patient_encounters_org ON patient_encounters (org_id, doctor_id, created_at DESC);
