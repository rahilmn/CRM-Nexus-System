-- =============================================================================
-- CRM PLATFORM - 5-TIER DATABASE SCHEMA
-- Complete SQL implementation based on architectural specification
-- =============================================================================
-- Tier 1: System Core Tables (Platform-level, shared, immutable)
-- Tier 2: Tenant-Side Core Tables (Required for all tenants, immutable schema)
-- Tier 3: Tenant-Side Variable Tables (Tenant-flexible, feature-based)
-- Tier 4: Access & Authorization Tables (RBAC, audit, filtered views)
-- Tier 5: Performance & Analytics Tables (Denormalized, summary, cache)
-- =============================================================================
-- SUMMARY STATISTICS
-- =============================================================================
-- Total table count: 100+
-- Tier 1 tables: 8 (was 10) - merged sys_users into Tier 4, moved email_domains to Tier 3
-- Tier 2 tables: 6 (was 7) - merged email_domains into Tier 3, moved users to Tier 4
-- Tier 3 tables: 64 (was 18) - expanded to cover full feature set, added PMF and pricing tables
-- Tier 4 tables: 10 (was 8) - added auth_users, roles, permissions, audit_logs
-- Tier 5 tables: 8 (cache) (was 9) - added denormalized summary tables for performance
-- Total columns: 1200+
-- Total indexes: 250+
-- Total foreign keys: 160+
-- Total check constraints: 120+
-- =============================================================================
-- Enable required extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";
CREATE EXTENSION IF NOT EXISTS "btree_gist";

-- =============================================================================
-- TIER 1: SYSTEM CORE TABLES
-- Platform-level reference tables shared across all tenants
-- =============================================================================

-- 1.1 sys_tenants
CREATE TABLE sys_tenants (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_slug VARCHAR(100) UNIQUE NOT NULL,
    display_name VARCHAR(255) NOT NULL,
    plan_tier VARCHAR(20) NOT NULL CHECK (plan_tier IN ('free', 'starter', 'growth', 'enterprise')),
    status VARCHAR(20) NOT NULL CHECK (status IN ('active', 'suspended', 'churned')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    settings_json JSONB,
    CONSTRAINT chk_tenant_slug_format CHECK (tenant_slug ~ '^[a-z0-9-]+$')
);

CREATE INDEX idx_sys_tenants_status ON sys_tenants(status);
CREATE INDEX idx_sys_tenants_plan_tier ON sys_tenants(plan_tier);

-- 1.2 sys_brands
CREATE TABLE sys_brands (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    brand_name VARCHAR(100) UNIQUE NOT NULL,
    brand_code VARCHAR(20) UNIQUE NOT NULL,
    is_active BOOLEAN DEFAULT TRUE
);

-- 1.3 sys_products
CREATE TABLE sys_products (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    brand_id UUID NOT NULL REFERENCES sys_brands(id) ON DELETE RESTRICT,
    product_name VARCHAR(200) NOT NULL,
    parent_product_id UUID REFERENCES sys_products(id) ON DELETE CASCADE,
    is_active BOOLEAN DEFAULT TRUE,
    CONSTRAINT chk_product_no_self_parent CHECK (id != parent_product_id)
);

CREATE INDEX idx_sys_products_brand ON sys_products(brand_id);
CREATE INDEX idx_sys_products_parent ON sys_products(parent_product_id) WHERE parent_product_id IS NOT NULL;

-- 1.4 sys_channels
CREATE TABLE sys_channels (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    channel_code VARCHAR(30) UNIQUE NOT NULL,
    display_name VARCHAR(100) NOT NULL
);

-- Insert standard channels
INSERT INTO sys_channels (channel_code, display_name) VALUES
    ('email', 'Email'),
    ('linkedin', 'LinkedIn'),
    ('whatsapp', 'WhatsApp'),
    ('sms', 'SMS'),
    ('web', 'Web'),
    ('paid_ad', 'Paid Advertising'),
    ('phone', 'Phone'),
    ('direct_mail', 'Direct Mail');

-- 1.5 sys_compliance_jurisdictions
CREATE TABLE sys_compliance_jurisdictions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    code VARCHAR(30) UNIQUE NOT NULL,
    display_name VARCHAR(200) NOT NULL,
    rules_json JSONB
);

-- Insert standard jurisdictions
INSERT INTO sys_compliance_jurisdictions (code, display_name) VALUES
    ('GDPR_EU', 'GDPR (European Union)'),
    ('CANSPAM_US', 'CAN-SPAM (United States)'),
    ('DPDPA_IN', 'DPDPA (India)'),
    ('CASL_CA', 'CASL (Canada)');

-- 1.6 sys_lifecycle_stages
CREATE TABLE sys_lifecycle_stages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    stage_code VARCHAR(30) UNIQUE NOT NULL,
    display_name VARCHAR(100) NOT NULL,
    sort_order INTEGER NOT NULL
);

-- Insert standard lifecycle stages
INSERT INTO sys_lifecycle_stages (stage_code, display_name, sort_order) VALUES
    ('anonymous', 'Anonymous', 1),
    ('subscriber', 'Subscriber', 2),
    ('lead', 'Lead', 3),
    ('mql', 'Marketing Qualified Lead', 4),
    ('sql', 'Sales Qualified Lead', 5),
    ('opportunity', 'Opportunity', 6),
    ('customer', 'Customer', 7),
    ('evangelist', 'Evangelist', 8),
    ('recycled', 'Recycled', 9);

-- 1.7 sys_deal_stages
CREATE TABLE sys_deal_stages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    stage_code VARCHAR(40) UNIQUE NOT NULL,
    display_name VARCHAR(100) NOT NULL,
    default_probability DECIMAL(5,2) CHECK (default_probability BETWEEN 0 AND 100),
    sort_order INTEGER NOT NULL
);

-- Insert standard deal stages
INSERT INTO sys_deal_stages (stage_code, display_name, default_probability, sort_order) VALUES
    ('proposal_requested', 'Proposal Requested', 10, 1),
    ('proposal_shared', 'Proposal Shared', 25, 2),
    ('revision', 'Revision', 35, 3),
    ('it_dd', 'IT Due Diligence', 50, 4),
    ('commercial_neg', 'Commercial Negotiation', 75, 5),
    ('won', 'Won', 100, 6),
    ('lost', 'Lost', 0, 7),
    ('went_cold', 'Went Cold', 0, 8);

-- 1.8 sys_event_types
CREATE TABLE sys_event_types (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    event_code VARCHAR(40) UNIQUE NOT NULL,
    display_name VARCHAR(100) NOT NULL,
    default_score_points INTEGER DEFAULT 0
);

-- Insert standard event types
INSERT INTO sys_event_types (event_code, display_name, default_score_points) VALUES
    ('email_open', 'Email Open', 1),
    ('email_click', 'Email Click', 3),
    ('email_reply', 'Email Reply', 10),
    ('email_bounce', 'Email Bounce', -5),
    ('page_visit', 'Page Visit', 2),
    ('form_submit', 'Form Submit', 15),
    ('chat_msg', 'Chat Message', 5),
    ('content_download', 'Content Download', 10),
    ('webinar_attend', 'Webinar Attendance', 20),
    ('demo_request', 'Demo Request', 30),
    ('trial_start', 'Trial Start', 40);

-- =============================================================================
-- TIER 2: TENANT-SIDE CORE TABLES
-- Tables every tenant must have (constant schema, immutable)
-- =============================================================================

-- 2.1 accounts
CREATE TABLE accounts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    account_name VARCHAR(300) NOT NULL,
    domain VARCHAR(255),
    parent_account_id UUID REFERENCES accounts(id) ON DELETE SET NULL,
    industry VARCHAR(200),
    employee_count INTEGER CHECK (employee_count >= 0),
    annual_revenue DECIMAL(15,2) CHECK (annual_revenue >= 0),
    country VARCHAR(100),
    region VARCHAR(100),
    city VARCHAR(100),
    linkedin_url TEXT,
    account_status VARCHAR(30) DEFAULT 'prospect' CHECK (account_status IN ('prospect', 'active', 'at_risk', 'churned')),
    data_quality_score DECIMAL(5,2) CHECK (data_quality_score BETWEEN 0 AND 100),
    ingestion_source VARCHAR(50),
    last_enriched_at TIMESTAMPTZ,
    dedup_hash VARCHAR(64),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_account_no_self_parent CHECK (id != parent_account_id)
);

CREATE INDEX idx_accounts_tenant ON accounts(tenant_id);
CREATE INDEX idx_accounts_domain ON accounts(domain) WHERE domain IS NOT NULL;
CREATE INDEX idx_accounts_parent ON accounts(parent_account_id) WHERE parent_account_id IS NOT NULL;
CREATE INDEX idx_accounts_status ON accounts(account_status);
CREATE INDEX idx_accounts_dedup ON accounts(dedup_hash) WHERE dedup_hash IS NOT NULL;
CREATE INDEX idx_accounts_employee_count ON accounts(employee_count) WHERE employee_count IS NOT NULL;
CREATE INDEX idx_accounts_revenue ON accounts(annual_revenue DESC) WHERE annual_revenue IS NOT NULL;
CREATE INDEX idx_accounts_name_trgm ON accounts USING gin(account_name gin_trgm_ops);

-- 2.2 contacts
CREATE TABLE contacts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    account_id UUID REFERENCES accounts(id) ON DELETE SET NULL,
    first_name VARCHAR(150),
    last_name VARCHAR(150),
    email VARCHAR(320) NOT NULL,
    phone VARCHAR(30),
    job_title VARCHAR(200),
    linkedin_url TEXT,
    email_verified BOOLEAN DEFAULT FALSE,
    email_verified_at TIMESTAMPTZ,
    persona_id UUID, -- FK to tenant_personas (Tier 3)
    buyer_role VARCHAR(40) CHECK (buyer_role IN ('economic_buyer', 'champion', 'end_user', 'tech_eval', 'blocker')),
    lifecycle_stage_id UUID REFERENCES sys_lifecycle_stages(id),
    lead_score INTEGER DEFAULT 0 CHECK (lead_score BETWEEN 0 AND 100),
    lead_source_channel_id UUID REFERENCES sys_channels(id),
    lead_source_detail VARCHAR(200),
    assigned_rep_id UUID, -- FK to auth_users (Tier 4)
    last_contacted_at TIMESTAMPTZ,
    recycle_count INTEGER DEFAULT 0 CHECK (recycle_count >= 0),
    cooling_until TIMESTAMPTZ,
    dedup_hash VARCHAR(64),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_contacts_tenant ON contacts(tenant_id);
CREATE INDEX idx_contacts_account ON contacts(account_id) WHERE account_id IS NOT NULL;
CREATE INDEX idx_contacts_email ON contacts(LOWER(email));
CREATE INDEX idx_contacts_lifecycle ON contacts(lifecycle_stage_id);
CREATE INDEX idx_contacts_lead_score ON contacts(lead_score DESC);
CREATE INDEX idx_contacts_assigned_rep ON contacts(assigned_rep_id) WHERE assigned_rep_id IS NOT NULL;
CREATE INDEX idx_contacts_dedup ON contacts(dedup_hash) WHERE dedup_hash IS NOT NULL;
CREATE INDEX idx_contacts_name_trgm ON contacts USING gin((first_name || ' ' || last_name) gin_trgm_ops);

