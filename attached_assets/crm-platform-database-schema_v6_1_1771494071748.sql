-- =============================================================================
-- CRM & MARKETING AUTOMATION PLATFORM - DATABASE SCHEMA
-- Based on OWL Ontology v2.0 Extended
-- Database: PostgreSQL 14+
-- Purpose: Complete schema for CRM platform with comprehensive data layer
-- =============================================================================

-- Enable required extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";
CREATE EXTENSION IF NOT EXISTS "btree_gin";
CREATE EXTENSION IF NOT EXISTS "vector"; -- For pgvector support

-- =============================================================================
-- CORE ENUMERATIONS
-- =============================================================================

CREATE TYPE account_status_enum AS ENUM (
    'active', 'prospect', 'churned', 'dormant'
);

CREATE TYPE deal_stage_enum AS ENUM (
    'qualification', 'proposal_sent', 'negotiation', 'won', 'lost'
);

CREATE TYPE campaign_status_enum AS ENUM (
    'draft', 'scheduled', 'running', 'paused', 'completed'
);

CREATE TYPE consent_status_enum AS ENUM (
    'granted', 'denied', 'pending', 'revoked'
);

CREATE TYPE ticket_status_enum AS ENUM (
    'open', 'in_progress', 'resolved', 'closed'
);

CREATE TYPE lead_lifecycle_stage_enum AS ENUM (
    'new_lead', 'contacted', 'qualified', 'opportunity', 'customer'
);

CREATE TYPE agent_action_status_enum AS ENUM (
    'queued', 'running', 'completed', 'failed', 'retrying'
);

-- =============================================================================
-- ORGANIZATION & ACCOUNT TABLES
-- =============================================================================

CREATE TABLE tenants (
    tenant_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_name VARCHAR(255) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_active BOOLEAN DEFAULT TRUE
);

CREATE TABLE accounts (
    account_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    account_name VARCHAR(255) NOT NULL,
    account_domain VARCHAR(500),
    account_status account_status_enum DEFAULT 'prospect',
    industry VARCHAR(255),
    employee_count INTEGER CHECK (employee_count >= 0),
    annual_revenue DECIMAL(15,2) CHECK (annual_revenue >= 0),
    icp_score DECIMAL(5,2) CHECK (icp_score >= 0 AND icp_score <= 100),
    founded_year INTEGER,
    country VARCHAR(100),
    region VARCHAR(100),
    city VARCHAR(100),
    linkedin_url TEXT,
    data_quality_score DECIMAL(5,2) CHECK (data_quality_score >= 0 AND data_quality_score <= 100),
    last_enriched_at TIMESTAMPTZ,
    parent_account_id UUID REFERENCES accounts(account_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_active BOOLEAN DEFAULT TRUE
);

CREATE INDEX idx_accounts_tenant ON accounts(tenant_id);
CREATE INDEX idx_accounts_parent ON accounts(parent_account_id);
CREATE INDEX idx_accounts_status ON accounts(account_status);
CREATE INDEX idx_accounts_name_trgm ON accounts USING gin(account_name gin_trgm_ops);

-- =============================================================================
-- PERSON & CONTACT TABLES
-- =============================================================================

CREATE TABLE contacts (
    contact_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    account_id UUID REFERENCES accounts(account_id),
    first_name VARCHAR(100),
    last_name VARCHAR(100),
    email VARCHAR(255) UNIQUE,
    phone_number VARCHAR(50),
    job_title VARCHAR(255),
    linkedin_profile_url TEXT,
    email_verified BOOLEAN DEFAULT FALSE,
    email_verified_at TIMESTAMPTZ,
    last_contacted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_contacts_tenant ON contacts(tenant_id);
CREATE INDEX idx_contacts_account ON contacts(account_id);
CREATE INDEX idx_contacts_email ON contacts(email);
CREATE INDEX idx_contacts_name_trgm ON contacts USING gin((first_name || ' ' || last_name) gin_trgm_ops);

CREATE TABLE leads (
    lead_id UUID PRIMARY KEY,
    lead_score_value INTEGER CHECK (lead_score_value >= 0 AND lead_score_value <= 100),
    lead_source VARCHAR(255),
    lifecycle_stage lead_lifecycle_stage_enum DEFAULT 'new_lead',
    first_touch_date TIMESTAMPTZ,
    last_engagement_date TIMESTAMPTZ,
    recycle_count INTEGER DEFAULT 0 CHECK (recycle_count >= 0),
    cooling_period_end TIMESTAMPTZ,
    routed_to_rep_id UUID REFERENCES users(user_id),
    FOREIGN KEY (lead_id) REFERENCES contacts(contact_id) ON DELETE CASCADE
);

CREATE INDEX idx_leads_lifecycle_stage ON leads(lifecycle_stage);
CREATE INDEX idx_leads_routed_to ON leads(routed_to_rep_id);
CREATE INDEX idx_leads_score ON leads(lead_score_value DESC);

-- Lead lifecycle stage transition history (supports conversion analysis)
CREATE TABLE lead_lifecycle_stage_history (
    stage_history_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    lead_id UUID NOT NULL REFERENCES leads(lead_id),
    from_stage lead_lifecycle_stage_enum,
    to_stage lead_lifecycle_stage_enum NOT NULL,
    transition_date TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    transition_reason VARCHAR(255),
    triggered_by VARCHAR(100), -- automatic, manual, agent
    triggered_by_user_id UUID REFERENCES users(user_id),
    lead_score_at_transition INTEGER,
    notes TEXT
);

CREATE INDEX idx_stage_history_lead ON lead_lifecycle_stage_history(lead_id);
CREATE INDEX idx_stage_history_date ON lead_lifecycle_stage_history(transition_date DESC);
CREATE INDEX idx_stage_history_to_stage ON lead_lifecycle_stage_history(to_stage);

CREATE TABLE users (
    user_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    email VARCHAR(255) UNIQUE NOT NULL,
    user_type VARCHAR(50) NOT NULL, -- admin, sales_rep, marketing_user, csm
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_users_tenant ON users(tenant_id);
CREATE INDEX idx_users_email ON users(email);

-- =============================================================================
-- COMMERCIAL ENTITY TABLES
-- =============================================================================

CREATE TABLE brands (
    brand_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    brand_name VARCHAR(255) NOT NULL,
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE products (
    product_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    brand_id UUID NOT NULL REFERENCES brands(brand_id),
    product_name VARCHAR(255) NOT NULL,
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE modules (
    module_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    product_id UUID NOT NULL REFERENCES products(product_id),
    module_name VARCHAR(255) NOT NULL,
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE pricing_models (
    pricing_model_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    product_id UUID REFERENCES products(product_id),
    pricing_model_name VARCHAR(255) NOT NULL,
    pricing_type VARCHAR(50) NOT NULL, -- subscription, outcome, adoption
    base_price DECIMAL(15,2) CHECK (base_price >= 0),
    currency VARCHAR(3), -- ISO 4217
    billing_cadence VARCHAR(50), -- monthly, quarterly, annual
    outcome_metric VARCHAR(255),
    outcome_threshold DECIMAL(15,2),
    adoption_tier_name VARCHAR(255),
    adoption_seat_min INTEGER CHECK (adoption_seat_min >= 1),
    adoption_seat_max INTEGER CHECK (adoption_seat_max >= 1),
    price_per_seat DECIMAL(15,2) CHECK (price_per_seat >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE value_claims (
    value_claim_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    module_id UUID REFERENCES modules(module_id),
    claim_statement TEXT NOT NULL,
    claim_category VARCHAR(50), -- cost_reduction, revenue_growth, efficiency, compliance, risk
    quantifiable BOOLEAN DEFAULT FALSE,
    metric_name VARCHAR(255),
    metric_value VARCHAR(255),
    evidence_url TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- =============================================================================
-- MARKET DEFINITION TABLES
-- =============================================================================

CREATE TABLE icps (
    icp_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    icp_name VARCHAR(255) NOT NULL,
    description TEXT,
    min_employee_count INTEGER,
    max_employee_count INTEGER,
    target_industries JSONB,
    min_annual_revenue DECIMAL(15,2),
    target_geographies JSONB,
    required_technologies JSONB,
    scoring_weights JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE personas (
    persona_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    persona_name VARCHAR(255) NOT NULL,
    persona_archetype VARCHAR(255),
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE segments (
    segment_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    segment_name VARCHAR(255) NOT NULL,
    segment_type VARCHAR(50), -- tam, sam, osam
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE pmf_matrices (
    pmf_matrix_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    brand_id UUID NOT NULL REFERENCES brands(brand_id),
    matrix_name VARCHAR(255) NOT NULL,
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE pmf_variants (
    pmf_variant_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    pmf_matrix_id UUID NOT NULL REFERENCES pmf_matrices(pmf_matrix_id),
    variant_name VARCHAR(255) NOT NULL,
    variant_type VARCHAR(50), -- industry, persona, composite
    industry_vertical VARCHAR(255),
    persona_archetype VARCHAR(255),
    pain_points_json JSONB,
    value_prop_json JSONB,
    objections_json JSONB,
    win_rate DECIMAL(5,2) CHECK (win_rate >= 0 AND win_rate <= 100),
    avg_deal_size DECIMAL(15,2) CHECK (avg_deal_size >= 0),
    confidence_score DECIMAL(5,2) CHECK (confidence_score >= 0 AND confidence_score <= 100),
    last_validated_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE qualification_slabs (
    slab_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    lifecycle_stage_id UUID REFERENCES lead_lifecycle_stages(stage_id),
    slab_name VARCHAR(255) NOT NULL,
    min_score INTEGER CHECK (min_score >= 0),
    max_score INTEGER CHECK (max_score <= 100),
    required_events_json JSONB,
    min_engagements INTEGER CHECK (min_engagements >= 0),
    max_age_days INTEGER,
    auto_promote BOOLEAN DEFAULT FALSE,
    auto_demote BOOLEAN DEFAULT FALSE
);

CREATE TABLE external_signals (
    signal_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    signal_type VARCHAR(50) NOT NULL, -- voice_of_customer, regulatory, competitive
    signal_source VARCHAR(255),
    signal_title VARCHAR(500),
    signal_body TEXT,
    sentiment_score DECIMAL(3,2) CHECK (sentiment_score >= -1.0 AND sentiment_score <= 1.0),
    relevance_score DECIMAL(5,2) CHECK (relevance_score >= 0 AND relevance_score <= 100),
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ,
    is_actionable BOOLEAN DEFAULT TRUE
);

-- =============================================================================
-- CAMPAIGN & MARKETING ACTION TABLES
-- =============================================================================

CREATE TABLE campaigns (
    campaign_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    campaign_name VARCHAR(255) NOT NULL,
    campaign_type VARCHAR(100), -- cold_email, newsletter, drip, abm, paid_media, webinar, referral
    campaign_status campaign_status_enum DEFAULT 'draft',
    start_date DATE,
    end_date DATE,
    budget DECIMAL(15,2) CHECK (budget >= 0),
    total_sent INTEGER DEFAULT 0 CHECK (total_sent >= 0),
    total_opens INTEGER DEFAULT 0 CHECK (total_opens >= 0),
    total_clicks INTEGER DEFAULT 0 CHECK (total_clicks >= 0),
    total_replies INTEGER DEFAULT 0 CHECK (total_replies >= 0),
    total_bounces INTEGER DEFAULT 0 CHECK (total_bounces >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_campaigns_tenant ON campaigns(tenant_id);
CREATE INDEX idx_campaigns_status ON campaigns(campaign_status);

CREATE TABLE campaign_steps (
    campaign_step_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    campaign_id UUID NOT NULL REFERENCES campaigns(campaign_id),
    step_name VARCHAR(255) NOT NULL,
    step_order INTEGER NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE content_assets (
    content_asset_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    asset_type VARCHAR(100), -- email_template, landing_page, gated_content, proposal
    asset_name VARCHAR(255) NOT NULL,
    content_body TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE content_variants (
    content_variant_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    content_asset_id UUID NOT NULL REFERENCES content_assets(content_asset_id),
    variant_label VARCHAR(255) NOT NULL,
    variant_level VARCHAR(50), -- cohort, persona
    base_asset_ref TEXT,
    subject_line VARCHAR(500),
    body_snippet TEXT,
    cta_text VARCHAR(255),
    tone_profile VARCHAR(50), -- formal, conversational, technical, executive
    language_code VARCHAR(10), -- ISO 639-1
    performance_score DECIMAL(5,2) CHECK (performance_score >= 0 AND performance_score <= 100),
    usage_count INTEGER DEFAULT 0 CHECK (usage_count >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE channels (
    channel_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    channel_name VARCHAR(255) NOT NULL,
    channel_type VARCHAR(100) -- email, linkedin, whatsapp, sms, web, paid_ad
);

-- =============================================================================
-- SALES & DEAL TABLES
-- =============================================================================

CREATE TABLE pipelines (
    pipeline_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    pipeline_name VARCHAR(255) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE deal_stages (
    deal_stage_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    pipeline_id UUID NOT NULL REFERENCES pipelines(pipeline_id),
    stage_name VARCHAR(255) NOT NULL,
    stage_order INTEGER NOT NULL,
    stage_value deal_stage_enum NOT NULL
);

CREATE TABLE deals (
    deal_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    account_id UUID NOT NULL REFERENCES accounts(account_id),
    pipeline_id UUID NOT NULL REFERENCES pipelines(pipeline_id),
    deal_stage_id UUID REFERENCES deal_stages(deal_stage_id),
    owner_sales_rep_id UUID REFERENCES users(user_id),
    deal_name VARCHAR(255) NOT NULL,
    deal_value DECIMAL(15,2) CHECK (deal_value >= 0),
    win_probability DECIMAL(5,2) CHECK (win_probability >= 0 AND win_probability <= 100),
    expected_close_date DATE,
    actual_close_date DATE,
    days_since_last_activity INTEGER CHECK (days_since_last_activity >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_deals_tenant ON deals(tenant_id);
CREATE INDEX idx_deals_account ON deals(account_id);
CREATE INDEX idx_deals_pipeline ON deals(pipeline_id);
CREATE INDEX idx_deals_owner ON deals(owner_sales_rep_id);

CREATE TABLE activities (
    activity_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    activity_type VARCHAR(100), -- call, meeting, task, email, linkedin, whatsapp
    contact_id UUID REFERENCES contacts(contact_id),
    deal_id UUID REFERENCES deals(deal_id),
    owner_user_id UUID REFERENCES users(user_id),
    subject VARCHAR(500),
    description TEXT,
    activity_date TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_activities_tenant ON activities(tenant_id);
CREATE INDEX idx_activities_contact ON activities(contact_id);
CREATE INDEX idx_activities_deal ON activities(deal_id);
CREATE INDEX idx_activities_date ON activities(activity_date DESC);

CREATE TABLE proposals (
    proposal_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    deal_id UUID NOT NULL REFERENCES deals(deal_id),
    proposal_name VARCHAR(255) NOT NULL,
    content_url TEXT,
    sent_date DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE contracts (
    contract_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    deal_id UUID UNIQUE NOT NULL REFERENCES deals(deal_id),
    contract_name VARCHAR(255) NOT NULL,
    contract_value DECIMAL(15,2) CHECK (contract_value >= 0),
    signed_date DATE,
    start_date DATE,
    end_date DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- =============================================================================
-- CUSTOMER SUCCESS TABLES
-- =============================================================================

CREATE TABLE onboardings (
    onboarding_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    account_id UUID UNIQUE NOT NULL REFERENCES accounts(account_id),
    onboarding_progress DECIMAL(5,2) CHECK (onboarding_progress >= 0 AND onboarding_progress <= 100),
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ
);

CREATE TABLE health_scores (
    health_score_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    account_id UUID UNIQUE NOT NULL REFERENCES accounts(account_id),
    health_score_value DECIMAL(5,2) CHECK (health_score_value >= 0 AND health_score_value <= 100),
    churn_risk_score DECIMAL(5,2) CHECK (churn_risk_score >= 0 AND churn_risk_score <= 100),
    calculated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE renewals (
    renewal_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    account_id UUID NOT NULL REFERENCES accounts(account_id),
    renewal_date DATE NOT NULL,
    contract_value DECIMAL(15,2) CHECK (contract_value >= 0),
    status VARCHAR(50),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE support_tickets (
    ticket_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    account_id UUID NOT NULL REFERENCES accounts(account_id),
    contact_id UUID REFERENCES contacts(contact_id),
    ticket_status ticket_status_enum DEFAULT 'open',
    subject VARCHAR(500),
    description TEXT,
    priority VARCHAR(50),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved_at TIMESTAMPTZ
);

CREATE INDEX idx_support_tickets_tenant ON support_tickets(tenant_id);
CREATE INDEX idx_support_tickets_account ON support_tickets(account_id);
CREATE INDEX idx_support_tickets_status ON support_tickets(ticket_status);

CREATE TABLE surveys (
    survey_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    survey_type VARCHAR(50), -- nps, csat
    account_id UUID REFERENCES accounts(account_id),
    contact_id UUID REFERENCES contacts(contact_id),
    nps_score INTEGER CHECK (nps_score >= -100 AND nps_score <= 100),
    csat_score DECIMAL(3,2) CHECK (csat_score >= 0 AND csat_score <= 5),
    feedback TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- =============================================================================
-- DATA MANAGEMENT TABLES
-- =============================================================================

-- System registry of external source systems + field mapping metadata (Token Resolution Tier 1)
CREATE TABLE sys_source_systems (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    system_code VARCHAR(30) UNIQUE NOT NULL, -- hubspot, salesforce, apollo, csv, web_scrape, pipedrive
    display_name VARCHAR(200),
    api_base_url TEXT, -- e.g. https://api.hubapi.com
    auth_method VARCHAR(20), -- oauth2, api_key, bearer_token
    entity_types_json JSONB, -- e.g. ["company","contact","deal","note","task"]
    token_field_map_json JSONB, -- e.g. {"company":"hs_object_id","contact":"vid"}
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_sys_source_systems_code ON sys_source_systems(system_code);
CREATE INDEX idx_sys_source_systems_active ON sys_source_systems(is_active);

CREATE TABLE sys_schema_field_map (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    source_system_id UUID NOT NULL REFERENCES sys_source_systems(id),
    source_entity_type VARCHAR(40) NOT NULL, -- company, contact, deal, note, task
    source_field_name VARCHAR(200) NOT NULL, -- e.g. hs_company_name, associatedcompanyid
    target_table VARCHAR(60) NOT NULL, -- accounts, contacts, deals, activities
    target_field_name VARCHAR(100) NOT NULL, -- e.g. account_name, account_id
    field_type VARCHAR(20) NOT NULL, -- direct, token_self, token_ref, transform
    ref_entity_type VARCHAR(40), -- only when field_type = token_ref
    transform_rule VARCHAR(100), -- only when field_type = transform
    is_required BOOLEAN DEFAULT FALSE,
    default_value TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (field_type IN ('direct', 'token_self', 'token_ref', 'transform')),
    CHECK (
        (field_type <> 'token_ref' OR ref_entity_type IS NOT NULL)
        AND (field_type <> 'transform' OR transform_rule IS NOT NULL)
    ),
    UNIQUE (source_system_id, source_entity_type, source_field_name, target_table, target_field_name)
);

CREATE INDEX idx_sys_schema_field_map_source
    ON sys_schema_field_map(source_system_id, source_entity_type, source_field_name);
CREATE INDEX idx_sys_schema_field_map_target
    ON sys_schema_field_map(target_table, target_field_name);

-- Ingestion batches for auditability/retry (Token Resolution Tier 3)
CREATE TABLE etl_ingestion_jobs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    source_system_id UUID NOT NULL REFERENCES sys_source_systems(id),
    job_type VARCHAR(30) NOT NULL, -- full_sync, incremental, manual_import
    entity_type VARCHAR(40) NOT NULL, -- company, contact, deal, note, task
    status VARCHAR(20) NOT NULL, -- queued, running, completed, failed, partial
    total_records INTEGER,
    records_created INTEGER DEFAULT 0,
    records_updated INTEGER DEFAULT 0,
    records_skipped INTEGER DEFAULT 0,
    records_unresolved INTEGER DEFAULT 0,
    error_log_json JSONB,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    triggered_by_user_id UUID REFERENCES users(user_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (job_type IN ('full_sync', 'incremental', 'manual_import')),
    CHECK (status IN ('queued', 'running', 'completed', 'failed', 'partial'))
);

CREATE INDEX idx_etl_ingestion_jobs_tenant ON etl_ingestion_jobs(tenant_id);
CREATE INDEX idx_etl_ingestion_jobs_source ON etl_ingestion_jobs(source_system_id, entity_type);
CREATE INDEX idx_etl_ingestion_jobs_status ON etl_ingestion_jobs(status);
CREATE INDEX idx_etl_ingestion_jobs_started ON etl_ingestion_jobs(started_at DESC);

-- Token resolution core table (Token Resolution Tier 2)
CREATE TABLE etl_token_map (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    source_system_id UUID NOT NULL REFERENCES sys_source_systems(id),
    source_entity_type VARCHAR(40) NOT NULL, -- company, contact, deal, note, task
    source_token VARCHAR(500) NOT NULL, -- opaque source ID/token
    internal_entity_type VARCHAR(40) NOT NULL, -- account, contact, deal, activity
    internal_entity_id UUID NOT NULL,
    ingestion_job_id UUID REFERENCES etl_ingestion_jobs(id),
    resolved_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, source_system_id, source_entity_type, source_token)
);

CREATE INDEX idx_etl_token_map_lookup
    ON etl_token_map(tenant_id, source_system_id, source_entity_type, source_token);

CREATE INDEX idx_etl_token_map_internal
    ON etl_token_map(tenant_id, internal_entity_type, internal_entity_id);

-- Unresolved token queue for retries/manual review (Token Resolution Tier 4)
CREATE TABLE etl_unresolved_tokens (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    ingestion_job_id UUID NOT NULL REFERENCES etl_ingestion_jobs(id) ON DELETE CASCADE,
    source_system_id UUID NOT NULL REFERENCES sys_source_systems(id),
    source_entity_type VARCHAR(40) NOT NULL, -- entity being ingested (e.g. contact)
    source_token VARCHAR(500) NOT NULL, -- token of entity being ingested
    unresolved_field VARCHAR(200) NOT NULL, -- e.g. associatedcompanyid
    unresolved_token_value VARCHAR(500) NOT NULL, -- token value not found in etl_token_map
    expected_entity_type VARCHAR(40) NOT NULL, -- referent entity type (e.g. company)
    status VARCHAR(20) NOT NULL DEFAULT 'pending', -- pending, resolved, orphaned, manual_review
    retry_count INTEGER NOT NULL DEFAULT 0,
    resolved_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (status IN ('pending', 'resolved', 'orphaned', 'manual_review')),
    CHECK (retry_count >= 0)
);

CREATE INDEX idx_etl_unresolved_tokens_status
    ON etl_unresolved_tokens(tenant_id, status, expected_entity_type);
CREATE INDEX idx_etl_unresolved_tokens_job
    ON etl_unresolved_tokens(ingestion_job_id);
CREATE INDEX idx_etl_unresolved_tokens_lookup
    ON etl_unresolved_tokens(tenant_id, source_system_id, expected_entity_type, unresolved_token_value);

-- Hot cache of recently-used token lookups (Token Resolution Tier 5)
CREATE TABLE cache_token_lookup (
    lookup_key VARCHAR(600) PRIMARY KEY, -- {system_code}:{entity_type}:{token}
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    internal_entity_id UUID NOT NULL,
    internal_entity_type VARCHAR(40) NOT NULL,
    last_accessed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_cache_token_lookup_tenant_accessed
    ON cache_token_lookup(tenant_id, last_accessed_at DESC);

CREATE TABLE data_ingestions (
    ingestion_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    ingestion_type VARCHAR(100), -- csv_import, api_sync, web_scrape
    source_name VARCHAR(255),
    records_ingested INTEGER DEFAULT 0,
    status VARCHAR(50),
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ
);

-- Source token mappings & schema field maps (supports CQ9–CQ12)
CREATE TABLE source_token_mappings (
    mapping_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    ingestion_id UUID REFERENCES data_ingestions(ingestion_id),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    source_system_code VARCHAR(50) NOT NULL, -- hubspot, salesforce, etc.
    source_entity_type VARCHAR(50) NOT NULL, -- company, contact, deal, etc.
    source_token TEXT NOT NULL,
    internal_entity_type VARCHAR(50) NOT NULL, -- account, contact, etc.
    internal_entity_id UUID,
    unresolved_reason TEXT,
    resolved_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, source_system_code, source_entity_type, source_token)
);

CREATE INDEX idx_source_token_mappings_lookup
    ON source_token_mappings(tenant_id, source_system_code, source_entity_type, source_token);

CREATE INDEX idx_source_token_mappings_unresolved_contacts
    ON source_token_mappings(tenant_id, source_system_code, source_entity_type)
    WHERE internal_entity_id IS NULL AND source_entity_type = 'contact';

CREATE TABLE schema_field_maps (
    field_map_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    ingestion_id UUID REFERENCES data_ingestions(ingestion_id),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    source_system_code VARCHAR(50) NOT NULL,
    source_entity_type VARCHAR(50) NOT NULL,
    source_field_name TEXT NOT NULL,
    target_entity_type VARCHAR(50) NOT NULL,
    target_field_name TEXT NOT NULL,
    transform_rule TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, source_system_code, source_entity_type, source_field_name, target_entity_type, target_field_name)
);

CREATE INDEX idx_schema_field_maps_source
    ON schema_field_maps(tenant_id, source_system_code, source_entity_type, source_field_name);

-- Duplicate/merge candidates with ingestion lineage (CQ12)
CREATE TABLE merge_candidates (
    merge_candidate_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    ingestion_id UUID REFERENCES data_ingestions(ingestion_id),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    entity_type VARCHAR(50) NOT NULL, -- account, contact, deal, etc.
    entity_id_a UUID NOT NULL,
    entity_id_b UUID NOT NULL,
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    detection_reason TEXT,
    CHECK (entity_id_a <> entity_id_b)
);

CREATE INDEX idx_merge_candidates_ingestion
    ON merge_candidates(tenant_id, ingestion_id, entity_type, detected_at DESC);

CREATE TABLE enrichment_records (
    enrichment_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    entity_type VARCHAR(100), -- account, contact
    entity_id UUID NOT NULL,
    enrichment_source VARCHAR(255),
    enriched_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE data_quality_rules (
    rule_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    rule_name VARCHAR(255) NOT NULL,
    rule_type VARCHAR(50), -- dedup, enrichment, pruning, verification
    cadence VARCHAR(50), -- daily, weekly, monthly, quarterly
    target_entity_type VARCHAR(100),
    condition_expr TEXT,
    action_on_fail VARCHAR(100),
    last_run_at TIMESTAMPTZ,
    last_run_result VARCHAR(50),
    records_affected INTEGER DEFAULT 0
);

-- =============================================================================
-- POLICY ENFORCEMENT (Operational enforcement layer)
-- =============================================================================

CREATE TABLE policy_enforcement_config (
    constraint_id TEXT PRIMARY KEY,
    constraint_category TEXT NOT NULL, -- cardinality | range | mece | temporal | logical_dependency | disjointness | pattern | multi_tenant | referential_integrity | enumeration
    enforcement_layer TEXT NOT NULL, -- pre_write | post_write | async_validation | human_review
    severity TEXT NOT NULL, -- critical | high | medium | low
    blocking BOOLEAN NOT NULL DEFAULT TRUE,
    validation_function TEXT NOT NULL, -- SQL function name
    error_message_template TEXT,
    remediation_strategy TEXT, -- auto_fix | queue_for_review | alert_owner | block
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (constraint_category IN (
        'cardinality', 'range', 'mece', 'temporal', 'logical_dependency', 'disjointness',
        'pattern', 'multi_tenant', 'referential_integrity', 'enumeration'
    )),
    CHECK (enforcement_layer IN ('pre_write', 'post_write', 'async_validation', 'human_review')),
    CHECK (severity IN ('critical', 'high', 'medium', 'low')),
    CHECK (remediation_strategy IS NULL OR remediation_strategy IN ('auto_fix', 'queue_for_review', 'alert_owner', 'block'))
);

CREATE INDEX idx_enforcement_layer ON policy_enforcement_config(enforcement_layer, enabled);
CREATE INDEX idx_severity ON policy_enforcement_config(severity, blocking);

CREATE TABLE policy_violation_log (
    violation_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    agent_workflow_id UUID,
    agent_confidence NUMERIC(3,2),
    constraint_id TEXT REFERENCES policy_enforcement_config(constraint_id),
    entity_type TEXT NOT NULL, -- account | contact | lead | deal | ...
    entity_id UUID NOT NULL,
    violation_description TEXT,
    severity TEXT NOT NULL,
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    remediation_status TEXT NOT NULL DEFAULT 'pending', -- pending | auto_fixed | queued_for_review | resolved | dismissed
    remediation_action_json JSONB,
    assigned_to_user_id UUID REFERENCES users(user_id),
    resolved_at TIMESTAMPTZ,
    resolved_by_user_id UUID REFERENCES users(user_id),
    resolution_notes TEXT,
    CHECK (severity IN ('critical', 'high', 'medium', 'low')),
    CHECK (remediation_status IN ('pending', 'auto_fixed', 'queued_for_review', 'resolved', 'dismissed'))
);

CREATE INDEX idx_violation_status ON policy_violation_log(remediation_status, severity, detected_at DESC);
CREATE INDEX idx_violation_tenant ON policy_violation_log(tenant_id, remediation_status);
CREATE INDEX idx_violation_entity ON policy_violation_log(entity_type, entity_id);
CREATE INDEX idx_violation_constraint ON policy_violation_log(constraint_id, tenant_id, detected_at DESC);
CREATE INDEX idx_violation_agent_workflow ON policy_violation_log(agent_workflow_id, detected_at DESC);

CREATE TABLE policy_review_queue (
    review_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    violation_id UUID REFERENCES policy_violation_log(violation_id) ON DELETE CASCADE,
    entity_type TEXT NOT NULL,
    entity_id UUID NOT NULL,
    property_name TEXT,
    proposed_value_json JSONB,
    current_value_json JSONB,
    violation_reason TEXT,
    agent_confidence NUMERIC(3,2),
    provenance JSONB,
    assigned_to_user_id UUID REFERENCES users(user_id),
    assigned_at TIMESTAMPTZ DEFAULT NOW(),
    priority TEXT NOT NULL DEFAULT 'medium', -- critical | high | medium | low
    review_status TEXT NOT NULL DEFAULT 'pending', -- pending | approved | rejected | modified
    reviewed_at TIMESTAMPTZ,
    reviewed_by_user_id UUID REFERENCES users(user_id),
    review_decision JSONB,
    escalated_to_user_id UUID REFERENCES users(user_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (priority IN ('critical', 'high', 'medium', 'low')),
    CHECK (review_status IN ('pending', 'approved', 'rejected', 'modified'))
);

CREATE INDEX idx_review_status ON policy_review_queue(review_status, priority, assigned_at DESC);
CREATE INDEX idx_review_assigned ON policy_review_queue(assigned_to_user_id, review_status);

-- Default enforcement strategies by constraint category (Decision tree input)
CREATE TABLE policy_strategy_defaults (
    constraint_category TEXT PRIMARY KEY,
    enforcement_layer TEXT NOT NULL,
    severity TEXT NOT NULL,
    blocking BOOLEAN NOT NULL,
    remediation_strategy TEXT NOT NULL,
    expensive_cutoff_ms INTEGER NOT NULL DEFAULT 50,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (constraint_category IN (
        'cardinality', 'range', 'mece', 'temporal', 'logical_dependency', 'disjointness',
        'pattern', 'multi_tenant', 'referential_integrity', 'enumeration', 'custom_owl_rules'
    )),
    CHECK (enforcement_layer IN ('pre_write', 'post_write', 'async_validation', 'human_review')),
    CHECK (severity IN ('critical', 'high', 'medium', 'low')),
    CHECK (remediation_strategy IN ('auto_fix', 'queue_for_review', 'alert_owner', 'block')),
    CHECK (expensive_cutoff_ms >= 0)
);

CREATE INDEX idx_policy_strategy_layer ON policy_strategy_defaults(enforcement_layer);
CREATE INDEX idx_policy_strategy_severity ON policy_strategy_defaults(severity, blocking);

-- Validation result cache (Performance optimization: 24h cache for expensive/immutable checks)
CREATE TABLE policy_validation_result_cache (
    cache_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    constraint_id TEXT REFERENCES policy_enforcement_config(constraint_id),
    entity_type TEXT NOT NULL,
    entity_id UUID NOT NULL,
    is_valid BOOLEAN NOT NULL,
    validated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NOT NULL,
    details_json JSONB,
    UNIQUE (tenant_id, constraint_id, entity_type, entity_id)
);

CREATE INDEX idx_policy_validation_cache_expiry
    ON policy_validation_result_cache(expires_at);
CREATE INDEX idx_policy_validation_cache_lookup
    ON policy_validation_result_cache(tenant_id, constraint_id, entity_type, entity_id);

-- Policy change audit trail (Change control)
CREATE TABLE policy_enforcement_audit (
    audit_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    constraint_id TEXT REFERENCES policy_enforcement_config(constraint_id),
    change_type TEXT NOT NULL, -- created | updated | disabled | deleted
    changed_fields_json JSONB, -- {old: {...}, new: {...}}
    changed_by_user_id UUID REFERENCES users(user_id),
    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    reason TEXT,
    CHECK (change_type IN ('created', 'updated', 'disabled', 'deleted'))
);

CREATE INDEX idx_policy_audit_time ON policy_enforcement_audit(changed_at DESC);
CREATE INDEX idx_policy_audit_constraint ON policy_enforcement_audit(constraint_id, changed_at DESC);

-- Gate/policy rejections for agent/runtime metrics (Integration with gate system)
CREATE TABLE gate_rejection_log (
    rejection_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    agent_workflow_id UUID,
    violation_id UUID REFERENCES policy_violation_log(violation_id) ON DELETE SET NULL,
    rejection_type VARCHAR(20) NOT NULL, -- policy | gate
    rejection_reason TEXT,
    rejected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    context_json JSONB,
    CHECK (rejection_type IN ('policy', 'gate'))
);

CREATE INDEX idx_gate_rejection_log_time ON gate_rejection_log(rejected_at DESC);
CREATE INDEX idx_gate_rejection_log_agent ON gate_rejection_log(agent_workflow_id, rejected_at DESC);
CREATE INDEX idx_gate_rejection_log_type ON gate_rejection_log(rejection_type, rejected_at DESC);
CREATE INDEX idx_gate_rejection_log_tenant_type_time ON gate_rejection_log(tenant_id, rejection_type, rejected_at DESC);

CREATE TABLE vector_stores (
    vector_store_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    store_name VARCHAR(255) NOT NULL,
    provider VARCHAR(100), -- pinecone, pgvector, qdrant, weaviate
    index_name VARCHAR(255),
    dimensions INTEGER CHECK (dimensions >= 1),
    distance_metric VARCHAR(50), -- cosine, euclidean, dot_product
    total_embeddings INTEGER DEFAULT 0,
    last_synced_at TIMESTAMPTZ
);

CREATE TABLE vector_embeddings (
    embedding_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    vector_store_id UUID NOT NULL REFERENCES vector_stores(vector_store_id),
    embedding_model VARCHAR(255),
    embedding_dimension INTEGER,
    source_text TEXT,
    source_entity_type VARCHAR(100),
    source_entity_id UUID,
    embedding_vector vector, -- pgvector type
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_refreshed_at TIMESTAMPTZ,
    is_stale BOOLEAN DEFAULT FALSE
);

CREATE INDEX idx_vector_embeddings_entity ON vector_embeddings(source_entity_type, source_entity_id);

-- =============================================================================
-- ENGAGEMENT TABLES
-- =============================================================================

CREATE TABLE engagement_events (
    event_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    contact_id UUID REFERENCES contacts(contact_id),
    event_type VARCHAR(100), -- email_open, email_click, email_reply, page_visit, form_submission
    campaign_id UUID REFERENCES campaigns(campaign_id),
    event_timestamp TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata JSONB
);

CREATE INDEX idx_engagement_events_tenant ON engagement_events(tenant_id);
CREATE INDEX idx_engagement_events_contact ON engagement_events(contact_id);
CREATE INDEX idx_engagement_events_timestamp ON engagement_events(event_timestamp DESC);

CREATE TABLE lead_scores (
    lead_score_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    lead_id UUID UNIQUE NOT NULL REFERENCES leads(lead_id),
    score_value INTEGER CHECK (score_value >= 0 AND score_value <= 100),
    calculated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE attribution_touches (
    touch_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    lead_id UUID NOT NULL REFERENCES leads(lead_id),
    campaign_id UUID REFERENCES campaigns(campaign_id),
    touch_type VARCHAR(100),
    touch_timestamp TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE deal_attributions (
    deal_attribution_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    deal_id UUID NOT NULL REFERENCES deals(deal_id),
    campaign_id UUID NOT NULL REFERENCES campaigns(campaign_id),
    attribution_model VARCHAR(50) NOT NULL, -- first_touch, last_touch, linear, w_shaped, time_decay
    attribution_weight DECIMAL(5,4) CHECK (attribution_weight >= 0 AND attribution_weight <= 1),
    attributed_revenue DECIMAL(15,2),
    touch_timestamp TIMESTAMPTZ NOT NULL,
    touch_type VARCHAR(100), -- email_open, email_click, form_submit, meeting_booked, etc.
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_deal_attributions_deal ON deal_attributions(deal_id);
CREATE INDEX idx_deal_attributions_campaign ON deal_attributions(campaign_id);
CREATE INDEX idx_deal_attributions_model ON deal_attributions(attribution_model);

-- =============================================================================
-- AI AGENT TABLES
-- =============================================================================

CREATE TABLE agent_workflows (
    agent_workflow_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    agent_name VARCHAR(255) NOT NULL,
    agent_type VARCHAR(100), -- ingestion, enrichment, scoring, campaign_orchestration, etc.
    agent_version VARCHAR(50),
    agent_description TEXT,
    trigger_type VARCHAR(50),
    trigger_config_json JSONB,
    input_schema_json JSONB,
    output_schema_json JSONB,
    operates_on_entities VARCHAR(500),
    llm_model VARCHAR(100),
    max_token_budget INTEGER CHECK (max_token_budget >= 0),
    timeout_seconds INTEGER CHECK (timeout_seconds >= 0),
    retry_policy VARCHAR(50),
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_agent_workflows_tenant ON agent_workflows(tenant_id);
CREATE INDEX idx_agent_workflows_type ON agent_workflows(agent_type);

-- Add FKs that depend on agent_workflows (defined above). Wrapped for migration-friendliness.
DO $$
BEGIN
    ALTER TABLE policy_violation_log
        ADD CONSTRAINT fk_policy_violation_log_agent_workflow
        FOREIGN KEY (agent_workflow_id)
        REFERENCES agent_workflows(agent_workflow_id)
        ON DELETE SET NULL;
EXCEPTION
    WHEN duplicate_object THEN
        NULL;
END;
$$;

DO $$
BEGIN
    ALTER TABLE gate_rejection_log
        ADD CONSTRAINT fk_gate_rejection_log_agent_workflow
        FOREIGN KEY (agent_workflow_id)
        REFERENCES agent_workflows(agent_workflow_id)
        ON DELETE SET NULL;
EXCEPTION
    WHEN duplicate_object THEN
        NULL;
END;
$$;

CREATE TABLE agent_actions (
    agent_action_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    agent_workflow_id UUID NOT NULL REFERENCES agent_workflows(agent_workflow_id),
    action_name VARCHAR(255) NOT NULL,
    action_type VARCHAR(100), -- read, write, transform, reason, notify, orchestrate
    target_entity_type VARCHAR(100),
    target_entity_id UUID,
    input_json JSONB,
    output_json JSONB,
    status_value agent_action_status_enum DEFAULT 'queued',
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    error_message TEXT,
    token_usage INTEGER CHECK (token_usage >= 0),
    cost_usd DECIMAL(10,4) CHECK (cost_usd >= 0)
);

CREATE INDEX idx_agent_actions_workflow ON agent_actions(agent_workflow_id);
CREATE INDEX idx_agent_actions_status ON agent_actions(status_value);
CREATE INDEX idx_agent_actions_started ON agent_actions(started_at DESC);

CREATE TABLE agent_triggers (
    agent_trigger_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    agent_workflow_id UUID NOT NULL REFERENCES agent_workflows(agent_workflow_id),
    trigger_name VARCHAR(255) NOT NULL,
    trigger_source VARCHAR(100),
    trigger_condition TEXT,
    last_fired_at TIMESTAMPTZ,
    fire_count INTEGER DEFAULT 0 CHECK (fire_count >= 0),
    is_enabled BOOLEAN DEFAULT TRUE
);

-- =============================================================================
-- MESSAGING TABLES
-- =============================================================================

CREATE TABLE linkedin_messages (
    linkedin_message_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    contact_id UUID NOT NULL REFERENCES contacts(contact_id),
    linkedin_msg_type VARCHAR(100), -- connection_request, inmail, message, comment
    linkedin_profile_url TEXT,
    message_body TEXT,
    sent_at TIMESTAMPTZ,
    delivered_at TIMESTAMPTZ,
    read_at TIMESTAMPTZ,
    replied_at TIMESTAMPTZ,
    campaign_step_ref UUID
);

CREATE INDEX idx_linkedin_messages_contact ON linkedin_messages(contact_id);

CREATE TABLE whatsapp_messages (
    whatsapp_message_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    contact_id UUID NOT NULL REFERENCES contacts(contact_id),
    whatsapp_msg_type VARCHAR(100), -- template, session, interactive, media
    whatsapp_phone_number VARCHAR(50),
    template_name VARCHAR(255),
    message_body TEXT,
    sent_at TIMESTAMPTZ,
    delivered_at TIMESTAMPTZ,
    read_at TIMESTAMPTZ,
    replied_at TIMESTAMPTZ,
    media_url TEXT,
    campaign_step_ref UUID
);

CREATE INDEX idx_whatsapp_messages_contact ON whatsapp_messages(contact_id);

CREATE TABLE communication_timeline_entries (
    timeline_entry_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    contact_id UUID NOT NULL REFERENCES contacts(contact_id),
    entry_channel VARCHAR(50), -- email, linkedin, whatsapp, sms, call, meeting
    entry_direction VARCHAR(50), -- inbound, outbound
    entry_subject VARCHAR(500),
    entry_summary TEXT,
    entry_timestamp TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    sentiment_score DECIMAL(3,2) CHECK (sentiment_score >= -1.0 AND sentiment_score <= 1.0),
    is_auto_generated BOOLEAN DEFAULT FALSE
);

CREATE INDEX idx_communication_timeline_contact ON communication_timeline_entries(contact_id);
CREATE INDEX idx_communication_timeline_timestamp ON communication_timeline_entries(entry_timestamp DESC);

-- =============================================================================
-- EVENT & REFERRAL TABLES
-- =============================================================================

CREATE TABLE webinars (
    webinar_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    campaign_id UUID REFERENCES campaigns(campaign_id),
    webinar_title VARCHAR(500) NOT NULL,
    webinar_platform VARCHAR(100),
    scheduled_at TIMESTAMPTZ NOT NULL,
    duration_minutes INTEGER CHECK (duration_minutes >= 0),
    registration_count INTEGER DEFAULT 0 CHECK (registration_count >= 0),
    attendee_count INTEGER DEFAULT 0 CHECK (attendee_count >= 0),
    recording_url TEXT,
    landing_page_url TEXT
);

CREATE TABLE trade_shows (
    trade_show_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    brand_id UUID NOT NULL REFERENCES brands(brand_id),
    show_name VARCHAR(255) NOT NULL,
    show_location VARCHAR(255),
    start_date DATE,
    end_date DATE,
    booth_number VARCHAR(50),
    leads_collected INTEGER DEFAULT 0 CHECK (leads_collected >= 0),
    total_cost DECIMAL(15,2) CHECK (total_cost >= 0)
);

CREATE TABLE referral_programs (
    referral_program_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    brand_id UUID NOT NULL REFERENCES brands(brand_id),
    program_name VARCHAR(255) NOT NULL,
    program_type VARCHAR(100), -- customer_referral, partner_affiliate, internal
    reward_type VARCHAR(100),
    reward_value DECIMAL(15,2) CHECK (reward_value >= 0),
    total_referrals INTEGER DEFAULT 0 CHECK (total_referrals >= 0),
    converted_referrals INTEGER DEFAULT 0 CHECK (converted_referrals >= 0),
    program_start_date DATE,
    program_end_date DATE,
    is_active BOOLEAN DEFAULT TRUE
);

-- =============================================================================
-- COMPLIANCE & GOVERNANCE TABLES
-- =============================================================================

CREATE TABLE consent_records (
    consent_record_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    contact_id UUID NOT NULL REFERENCES contacts(contact_id),
    consent_type VARCHAR(100),
    consent_status consent_status_enum DEFAULT 'pending',
    consent_given BOOLEAN DEFAULT FALSE,
    consent_date TIMESTAMPTZ,
    consent_expiry TIMESTAMPTZ,
    jurisdiction_id UUID REFERENCES compliance_jurisdictions(jurisdiction_id)
);

CREATE INDEX idx_consent_records_contact ON consent_records(contact_id);

CREATE TABLE compliance_jurisdictions (
    jurisdiction_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    jurisdiction_name VARCHAR(255) NOT NULL,
    jurisdiction_code VARCHAR(50) NOT NULL UNIQUE,
    description TEXT
);

CREATE TABLE audit_entries (
    audit_entry_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    entity_type VARCHAR(100),
    entity_id UUID,
    audit_action VARCHAR(100),
    audit_user_id UUID REFERENCES users(user_id),
    audit_timestamp TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    audit_old_value TEXT,
    audit_new_value TEXT
);

CREATE INDEX idx_audit_entries_entity ON audit_entries(entity_type, entity_id);
CREATE INDEX idx_audit_entries_timestamp ON audit_entries(audit_timestamp DESC);

-- =============================================================================
-- DOMAIN MANAGEMENT TABLES
-- =============================================================================

CREATE TABLE email_domains (
    email_domain_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    domain_name VARCHAR(255) NOT NULL,
    deliverability_score DECIMAL(5,2) CHECK (deliverability_score >= 0 AND deliverability_score <= 100),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX ux_email_domains_tenant_domain ON email_domains(tenant_id, domain_name);

CREATE TABLE warmup_schedules (
    warmup_schedule_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    email_domain_id UUID NOT NULL REFERENCES email_domains(email_domain_id),
    schedule_config JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- =============================================================================
-- IMPACT & PROCESS MODEL TABLES
-- =============================================================================

CREATE TABLE impact_metrics (
    impact_metric_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    campaign_id UUID REFERENCES campaigns(campaign_id),
    deal_id UUID REFERENCES deals(deal_id),
    agent_workflow_id UUID REFERENCES agent_workflows(agent_workflow_id),
    metric_name VARCHAR(255) NOT NULL,
    metric_category VARCHAR(100),
    metric_value DECIMAL(15,2),
    metric_unit VARCHAR(50),
    baseline_value DECIMAL(15,2),
    target_value DECIMAL(15,2),
    measurement_period VARCHAR(50),
    measured_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_impact_metrics_campaign ON impact_metrics(campaign_id);
CREATE INDEX idx_impact_metrics_deal ON impact_metrics(deal_id);

CREATE TABLE financial_outcomes (
    financial_outcome_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    impact_metric_id UUID NOT NULL REFERENCES impact_metrics(impact_metric_id),
    outcome_type VARCHAR(100) NOT NULL, -- revenue_generated, cost_reduced, etc.
    outcome_value DECIMAL(15,2) NOT NULL,
    outcome_unit VARCHAR(50),
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_financial_outcomes_impact_metric ON financial_outcomes(impact_metric_id);

CREATE TABLE non_financial_outcomes (
    non_financial_outcome_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    impact_metric_id UUID NOT NULL REFERENCES impact_metrics(impact_metric_id),
    outcome_type VARCHAR(100) NOT NULL,
    outcome_value DECIMAL(15,2),
    outcome_unit VARCHAR(50),
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_non_financial_outcomes_impact_metric ON non_financial_outcomes(impact_metric_id);

CREATE TABLE playbook_stages (
    playbook_stage_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    stage_name VARCHAR(255) NOT NULL,
    stage_code VARCHAR(100) NOT NULL,
    stage_order INTEGER CHECK (stage_order >= 1),
    description TEXT,
    is_repeatable BOOLEAN DEFAULT FALSE,
    avg_duration_days INTEGER CHECK (avg_duration_days >= 0),
    owner_role VARCHAR(100)
);

CREATE TABLE stage_transitions (
    stage_transition_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    from_stage_id UUID NOT NULL REFERENCES playbook_stages(playbook_stage_id),
    to_stage_id UUID NOT NULL REFERENCES playbook_stages(playbook_stage_id),
    transition_name VARCHAR(255),
    transition_type VARCHAR(50),
    condition_expr TEXT,
    is_automatic BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- =============================================================================
-- PLAYBOOK EXECUTION TRACKING (Gap 5)
-- =============================================================================

CREATE TABLE playbook_executions (
    execution_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    account_id UUID REFERENCES accounts(account_id),
    deal_id UUID REFERENCES deals(deal_id),
    status VARCHAR(50) NOT NULL DEFAULT 'active', -- active, completed, canceled
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,
    current_stage_id UUID REFERENCES playbook_stages(playbook_stage_id),
    created_by_user_id UUID REFERENCES users(user_id),
    completed_by_user_id UUID REFERENCES users(user_id),
    metadata JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (status IN ('active', 'completed', 'canceled'))
);

CREATE INDEX idx_playbook_executions_deal ON playbook_executions(deal_id);
CREATE INDEX idx_playbook_executions_account ON playbook_executions(account_id);
CREATE INDEX idx_playbook_executions_stage ON playbook_executions(current_stage_id);
CREATE INDEX idx_playbook_executions_started ON playbook_executions(started_at DESC);
CREATE INDEX idx_playbook_executions_completed ON playbook_executions(completed_at DESC);

CREATE UNIQUE INDEX ux_playbook_executions_active_deal
    ON playbook_executions(deal_id)
    WHERE status = 'active' AND deal_id IS NOT NULL;

CREATE TABLE playbook_stage_executions (
    stage_execution_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    execution_id UUID NOT NULL REFERENCES playbook_executions(execution_id) ON DELETE CASCADE,
    playbook_stage_id UUID NOT NULL REFERENCES playbook_stages(playbook_stage_id),
    status VARCHAR(50) NOT NULL DEFAULT 'active', -- active, completed, canceled
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,
    duration_seconds INTEGER CHECK (duration_seconds >= 0),
    started_by_user_id UUID REFERENCES users(user_id),
    completed_by_user_id UUID REFERENCES users(user_id),
    notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (status IN ('active', 'completed', 'canceled'))
);

CREATE INDEX idx_playbook_stage_exec_execution ON playbook_stage_executions(execution_id);
CREATE INDEX idx_playbook_stage_exec_stage ON playbook_stage_executions(playbook_stage_id);
CREATE INDEX idx_playbook_stage_exec_started ON playbook_stage_executions(started_at DESC);
CREATE INDEX idx_playbook_stage_exec_completed ON playbook_stage_executions(completed_at DESC);

CREATE UNIQUE INDEX ux_playbook_stage_exec_active_per_execution
    ON playbook_stage_executions(execution_id)
    WHERE status = 'active';

CREATE TABLE playbook_tasks (
    task_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    playbook_stage_id UUID NOT NULL REFERENCES playbook_stages(playbook_stage_id),
    task_name VARCHAR(255) NOT NULL,
    task_code VARCHAR(100),
    description TEXT,
    is_required BOOLEAN NOT NULL DEFAULT TRUE,
    sla_hours INTEGER CHECK (sla_hours >= 0),
    sort_order INTEGER CHECK (sort_order >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, playbook_stage_id, task_code)
);

CREATE INDEX idx_playbook_tasks_stage ON playbook_tasks(playbook_stage_id);

CREATE TABLE playbook_task_executions (
    task_execution_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    stage_execution_id UUID NOT NULL REFERENCES playbook_stage_executions(stage_execution_id) ON DELETE CASCADE,
    task_id UUID REFERENCES playbook_tasks(task_id),
    status VARCHAR(50) NOT NULL DEFAULT 'pending', -- pending, active, completed, skipped, canceled, failed
    assigned_user_id UUID REFERENCES users(user_id),
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    duration_seconds INTEGER CHECK (duration_seconds >= 0),
    notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (status IN ('pending', 'active', 'completed', 'skipped', 'canceled', 'failed'))
);

CREATE INDEX idx_playbook_task_exec_stage ON playbook_task_executions(stage_execution_id);
CREATE INDEX idx_playbook_task_exec_assignee ON playbook_task_executions(assigned_user_id);
CREATE INDEX idx_playbook_task_exec_started ON playbook_task_executions(started_at DESC);
CREATE INDEX idx_playbook_task_exec_completed ON playbook_task_executions(completed_at DESC);

CREATE TABLE feedback_signals (
    feedback_signal_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    playbook_stage_id UUID REFERENCES playbook_stages(playbook_stage_id),
    signal_type VARCHAR(50), -- performance, content, market
    signal_source VARCHAR(255),
    signal_severity VARCHAR(50),
    signal_message TEXT,
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_acted_upon BOOLEAN DEFAULT FALSE
);

-- =============================================================================
-- CUSTOMER INTERACTION TABLES
-- =============================================================================

CREATE TABLE customer_meeting_notes (
    meeting_note_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    account_id UUID REFERENCES accounts(account_id),
    contact_id UUID REFERENCES contacts(contact_id),
    deal_id UUID REFERENCES deals(deal_id),
    meeting_date TIMESTAMPTZ NOT NULL,
    meeting_type VARCHAR(100),
    attendees_json JSONB,
    summary_text TEXT,
    action_items_json JSONB,
    sentiment VARCHAR(50),
    next_steps TEXT
);

CREATE TABLE customer_recordings (
    recording_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    meeting_note_id UUID REFERENCES customer_meeting_notes(meeting_note_id),
    recording_type VARCHAR(50), -- audio, video, screen_share
    recording_url TEXT,
    duration_seconds INTEGER CHECK (duration_seconds >= 0),
    transcript_text TEXT,
    transcript_summary TEXT,
    recorded_at TIMESTAMPTZ NOT NULL,
    processing_status VARCHAR(50)
);

CREATE TABLE customer_feedback_captures (
    feedback_capture_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    account_id UUID REFERENCES accounts(account_id),
    contact_id UUID REFERENCES contacts(contact_id),
    feedback_type VARCHAR(100),
    feedback_source VARCHAR(100),
    feedback_text TEXT,
    urgency VARCHAR(50),
    captured_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_escalated BOOLEAN DEFAULT FALSE
);

-- =============================================================================
-- PRODUCT DEVELOPMENT TABLES
-- =============================================================================

CREATE TABLE feature_requirements (
    feature_requirement_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    product_id UUID REFERENCES products(product_id),
    module_id UUID REFERENCES modules(module_id),
    account_id UUID REFERENCES accounts(account_id),
    feature_name VARCHAR(255) NOT NULL,
    feature_description TEXT,
    priority VARCHAR(50),
    request_count INTEGER DEFAULT 1 CHECK (request_count >= 1),
    revenue_at_stake DECIMAL(15,2) CHECK (revenue_at_stake >= 0),
    target_release VARCHAR(100),
    status VARCHAR(50),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE backlog_items (
    backlog_item_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    feature_requirement_id UUID REFERENCES feature_requirements(feature_requirement_id),
    item_title VARCHAR(255) NOT NULL,
    item_type VARCHAR(50),
    estimated_effort VARCHAR(10),
    sprint_ref VARCHAR(100),
    assigned_team VARCHAR(100),
    status VARCHAR(50),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE product_insights (
    product_insight_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    insight_title VARCHAR(255) NOT NULL,
    insight_category VARCHAR(100),
    insight_body TEXT,
    data_source VARCHAR(255),
    confidence_score DECIMAL(5,2) CHECK (confidence_score >= 0 AND confidence_score <= 100),
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_validated BOOLEAN DEFAULT FALSE
);

-- =============================================================================
-- MULTIMODAL ENTITY TABLES
-- =============================================================================

CREATE TABLE multimodal_assets (
    multimodal_asset_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    asset_type VARCHAR(50), -- image, audio, video, document
    file_name VARCHAR(500),
    file_size BIGINT CHECK (file_size >= 0),
    mime_type VARCHAR(100),
    storage_url TEXT,
    storage_provider VARCHAR(100),
    duration_seconds INTEGER CHECK (duration_seconds >= 0),
    width INTEGER CHECK (width >= 0),
    height INTEGER CHECK (height >= 0),
    frame_rate DECIMAL(8,2),
    bit_rate INTEGER,
    page_count INTEGER,
    has_audio BOOLEAN,
    has_subtitles BOOLEAN,
    thumbnail_url TEXT,
    checksum VARCHAR(64),
    is_processed BOOLEAN DEFAULT FALSE,
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    processed_at TIMESTAMPTZ
);

CREATE INDEX idx_multimodal_assets_tenant ON multimodal_assets(tenant_id);
CREATE INDEX idx_multimodal_assets_type ON multimodal_assets(asset_type);

CREATE TABLE transcription_records (
    transcription_record_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    multimodal_asset_id UUID NOT NULL REFERENCES multimodal_assets(multimodal_asset_id),
    transcription_text TEXT,
    transcription_model VARCHAR(100),
    language_code VARCHAR(10),
    confidence_score DECIMAL(4,3) CHECK (confidence_score >= 0 AND confidence_score <= 1),
    speaker_count INTEGER CHECK (speaker_count >= 0),
    speaker_diarization_json JSONB,
    word_timestamps_json JSONB,
    sentiment_score DECIMAL(3,2) CHECK (sentiment_score >= -1.0 AND sentiment_score <= 1.0),
    key_topics_json JSONB,
    action_items_json JSONB,
    transcribed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE ocr_records (
    ocr_record_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    multimodal_asset_id UUID NOT NULL REFERENCES multimodal_assets(multimodal_asset_id),
    extracted_text TEXT,
    ocr_engine VARCHAR(100),
    language_code VARCHAR(10),
    confidence_score DECIMAL(4,3) CHECK (confidence_score >= 0 AND confidence_score <= 1),
    structured_data_json JSONB,
    bounding_boxes_json JSONB,
    page_number INTEGER,
    processed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE multimodal_embeddings (
    multimodal_embedding_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    multimodal_asset_id UUID NOT NULL REFERENCES multimodal_assets(multimodal_asset_id),
    embedding_type VARCHAR(100),
    embedding_model VARCHAR(100),
    embedding_dimension INTEGER,
    embedding_vector vector,
    vector_storage_ref VARCHAR(500),
    chunk_index INTEGER,
    timestamp_start DECIMAL(10,2),
    timestamp_end DECIMAL(10,2),
    similarity_threshold DECIMAL(4,3) CHECK (similarity_threshold >= 0 AND similarity_threshold <= 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_queried_at TIMESTAMPTZ
);

CREATE TABLE multimodal_annotations (
    multimodal_annotation_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    multimodal_asset_id UUID NOT NULL REFERENCES multimodal_assets(multimodal_asset_id),
    annotation_type VARCHAR(100),
    annotation_text TEXT,
    bbox_x INTEGER,
    bbox_y INTEGER,
    bbox_width INTEGER,
    bbox_height INTEGER,
    temporal_start DECIMAL(10,2),
    temporal_end DECIMAL(10,2),
    entity_type VARCHAR(100),
    entity_ref UUID,
    confidence_score DECIMAL(4,3) CHECK (confidence_score >= 0 AND confidence_score <= 1),
    annotator_type VARCHAR(50),
    annotated_by UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- =============================================================================
-- HUMAN-AI WORKLOAD TABLES
-- =============================================================================

CREATE TABLE raci_entries (
    raci_entry_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    function_ref VARCHAR(50),
    function_name VARCHAR(255),
    responsible_type VARCHAR(50),
    responsible_id UUID,
    accountable_id UUID,
    consulted_ids_json JSONB,
    informed_ids_json JSONB,
    human_pct DECIMAL(5,2) CHECK (human_pct >= 0 AND human_pct <= 100),
    ai_pct DECIMAL(5,2) CHECK (ai_pct >= 0 AND ai_pct <= 100),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE ai_workload_allocations (
    ai_workload_allocation_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    raci_entry_id UUID UNIQUE NOT NULL REFERENCES raci_entries(raci_entry_id),
    agent_type VARCHAR(100),
    estimated_tokens_per_run INTEGER CHECK (estimated_tokens_per_run >= 0),
    estimated_cost_per_run DECIMAL(10,4) CHECK (estimated_cost_per_run >= 0),
    automation_level VARCHAR(50),
    target_automation_level VARCHAR(50),
    timeline_to_target VARCHAR(100)
);

CREATE TABLE human_time_investments (
    human_time_investment_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    raci_entry_id UUID UNIQUE NOT NULL REFERENCES raci_entries(raci_entry_id),
    role_type VARCHAR(100),
    monthly_hours_estimate DECIMAL(8,2) CHECK (monthly_hours_estimate >= 0),
    month_ref VARCHAR(10),
    trend_direction VARCHAR(50),
    notes TEXT
);

-- =============================================================================
-- JUNCTION TABLES (Many-to-Many Relationships)
-- =============================================================================

CREATE TABLE campaign_segments (
    campaign_id UUID NOT NULL REFERENCES campaigns(campaign_id),
    segment_id UUID NOT NULL REFERENCES segments(segment_id),
    PRIMARY KEY (campaign_id, segment_id)
);

CREATE TABLE campaign_personas (
    campaign_id UUID NOT NULL REFERENCES campaigns(campaign_id),
    persona_id UUID NOT NULL REFERENCES personas(persona_id),
    PRIMARY KEY (campaign_id, persona_id)
);

CREATE TABLE campaign_channels (
    campaign_id UUID NOT NULL REFERENCES campaigns(campaign_id),
    channel_id UUID NOT NULL REFERENCES channels(channel_id),
    PRIMARY KEY (campaign_id, channel_id)
);

CREATE TABLE account_icps (
    account_id UUID NOT NULL REFERENCES accounts(account_id),
    icp_id UUID NOT NULL REFERENCES icps(icp_id),
    PRIMARY KEY (account_id, icp_id)
);

CREATE TABLE contact_personas (
    contact_id UUID NOT NULL REFERENCES contacts(contact_id),
    persona_id UUID NOT NULL REFERENCES personas(persona_id),
    PRIMARY KEY (contact_id, persona_id)
);

CREATE TABLE product_segments (
    product_id UUID NOT NULL REFERENCES products(product_id),
    segment_id UUID NOT NULL REFERENCES segments(segment_id),
    PRIMARY KEY (product_id, segment_id)
);

-- =============================================================================
-- UTILITY TABLES
-- =============================================================================

CREATE TABLE lead_lifecycle_stages (
    stage_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    stage_name VARCHAR(255) NOT NULL UNIQUE,
    stage_value lead_lifecycle_stage_enum NOT NULL,
    stage_order INTEGER NOT NULL
);

CREATE TABLE booking_links (
    booking_link_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID REFERENCES users(user_id),
    booking_provider VARCHAR(100),
    booking_url TEXT NOT NULL,
    meeting_duration INTEGER CHECK (meeting_duration >= 5),
    availability_window JSONB,
    assigned_rep_id UUID,
    total_bookings INTEGER DEFAULT 0 CHECK (total_bookings >= 0),
    no_show_rate DECIMAL(5,2) CHECK (no_show_rate >= 0 AND no_show_rate <= 100)
);

CREATE TABLE notification_rules (
    notification_rule_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    rule_name VARCHAR(255) NOT NULL,
    trigger_event_type VARCHAR(100),
    condition_expr TEXT,
    notify_channel VARCHAR(50),
    notify_recipient VARCHAR(255),
    message_template TEXT,
    is_enabled BOOLEAN DEFAULT TRUE,
    last_triggered_at TIMESTAMPTZ
);

CREATE TABLE suppression_lists (
    suppression_list_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    suppression_list_name VARCHAR(255) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE suppression_entries (
    suppression_entry_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    suppression_list_id UUID NOT NULL REFERENCES suppression_lists(suppression_list_id),
    suppression_reason VARCHAR(100),
    suppressed_entity VARCHAR(500), -- email or domain
    suppressed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    suppression_scope VARCHAR(50),
    expires_at TIMESTAMPTZ
);

CREATE TABLE segment_drift_logs (
    segment_drift_log_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    segment_id UUID NOT NULL REFERENCES segments(segment_id),
    snapshot_date DATE NOT NULL,
    member_count_before INTEGER CHECK (member_count_before >= 0),
    member_count_after INTEGER CHECK (member_count_after >= 0),
    drift_pct DECIMAL(5,2),
    drift_direction VARCHAR(50),
    top_added_industries JSONB,
    top_removed_industries JSONB,
    alert_triggered BOOLEAN DEFAULT FALSE
);

-- =============================================================================
-- VIEWS FOR COMMON QUERIES
-- =============================================================================

CREATE OR REPLACE VIEW v_active_deals AS
SELECT 
    d.deal_id,
    d.deal_name,
    d.deal_value,
    d.win_probability,
    a.account_name,
    u.first_name || ' ' || u.last_name AS owner_name,
    ds.stage_name,
    d.expected_close_date,
    d.created_at
FROM deals d
JOIN accounts a ON d.account_id = a.account_id
LEFT JOIN users u ON d.owner_sales_rep_id = u.user_id
LEFT JOIN deal_stages ds ON d.deal_stage_id = ds.deal_stage_id
WHERE d.actual_close_date IS NULL;

CREATE OR REPLACE VIEW v_hot_leads AS
SELECT 
    c.contact_id,
    c.first_name,
    c.last_name,
    c.email,
    l.lead_score_value,
    l.lifecycle_stage,
    a.account_name,
    l.last_engagement_date
FROM contacts c
JOIN leads l ON c.contact_id = l.lead_id
LEFT JOIN accounts a ON c.account_id = a.account_id
WHERE l.lead_score_value >= 70
ORDER BY l.lead_score_value DESC;

CREATE OR REPLACE VIEW v_campaign_performance AS
SELECT 
    c.campaign_id,
    c.campaign_name,
    c.campaign_type,
    c.campaign_status,
    c.total_sent,
    c.total_opens,
    CASE WHEN c.total_sent > 0 THEN (c.total_opens::DECIMAL / c.total_sent * 100) ELSE 0 END AS open_rate,
    c.total_clicks,
    CASE WHEN c.total_sent > 0 THEN (c.total_clicks::DECIMAL / c.total_sent * 100) ELSE 0 END AS click_rate,
    c.total_replies,
    c.budget,
    c.created_at
FROM campaigns c;

-- =============================================================================
-- FUNCTIONS AND TRIGGERS
-- =============================================================================

-- Trigger to update updated_at timestamp
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ language 'plpgsql';

-- Apply update trigger to all relevant tables
CREATE TRIGGER update_accounts_updated_at BEFORE UPDATE ON accounts
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_contacts_updated_at BEFORE UPDATE ON contacts
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_campaigns_updated_at BEFORE UPDATE ON campaigns
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_deals_updated_at BEFORE UPDATE ON deals
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER update_users_updated_at BEFORE UPDATE ON users
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- Function to calculate lead score based on engagement
CREATE OR REPLACE FUNCTION calculate_lead_score(p_lead_id UUID)
RETURNS INTEGER AS $$
DECLARE
    v_score INTEGER := 0;
    v_engagement_count INTEGER;
    v_days_since_touch INTEGER;
BEGIN
    -- Count engagement events
    SELECT COUNT(*) INTO v_engagement_count
    FROM engagement_events
    WHERE contact_id = p_lead_id
    AND event_timestamp >= NOW() - INTERVAL '30 days';
    
    -- Add points for engagement
    v_score := v_score + (v_engagement_count * 5);
    
    -- Deduct points for staleness
    SELECT EXTRACT(DAY FROM NOW() - last_engagement_date) INTO v_days_since_touch
    FROM leads
    WHERE lead_id = p_lead_id;
    
    IF v_days_since_touch > 30 THEN
        v_score := v_score - 20;
    END IF;
    
    -- Cap score between 0 and 100
    v_score := GREATEST(0, LEAST(100, v_score));
    
    RETURN v_score;
END;
$$ LANGUAGE plpgsql;

-- =============================================================================
-- SAMPLE DATA (Optional - commented out)
-- =============================================================================

/*
-- Insert sample tenant
INSERT INTO tenants (tenant_name) VALUES ('Demo Corp');

-- Insert sample channels
INSERT INTO channels (channel_name, channel_type) VALUES 
    ('Email', 'email'),
    ('LinkedIn', 'linkedin'),
    ('WhatsApp', 'whatsapp'),
    ('SMS', 'sms');

-- Insert sample lead lifecycle stages
INSERT INTO lead_lifecycle_stages (stage_name, stage_value, stage_order) VALUES
    ('New Lead', 'new_lead', 1),
    ('Contacted', 'contacted', 2),
    ('Qualified', 'qualified', 3),
    ('Opportunity', 'opportunity', 4),
    ('Customer', 'customer', 5);
*/

-- =============================================================================
-- GRANTS (Customize based on your role structure)
-- =============================================================================

-- Example grants for different roles
-- GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO crm_admin;
-- GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO crm_sales_rep;
-- GRANT SELECT ON ALL TABLES IN SCHEMA public TO crm_analyst;

-- =============================================================================
-- END OF SCHEMA
-- =============================================================================

-- =============================================================================
-- ROLE MODELING TABLES (Contextual Roles)
-- =============================================================================

-- Buyer Roles (played by Contact in deals)
CREATE TABLE buyer_roles (
    buyer_role_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    buyer_role_type VARCHAR(100) NOT NULL, -- economic_buyer, champion, end_user, technical_evaluator, blocker
    buyer_role_name VARCHAR(255) NOT NULL,
    description TEXT
);

CREATE TABLE contact_buyer_roles (
    contact_buyer_role_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    contact_id UUID NOT NULL REFERENCES contacts(contact_id),
    buyer_role_id UUID NOT NULL REFERENCES buyer_roles(buyer_role_id),
    deal_id UUID REFERENCES deals(deal_id),
    account_id UUID REFERENCES accounts(account_id),
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_primary BOOLEAN DEFAULT FALSE,
    notes TEXT,
    UNIQUE(contact_id, buyer_role_id, deal_id)
);

CREATE INDEX idx_contact_buyer_roles_contact ON contact_buyer_roles(contact_id);
CREATE INDEX idx_contact_buyer_roles_deal ON contact_buyer_roles(deal_id);
CREATE INDEX idx_contact_buyer_roles_role ON contact_buyer_roles(buyer_role_id);

-- System Roles (played by User)
CREATE TABLE system_roles (
    system_role_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    system_role_type VARCHAR(100) NOT NULL, -- sales_rep, marketing_ops, customer_success, admin, pod_leader
    system_role_name VARCHAR(255) NOT NULL,
    permissions_json JSONB,
    description TEXT
);

CREATE TABLE user_system_roles (
    user_system_role_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(user_id),
    system_role_id UUID NOT NULL REFERENCES system_roles(system_role_id),
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ,
    is_active BOOLEAN DEFAULT TRUE,
    UNIQUE(user_id, system_role_id)
);

CREATE INDEX idx_user_system_roles_user ON user_system_roles(user_id);
CREATE INDEX idx_user_system_roles_role ON user_system_roles(system_role_id);

-- Account Roles (strategic/relational roles played by Account)
CREATE TABLE account_roles (
    account_role_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    account_role_type VARCHAR(100) NOT NULL, -- strategic_account, abm_target, referral_partner
    account_role_name VARCHAR(255) NOT NULL,
    description TEXT
);

CREATE TABLE account_role_assignments (
    account_role_assignment_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    account_id UUID NOT NULL REFERENCES accounts(account_id),
    account_role_id UUID NOT NULL REFERENCES account_roles(account_role_id),
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    assigned_by UUID REFERENCES users(user_id),
    expires_at TIMESTAMPTZ,
    is_active BOOLEAN DEFAULT TRUE,
    notes TEXT,
    UNIQUE(account_id, account_role_id)
);

CREATE INDEX idx_account_role_assignments_account ON account_role_assignments(account_id);
CREATE INDEX idx_account_role_assignments_role ON account_role_assignments(account_role_id);

-- =============================================================================
-- EXTENDED STATUS VALUE TABLES
-- =============================================================================

-- Extended Lead Lifecycle Stages
INSERT INTO lead_lifecycle_stages (stage_name, stage_value, stage_order) VALUES
    ('Anonymous', 'anonymous', 0),
    ('Subscriber', 'subscriber', 1),
    ('Lead', 'lead', 2),
    ('MQL', 'mql', 3),
    ('SQL', 'sql', 4),
    ('Opportunity', 'opportunity', 5),
    ('Customer', 'customer', 6),
    ('Evangelist', 'evangelist', 7),
    ('Recycled', 'recycled', 99)
ON CONFLICT (stage_name) DO NOTHING;

-- =============================================================================
-- VIEWS FOR ROLE QUERIES
-- =============================================================================

CREATE OR REPLACE VIEW v_deal_buying_committee AS
SELECT 
    d.deal_id,
    d.deal_name,
    a.account_name,
    c.contact_id,
    c.first_name || ' ' || c.last_name AS contact_name,
    c.job_title,
    br.buyer_role_name,
    br.buyer_role_type,
    cbr.is_primary,
    cbr.notes
FROM deals d
JOIN accounts a ON d.account_id = a.account_id
JOIN contact_buyer_roles cbr ON d.deal_id = cbr.deal_id
JOIN contacts c ON cbr.contact_id = c.contact_id
JOIN buyer_roles br ON cbr.buyer_role_id = br.buyer_role_id
ORDER BY d.deal_id, cbr.is_primary DESC, br.buyer_role_type;

CREATE OR REPLACE VIEW v_strategic_accounts AS
SELECT 
    a.account_id,
    a.account_name,
    a.industry,
    a.annual_revenue,
    ar.account_role_name,
    ar.account_role_type,
    ara.assigned_at,
    u.first_name || ' ' || u.last_name AS assigned_by_name
FROM accounts a
JOIN account_role_assignments ara ON a.account_id = ara.account_id
JOIN account_roles ar ON ara.account_role_id = ar.account_role_id
LEFT JOIN users u ON ara.assigned_by = u.user_id
WHERE ara.is_active = TRUE;

CREATE OR REPLACE VIEW v_user_roles_summary AS
SELECT 
    u.user_id,
    u.first_name || ' ' || u.last_name AS user_name,
    u.email,
    u.user_type,
    array_agg(DISTINCT sr.system_role_name) AS roles,
    array_agg(DISTINCT sr.system_role_type) AS role_types,
    MAX(usr.assigned_at) AS last_role_assigned
FROM users u
LEFT JOIN user_system_roles usr ON u.user_id = usr.user_id
LEFT JOIN system_roles sr ON usr.system_role_id = sr.system_role_id
WHERE usr.is_active = TRUE OR usr.is_active IS NULL
GROUP BY u.user_id, u.first_name, u.last_name, u.email, u.user_type;

-- =============================================================================
-- SAMPLE ROLE DATA (Optional - commented out)
-- =============================================================================

/*
-- Insert standard buyer roles
INSERT INTO buyer_roles (buyer_role_type, buyer_role_name, description) VALUES
    ('economic_buyer', 'Economic Buyer', 'Has budget authority and final purchasing decision power'),
    ('champion', 'Champion', 'Internal advocate who promotes the solution'),
    ('end_user', 'End User', 'Will directly use the product or service'),
    ('technical_evaluator', 'Technical Evaluator', 'Responsible for technical assessment'),
    ('blocker', 'Blocker', 'Opposes or blocks the purchase decision');

-- Insert standard system roles
INSERT INTO system_roles (system_role_type, system_role_name, description) VALUES
    ('sales_rep', 'Sales Representative', 'Manages deals and customer relationships'),
    ('marketing_ops', 'Marketing Operations', 'Manages campaigns and marketing automation'),
    ('customer_success', 'Customer Success Manager', 'Manages customer onboarding and success'),
    ('admin', 'Administrator', 'Full system access and configuration'),
    ('pod_leader', 'POD Leader', 'Leads cross-functional strategic initiatives');

-- Insert standard account roles
INSERT INTO account_roles (account_role_type, account_role_name, description) VALUES
    ('strategic_account', 'Strategic Account', 'High-value account with executive sponsorship'),
    ('abm_target', 'ABM Target', 'Targeted for account-based marketing campaigns'),
    ('referral_partner', 'Referral Partner', 'Active referral partner introducing new prospects');
*/

-- =============================================================================
-- FUNCTIONS FOR ROLE MANAGEMENT
-- =============================================================================

-- Function to get all contacts in a deal with their roles
CREATE OR REPLACE FUNCTION get_deal_buying_committee(p_deal_id UUID)
RETURNS TABLE (
    contact_id UUID,
    contact_name VARCHAR,
    job_title VARCHAR,
    buyer_role VARCHAR,
    is_primary BOOLEAN
) AS $$
BEGIN
    RETURN QUERY
    SELECT 
        c.contact_id,
        c.first_name || ' ' || c.last_name AS contact_name,
        c.job_title,
        br.buyer_role_name,
        cbr.is_primary
    FROM contact_buyer_roles cbr
    JOIN contacts c ON cbr.contact_id = c.contact_id
    JOIN buyer_roles br ON cbr.buyer_role_id = br.buyer_role_id
    WHERE cbr.deal_id = p_deal_id
    ORDER BY cbr.is_primary DESC, br.buyer_role_type;
END;
$$ LANGUAGE plpgsql;

-- Function to check if account has specific role
CREATE OR REPLACE FUNCTION account_has_role(p_account_id UUID, p_role_type VARCHAR)
RETURNS BOOLEAN AS $$
DECLARE
    v_has_role BOOLEAN;
BEGIN
    SELECT EXISTS(
        SELECT 1
        FROM account_role_assignments ara
        JOIN account_roles ar ON ara.account_role_id = ar.account_role_id
        WHERE ara.account_id = p_account_id
        AND ar.account_role_type = p_role_type
        AND ara.is_active = TRUE
    ) INTO v_has_role;
    
    RETURN v_has_role;
END;
$$ LANGUAGE plpgsql;