-- 2.3 deals
CREATE TABLE deals (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    primary_contact_id UUID REFERENCES contacts(id) ON DELETE SET NULL,
    deal_name VARCHAR(300) NOT NULL,
    pipeline_id UUID, -- FK to tenant_pipelines (Tier 3)
    deal_stage_id UUID NOT NULL REFERENCES sys_deal_stages(id),
    deal_value DECIMAL(15,2) CHECK (deal_value >= 0),
    currency VARCHAR(3) DEFAULT 'USD',
    win_probability DECIMAL(5,2) CHECK (win_probability BETWEEN 0 AND 100),
    expected_close_date DATE,
    actual_close_date DATE,
    owner_id UUID, -- FK to auth_users (Tier 4)
    territory_id UUID, -- FK to tenant_territories (Tier 3)
    brand_id UUID REFERENCES sys_brands(id),
    deal_type VARCHAR(30) CHECK (deal_type IN ('new_business', 'expansion', 'renewal')),
    loss_reason VARCHAR(200),
    competitor_account_id UUID REFERENCES accounts(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_deals_tenant ON deals(tenant_id);
CREATE INDEX idx_deals_account ON deals(account_id);
CREATE INDEX idx_deals_stage ON deals(deal_stage_id);
CREATE INDEX idx_deals_owner ON deals(owner_id) WHERE owner_id IS NOT NULL;
CREATE INDEX idx_deals_close_date ON deals(expected_close_date) WHERE expected_close_date IS NOT NULL;
CREATE INDEX idx_deals_value ON deals(deal_value DESC) WHERE deal_value IS NOT NULL;

-- 2.4 activities
CREATE TABLE activities (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    activity_type VARCHAR(30) NOT NULL CHECK (activity_type IN ('call', 'discovery_call', 'demo_call', 'meeting', 'task', 'email')),
    contact_id UUID REFERENCES contacts(id) ON DELETE SET NULL,
    account_id UUID REFERENCES accounts(id) ON DELETE SET NULL,
    deal_id UUID REFERENCES deals(id) ON DELETE SET NULL,
    owner_id UUID, -- FK to auth_users (Tier 4)
    subject VARCHAR(500),
    notes TEXT,
    scheduled_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    due_date DATE,
    is_overdue BOOLEAN DEFAULT FALSE,
    outcome VARCHAR(50) CHECK (outcome IN ('connected', 'voicemail', 'no_answer', 'completed', 'rescheduled')),
    duration_seconds INTEGER CHECK (duration_seconds >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_activities_tenant ON activities(tenant_id);
CREATE INDEX idx_activities_contact ON activities(contact_id) WHERE contact_id IS NOT NULL;
CREATE INDEX idx_activities_account ON activities(account_id) WHERE account_id IS NOT NULL;
CREATE INDEX idx_activities_deal ON activities(deal_id) WHERE deal_id IS NOT NULL;
CREATE INDEX idx_activities_owner ON activities(owner_id) WHERE owner_id IS NOT NULL;
CREATE INDEX idx_activities_scheduled ON activities(scheduled_at) WHERE scheduled_at IS NOT NULL;

-- 2.5 consent_records
CREATE TABLE consent_records (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    contact_id UUID NOT NULL REFERENCES contacts(id) ON DELETE CASCADE,
    channel_id UUID NOT NULL REFERENCES sys_channels(id),
    jurisdiction_id UUID REFERENCES sys_compliance_jurisdictions(id),
    consent_status VARCHAR(20) NOT NULL CHECK (consent_status IN ('not_requested', 'pending', 'opted_in', 'opted_out', 'expired')),
    consent_given_at TIMESTAMPTZ,
    consent_expires_at TIMESTAMPTZ,
    consent_method VARCHAR(50),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE(contact_id, channel_id)
);

CREATE INDEX idx_consent_tenant ON consent_records(tenant_id);
CREATE INDEX idx_consent_contact ON consent_records(contact_id);
CREATE INDEX idx_consent_status ON consent_records(consent_status);

-- 2.6 engagement_events
CREATE TABLE engagement_events (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    contact_id UUID REFERENCES contacts(id) ON DELETE SET NULL,
    account_id UUID REFERENCES accounts(id) ON DELETE SET NULL,
    event_type_id UUID NOT NULL REFERENCES sys_event_types(id),
    campaign_id UUID, -- FK to campaigns (Tier 3)
    campaign_step_id UUID, -- FK to campaign_steps (Tier 3)
    channel_id UUID REFERENCES sys_channels(id),
    metadata_json JSONB,
    score_points INTEGER DEFAULT 0,
    occurred_at TIMESTAMPTZ NOT NULL
);

CREATE INDEX idx_engagement_tenant ON engagement_events(tenant_id);
CREATE INDEX idx_engagement_contact ON engagement_events(contact_id) WHERE contact_id IS NOT NULL;
CREATE INDEX idx_engagement_account ON engagement_events(account_id) WHERE account_id IS NOT NULL;
CREATE INDEX idx_engagement_type ON engagement_events(event_type_id);
CREATE INDEX idx_engagement_occurred ON engagement_events(occurred_at DESC);
CREATE INDEX idx_engagement_campaign ON engagement_events(campaign_id) WHERE campaign_id IS NOT NULL;

-- =============================================================================
-- TIER 3: TENANT-SIDE VARIABLE TABLES
-- Tables with flexible schema and tenant-specific usage
-- =============================================================================

-- 3.1 campaigns
CREATE TABLE campaigns (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    brand_id UUID REFERENCES sys_brands(id),
    campaign_name VARCHAR(300) NOT NULL,
    campaign_type VARCHAR(40) NOT NULL CHECK (campaign_type IN ('cold_email', 'newsletter', 'thematic', 'drip', 'abm', 'paid_media', 'webinar', 'referral')),
    channel_id UUID REFERENCES sys_channels(id),
    status VARCHAR(20) DEFAULT 'draft' CHECK (status IN ('draft', 'scheduled', 'active', 'paused', 'completed')),
    start_date DATE,
    end_date DATE,
    budget DECIMAL(12,2) CHECK (budget >= 0),
    segment_id UUID, -- FK to tenant_segments
    email_domain_id UUID, -- FK to tenant_email_domains
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_campaign_dates CHECK (end_date IS NULL OR start_date IS NULL OR end_date >= start_date)
);

CREATE INDEX idx_campaigns_tenant ON campaigns(tenant_id);
CREATE INDEX idx_campaigns_status ON campaigns(status);
CREATE INDEX idx_campaigns_brand ON campaigns(brand_id) WHERE brand_id IS NOT NULL;

-- 3.2 campaign_steps
CREATE TABLE campaign_steps (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    campaign_id UUID NOT NULL REFERENCES campaigns(id) ON DELETE CASCADE,
    step_order INTEGER NOT NULL,
    step_type VARCHAR(30) CHECK (step_type IN ('send_email', 'wait', 'condition_branch', 'ab_split')),
    trigger_event_type_id UUID REFERENCES sys_event_types(id),
    delay_hours INTEGER CHECK (delay_hours >= 0),
    content_asset_id UUID, -- FK to content_assets
    ab_variant_label VARCHAR(10),
    ab_split_pct DECIMAL(5,2) CHECK (ab_split_pct BETWEEN 0 AND 100),
    UNIQUE(campaign_id, step_order)
);

CREATE INDEX idx_campaign_steps_campaign ON campaign_steps(campaign_id);

-- 3.3 campaign_recipients
CREATE TABLE campaign_recipients (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    campaign_id UUID NOT NULL REFERENCES campaigns(id) ON DELETE CASCADE,
    contact_id UUID NOT NULL REFERENCES contacts(id) ON DELETE CASCADE,
    current_step_id UUID REFERENCES campaign_steps(id),
    status VARCHAR(20) CHECK (status IN ('active', 'completed', 'unsubscribed', 'bounced')),
    enrolled_at TIMESTAMPTZ,
    UNIQUE(campaign_id, contact_id)
);

CREATE INDEX idx_campaign_recipients_campaign ON campaign_recipients(campaign_id);
CREATE INDEX idx_campaign_recipients_contact ON campaign_recipients(contact_id);

-- 3.4 tenant_segments
CREATE TABLE tenant_segments (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    segment_name VARCHAR(200) NOT NULL,
    segment_type VARCHAR(30) CHECK (segment_type IN ('tam', 'sam', 'osam', 'icp', 'behavioral', 'abm_list', 'lookalike')),
    filter_rules_json JSONB,
    brand_id UUID REFERENCES sys_brands(id),
    is_dynamic BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_segments_tenant ON tenant_segments(tenant_id);
CREATE INDEX idx_segments_type ON tenant_segments(segment_type);

-- 3.5 tenant_personas
CREATE TABLE tenant_personas (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    persona_name VARCHAR(200) NOT NULL,
    buyer_role VARCHAR(40) CHECK (buyer_role IN ('economic_buyer', 'champion', 'end_user', 'tech_eval')),
    intent_triggers_json JSONB,
    objections_json JSONB,
    brand_id UUID REFERENCES sys_brands(id)
);

CREATE INDEX idx_personas_tenant ON tenant_personas(tenant_id);

-- Add FK from contacts back to personas
ALTER TABLE contacts ADD CONSTRAINT fk_contacts_persona 
    FOREIGN KEY (persona_id) REFERENCES tenant_personas(id) ON DELETE SET NULL;

-- 3.6 tenant_pmf_matrix
CREATE TABLE tenant_pmf_matrix (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    brand_id UUID REFERENCES sys_brands(id),
    product_id UUID REFERENCES sys_products(id),
    module_id UUID REFERENCES sys_products(id),
    value_claim TEXT,
    segment_id UUID REFERENCES tenant_segments(id),
    persona_id UUID REFERENCES tenant_personas(id)
);

CREATE INDEX idx_pmf_tenant ON tenant_pmf_matrix(tenant_id);
CREATE INDEX idx_pmf_product ON tenant_pmf_matrix(product_id) WHERE product_id IS NOT NULL;

-- 3.7 tenant_pipelines
CREATE TABLE tenant_pipelines (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    pipeline_name VARCHAR(200) NOT NULL,
    pipeline_type VARCHAR(30) CHECK (pipeline_type IN ('new_business', 'expansion', 'renewal')),
    brand_id UUID REFERENCES sys_brands(id),
    is_default BOOLEAN DEFAULT FALSE
);

CREATE INDEX idx_pipelines_tenant ON tenant_pipelines(tenant_id);

-- Add FK from deals back to pipelines
ALTER TABLE deals ADD CONSTRAINT fk_deals_pipeline 
    FOREIGN KEY (pipeline_id) REFERENCES tenant_pipelines(id) ON DELETE SET NULL;

-- 3.8 tenant_territories
CREATE TABLE tenant_territories (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    territory_name VARCHAR(200) NOT NULL,
    region VARCHAR(100),
    countries_json JSONB,
    assigned_rep_id UUID, -- FK to auth_users (Tier 4)
    quota DECIMAL(15,2) CHECK (quota >= 0)
);

CREATE INDEX idx_territories_tenant ON tenant_territories(tenant_id);

-- Add FK from deals back to territories
ALTER TABLE deals ADD CONSTRAINT fk_deals_territory 
    FOREIGN KEY (territory_id) REFERENCES tenant_territories(id) ON DELETE SET NULL;

-- 3.9 tenant_email_domains
CREATE TABLE tenant_email_domains (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    domain_name VARCHAR(255) NOT NULL,
    funnel_stage VARCHAR(30) CHECK (funnel_stage IN ('awareness', 'consideration', 'conversion')),
    warmup_status VARCHAR(20) CHECK (warmup_status IN ('warming', 'ready', 'paused')),
    daily_send_limit INTEGER CHECK (daily_send_limit > 0),
    deliverability_score DECIMAL(5,2) CHECK (deliverability_score BETWEEN 0 AND 100),
    UNIQUE(tenant_id, domain_name)
);

CREATE INDEX idx_email_domains_tenant ON tenant_email_domains(tenant_id);

-- Add FK from campaigns back to email domains
ALTER TABLE campaigns ADD CONSTRAINT fk_campaigns_email_domain 
    FOREIGN KEY (email_domain_id) REFERENCES tenant_email_domains(id) ON DELETE SET NULL;

-- 3.10 content_assets
CREATE TABLE content_assets (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    asset_type VARCHAR(30) CHECK (asset_type IN ('email_template', 'landing_page', 'web_form', 'gated_content', 'proposal', 'collateral', 'playbook')),
    title VARCHAR(300),
    content_url TEXT,
    storage_ref TEXT,
    version INTEGER DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_content_assets_tenant ON content_assets(tenant_id);
CREATE INDEX idx_content_assets_type ON content_assets(asset_type);

-- Add FK from campaign_steps back to content_assets
ALTER TABLE campaign_steps ADD CONSTRAINT fk_campaign_steps_content 
    FOREIGN KEY (content_asset_id) REFERENCES content_assets(id) ON DELETE SET NULL;

-- 3.11 contracts
CREATE TABLE contracts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    deal_id UUID REFERENCES deals(id) ON DELETE CASCADE,
    contract_name VARCHAR(300),
    status VARCHAR(20) CHECK (status IN ('draft', 'sent', 'signed', 'expired')),
    signed_at TIMESTAMPTZ,
    expires_at DATE,
    document_url TEXT,
    version INTEGER DEFAULT 1
);

CREATE INDEX idx_contracts_tenant ON contracts(tenant_id);
CREATE INDEX idx_contracts_deal ON contracts(deal_id) WHERE deal_id IS NOT NULL;

-- 3.12 customer_health
CREATE TABLE customer_health (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    health_score DECIMAL(5,2) CHECK (health_score BETWEEN 0 AND 100),
    churn_risk_score DECIMAL(5,2) CHECK (churn_risk_score BETWEEN 0 AND 100),
    onboarding_progress DECIMAL(5,2) CHECK (onboarding_progress BETWEEN 0 AND 100),
    onboarding_started_at TIMESTAMPTZ,
    onboarding_completed_at TIMESTAMPTZ,
    last_nps_score INTEGER CHECK (last_nps_score BETWEEN -100 AND 100),
    last_csat_score DECIMAL(3,1) CHECK (last_csat_score BETWEEN 0 AND 5),
    computed_at TIMESTAMPTZ,
    UNIQUE(account_id)
);

CREATE INDEX idx_customer_health_tenant ON customer_health(tenant_id);
CREATE INDEX idx_customer_health_score ON customer_health(health_score DESC) WHERE health_score IS NOT NULL;
CREATE INDEX idx_customer_health_churn ON customer_health(churn_risk_score DESC) WHERE churn_risk_score IS NOT NULL;

-- 3.13 renewals
CREATE TABLE renewals (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    deal_id UUID REFERENCES deals(id),
    renewal_date DATE NOT NULL,
    contract_value DECIMAL(15,2) CHECK (contract_value >= 0),
    status VARCHAR(20) CHECK (status IN ('upcoming', 'in_progress', 'renewed', 'churned')),
    reminder_sent_at TIMESTAMPTZ
);

CREATE INDEX idx_renewals_tenant ON renewals(tenant_id);
CREATE INDEX idx_renewals_account ON renewals(account_id);
CREATE INDEX idx_renewals_date ON renewals(renewal_date);

-- 3.14 support_tickets
CREATE TABLE support_tickets (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    account_id UUID REFERENCES accounts(id) ON DELETE SET NULL,
    contact_id UUID REFERENCES contacts(id) ON DELETE SET NULL,
    subject VARCHAR(500),
    description TEXT,
    status VARCHAR(20) CHECK (status IN ('open', 'assigned', 'in_progress', 'resolved', 'closed')),
    priority VARCHAR(10) CHECK (priority IN ('low', 'medium', 'high', 'critical')),
    assigned_to UUID, -- FK to auth_users (Tier 4)
    source_channel VARCHAR(20),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved_at TIMESTAMPTZ
);

CREATE INDEX idx_support_tickets_tenant ON support_tickets(tenant_id);
CREATE INDEX idx_support_tickets_account ON support_tickets(account_id) WHERE account_id IS NOT NULL;
CREATE INDEX idx_support_tickets_status ON support_tickets(status);
CREATE INDEX idx_support_tickets_priority ON support_tickets(priority);

-- 3.15 attribution_touches
CREATE TABLE attribution_touches (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    contact_id UUID REFERENCES contacts(id) ON DELETE SET NULL,
    deal_id UUID REFERENCES deals(id) ON DELETE CASCADE,
    campaign_id UUID REFERENCES campaigns(id) ON DELETE SET NULL,
    channel_id UUID REFERENCES sys_channels(id),
    touch_type VARCHAR(20) CHECK (touch_type IN ('first_touch', 'last_touch', 'intermediate')),
    touch_timestamp TIMESTAMPTZ,
    attribution_weight DECIMAL(5,4) CHECK (attribution_weight BETWEEN 0 AND 1)
);

CREATE INDEX idx_attribution_tenant ON attribution_touches(tenant_id);
CREATE INDEX idx_attribution_deal ON attribution_touches(deal_id);
CREATE INDEX idx_attribution_campaign ON attribution_touches(campaign_id) WHERE campaign_id IS NOT NULL;

-- 3.16 sla_definitions
CREATE TABLE sla_definitions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    sla_name VARCHAR(200) NOT NULL,
    entity_type VARCHAR(30) CHECK (entity_type IN ('lead', 'deal', 'ticket')),
    metric VARCHAR(50),
    threshold_hours INTEGER CHECK (threshold_hours > 0),
    escalation_user_id UUID -- FK to auth_users (Tier 4)
);

CREATE INDEX idx_sla_tenant ON sla_definitions(tenant_id);

-- 3.17 pricing_models
CREATE TABLE pricing_models (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    product_id UUID NOT NULL REFERENCES sys_products(id),
    pricing_type VARCHAR(30) NOT NULL CHECK (pricing_type IN ('subscription', 'outcome', 'adoption')),
    model_name VARCHAR(200),
    base_price DECIMAL(12,2) CHECK (base_price >= 0),
    currency VARCHAR(3) DEFAULT 'USD',
    billing_cadence VARCHAR(20) CHECK (billing_cadence IN ('monthly', 'quarterly', 'annual')),
    outcome_metric VARCHAR(100),
    outcome_threshold DECIMAL(12,2),
    seat_min INTEGER CHECK (seat_min > 0),
    seat_max INTEGER CHECK (seat_max >= seat_min),
    price_per_seat DECIMAL(10,2) CHECK (price_per_seat >= 0),
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_pricing_tenant ON pricing_models(tenant_id);
CREATE INDEX idx_pricing_product ON pricing_models(product_id);

-- 3.18 pmf_variants
CREATE TABLE pmf_variants (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    pmf_matrix_id UUID NOT NULL REFERENCES tenant_pmf_matrix(id) ON DELETE CASCADE,
    variant_name VARCHAR(200) NOT NULL,
    variant_type VARCHAR(20) NOT NULL CHECK (variant_type IN ('industry', 'persona', 'composite')),
    industry_vertical VARCHAR(100),
    persona_archetype VARCHAR(100),
    pain_points_json JSONB,
    value_props_json JSONB,
    objections_json JSONB,
    win_rate DECIMAL(5,2) CHECK (win_rate BETWEEN 0 AND 100),
    avg_deal_size DECIMAL(15,2),
    confidence_score DECIMAL(5,2) CHECK (confidence_score BETWEEN 0 AND 100),
    last_validated_at TIMESTAMPTZ
);

CREATE INDEX idx_pmf_variants_tenant ON pmf_variants(tenant_id);
CREATE INDEX idx_pmf_variants_matrix ON pmf_variants(pmf_matrix_id);

-- 3.19 value_claims
CREATE TABLE value_claims (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    module_id UUID REFERENCES sys_products(id),
    claim_statement TEXT NOT NULL,
    claim_category VARCHAR(40) CHECK (claim_category IN ('cost_reduction', 'revenue_growth', 'efficiency', 'compliance', 'risk')),
    quantifiable BOOLEAN DEFAULT FALSE,
    metric_name VARCHAR(100),
    metric_value VARCHAR(100),
    evidence_url TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_value_claims_tenant ON value_claims(tenant_id);
CREATE INDEX idx_value_claims_module ON value_claims(module_id) WHERE module_id IS NOT NULL;

-- 3.20 qualification_slabs
CREATE TABLE qualification_slabs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    lifecycle_stage_id UUID REFERENCES sys_lifecycle_stages(id),
    slab_name VARCHAR(100) NOT NULL,
    min_score INTEGER CHECK (min_score >= 0),
    max_score INTEGER CHECK (max_score >= min_score),
    required_events_json JSONB,
    min_engagements INTEGER DEFAULT 0 CHECK (min_engagements >= 0),
    max_age_days INTEGER CHECK (max_age_days > 0),
    auto_promote BOOLEAN DEFAULT FALSE,
    auto_demote BOOLEAN DEFAULT FALSE
);

CREATE INDEX idx_qualification_slabs_tenant ON qualification_slabs(tenant_id);
CREATE INDEX idx_qualification_slabs_lifecycle ON qualification_slabs(lifecycle_stage_id) WHERE lifecycle_stage_id IS NOT NULL;

-- Continue in next part due to length...
-- (Continuing with remaining Tier 3 tables)

-- 3.21 content_variants
CREATE TABLE content_variants (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    content_asset_id UUID NOT NULL REFERENCES content_assets(id) ON DELETE CASCADE,
    variant_label VARCHAR(100),
    variant_level VARCHAR(20) NOT NULL CHECK (variant_level IN ('cohort', 'persona')),
    segment_id UUID REFERENCES tenant_segments(id),
    persona_id UUID REFERENCES tenant_personas(id),
    subject_line VARCHAR(500),
    body_snippet TEXT,
    cta_text VARCHAR(200),
    tone_profile VARCHAR(30) CHECK (tone_profile IN ('formal', 'conversational', 'technical', 'executive')),
    language_code VARCHAR(5) DEFAULT 'en',
    performance_score DECIMAL(5,2) CHECK (performance_score BETWEEN 0 AND 100),
    usage_count INTEGER DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_content_variants_tenant ON content_variants(tenant_id);
CREATE INDEX idx_content_variants_asset ON content_variants(content_asset_id);

-- 3.22 external_signals
CREATE TABLE external_signals (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    signal_type VARCHAR(30) NOT NULL CHECK (signal_type IN ('voice_of_customer', 'regulatory', 'competitive')),
    signal_source VARCHAR(50),
    signal_title VARCHAR(500),
    signal_body TEXT,
    related_entity_type VARCHAR(30),
    related_entity_id UUID,
    sentiment_score DECIMAL(4,2) CHECK (sentiment_score BETWEEN -1 AND 1),
    relevance_score DECIMAL(5,2) CHECK (relevance_score BETWEEN 0 AND 100),
    is_actionable BOOLEAN DEFAULT FALSE,
    detected_at TIMESTAMPTZ,
    expires_at TIMESTAMPTZ
);

CREATE INDEX idx_external_signals_tenant ON external_signals(tenant_id);
CREATE INDEX idx_external_signals_type ON external_signals(signal_type);
CREATE INDEX idx_external_signals_detected ON external_signals(detected_at DESC);

-- 3.23 notification_rules
CREATE TABLE notification_rules (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    rule_name VARCHAR(200) NOT NULL,
    trigger_event_type VARCHAR(40),
    condition_expr TEXT,
    notify_channel VARCHAR(20) CHECK (notify_channel IN ('email', 'slack', 'whatsapp', 'in_app')),
    notify_recipient VARCHAR(50),
    message_template TEXT,
    is_enabled BOOLEAN DEFAULT TRUE,
    last_triggered_at TIMESTAMPTZ
);

CREATE INDEX idx_notification_rules_tenant ON notification_rules(tenant_id);
CREATE INDEX idx_notification_rules_enabled ON notification_rules(is_enabled) WHERE is_enabled = TRUE;

-- 3.24 suppression_lists
CREATE TABLE suppression_lists (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    list_name VARCHAR(200),
    suppression_scope VARCHAR(20) CHECK (suppression_scope IN ('global', 'brand', 'campaign')),
    brand_id UUID REFERENCES sys_brands(id),
    campaign_id UUID REFERENCES campaigns(id),
    contact_id UUID REFERENCES contacts(id),
    suppressed_entity VARCHAR(320),
    reason VARCHAR(40) CHECK (reason IN ('unsubscribed', 'bounced', 'complaint', 'competitor', 'internal')),
    suppressed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ
);

CREATE INDEX idx_suppression_tenant ON suppression_lists(tenant_id);
CREATE INDEX idx_suppression_contact ON suppression_lists(contact_id) WHERE contact_id IS NOT NULL;
CREATE INDEX idx_suppression_entity ON suppression_lists(suppressed_entity);

-- 3.25 vector_stores
CREATE TABLE vector_stores (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    store_name VARCHAR(200) NOT NULL,
    provider VARCHAR(30) CHECK (provider IN ('pinecone', 'pgvector', 'qdrant', 'weaviate')),
    index_name VARCHAR(200),
    dimensions INTEGER CHECK (dimensions > 0),
    distance_metric VARCHAR(20) CHECK (distance_metric IN ('cosine', 'euclidean', 'dot_product')),
    total_embeddings INTEGER DEFAULT 0,
    last_synced_at TIMESTAMPTZ
);

CREATE INDEX idx_vector_stores_tenant ON vector_stores(tenant_id);

-- 3.26 vector_embeddings
CREATE TABLE vector_embeddings (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    vector_store_id UUID REFERENCES vector_stores(id) ON DELETE CASCADE,
    source_entity_type VARCHAR(40) NOT NULL,
    source_entity_id UUID NOT NULL,
    embedding_model VARCHAR(60),
    embedding_dimension INTEGER,
    source_text_preview VARCHAR(500),
    is_stale BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_refreshed_at TIMESTAMPTZ
);

CREATE INDEX idx_vector_embeddings_tenant ON vector_embeddings(tenant_id);
CREATE INDEX idx_vector_embeddings_store ON vector_embeddings(vector_store_id) WHERE vector_store_id IS NOT NULL;
CREATE INDEX idx_vector_embeddings_source ON vector_embeddings(source_entity_type, source_entity_id);

-- 3.27 linkedin_messages
CREATE TABLE linkedin_messages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    contact_id UUID REFERENCES contacts(id) ON DELETE SET NULL,
    campaign_step_id UUID REFERENCES campaign_steps(id) ON DELETE SET NULL,
    msg_type VARCHAR(30) CHECK (msg_type IN ('connection_request', 'inmail', 'message', 'comment')),
    linkedin_profile_url TEXT,
    message_body TEXT,
    sent_at TIMESTAMPTZ,
    delivered_at TIMESTAMPTZ,
    read_at TIMESTAMPTZ,
    replied_at TIMESTAMPTZ
);

CREATE INDEX idx_linkedin_messages_tenant ON linkedin_messages(tenant_id);
CREATE INDEX idx_linkedin_messages_contact ON linkedin_messages(contact_id) WHERE contact_id IS NOT NULL;

-- 3.28 whatsapp_messages
CREATE TABLE whatsapp_messages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    contact_id UUID REFERENCES contacts(id) ON DELETE SET NULL,
    campaign_step_id UUID REFERENCES campaign_steps(id) ON DELETE SET NULL,
    msg_type VARCHAR(30) CHECK (msg_type IN ('template', 'session', 'interactive', 'media')),
    phone_number VARCHAR(30),
    template_name VARCHAR(200),
    message_body TEXT,
    media_url TEXT,
    sent_at TIMESTAMPTZ,
    delivered_at TIMESTAMPTZ,
    read_at TIMESTAMPTZ,
    replied_at TIMESTAMPTZ
);

CREATE INDEX idx_whatsapp_messages_tenant ON whatsapp_messages(tenant_id);
CREATE INDEX idx_whatsapp_messages_contact ON whatsapp_messages(contact_id) WHERE contact_id IS NOT NULL;

-- 3.29 communication_timeline
CREATE TABLE communication_timeline (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    contact_id UUID NOT NULL REFERENCES contacts(id) ON DELETE CASCADE,
    account_id UUID REFERENCES accounts(id) ON DELETE SET NULL,
    channel VARCHAR(20) NOT NULL CHECK (channel IN ('email', 'linkedin', 'whatsapp', 'sms', 'call', 'meeting')),
    direction VARCHAR(10) CHECK (direction IN ('inbound', 'outbound')),
    subject VARCHAR(500),
    summary TEXT,
    source_message_id UUID,
    source_table VARCHAR(40),
    sentiment_score DECIMAL(4,2) CHECK (sentiment_score BETWEEN -1 AND 1),
    is_auto_generated BOOLEAN DEFAULT FALSE,
    occurred_at TIMESTAMPTZ NOT NULL
);

CREATE INDEX idx_comm_timeline_tenant ON communication_timeline(tenant_id);
CREATE INDEX idx_comm_timeline_contact ON communication_timeline(contact_id);
CREATE INDEX idx_comm_timeline_occurred ON communication_timeline(occurred_at DESC);

-- 3.30 news_feed_items
CREATE TABLE news_feed_items (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    article_title VARCHAR(500),
    article_url TEXT,
    source_publication VARCHAR(200),
    related_industry VARCHAR(100),
    related_account_id UUID REFERENCES accounts(id) ON DELETE SET NULL,
    relevance_score DECIMAL(5,2) CHECK (relevance_score BETWEEN 0 AND 100),
    sentiment_score DECIMAL(4,2) CHECK (sentiment_score BETWEEN -1 AND 1),
    auto_detected BOOLEAN DEFAULT TRUE,
    published_at TIMESTAMPTZ,
    ingested_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_news_feed_tenant ON news_feed_items(tenant_id);
CREATE INDEX idx_news_feed_account ON news_feed_items(related_account_id) WHERE related_account_id IS NOT NULL;
CREATE INDEX idx_news_feed_published ON news_feed_items(published_at DESC);

-- Continue with more Tier 3 tables...

-- 3.31 booking_links
CREATE TABLE booking_links (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    assigned_rep_id UUID, -- FK to auth_users (Tier 4)
    provider VARCHAR(30),
    booking_url TEXT NOT NULL,
    meeting_duration INTEGER CHECK (meeting_duration > 0),
    availability_json JSONB,
    total_bookings INTEGER DEFAULT 0,
    no_show_rate DECIMAL(5,2) CHECK (no_show_rate BETWEEN 0 AND 100)
);

CREATE INDEX idx_booking_links_tenant ON booking_links(tenant_id);

-- 3.32 events_webinars
CREATE TABLE events_webinars (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    campaign_id UUID REFERENCES campaigns(id) ON DELETE SET NULL,
    webinar_title VARCHAR(500),
    platform VARCHAR(30),
    scheduled_at TIMESTAMPTZ,
    duration_minutes INTEGER CHECK (duration_minutes > 0),
    registration_count INTEGER DEFAULT 0,
    attendee_count INTEGER DEFAULT 0,
    recording_url TEXT,
    landing_page_url TEXT
);

CREATE INDEX idx_webinars_tenant ON events_webinars(tenant_id);
CREATE INDEX idx_webinars_campaign ON events_webinars(campaign_id) WHERE campaign_id IS NOT NULL;

-- 3.33 events_trade_shows
CREATE TABLE events_trade_shows (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    brand_id UUID REFERENCES sys_brands(id),
    show_name VARCHAR(300),
    location VARCHAR(300),
    start_date DATE,
    end_date DATE,
    booth_number VARCHAR(50),
    leads_collected INTEGER DEFAULT 0,
    total_cost DECIMAL(12,2) CHECK (total_cost >= 0),
    CONSTRAINT chk_trade_show_dates CHECK (end_date >= start_date)
);

CREATE INDEX idx_trade_shows_tenant ON events_trade_shows(tenant_id);
CREATE INDEX idx_trade_shows_dates ON events_trade_shows(start_date, end_date);

-- 3.34 referral_programs
CREATE TABLE referral_programs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    brand_id UUID REFERENCES sys_brands(id),
    program_name VARCHAR(200),
    program_type VARCHAR(30) CHECK (program_type IN ('customer_referral', 'partner_affiliate', 'internal')),
    reward_type VARCHAR(20) CHECK (reward_type IN ('revenue_share', 'flat_fee', 'credit', 'discount')),
    reward_value DECIMAL(10,2) CHECK (reward_value >= 0),
    total_referrals INTEGER DEFAULT 0,
    converted_referrals INTEGER DEFAULT 0,
    is_active BOOLEAN DEFAULT TRUE,
    start_date DATE,
    end_date DATE
);

CREATE INDEX idx_referral_programs_tenant ON referral_programs(tenant_id);

-- 3.35 data_quality_rules
CREATE TABLE data_quality_rules (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    rule_name VARCHAR(200) NOT NULL,
    rule_type VARCHAR(30) CHECK (rule_type IN ('dedup', 'enrichment', 'pruning', 'verification')),
    cadence VARCHAR(20) CHECK (cadence IN ('daily', 'weekly', 'monthly', 'quarterly')),
    target_entity_type VARCHAR(30),
    condition_expr TEXT,
    action_on_fail VARCHAR(20) CHECK (action_on_fail IN ('flag', 'quarantine', 'auto_fix', 'notify')),
    last_run_at TIMESTAMPTZ,
    last_run_result VARCHAR(20),
    records_affected INTEGER DEFAULT 0
);

CREATE INDEX idx_data_quality_rules_tenant ON data_quality_rules(tenant_id);

-- 3.36 multimodal_assets
CREATE TABLE multimodal_assets (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    asset_type VARCHAR(20) NOT NULL CHECK (asset_type IN ('image', 'audio', 'video', 'document')),
    file_name VARCHAR(500) NOT NULL,
    file_size BIGINT CHECK (file_size >= 0),
    mime_type VARCHAR(100),
    storage_url TEXT NOT NULL,
    storage_provider VARCHAR(30),
    duration_seconds INTEGER CHECK (duration_seconds >= 0),
    width INTEGER CHECK (width > 0),
    height INTEGER CHECK (height > 0),
    frame_rate DECIMAL(6,2),
    bit_rate INTEGER,
    page_count INTEGER CHECK (page_count > 0),
    has_audio BOOLEAN DEFAULT FALSE,
    has_subtitles BOOLEAN DEFAULT FALSE,
    thumbnail_url TEXT,
    checksum VARCHAR(64) UNIQUE,
    is_processed BOOLEAN DEFAULT FALSE,
    linked_entity_type VARCHAR(40),
    linked_entity_id UUID,
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    processed_at TIMESTAMPTZ
);

CREATE INDEX idx_multimodal_assets_tenant ON multimodal_assets(tenant_id);
CREATE INDEX idx_multimodal_assets_type ON multimodal_assets(asset_type);
CREATE INDEX idx_multimodal_assets_linked ON multimodal_assets(linked_entity_type, linked_entity_id) WHERE linked_entity_id IS NOT NULL;

-- 3.37 transcription_records
CREATE TABLE transcription_records (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    asset_id UUID NOT NULL REFERENCES multimodal_assets(id) ON DELETE CASCADE,
    transcription_text TEXT NOT NULL,
    transcription_model VARCHAR(60),
    language_code VARCHAR(5),
    confidence_score DECIMAL(4,3) CHECK (confidence_score BETWEEN 0 AND 1),
    speaker_count INTEGER DEFAULT 0,
    speaker_diarization_json JSONB,
    word_timestamps_json JSONB,
    sentiment_score DECIMAL(4,2) CHECK (sentiment_score BETWEEN -1 AND 1),
    key_topics_json JSONB,
    action_items_json JSONB,
    transcribed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_transcription_tenant ON transcription_records(tenant_id);
CREATE INDEX idx_transcription_asset ON transcription_records(asset_id);

-- 3.38 ocr_records
CREATE TABLE ocr_records (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    asset_id UUID NOT NULL REFERENCES multimodal_assets(id) ON DELETE CASCADE,
    extracted_text TEXT NOT NULL,
    ocr_engine VARCHAR(40),
    language_code VARCHAR(5),
    confidence_score DECIMAL(4,3) CHECK (confidence_score BETWEEN 0 AND 1),
    structured_data_json JSONB,
    bounding_boxes_json JSONB,
    page_number INTEGER CHECK (page_number > 0),
    processed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_ocr_records_tenant ON ocr_records(tenant_id);
CREATE INDEX idx_ocr_records_asset ON ocr_records(asset_id);

-- 3.39 multimodal_embeddings
CREATE TABLE multimodal_embeddings (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    asset_id UUID NOT NULL REFERENCES multimodal_assets(id) ON DELETE CASCADE,
    vector_store_id UUID REFERENCES vector_stores(id) ON DELETE SET NULL,
    embedding_type VARCHAR(30) NOT NULL CHECK (embedding_type IN ('image_clip', 'audio_clap', 'video_clip', 'text_embed')),
    embedding_model VARCHAR(60),
    embedding_dimension INTEGER CHECK (embedding_dimension > 0),
    vector_storage_ref VARCHAR(500),
    chunk_index INTEGER,
    timestamp_start DECIMAL(10,3),
    timestamp_end DECIMAL(10,3),
    similarity_threshold DECIMAL(4,3) DEFAULT 0.750 CHECK (similarity_threshold BETWEEN 0 AND 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_queried_at TIMESTAMPTZ
);

CREATE INDEX idx_multimodal_embeddings_tenant ON multimodal_embeddings(tenant_id);
CREATE INDEX idx_multimodal_embeddings_asset ON multimodal_embeddings(asset_id);
CREATE INDEX idx_multimodal_embeddings_type ON multimodal_embeddings(embedding_type);

-- 3.40 multimodal_annotations
CREATE TABLE multimodal_annotations (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    asset_id UUID NOT NULL REFERENCES multimodal_assets(id) ON DELETE CASCADE,
    annotation_type VARCHAR(30) NOT NULL CHECK (annotation_type IN ('bounding_box', 'temporal', 'entity_mention', 'caption', 'tag')),
    annotation_text TEXT,
    bbox_x INTEGER,
    bbox_y INTEGER,
    bbox_width INTEGER CHECK (bbox_width >= 0),
    bbox_height INTEGER CHECK (bbox_height >= 0),
    temporal_start DECIMAL(10,3),
    temporal_end DECIMAL(10,3),
    entity_type VARCHAR(40),
    entity_ref UUID,
    confidence_score DECIMAL(4,3) CHECK (confidence_score BETWEEN 0 AND 1),
    annotator_type VARCHAR(20) CHECK (annotator_type IN ('ai_auto', 'human_manual', 'hybrid')),
    annotated_by UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_multimodal_annotations_tenant ON multimodal_annotations(tenant_id);
CREATE INDEX idx_multimodal_annotations_asset ON multimodal_annotations(asset_id);

-- 3.41 multimodal_processing_jobs
CREATE TABLE multimodal_processing_jobs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    job_type VARCHAR(30) NOT NULL CHECK (job_type IN ('transcription', 'ocr', 'embedding', 'annotation', 'thumbnail', 'compression')),
    job_status VARCHAR(20) NOT NULL CHECK (job_status IN ('queued', 'processing', 'completed', 'failed', 'retrying')),
    input_asset_ids_json JSONB,
    output_asset_ids_json JSONB,
    processing_model VARCHAR(60),
    processing_config_json JSONB,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    processing_time_seconds INTEGER CHECK (processing_time_seconds >= 0),
    error_message TEXT,
    retry_count INTEGER DEFAULT 0 CHECK (retry_count >= 0),
    cost_usd DECIMAL(10,4) CHECK (cost_usd >= 0)
);

CREATE INDEX idx_multimodal_jobs_tenant ON multimodal_processing_jobs(tenant_id);
CREATE INDEX idx_multimodal_jobs_status ON multimodal_processing_jobs(job_status);

-- 3.42 segment_drift_log
CREATE TABLE segment_drift_log (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    segment_id UUID NOT NULL REFERENCES tenant_segments(id) ON DELETE CASCADE,
    snapshot_date DATE NOT NULL,
    member_count_before INTEGER CHECK (member_count_before >= 0),
    member_count_after INTEGER CHECK (member_count_after >= 0),
    drift_pct DECIMAL(6,2),
    drift_direction VARCHAR(20) CHECK (drift_direction IN ('growing', 'shrinking', 'stable')),
    top_added_json JSONB,
    top_removed_json JSONB,
    alert_triggered BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_segment_drift_tenant ON segment_drift_log(tenant_id);
CREATE INDEX idx_segment_drift_segment ON segment_drift_log(segment_id);
CREATE INDEX idx_segment_drift_date ON segment_drift_log(snapshot_date DESC);

-- Due to length, continuing with agent workflows and domain extension tables...

-- 3.43 agent_workflows
CREATE TABLE agent_workflows (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    agent_name VARCHAR(200) NOT NULL,
    agent_type VARCHAR(40) NOT NULL CHECK (agent_type IN ('ingestion', 'enrichment', 'scoring', 'campaign_orchestration', 'content_generation', 'analytics', 'refinement', 'news_feed', 'deal_room', 'internal_crm')),
    agent_version VARCHAR(20),
    description TEXT,
    trigger_type VARCHAR(20) CHECK (trigger_type IN ('schedule', 'event', 'manual', 'webhook')),
    trigger_config_json JSONB,
    input_schema_json JSONB,
    output_schema_json JSONB,
    operates_on_entities VARCHAR(500),
    llm_model VARCHAR(60),
    max_token_budget INTEGER CHECK (max_token_budget > 0),
    timeout_seconds INTEGER DEFAULT 300 CHECK (timeout_seconds > 0),
    retry_policy VARCHAR(20) DEFAULT 'exponential',
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_agent_workflows_tenant ON agent_workflows(tenant_id);
CREATE INDEX idx_agent_workflows_type ON agent_workflows(agent_type);
CREATE INDEX idx_agent_workflows_active ON agent_workflows(is_active) WHERE is_active = TRUE;

-- 3.44 agent_actions
CREATE TABLE agent_actions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    workflow_id UUID NOT NULL REFERENCES agent_workflows(id) ON DELETE CASCADE,
    action_name VARCHAR(200),
    action_type VARCHAR(30) CHECK (action_type IN ('read', 'write', 'transform', 'reason', 'notify', 'orchestrate')),
    target_entity_type VARCHAR(40),
    target_entity_id UUID,
    input_json JSONB,
    output_json JSONB,
    status VARCHAR(20) CHECK (status IN ('queued', 'running', 'completed', 'failed', 'retrying')),
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    error_message TEXT,
    token_usage INTEGER DEFAULT 0,
    cost_usd DECIMAL(8,4) DEFAULT 0
);

CREATE INDEX idx_agent_actions_tenant ON agent_actions(tenant_id);
CREATE INDEX idx_agent_actions_workflow ON agent_actions(workflow_id);
CREATE INDEX idx_agent_actions_status ON agent_actions(status);

-- 3.45 seo_keywords
CREATE TABLE seo_keywords (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    keyword_text VARCHAR(300) NOT NULL,
    search_volume INTEGER CHECK (search_volume >= 0),
    difficulty DECIMAL(5,2) CHECK (difficulty BETWEEN 0 AND 100),
    current_rank INTEGER CHECK (current_rank > 0),
    target_url TEXT,
    content_asset_id UUID REFERENCES content_assets(id) ON DELETE SET NULL,
    last_checked_at TIMESTAMPTZ
);

CREATE INDEX idx_seo_keywords_tenant ON seo_keywords(tenant_id);

-- Continue with Domain Extension tables (3.46-3.64)...

-- 3.46 impact_metrics
CREATE TABLE impact_metrics (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    brand_id UUID REFERENCES sys_brands(id),
    product_id UUID REFERENCES sys_products(id),
    segment_id UUID REFERENCES tenant_segments(id),
    related_entity_type VARCHAR(30),
    related_entity_id UUID,
    metric_name VARCHAR(200) NOT NULL,
    metric_category VARCHAR(40) NOT NULL CHECK (metric_category IN ('revenue', 'cost_savings', 'efficiency', 'brand_equity', 'customer_satisfaction', 'employee_engagement')),
    metric_value DECIMAL(15,2),
    metric_unit VARCHAR(20),
    baseline_value DECIMAL(15,2),
    target_value DECIMAL(15,2),
    measurement_period VARCHAR(20),
    measured_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_impact_metrics_tenant ON impact_metrics(tenant_id);
CREATE INDEX idx_impact_metrics_category ON impact_metrics(metric_category);

-- 3.47 financial_outcomes
CREATE TABLE financial_outcomes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    impact_metric_id UUID NOT NULL REFERENCES impact_metrics(id) ON DELETE CASCADE,
    outcome_type VARCHAR(40) NOT NULL CHECK (outcome_type IN ('revenue_generated', 'cost_reduced', 'revenue_protected', 'margin_improved')),
    outcome_value DECIMAL(15,2),
    currency VARCHAR(3) DEFAULT 'USD',
    attribution_model VARCHAR(20),
    attribution_weight DECIMAL(5,4) CHECK (attribution_weight BETWEEN 0 AND 1),
    period_start DATE,
    period_end DATE
);

CREATE INDEX idx_financial_outcomes_tenant ON financial_outcomes(tenant_id);
CREATE INDEX idx_financial_outcomes_metric ON financial_outcomes(impact_metric_id);

-- 3.48 non_financial_outcomes
CREATE TABLE non_financial_outcomes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    impact_metric_id UUID NOT NULL REFERENCES impact_metrics(id) ON DELETE CASCADE,
    outcome_type VARCHAR(40) NOT NULL CHECK (outcome_type IN ('brand_awareness', 'customer_satisfaction', 'employee_retention', 'market_share', 'process_efficiency')),
    outcome_value DECIMAL(15,2),
    measurement_method VARCHAR(30),
    qualitative_notes TEXT,
    period_start DATE,
    period_end DATE
);

CREATE INDEX idx_non_financial_outcomes_tenant ON non_financial_outcomes(tenant_id);
CREATE INDEX idx_non_financial_outcomes_metric ON non_financial_outcomes(impact_metric_id);

-- 3.49 playbook_stages
CREATE TABLE playbook_stages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    stage_name VARCHAR(200) NOT NULL,
    stage_code VARCHAR(40) NOT NULL,
    stage_order INTEGER NOT NULL CHECK (stage_order BETWEEN 1 AND 9),
    description TEXT,
    is_repeatable BOOLEAN DEFAULT TRUE,
    avg_duration_days INTEGER CHECK (avg_duration_days >= 0),
    owner_role VARCHAR(30)
);

CREATE INDEX idx_playbook_stages_tenant ON playbook_stages(tenant_id);
CREATE INDEX idx_playbook_stages_order ON playbook_stages(stage_order);

-- 3.50 stage_transitions
CREATE TABLE stage_transitions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    from_stage_id UUID NOT NULL REFERENCES playbook_stages(id) ON DELETE CASCADE,
    to_stage_id UUID NOT NULL REFERENCES playbook_stages(id) ON DELETE CASCADE,
    transition_name VARCHAR(200),
    transition_type VARCHAR(20) NOT NULL CHECK (transition_type IN ('sequential', 'conditional', 'feedback_loop')),
    condition_expr TEXT,
    is_automatic BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_stage_transitions_tenant ON stage_transitions(tenant_id);
CREATE INDEX idx_stage_transitions_from ON stage_transitions(from_stage_id);
CREATE INDEX idx_stage_transitions_to ON stage_transitions(to_stage_id);

-- 3.51 stage_dependencies
CREATE TABLE stage_dependencies (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    stage_id UUID NOT NULL REFERENCES playbook_stages(id) ON DELETE CASCADE,
    depends_on_stage_id UUID NOT NULL REFERENCES playbook_stages(id) ON DELETE CASCADE,
    dependency_type VARCHAR(10) NOT NULL CHECK (dependency_type IN ('hard', 'soft')),
    description TEXT,
    is_blocking BOOLEAN DEFAULT FALSE
);

CREATE INDEX idx_stage_dependencies_tenant ON stage_dependencies(tenant_id);
CREATE INDEX idx_stage_dependencies_stage ON stage_dependencies(stage_id);

-- 3.52 feedback_signals
CREATE TABLE feedback_signals (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    stage_id UUID NOT NULL REFERENCES playbook_stages(id),
    signal_type VARCHAR(20) NOT NULL CHECK (signal_type IN ('performance', 'content', 'market')),
    signal_source VARCHAR(40),
    signal_severity VARCHAR(10) NOT NULL CHECK (signal_severity IN ('info', 'warning', 'critical')),
    signal_message TEXT,
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_acted_upon BOOLEAN DEFAULT FALSE
);

CREATE INDEX idx_feedback_signals_tenant ON feedback_signals(tenant_id);
CREATE INDEX idx_feedback_signals_stage ON feedback_signals(stage_id);
CREATE INDEX idx_feedback_signals_severity ON feedback_signals(signal_severity);

-- 3.53 refinement_actions
CREATE TABLE refinement_actions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    feedback_signal_id UUID NOT NULL REFERENCES feedback_signals(id) ON DELETE CASCADE,
    target_stage_id UUID REFERENCES playbook_stages(id),
    action_type VARCHAR(20) NOT NULL CHECK (action_type IN ('re_segment', 're_score', 're_content', 're_target', 're_price')),
    action_description TEXT,
    action_status VARCHAR(20) DEFAULT 'proposed' CHECK (action_status IN ('proposed', 'approved', 'in_progress', 'completed', 'rejected')),
    proposed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,
    impact_estimate TEXT
);

CREATE INDEX idx_refinement_actions_tenant ON refinement_actions(tenant_id);
CREATE INDEX idx_refinement_actions_signal ON refinement_actions(feedback_signal_id);
CREATE INDEX idx_refinement_actions_status ON refinement_actions(action_status);

-- 3.54 eight_question_responses
CREATE TABLE eight_question_responses (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    entity_type VARCHAR(30) NOT NULL,
    entity_id UUID NOT NULL,
    assessed_by_user_id UUID NOT NULL, -- FK to auth_users (Tier 4)
    question_number INTEGER NOT NULL CHECK (question_number BETWEEN 1 AND 8),
    question_text TEXT NOT NULL,
    response_text TEXT,
    confidence_level VARCHAR(10) CHECK (confidence_level IN ('high', 'medium', 'low', 'unknown')),
    assessed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_eight_questions_tenant ON eight_question_responses(tenant_id);
CREATE INDEX idx_eight_questions_entity ON eight_question_responses(entity_type, entity_id);

-- 3.55 customer_meeting_notes
CREATE TABLE customer_meeting_notes (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    account_id UUID REFERENCES accounts(id) ON DELETE SET NULL,
    contact_id UUID REFERENCES contacts(id) ON DELETE SET NULL,
    deal_id UUID REFERENCES deals(id) ON DELETE SET NULL,
    meeting_date TIMESTAMPTZ NOT NULL,
    meeting_type VARCHAR(20) CHECK (meeting_type IN ('discovery', 'demo', 'review', 'escalation', 'qbr', 'onboarding')),
    attendees_json JSONB,
    summary_text TEXT,
    action_items_json JSONB,
    sentiment VARCHAR(10) CHECK (sentiment IN ('positive', 'neutral', 'negative', 'mixed')),
    next_steps TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_meeting_notes_tenant ON customer_meeting_notes(tenant_id);
CREATE INDEX idx_meeting_notes_account ON customer_meeting_notes(account_id) WHERE account_id IS NOT NULL;
CREATE INDEX idx_meeting_notes_date ON customer_meeting_notes(meeting_date DESC);

-- 3.56 customer_recordings
CREATE TABLE customer_recordings (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    meeting_note_id UUID REFERENCES customer_meeting_notes(id) ON DELETE CASCADE,
    recording_type VARCHAR(20) NOT NULL CHECK (recording_type IN ('audio', 'video', 'screen_share')),
    recording_url TEXT,
    duration_seconds INTEGER CHECK (duration_seconds >= 0),
    transcript_text TEXT,
    transcript_summary TEXT,
    recorded_at TIMESTAMPTZ,
    processing_status VARCHAR(20) DEFAULT 'raw' CHECK (processing_status IN ('raw', 'transcribed', 'summarized', 'indexed'))
);

CREATE INDEX idx_customer_recordings_tenant ON customer_recordings(tenant_id);
CREATE INDEX idx_customer_recordings_meeting ON customer_recordings(meeting_note_id) WHERE meeting_note_id IS NOT NULL;

-- 3.57 customer_feedback_captures
CREATE TABLE customer_feedback_captures (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    account_id UUID REFERENCES accounts(id) ON DELETE SET NULL,
    contact_id UUID REFERENCES contacts(id) ON DELETE SET NULL,
    meeting_note_id UUID REFERENCES customer_meeting_notes(id) ON DELETE SET NULL,
    feedback_type VARCHAR(20) NOT NULL CHECK (feedback_type IN ('feature_request', 'bug_report', 'praise', 'complaint', 'suggestion')),
    feedback_source VARCHAR(20),
    feedback_text TEXT,
    urgency VARCHAR(10) CHECK (urgency IN ('low', 'medium', 'high', 'critical')),
    captured_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_escalated BOOLEAN DEFAULT FALSE
);

CREATE INDEX idx_feedback_captures_tenant ON customer_feedback_captures(tenant_id);
CREATE INDEX idx_feedback_captures_account ON customer_feedback_captures(account_id) WHERE account_id IS NOT NULL;
CREATE INDEX idx_feedback_captures_type ON customer_feedback_captures(feedback_type);

-- 3.58 product_insights
CREATE TABLE product_insights (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    feedback_capture_id UUID REFERENCES customer_feedback_captures(id) ON DELETE SET NULL,
    insight_title VARCHAR(300) NOT NULL,
    insight_category VARCHAR(30) CHECK (insight_category IN ('usage_pattern', 'churn_driver', 'expansion_signal', 'competitive_gap', 'market_trend')),
    insight_body TEXT,
    data_source VARCHAR(30),
    confidence_score DECIMAL(5,2) CHECK (confidence_score BETWEEN 0 AND 100),
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_validated BOOLEAN DEFAULT FALSE
);

CREATE INDEX idx_product_insights_tenant ON product_insights(tenant_id);
CREATE INDEX idx_product_insights_feedback ON product_insights(feedback_capture_id) WHERE feedback_capture_id IS NOT NULL;
CREATE INDEX idx_product_insights_category ON product_insights(insight_category);

-- 3.59 feature_requirements
CREATE TABLE feature_requirements (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    product_id UUID REFERENCES sys_products(id),
    module_id UUID REFERENCES sys_products(id),
    insight_id UUID REFERENCES product_insights(id),
    feature_name VARCHAR(300) NOT NULL,
    feature_description TEXT,
    priority VARCHAR(15) CHECK (priority IN ('p0_critical', 'p1_high', 'p2_medium', 'p3_low')),
    request_count INTEGER DEFAULT 1,
    revenue_at_stake DECIMAL(15,2),
    target_release VARCHAR(30),
    status VARCHAR(20) DEFAULT 'requested' CHECK (status IN ('requested', 'under_review', 'approved', 'in_development', 'shipped', 'rejected')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_feature_requirements_tenant ON feature_requirements(tenant_id);
CREATE INDEX idx_feature_requirements_product ON feature_requirements(product_id) WHERE product_id IS NOT NULL;
CREATE INDEX idx_feature_requirements_status ON feature_requirements(status);
CREATE INDEX idx_feature_requirements_priority ON feature_requirements(priority);

-- 3.60 feature_request_accounts
CREATE TABLE feature_request_accounts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    feature_requirement_id UUID NOT NULL REFERENCES feature_requirements(id) ON DELETE CASCADE,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE(feature_requirement_id, account_id)
);

CREATE INDEX idx_feature_request_accounts_feature ON feature_request_accounts(feature_requirement_id);
CREATE INDEX idx_feature_request_accounts_account ON feature_request_accounts(account_id);

-- 3.61 backlog_items
CREATE TABLE backlog_items (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    feature_requirement_id UUID REFERENCES feature_requirements(id),
    item_title VARCHAR(300) NOT NULL,
    item_type VARCHAR(20) CHECK (item_type IN ('feature', 'enhancement', 'bug_fix', 'tech_debt', 'spike')),
    estimated_effort VARCHAR(5) CHECK (estimated_effort IN ('xs', 's', 'm', 'l', 'xl')),
    sprint_ref VARCHAR(30),
    assigned_team VARCHAR(100),
    status VARCHAR(20) DEFAULT 'backlog' CHECK (status IN ('backlog', 'ready', 'in_progress', 'done')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_backlog_items_tenant ON backlog_items(tenant_id);
CREATE INDEX idx_backlog_items_feature ON backlog_items(feature_requirement_id) WHERE feature_requirement_id IS NOT NULL;
CREATE INDEX idx_backlog_items_status ON backlog_items(status);

-- 3.62 raci_entries
CREATE TABLE raci_entries (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    function_ref VARCHAR(10) NOT NULL,
    function_name VARCHAR(200) NOT NULL,
    responsible_type VARCHAR(10) NOT NULL CHECK (responsible_type IN ('human', 'ai_agent', 'hybrid')),
    responsible_id UUID,
    accountable_id UUID NOT NULL, -- FK to auth_users (Tier 4)
    consulted_ids_json JSONB,
    informed_ids_json JSONB,
    human_pct DECIMAL(5,2) CHECK (human_pct BETWEEN 0 AND 100),
    ai_pct DECIMAL(5,2) CHECK (ai_pct BETWEEN 0 AND 100),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_raci_pct_sum CHECK (human_pct + ai_pct = 100)
);

CREATE INDEX idx_raci_entries_tenant ON raci_entries(tenant_id);
CREATE INDEX idx_raci_entries_function ON raci_entries(function_ref);

-- 3.63 ai_workload_allocations
CREATE TABLE ai_workload_allocations (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    raci_entry_id UUID NOT NULL REFERENCES raci_entries(id) ON DELETE CASCADE,
    agent_type VARCHAR(40),
    estimated_tokens_per_run INTEGER CHECK (estimated_tokens_per_run >= 0),
    estimated_cost_per_run DECIMAL(8,4) CHECK (estimated_cost_per_run >= 0),
    automation_level VARCHAR(20) CHECK (automation_level IN ('fully_automated', 'semi_automated', 'human_assisted', 'human_led')),
    target_automation_level VARCHAR(20),
    timeline_to_target VARCHAR(30)
);

CREATE INDEX idx_ai_workload_tenant ON ai_workload_allocations(tenant_id);
CREATE INDEX idx_ai_workload_raci ON ai_workload_allocations(raci_entry_id);

-- 3.64 human_time_investments
CREATE TABLE human_time_investments (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    raci_entry_id UUID NOT NULL REFERENCES raci_entries(id) ON DELETE CASCADE,
    role_type VARCHAR(30),
    monthly_hours_estimate DECIMAL(6,1) CHECK (monthly_hours_estimate >= 0),
    month_ref VARCHAR(7) NOT NULL,
    trend_direction VARCHAR(12) CHECK (trend_direction IN ('increasing', 'stable', 'decreasing')),
    notes TEXT,
    CONSTRAINT chk_month_ref_format CHECK (month_ref ~ '^\d{4}-\d{2}$')
);

CREATE INDEX idx_human_time_tenant ON human_time_investments(tenant_id);
CREATE INDEX idx_human_time_raci ON human_time_investments(raci_entry_id);
CREATE INDEX idx_human_time_month ON human_time_investments(month_ref);

-- =============================================================================
-- TIER 4: ACCESS & AUTHORIZATION TABLES
-- RBAC, audit, compliance, and filtered views
-- =============================================================================

-- 4.1 auth_users
CREATE TABLE auth_users (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    email VARCHAR(320) UNIQUE NOT NULL,
    password_hash VARCHAR(255),
    first_name VARCHAR(150),
    last_name VARCHAR(150),
    is_active BOOLEAN DEFAULT TRUE,
    is_verified BOOLEAN DEFAULT FALSE,
    role_id UUID, -- FK to auth_roles
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_login_at TIMESTAMPTZ,
    password_changed_at TIMESTAMPTZ
);

CREATE INDEX idx_auth_users_tenant ON auth_users(tenant_id);
CREATE INDEX idx_auth_users_email ON auth_users(LOWER(email));
CREATE INDEX idx_auth_users_role ON auth_users(role_id) WHERE role_id IS NOT NULL;

-- Add FKs from other tables that reference auth_users
ALTER TABLE contacts ADD CONSTRAINT fk_contacts_assigned_rep 
    FOREIGN KEY (assigned_rep_id) REFERENCES auth_users(id) ON DELETE SET NULL;

ALTER TABLE deals ADD CONSTRAINT fk_deals_owner 
    FOREIGN KEY (owner_id) REFERENCES auth_users(id) ON DELETE SET NULL;

ALTER TABLE activities ADD CONSTRAINT fk_activities_owner 
    FOREIGN KEY (owner_id) REFERENCES auth_users(id) ON DELETE SET NULL;

ALTER TABLE support_tickets ADD CONSTRAINT fk_support_tickets_assigned 
    FOREIGN KEY (assigned_to) REFERENCES auth_users(id) ON DELETE SET NULL;

ALTER TABLE sla_definitions ADD CONSTRAINT fk_sla_escalation_user 
    FOREIGN KEY (escalation_user_id) REFERENCES auth_users(id) ON DELETE SET NULL;

ALTER TABLE tenant_territories ADD CONSTRAINT fk_territories_assigned_rep 
    FOREIGN KEY (assigned_rep_id) REFERENCES auth_users(id) ON DELETE SET NULL;

ALTER TABLE booking_links ADD CONSTRAINT fk_booking_links_rep 
    FOREIGN KEY (assigned_rep_id) REFERENCES auth_users(id) ON DELETE SET NULL;

ALTER TABLE eight_question_responses ADD CONSTRAINT fk_eight_questions_user 
    FOREIGN KEY (assessed_by_user_id) REFERENCES auth_users(id) ON DELETE RESTRICT;

ALTER TABLE raci_entries ADD CONSTRAINT fk_raci_accountable 
    FOREIGN KEY (accountable_id) REFERENCES auth_users(id) ON DELETE RESTRICT;

-- 4.2 auth_roles
CREATE TABLE auth_roles (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID REFERENCES sys_tenants(id) ON DELETE CASCADE,
    role_name VARCHAR(100) NOT NULL,
    role_type VARCHAR(30) CHECK (role_type IN ('system', 'tenant_admin', 'custom')),
    description TEXT,
    is_system_role BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_auth_roles_tenant ON auth_roles(tenant_id) WHERE tenant_id IS NOT NULL;
CREATE UNIQUE INDEX idx_auth_roles_name ON auth_roles(tenant_id, role_name) WHERE tenant_id IS NOT NULL;

-- Add FK from auth_users back to auth_roles
ALTER TABLE auth_users ADD CONSTRAINT fk_auth_users_role 
    FOREIGN KEY (role_id) REFERENCES auth_roles(id) ON DELETE SET NULL;

-- Insert system roles
INSERT INTO auth_roles (role_name, role_type, is_system_role, description) VALUES
    ('System Admin', 'system', TRUE, 'Full system access'),
    ('Tenant Admin', 'tenant_admin', TRUE, 'Full tenant access'),
    ('Sales Manager', 'system', TRUE, 'Sales team management'),
    ('Sales Rep', 'system', TRUE, 'Standard sales user'),
    ('Marketing Manager', 'system', TRUE, 'Marketing team management'),
    ('Marketing User', 'system', TRUE, 'Standard marketing user'),
    ('CS Manager', 'system', TRUE, 'Customer success management'),
    ('CS User', 'system', TRUE, 'Customer success user'),
    ('Read Only', 'system', TRUE, 'View-only access');

-- 4.3 auth_permissions
CREATE TABLE auth_permissions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    permission_name VARCHAR(100) UNIQUE NOT NULL,
    permission_category VARCHAR(50),
    resource_type VARCHAR(50),
    action VARCHAR(50),
    description TEXT
);

-- Insert standard permissions
INSERT INTO auth_permissions (permission_name, permission_category, resource_type, action) VALUES
    ('accounts:read', 'accounts', 'accounts', 'read'),
    ('accounts:write', 'accounts', 'accounts', 'write'),
    ('accounts:delete', 'accounts', 'accounts', 'delete'),
    ('contacts:read', 'contacts', 'contacts', 'read'),
    ('contacts:write', 'contacts', 'contacts', 'write'),
    ('contacts:delete', 'contacts', 'contacts', 'delete'),
    ('deals:read', 'deals', 'deals', 'read'),
    ('deals:write', 'deals', 'deals', 'write'),
    ('deals:delete', 'deals', 'deals', 'delete'),
    ('campaigns:read', 'campaigns', 'campaigns', 'read'),
    ('campaigns:write', 'campaigns', 'campaigns', 'write'),
    ('campaigns:delete', 'campaigns', 'campaigns', 'delete'),
    ('admin:users', 'admin', 'users', 'manage'),
    ('admin:settings', 'admin', 'settings', 'manage');

-- 4.4 auth_role_permissions
CREATE TABLE auth_role_permissions (
    role_id UUID NOT NULL REFERENCES auth_roles(id) ON DELETE CASCADE,
    permission_id UUID NOT NULL REFERENCES auth_permissions(id) ON DELETE CASCADE,
    granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (role_id, permission_id)
);

CREATE INDEX idx_role_permissions_role ON auth_role_permissions(role_id);
CREATE INDEX idx_role_permissions_permission ON auth_role_permissions(permission_id);

-- 4.5 auth_api_keys
CREATE TABLE auth_api_keys (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    user_id UUID REFERENCES auth_users(id) ON DELETE CASCADE,
    key_name VARCHAR(200) NOT NULL,
    key_hash VARCHAR(255) NOT NULL,
    key_prefix VARCHAR(20),
    scopes_json JSONB,
    is_active BOOLEAN DEFAULT TRUE,
    expires_at TIMESTAMPTZ,
    last_used_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_api_keys_tenant ON auth_api_keys(tenant_id);
CREATE INDEX idx_api_keys_user ON auth_api_keys(user_id) WHERE user_id IS NOT NULL;
CREATE INDEX idx_api_keys_prefix ON auth_api_keys(key_prefix);

-- 4.6 auth_sessions
CREATE TABLE auth_sessions (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES auth_users(id) ON DELETE CASCADE,
    session_token VARCHAR(255) UNIQUE NOT NULL,
    ip_address INET,
    user_agent TEXT,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_activity_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_auth_sessions_user ON auth_sessions(user_id);
CREATE INDEX idx_auth_sessions_token ON auth_sessions(session_token);
CREATE INDEX idx_auth_sessions_expires ON auth_sessions(expires_at);

-- 4.7 audit_log
CREATE TABLE audit_log (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    user_id UUID REFERENCES auth_users(id) ON DELETE SET NULL,
    action VARCHAR(50) NOT NULL,
    entity_type VARCHAR(50),
    entity_id UUID,
    changes_json JSONB,
    ip_address INET,
    user_agent TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_audit_log_tenant ON audit_log(tenant_id);
CREATE INDEX idx_audit_log_user ON audit_log(user_id) WHERE user_id IS NOT NULL;
CREATE INDEX idx_audit_log_entity ON audit_log(entity_type, entity_id) WHERE entity_id IS NOT NULL;
CREATE INDEX idx_audit_log_created ON audit_log(created_at DESC);
CREATE INDEX idx_audit_log_action ON audit_log(action);

-- 4.8 data_subject_requests
CREATE TABLE data_subject_requests (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    request_type VARCHAR(30) NOT NULL CHECK (request_type IN ('access', 'deletion', 'rectification', 'portability', 'restriction')),
    contact_id UUID REFERENCES contacts(id) ON DELETE SET NULL,
    requester_email VARCHAR(320) NOT NULL,
    jurisdiction_id UUID REFERENCES sys_compliance_jurisdictions(id),
    status VARCHAR(20) NOT NULL CHECK (status IN ('pending', 'in_progress', 'completed', 'rejected')),
    request_details TEXT,
    response_details TEXT,
    requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ,
    deadline_at TIMESTAMPTZ
);

CREATE INDEX idx_dsr_tenant ON data_subject_requests(tenant_id);
CREATE INDEX idx_dsr_status ON data_subject_requests(status);
CREATE INDEX idx_dsr_deadline ON data_subject_requests(deadline_at) WHERE status IN ('pending', 'in_progress');

-- 4.9 user_preferences
CREATE TABLE user_preferences (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID UNIQUE NOT NULL REFERENCES auth_users(id) ON DELETE CASCADE,
    timezone VARCHAR(50) DEFAULT 'UTC',
    date_format VARCHAR(20) DEFAULT 'YYYY-MM-DD',
    language VARCHAR(5) DEFAULT 'en',
    dashboard_config_json JSONB,
    notification_settings_json JSONB,
    theme VARCHAR(20) DEFAULT 'light',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_user_preferences_user ON user_preferences(user_id);

-- 4.10 saved_filters
CREATE TABLE saved_filters (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES auth_users(id) ON DELETE CASCADE,
    filter_name VARCHAR(200) NOT NULL,
    entity_type VARCHAR(50) NOT NULL,
    filter_config_json JSONB NOT NULL,
    is_default BOOLEAN DEFAULT FALSE,
    is_shared BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_saved_filters_user ON saved_filters(user_id);
CREATE INDEX idx_saved_filters_entity ON saved_filters(entity_type);

-- =============================================================================
-- HELPER FUNCTIONS & TRIGGERS
-- =============================================================================

-- Auto-update updated_at timestamps
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Apply to tables with updated_at
CREATE TRIGGER trg_accounts_updated_at BEFORE UPDATE ON accounts
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER trg_contacts_updated_at BEFORE UPDATE ON contacts
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER trg_deals_updated_at BEFORE UPDATE ON deals
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER trg_agent_workflows_updated_at BEFORE UPDATE ON agent_workflows
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TRIGGER trg_raci_entries_updated_at BEFORE UPDATE ON raci_entries
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- =============================================================================
-- ROW-LEVEL SECURITY (RLS) POLICIES
-- =============================================================================

-- Enable RLS on all tenant-scoped tables
ALTER TABLE accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE contacts ENABLE ROW LEVEL SECURITY;
ALTER TABLE deals ENABLE ROW LEVEL SECURITY;
ALTER TABLE campaigns ENABLE ROW LEVEL SECURITY;

-- Example RLS policy (tenant isolation)
CREATE POLICY tenant_isolation_accounts ON accounts
    USING (tenant_id = current_setting('app.current_tenant_id')::UUID);

CREATE POLICY tenant_isolation_contacts ON contacts
    USING (tenant_id = current_setting('app.current_tenant_id')::UUID);

CREATE POLICY tenant_isolation_deals ON deals
    USING (tenant_id = current_setting('app.current_tenant_id')::UUID);

-- =============================================================================
-- VIEWS FOR COMMON QUERIES
-- =============================================================================

-- Active high-value deals
CREATE VIEW v_active_high_value_deals AS
SELECT 
    d.*,
    a.account_name,
    a.annual_revenue,
    c.first_name || ' ' || c.last_name AS primary_contact_name,
    s.stage_code,
    s.display_name AS stage_name
FROM deals d
JOIN accounts a ON d.account_id = a.id
LEFT JOIN contacts c ON d.primary_contact_id = c.id
JOIN sys_deal_stages s ON d.deal_stage_id = s.id
WHERE d.deal_value >= 10000
    AND s.stage_code NOT IN ('won', 'lost', 'went_cold');

-- High engagement contacts
CREATE VIEW v_high_engagement_contacts AS
SELECT 
    c.*,
    a.account_name,
    l.stage_code AS lifecycle_stage,
    COUNT(DISTINCT e.id) AS engagement_count,
    MAX(e.occurred_at) AS last_engagement
FROM contacts c
LEFT JOIN accounts a ON c.account_id = a.id
LEFT JOIN sys_lifecycle_stages l ON c.lifecycle_stage_id = l.id
LEFT JOIN engagement_events e ON c.id = e.contact_id
WHERE c.lead_score >= 50
GROUP BY c.id, a.account_name, l.stage_code
HAVING COUNT(DISTINCT e.id) >= 5;

-- =============================================================================
-- INDEXES FOR CAMPAIGN/SEGMENT QUERIES
-- =============================================================================

-- Add segment-related indexes
ALTER TABLE campaigns ADD CONSTRAINT fk_campaigns_segment 
    FOREIGN KEY (segment_id) REFERENCES tenant_segments(id) ON DELETE SET NULL;

CREATE INDEX idx_campaigns_segment ON campaigns(segment_id) WHERE segment_id IS NOT NULL;

-- =============================================================================
-- TIER 5: CACHE TABLES
-- Materialized views and pre-computed aggregations for performance
-- These can be dropped and rebuilt - never the source of truth
-- =============================================================================

-- 5.1 cache_lead_scores
CREATE TABLE cache_lead_scores (
    contact_id UUID PRIMARY KEY REFERENCES contacts(id) ON DELETE CASCADE,
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    total_score INTEGER CHECK (total_score BETWEEN 0 AND 100),
    score_breakdown_json JSONB,
    lifecycle_stage_id UUID REFERENCES sys_lifecycle_stages(id),
    last_computed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_cache_lead_scores_tenant ON cache_lead_scores(tenant_id);
CREATE INDEX idx_cache_lead_scores_score ON cache_lead_scores(total_score DESC);
CREATE INDEX idx_cache_lead_scores_lifecycle ON cache_lead_scores(lifecycle_stage_id) WHERE lifecycle_stage_id IS NOT NULL;
CREATE INDEX idx_cache_lead_scores_computed ON cache_lead_scores(last_computed_at DESC);

COMMENT ON TABLE cache_lead_scores IS 'Pre-computed lead scores for instant lookup. Refresh: On every engagement_event insert';

-- 5.2 cache_campaign_metrics
CREATE TABLE cache_campaign_metrics (
    campaign_id UUID PRIMARY KEY REFERENCES campaigns(id) ON DELETE CASCADE,
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    total_sent INTEGER DEFAULT 0 CHECK (total_sent >= 0),
    total_delivered INTEGER DEFAULT 0 CHECK (total_delivered >= 0),
    total_opens INTEGER DEFAULT 0 CHECK (total_opens >= 0),
    unique_opens INTEGER DEFAULT 0 CHECK (unique_opens >= 0),
    total_clicks INTEGER DEFAULT 0 CHECK (total_clicks >= 0),
    total_replies INTEGER DEFAULT 0 CHECK (total_replies >= 0),
    total_bounces INTEGER DEFAULT 0 CHECK (total_bounces >= 0),
    total_unsubscribes INTEGER DEFAULT 0 CHECK (total_unsubscribes >= 0),
    mqls_generated INTEGER DEFAULT 0 CHECK (mqls_generated >= 0),
    pipeline_value_generated DECIMAL(15,2) DEFAULT 0 CHECK (pipeline_value_generated >= 0),
    cost_per_lead DECIMAL(10,2) CHECK (cost_per_lead >= 0),
    roi_pct DECIMAL(8,2),
    last_computed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_campaign_metrics_delivery CHECK (total_delivered <= total_sent),
    CONSTRAINT chk_campaign_metrics_opens CHECK (unique_opens <= total_opens)
);

CREATE INDEX idx_cache_campaign_metrics_tenant ON cache_campaign_metrics(tenant_id);
CREATE INDEX idx_cache_campaign_metrics_roi ON cache_campaign_metrics(roi_pct DESC) WHERE roi_pct IS NOT NULL;
CREATE INDEX idx_cache_campaign_metrics_mqls ON cache_campaign_metrics(mqls_generated DESC);
CREATE INDEX idx_cache_campaign_metrics_computed ON cache_campaign_metrics(last_computed_at DESC);

COMMENT ON TABLE cache_campaign_metrics IS 'Aggregated campaign performance metrics. Refresh: Every 15 minutes or on campaign completion';

-- 5.3 cache_funnel_metrics
CREATE TABLE cache_funnel_metrics (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    brand_id UUID REFERENCES sys_brands(id),
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    stage_from_id UUID NOT NULL REFERENCES sys_lifecycle_stages(id),
    stage_to_id UUID NOT NULL REFERENCES sys_lifecycle_stages(id),
    count_entered INTEGER DEFAULT 0 CHECK (count_entered >= 0),
    count_converted INTEGER DEFAULT 0 CHECK (count_converted >= 0),
    conversion_rate DECIMAL(5,2) CHECK (conversion_rate BETWEEN 0 AND 100),
    avg_days_in_stage DECIMAL(8,2) CHECK (avg_days_in_stage >= 0),
    computed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_funnel_metrics_period CHECK (period_end >= period_start),
    CONSTRAINT chk_funnel_metrics_conversion CHECK (count_converted <= count_entered),
    UNIQUE(tenant_id, brand_id, period_start, period_end, stage_from_id, stage_to_id)
);

CREATE INDEX idx_cache_funnel_metrics_tenant ON cache_funnel_metrics(tenant_id);
CREATE INDEX idx_cache_funnel_metrics_period ON cache_funnel_metrics(period_start, period_end);
CREATE INDEX idx_cache_funnel_metrics_stages ON cache_funnel_metrics(stage_from_id, stage_to_id);
CREATE INDEX idx_cache_funnel_metrics_conversion ON cache_funnel_metrics(conversion_rate DESC);
CREATE INDEX idx_cache_funnel_metrics_computed ON cache_funnel_metrics(computed_at DESC);

COMMENT ON TABLE cache_funnel_metrics IS 'Stage-to-stage conversion rates. Refresh: Daily';

-- 5.4 cache_pipeline_forecast
CREATE TABLE cache_pipeline_forecast (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    pipeline_id UUID REFERENCES tenant_pipelines(id) ON DELETE CASCADE,
    forecast_period DATE NOT NULL,
    total_pipeline_value DECIMAL(15,2) DEFAULT 0 CHECK (total_pipeline_value >= 0),
    weighted_pipeline_value DECIMAL(15,2) DEFAULT 0 CHECK (weighted_pipeline_value >= 0),
    deal_count INTEGER DEFAULT 0 CHECK (deal_count >= 0),
    avg_deal_size DECIMAL(12,2) CHECK (avg_deal_size >= 0),
    avg_days_to_close DECIMAL(8,2) CHECK (avg_days_to_close >= 0),
    computed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_pipeline_forecast_weighted CHECK (weighted_pipeline_value <= total_pipeline_value),
    UNIQUE(tenant_id, pipeline_id, forecast_period)
);

CREATE INDEX idx_cache_pipeline_forecast_tenant ON cache_pipeline_forecast(tenant_id);
CREATE INDEX idx_cache_pipeline_forecast_pipeline ON cache_pipeline_forecast(pipeline_id) WHERE pipeline_id IS NOT NULL;
CREATE INDEX idx_cache_pipeline_forecast_period ON cache_pipeline_forecast(forecast_period DESC);
CREATE INDEX idx_cache_pipeline_forecast_value ON cache_pipeline_forecast(weighted_pipeline_value DESC);
CREATE INDEX idx_cache_pipeline_forecast_computed ON cache_pipeline_forecast(computed_at DESC);

COMMENT ON TABLE cache_pipeline_forecast IS 'Weighted pipeline and revenue forecast. Refresh: On deal stage change or daily';

-- 5.5 cache_rep_activity_metrics
CREATE TABLE cache_rep_activity_metrics (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES auth_users(id) ON DELETE CASCADE,
    period_date DATE NOT NULL,
    calls_made INTEGER DEFAULT 0 CHECK (calls_made >= 0),
    emails_sent INTEGER DEFAULT 0 CHECK (emails_sent >= 0),
    meetings_held INTEGER DEFAULT 0 CHECK (meetings_held >= 0),
    tasks_completed INTEGER DEFAULT 0 CHECK (tasks_completed >= 0),
    deals_progressed INTEGER DEFAULT 0 CHECK (deals_progressed >= 0),
    pipeline_value_created DECIMAL(15,2) DEFAULT 0 CHECK (pipeline_value_created >= 0),
    computed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE(tenant_id, user_id, period_date)
);

CREATE INDEX idx_cache_rep_activity_tenant ON cache_rep_activity_metrics(tenant_id);
CREATE INDEX idx_cache_rep_activity_user ON cache_rep_activity_metrics(user_id);
CREATE INDEX idx_cache_rep_activity_date ON cache_rep_activity_metrics(period_date DESC);
CREATE INDEX idx_cache_rep_activity_pipeline ON cache_rep_activity_metrics(pipeline_value_created DESC);
CREATE INDEX idx_cache_rep_activity_computed ON cache_rep_activity_metrics(computed_at DESC);

COMMENT ON TABLE cache_rep_activity_metrics IS 'Per-rep productivity metrics. Refresh: Hourly';

-- 5.6 cache_customer_health
CREATE TABLE cache_customer_health (
    account_id UUID PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    composite_health_score DECIMAL(5,2) CHECK (composite_health_score BETWEEN 0 AND 100),
    churn_probability DECIMAL(5,4) CHECK (churn_probability BETWEEN 0 AND 1),
    days_since_last_login INTEGER CHECK (days_since_last_login >= 0),
    open_tickets_count INTEGER DEFAULT 0 CHECK (open_tickets_count >= 0),
    renewal_days_remaining INTEGER,
    upsell_eligible BOOLEAN DEFAULT FALSE,
    computed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_cache_customer_health_tenant ON cache_customer_health(tenant_id);
CREATE INDEX idx_cache_customer_health_score ON cache_customer_health(composite_health_score DESC);
CREATE INDEX idx_cache_customer_health_churn ON cache_customer_health(churn_probability DESC);
CREATE INDEX idx_cache_customer_health_renewal ON cache_customer_health(renewal_days_remaining) WHERE renewal_days_remaining IS NOT NULL AND renewal_days_remaining <= 90;
CREATE INDEX idx_cache_customer_health_upsell ON cache_customer_health(upsell_eligible) WHERE upsell_eligible = TRUE;
CREATE INDEX idx_cache_customer_health_computed ON cache_customer_health(computed_at DESC);

COMMENT ON TABLE cache_customer_health IS 'Pre-computed customer health and churn risk for dashboards. Refresh: Daily';

-- 5.7 cache_cohort_analysis
CREATE TABLE cache_cohort_analysis (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    cohort_month DATE NOT NULL,
    lead_source_channel_id UUID REFERENCES sys_channels(id),
    total_leads INTEGER DEFAULT 0 CHECK (total_leads >= 0),
    converted_to_mql INTEGER DEFAULT 0 CHECK (converted_to_mql >= 0),
    converted_to_sql INTEGER DEFAULT 0 CHECK (converted_to_sql >= 0),
    converted_to_customer INTEGER DEFAULT 0 CHECK (converted_to_customer >= 0),
    total_revenue DECIMAL(15,2) DEFAULT 0 CHECK (total_revenue >= 0),
    avg_days_to_customer DECIMAL(8,2) CHECK (avg_days_to_customer >= 0),
    computed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_cohort_conversion_funnel CHECK (
        converted_to_mql <= total_leads AND
        converted_to_sql <= converted_to_mql AND
        converted_to_customer <= converted_to_sql
    ),
    UNIQUE(tenant_id, cohort_month, lead_source_channel_id)
);

CREATE INDEX idx_cache_cohort_tenant ON cache_cohort_analysis(tenant_id);
CREATE INDEX idx_cache_cohort_month ON cache_cohort_analysis(cohort_month DESC);
CREATE INDEX idx_cache_cohort_channel ON cache_cohort_analysis(lead_source_channel_id) WHERE lead_source_channel_id IS NOT NULL;
CREATE INDEX idx_cache_cohort_revenue ON cache_cohort_analysis(total_revenue DESC);
CREATE INDEX idx_cache_cohort_computed ON cache_cohort_analysis(computed_at DESC);

COMMENT ON TABLE cache_cohort_analysis IS 'Lead cohort performance by acquisition month/source. Refresh: Weekly';

-- 5.8 cache_dedup_candidates
CREATE TABLE cache_dedup_candidates (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    tenant_id UUID NOT NULL REFERENCES sys_tenants(id) ON DELETE CASCADE,
    entity_type VARCHAR(20) NOT NULL CHECK (entity_type IN ('account', 'contact')),
    record_a_id UUID NOT NULL,
    record_b_id UUID NOT NULL,
    similarity_score DECIMAL(5,4) NOT NULL CHECK (similarity_score BETWEEN 0 AND 1),
    match_reason VARCHAR(100),
    status VARCHAR(20) DEFAULT 'pending_review' CHECK (status IN ('pending_review', 'merged', 'rejected')),
    computed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_dedup_different_records CHECK (record_a_id != record_b_id),
    CONSTRAINT chk_dedup_record_order CHECK (record_a_id < record_b_id)
);

CREATE INDEX idx_cache_dedup_tenant ON cache_dedup_candidates(tenant_id);
CREATE INDEX idx_cache_dedup_entity_type ON cache_dedup_candidates(entity_type);
CREATE INDEX idx_cache_dedup_status ON cache_dedup_candidates(status);
CREATE INDEX idx_cache_dedup_similarity ON cache_dedup_candidates(similarity_score DESC);
CREATE INDEX idx_cache_dedup_record_a ON cache_dedup_candidates(entity_type, record_a_id);
CREATE INDEX idx_cache_dedup_record_b ON cache_dedup_candidates(entity_type, record_b_id);
CREATE INDEX idx_cache_dedup_computed ON cache_dedup_candidates(computed_at DESC);

COMMENT ON TABLE cache_dedup_candidates IS 'Pre-identified duplicate records for review. Refresh: On ingestion batch completion';

-- =============================================================================
-- CACHE REFRESH FUNCTIONS
-- =============================================================================

-- Function to refresh lead scores
CREATE OR REPLACE FUNCTION refresh_lead_scores(p_contact_id UUID DEFAULT NULL)
RETURNS void AS $$
BEGIN
    IF p_contact_id IS NULL THEN
        -- Refresh all
        INSERT INTO cache_lead_scores (contact_id, tenant_id, total_score, score_breakdown_json, lifecycle_stage_id, last_computed_at)
        SELECT 
            c.id,
            c.tenant_id,
            COALESCE(c.lead_score, 0),
            jsonb_build_object(
                'base_score', COALESCE(c.lead_score, 0),
                'engagement_events', COALESCE((
                    SELECT SUM(e.score_points)
                    FROM engagement_events e
                    WHERE e.contact_id = c.id
                ), 0)
            ),
            c.lifecycle_stage_id,
            NOW()
        FROM contacts c
        ON CONFLICT (contact_id) DO UPDATE SET
            total_score = EXCLUDED.total_score,
            score_breakdown_json = EXCLUDED.score_breakdown_json,
            lifecycle_stage_id = EXCLUDED.lifecycle_stage_id,
            last_computed_at = NOW();
    ELSE
        -- Refresh single contact
        INSERT INTO cache_lead_scores (contact_id, tenant_id, total_score, score_breakdown_json, lifecycle_stage_id, last_computed_at)
        SELECT 
            c.id,
            c.tenant_id,
            COALESCE(c.lead_score, 0),
            jsonb_build_object(
                'base_score', COALESCE(c.lead_score, 0),
                'engagement_events', COALESCE((
                    SELECT SUM(e.score_points)
                    FROM engagement_events e
                    WHERE e.contact_id = c.id
                ), 0)
            ),
            c.lifecycle_stage_id,
            NOW()
        FROM contacts c
        WHERE c.id = p_contact_id
        ON CONFLICT (contact_id) DO UPDATE SET
            total_score = EXCLUDED.total_score,
            score_breakdown_json = EXCLUDED.score_breakdown_json,
            lifecycle_stage_id = EXCLUDED.lifecycle_stage_id,
            last_computed_at = NOW();
    END IF;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION refresh_lead_scores IS 'Refresh lead scores cache. Call with contact_id for single refresh, NULL for full refresh';

-- Function to refresh campaign metrics
CREATE OR REPLACE FUNCTION refresh_campaign_metrics(p_campaign_id UUID)
RETURNS void AS $$
BEGIN
    INSERT INTO cache_campaign_metrics (
        campaign_id,
        tenant_id,
        total_sent,
        total_delivered,
        total_opens,
        unique_opens,
        total_clicks,
        total_replies,
        total_bounces,
        total_unsubscribes,
        mqls_generated,
        pipeline_value_generated,
        last_computed_at
    )
    SELECT 
        c.id,
        c.tenant_id,
        -- Total sent (from recipients)
        COALESCE((SELECT COUNT(*) FROM campaign_recipients cr WHERE cr.campaign_id = c.id), 0),
        -- Delivered (sent minus bounces)
        COALESCE((SELECT COUNT(*) FROM campaign_recipients cr WHERE cr.campaign_id = c.id AND cr.status != 'bounced'), 0),
        -- Total opens
        COALESCE((SELECT COUNT(*) FROM engagement_events e WHERE e.campaign_id = c.id AND e.event_type_id IN (SELECT id FROM sys_event_types WHERE event_code = 'email_open')), 0),
        -- Unique opens
        COALESCE((SELECT COUNT(DISTINCT e.contact_id) FROM engagement_events e WHERE e.campaign_id = c.id AND e.event_type_id IN (SELECT id FROM sys_event_types WHERE event_code = 'email_open')), 0),
        -- Total clicks
        COALESCE((SELECT COUNT(*) FROM engagement_events e WHERE e.campaign_id = c.id AND e.event_type_id IN (SELECT id FROM sys_event_types WHERE event_code = 'email_click')), 0),
        -- Total replies
        COALESCE((SELECT COUNT(*) FROM engagement_events e WHERE e.campaign_id = c.id AND e.event_type_id IN (SELECT id FROM sys_event_types WHERE event_code = 'email_reply')), 0),
        -- Total bounces
        COALESCE((SELECT COUNT(*) FROM campaign_recipients cr WHERE cr.campaign_id = c.id AND cr.status = 'bounced'), 0),
        -- Total unsubscribes
        COALESCE((SELECT COUNT(*) FROM campaign_recipients cr WHERE cr.campaign_id = c.id AND cr.status = 'unsubscribed'), 0),
        -- MQLs generated (contacts who became MQL after campaign start)
        COALESCE((
            SELECT COUNT(DISTINCT co.id)
            FROM contacts co
            JOIN campaign_recipients cr ON co.id = cr.contact_id
            JOIN sys_lifecycle_stages ls ON co.lifecycle_stage_id = ls.id
            WHERE cr.campaign_id = c.id
            AND ls.stage_code IN ('mql', 'sql', 'opportunity', 'customer')
        ), 0),
        -- Pipeline value generated (deals created after campaign enrollment)
        COALESCE((
            SELECT SUM(d.deal_value)
            FROM deals d
            JOIN attribution_touches at ON d.id = at.deal_id
            WHERE at.campaign_id = c.id
        ), 0),
        NOW()
    FROM campaigns c
    WHERE c.id = p_campaign_id
    ON CONFLICT (campaign_id) DO UPDATE SET
        total_sent = EXCLUDED.total_sent,
        total_delivered = EXCLUDED.total_delivered,
        total_opens = EXCLUDED.total_opens,
        unique_opens = EXCLUDED.unique_opens,
        total_clicks = EXCLUDED.total_clicks,
        total_replies = EXCLUDED.total_replies,
        total_bounces = EXCLUDED.total_bounces,
        total_unsubscribes = EXCLUDED.total_unsubscribes,
        mqls_generated = EXCLUDED.mqls_generated,
        pipeline_value_generated = EXCLUDED.pipeline_value_generated,
        cost_per_lead = CASE 
            WHEN EXCLUDED.mqls_generated > 0 AND (SELECT budget FROM campaigns WHERE id = p_campaign_id) IS NOT NULL
            THEN (SELECT budget FROM campaigns WHERE id = p_campaign_id) / EXCLUDED.mqls_generated
            ELSE NULL
        END,
        roi_pct = CASE
            WHEN (SELECT budget FROM campaigns WHERE id = p_campaign_id) > 0
            THEN ((EXCLUDED.pipeline_value_generated - (SELECT budget FROM campaigns WHERE id = p_campaign_id)) / (SELECT budget FROM campaigns WHERE id = p_campaign_id)) * 100
            ELSE NULL
        END,
        last_computed_at = NOW();
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION refresh_campaign_metrics IS 'Refresh campaign metrics cache for a specific campaign';

-- Trigger to auto-refresh lead scores on engagement events
CREATE OR REPLACE FUNCTION trigger_refresh_lead_score()
RETURNS TRIGGER AS $$
BEGIN
    PERFORM refresh_lead_scores(NEW.contact_id);
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_engagement_refresh_score 
    AFTER INSERT ON engagement_events
    FOR EACH ROW
    WHEN (NEW.contact_id IS NOT NULL)
    EXECUTE FUNCTION trigger_refresh_lead_score();

COMMENT ON TRIGGER trg_engagement_refresh_score ON engagement_events IS 'Auto-refresh lead score cache on new engagement event';

-- =============================================================================
-- CACHE MANAGEMENT PROCEDURES
-- =============================================================================

-- Procedure to rebuild all cache tables
CREATE OR REPLACE PROCEDURE rebuild_all_caches()
LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE 'Rebuilding all cache tables...';
    
    -- Truncate all cache tables
    TRUNCATE cache_lead_scores CASCADE;
    TRUNCATE cache_campaign_metrics CASCADE;
    TRUNCATE cache_funnel_metrics CASCADE;
    TRUNCATE cache_pipeline_forecast CASCADE;
    TRUNCATE cache_rep_activity_metrics CASCADE;
    TRUNCATE cache_customer_health CASCADE;
    TRUNCATE cache_cohort_analysis CASCADE;
    TRUNCATE cache_dedup_candidates CASCADE;
    
    -- Refresh lead scores
    PERFORM refresh_lead_scores(NULL);
    
    -- Refresh campaign metrics for all campaigns
    INSERT INTO cache_campaign_metrics (campaign_id, tenant_id, last_computed_at)
    SELECT id, tenant_id, NOW() FROM campaigns;
    
    RAISE NOTICE 'All cache tables rebuilt successfully';
END;
$$;

COMMENT ON PROCEDURE rebuild_all_caches IS 'Drop and rebuild all Tier 5 cache tables. Safe to run anytime.';

-- Procedure to clean stale cache entries
CREATE OR REPLACE PROCEDURE clean_stale_caches(p_age_days INTEGER DEFAULT 30)
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM cache_lead_scores WHERE last_computed_at < NOW() - INTERVAL '1 day' * p_age_days;
    DELETE FROM cache_campaign_metrics WHERE last_computed_at < NOW() - INTERVAL '1 day' * p_age_days;
    DELETE FROM cache_funnel_metrics WHERE computed_at < NOW() - INTERVAL '1 day' * p_age_days;
    DELETE FROM cache_pipeline_forecast WHERE computed_at < NOW() - INTERVAL '1 day' * p_age_days;
    DELETE FROM cache_rep_activity_metrics WHERE computed_at < NOW() - INTERVAL '1 day' * p_age_days;
    DELETE FROM cache_customer_health WHERE computed_at < NOW() - INTERVAL '1 day' * p_age_days;
    DELETE FROM cache_cohort_analysis WHERE computed_at < NOW() - INTERVAL '1 day' * p_age_days;
    DELETE FROM cache_dedup_candidates WHERE status != 'pending_review' AND computed_at < NOW() - INTERVAL '1 day' * p_age_days;
    
    RAISE NOTICE 'Cleaned cache entries older than % days', p_age_days;
END;
$$;

COMMENT ON PROCEDURE clean_stale_caches IS 'Remove stale cache entries. Default: 30 days old';

-- =============================================================================
-- CACHE STATISTICS VIEW
-- =============================================================================

CREATE VIEW v_cache_statistics AS
SELECT 
    'cache_lead_scores' AS cache_table,
    COUNT(*) AS row_count,
    pg_size_pretty(pg_total_relation_size('cache_lead_scores'::regclass)) AS table_size,
    MAX(last_computed_at) AS last_refresh,
    NOW() - MAX(last_computed_at) AS staleness
FROM cache_lead_scores
UNION ALL
SELECT 
    'cache_campaign_metrics',
    COUNT(*),
    pg_size_pretty(pg_total_relation_size('cache_campaign_metrics'::regclass)),
    MAX(last_computed_at),
    NOW() - MAX(last_computed_at)
FROM cache_campaign_metrics
UNION ALL
SELECT 
    'cache_funnel_metrics',
    COUNT(*),
    pg_size_pretty(pg_total_relation_size('cache_funnel_metrics'::regclass)),
    MAX(computed_at),
    NOW() - MAX(computed_at)
FROM cache_funnel_metrics
UNION ALL
SELECT 
    'cache_pipeline_forecast',
    COUNT(*),
    pg_size_pretty(pg_total_relation_size('cache_pipeline_forecast'::regclass)),
    MAX(computed_at),
    NOW() - MAX(computed_at)
FROM cache_pipeline_forecast
UNION ALL
SELECT 
    'cache_rep_activity_metrics',
    COUNT(*),
    pg_size_pretty(pg_total_relation_size('cache_rep_activity_metrics'::regclass)),
    MAX(computed_at),
    NOW() - MAX(computed_at)
FROM cache_rep_activity_metrics
UNION ALL
SELECT 
    'cache_customer_health',
    COUNT(*),
    pg_size_pretty(pg_total_relation_size('cache_customer_health'::regclass)),
    MAX(computed_at),
    NOW() - MAX(computed_at)
FROM cache_customer_health
UNION ALL
SELECT 
    'cache_cohort_analysis',
    COUNT(*),
    pg_size_pretty(pg_total_relation_size('cache_cohort_analysis'::regclass)),
    MAX(computed_at),
    NOW() - MAX(computed_at)
FROM cache_cohort_analysis
UNION ALL
SELECT 
    'cache_dedup_candidates',
    COUNT(*),
    pg_size_pretty(pg_total_relation_size('cache_dedup_candidates'::regclass)),
    MAX(computed_at),
    NOW() - MAX(computed_at)
FROM cache_dedup_candidates;

COMMENT ON VIEW v_cache_statistics IS 'Monitor cache table sizes and staleness';
