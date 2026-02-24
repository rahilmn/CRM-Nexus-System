# CRM Platform — Master Reference Document

> This document is the single source of truth for the entire codebase. It maps every table, schema, API endpoint, calculation, configuration option, and ontology class. Any developer, AI agent, or MCP tool can use this document to understand the full system.

---

## 1. System Architecture

### 1.1 Tech Stack

| Layer | Technology | Purpose |
|-------|-----------|---------|
| Runtime | Node.js + TypeScript | Server-side execution |
| Framework | Express.js | HTTP API server |
| ORM | Drizzle ORM | Type-safe database access |
| Database | PostgreSQL (Neon-backed) | Source of truth for all CRM data |
| Validation | Zod + drizzle-zod | Request body validation, type inference |
| Auth | Replit Auth (OpenID Connect) | Login/signup via Google, GitHub, email |
| AI | OpenAI integration | Enrichment, scoring, content generation (future) |
| Frontend | React + TypeScript, Vite, TanStack Query, shadcn/ui, Tailwind CSS, wouter | UI layer |

### 1.2 Five-Tier Database Architecture

```
┌─────────────────────────────────────────────────────────┐
│ TIER 1: System Core (8 tables)                          │
│ Platform-level reference data. Seeded once. Read-only.  │
│ Shared across ALL tenants.                              │
│ Tables: sys_tenants, sys_brands, sys_products,          │
│   sys_channels, sys_compliance_jurisdictions,            │
│   sys_lifecycle_stages, sys_deal_stages, sys_event_types │
├─────────────────────────────────────────────────────────┤
│ TIER 2: Tenant Core (6 tables)                          │
│ Essential CRM entities. Every tenant has these.         │
│ Every row has tenant_id FK for isolation.               │
│ Tables: accounts, contacts, deals, activities,          │
│   consent_records, engagement_events                    │
├─────────────────────────────────────────────────────────┤
│ TIER 3: Variable (20 MVP tables)                        │
│ Feature-specific tables.                                │
│ Tables: campaigns, campaign_steps, campaign_recipients, │
│   tenant_segments, tenant_personas, tenant_pmf_matrix,  │
│   tenant_pipelines, tenant_territories,                 │
│   tenant_email_domains, content_assets, content_variants│
│   contracts, pricing_models, renewals, customer_health, │
│   support_tickets, attribution_touches,                 │
│   agent_workflows, agent_actions, qualification_slabs   │
├─────────────────────────────────────────────────────────┤
│ TIER 4: Auth & Access (6 tables)                        │
│ RBAC, audit, sessions.                                  │
│ Tables: auth_users, auth_roles, auth_permissions,       │
│   auth_role_permissions, audit_log, auth_sessions        │
├─────────────────────────────────────────────────────────┤
│ TIER 5: Cache (3 tables)                                │
│ Pre-computed analytics. Disposable and rebuildable.     │
│ Tables: cache_lead_scores, cache_campaign_metrics,      │
│   cache_pipeline_forecast                               │
└─────────────────────────────────────────────────────────┘
```

### 1.3 Data Flow

```
User Browser → React Frontend → Express API (routes.ts)
                                      ↓
                              Zod Validation
                                      ↓
                              Storage Layer (storage.ts)
                                      ↓
                              Drizzle ORM → PostgreSQL
                                      ↓
                              Cache Engine (cache.ts) → Tier 5 tables
```

### 1.4 External Integration Flow (Future)

```
MCP Server (FastAPI, VS Code) ──HTTP──→ Express API (/api/*)
         ↓                                    ↓
    LangGraph Agent                    PostgreSQL (truth)
         ↓                                    ↓
    Tool Execution                   Triple Mapper (Python)
                                              ↓
                                    Apache Jena Fuseki (SPARQL)
                                              ↓
                                    OWL Ontology (semantic model)
```

### 1.5 Auth Architecture

1. **Replit Auth** handles login/signup via OpenID Connect (Google, GitHub, email)
2. **users table** (Replit Auth integration) stores OIDC user profiles
3. **auth_users table** (CRM Tier 4) stores CRM-level user data with tenant + role assignment
4. **Auto-provisioning**: First login creates an `auth_user` with default tenant and `roleId: null` (no role assigned initially — admin assigns role later)
5. **Middleware chain**: `isAuthenticated` → `resolveCrmUser` → route handler
6. **auth_roles → auth_role_permissions → auth_permissions** provides RBAC chain
7. Sessions stored in PostgreSQL via connect-pg-simple

---

## 2. Platform Capabilities

### 2.1 Core CRM Functions

| Capability | Description | Tables Involved |
|-----------|-------------|-----------------|
| Account Management | Create, view, update, search companies | accounts |
| Contact Management | Track people at accounts with lead fields | contacts |
| Deal Pipeline | Track sales opportunities through stages | deals, sys_deal_stages |
| Activity Tracking | Log calls, meetings, tasks, emails | activities |
| Consent Management | GDPR/privacy compliance per contact per channel | consent_records |
| Engagement Tracking | Track all digital interactions (opens, clicks, visits) | engagement_events, sys_event_types |

### 2.2 Marketing & Campaigns

| Capability | Description | Tables Involved |
|-----------|-------------|-----------------|
| Campaign Management | Create and manage marketing campaigns | campaigns |
| Campaign Orchestration | Multi-step campaign flows (email → wait → condition) | campaign_steps |
| Recipient Enrollment | Enroll contacts in campaigns, track progress | campaign_recipients |
| Audience Segmentation | Define TAM, SAM, ICP, behavioral segments | tenant_segments |
| Content Management | Email templates, landing pages, assets | content_assets, content_variants |

### 2.3 Sales Operations

| Capability | Description | Tables Involved |
|-----------|-------------|-----------------|
| Pipeline Management | Custom sales pipelines per tenant | tenant_pipelines |
| Territory Management | Geographic/vertical territory assignment | tenant_territories |
| Contract Lifecycle | Draft → active → expired contract tracking | contracts |
| Pricing Models | Product pricing configurations | pricing_models |
| Renewals | Track contract renewal cycles | renewals |
| Qualification | Lead qualification slab rules | qualification_slabs |

### 2.4 Analytics & Intelligence

| Capability | Description | Tables Involved |
|-----------|-------------|-----------------|
| Lead Scoring | Weighted engagement scoring with recency decay | cache_lead_scores |
| Campaign Metrics | Aggregated campaign performance (opens, clicks, replies) | cache_campaign_metrics |
| Pipeline Forecast | Probability-weighted deal value forecasting | cache_pipeline_forecast |
| Customer Health | Health score tracking per account | customer_health |
| Attribution | Multi-touch attribution tracking | attribution_touches |

### 2.5 Support & Success

| Capability | Description | Tables Involved |
|-----------|-------------|-----------------|
| Support Tickets | Customer support case management | support_tickets |
| Customer Health | Account health monitoring | customer_health |

### 2.6 AI Agent Operations

| Capability | Description | Tables Involved |
|-----------|-------------|-----------------|
| Agent Workflows | AI workflow execution tracking | agent_workflows |
| Agent Actions | Individual AI action logging | agent_actions |

### 2.7 Compliance & Audit

| Capability | Description | Tables Involved |
|-----------|-------------|-----------------|
| Audit Trail | Every data change logged with actor, action, before/after | audit_log |
| GDPR Consent | Per-channel, per-jurisdiction consent tracking | consent_records, sys_compliance_jurisdictions |
| Email Domain Management | Sending domain configuration | tenant_email_domains |

---

## 3. System Configuration (User-Level)

### 3.1 Tenant Settings

Stored in `sys_tenants.settings_json` (JSONB). Each tenant can configure:

| Setting | Type | Description |
|---------|------|-------------|
| planTier | string | `free`, `starter`, `professional`, `enterprise` |
| status | string | `active`, `suspended`, `trial` |
| settingsJson | object | Tenant-specific configuration (timezone, locale, feature flags) |

### 3.2 Role-Based Access Control (RBAC)

**9 System Roles** (seeded, `is_system_role = true`):

| Role | Intended Access Level |
|------|----------------------|
| super_admin | Full platform access across all tenants |
| tenant_admin | Full access within their tenant |
| sales_manager | Manage deals, accounts, contacts, pipelines, territories |
| sales_rep | Own deals, contacts, activities |
| marketing_manager | Campaigns, segments, content, analytics |
| marketing_analyst | Read-only analytics, campaign metrics |
| support_agent | Support tickets, customer health |
| viewer | Read-only access to all tenant data |
| api_service_account | Programmatic access for MCP/integrations |

**14 Standard Permissions**:

| Permission Code | Description |
|----------------|-------------|
| accounts:read | View accounts |
| accounts:write | Create/update accounts |
| contacts:read | View contacts |
| contacts:write | Create/update contacts |
| deals:read | View deals |
| deals:write | Create/update deals |
| campaigns:read | View campaigns |
| campaigns:write | Create/update campaigns |
| analytics:read | View analytics/reports |
| settings:write | Modify tenant settings |
| users:manage | Manage CRM users and roles |
| audit:read | View audit logs |
| consent:manage | Manage consent records |
| content:write | Create/update content assets |

### 3.3 User Configuration

Each CRM user (`auth_users`) has:

| Field | Description |
|-------|-------------|
| tenantId | Which organization they belong to |
| roleId | Their RBAC role |
| email | Login email (matched from OIDC) |
| firstName, lastName | Display name |
| isActive | Account enabled/disabled |
| isVerified | Email verification status |
| lastLoginAt | Last login timestamp |
| preferencesJson | User-specific UI preferences |

---

## 4. Internal API Documentation

### 4.1 Authentication

All CRUD endpoints require authentication. The middleware chain is:
1. `isAuthenticated` — checks for valid OIDC session
2. `resolveCrmUser` — finds or creates the CRM user, attaches `req.crmUser` with `{ id, tenantId, email, roleId, firstName, lastName }`

Unauthenticated requests to protected routes return `401`.
Cross-tenant access attempts return `403`.

### 4.2 Reference Data Endpoints (Public, Read-Only)

#### GET /api/ref/channels
Returns all communication channels.
```json
[{ "id": "uuid", "channelCode": "email", "displayName": "Email" }]
```

#### GET /api/ref/lifecycle-stages
Returns lifecycle stages ordered by sort_order.
```json
[{ "id": "uuid", "stageCode": "anonymous", "displayName": "Anonymous", "sortOrder": 1 }]
```
Stages: anonymous → subscriber → lead → mql → sql → opportunity → customer → evangelist → recycled

#### GET /api/ref/deal-stages
Returns deal pipeline stages ordered by sort_order.
```json
[{ "id": "uuid", "stageCode": "proposal_requested", "displayName": "Proposal Requested", "defaultProbability": "10.00", "sortOrder": 1 }]
```
Stages: proposal_requested → proposal_shared → revision → it_dd → negotiation → won → lost → went_cold

#### GET /api/ref/event-types
Returns engagement event types with default score points.
```json
[{ "id": "uuid", "eventCode": "email_open", "displayName": "Email Open", "defaultScorePoints": 1 }]
```
Event codes: email_open, email_click, email_reply, email_bounce, page_visit, form_submit, demo_request, webinar_attend, content_download, social_engage, meeting_booked

#### GET /api/ref/brands
Returns all brands.
```json
[{ "id": "uuid", "brandName": "Acme", "brandCode": "ACME", "isActive": true }]
```

### 4.3 Tenant Endpoints (Public)

#### GET /api/tenants
Returns all tenants.

#### POST /api/tenants
Creates a new tenant.
```json
Body: { "tenantSlug": "acme", "displayName": "Acme Corp", "planTier": "starter", "status": "active" }
```

#### GET /api/tenants/:id
Returns a single tenant by ID.

### 4.4 Account Endpoints (Protected)

#### GET /api/accounts
Returns accounts for the authenticated user's tenant.
- Query param `?search=query` — searches by account name (ILIKE)

#### POST /api/accounts
Creates a new account. `tenantId` is auto-injected from session.
```json
Body: {
  "accountName": "string (required)",
  "domain": "string",
  "parentAccountId": "uuid",
  "industry": "string",
  "employeeCount": number,
  "annualRevenue": "decimal",
  "country": "string",
  "region": "string",
  "city": "string",
  "linkedinUrl": "string",
  "accountStatus": "prospect|active|at_risk|churned",
  "ingestionSource": "string"
}
```

#### GET /api/accounts/:id
Returns a single account. Returns 403 if tenant mismatch.

#### PATCH /api/accounts/:id
Updates an account. Returns 403 if tenant mismatch.

### 4.5 Contact Endpoints (Protected)

#### GET /api/contacts
Returns contacts for the authenticated user's tenant.
- Query param `?accountId=uuid` — filter by account
- Query param `?search=query` — search by email (ILIKE)

#### POST /api/contacts
Creates a new contact. `tenantId` is auto-injected.
```json
Body: {
  "email": "string (required)",
  "accountId": "uuid",
  "firstName": "string",
  "lastName": "string",
  "phone": "string",
  "jobTitle": "string",
  "linkedinUrl": "string",
  "personaId": "uuid",
  "buyerRole": "economic_buyer|champion|end_user|tech_eval|blocker",
  "lifecycleStageId": "uuid",
  "leadScore": number,
  "leadSourceChannelId": "uuid",
  "leadSourceDetail": "string",
  "assignedRepId": "uuid"
}
```

#### GET /api/contacts/:id
Returns a single contact. Returns 403 if tenant mismatch.

#### PATCH /api/contacts/:id
Updates a contact. Returns 403 if tenant mismatch.

### 4.6 Deal Endpoints (Protected)

#### GET /api/deals
Returns deals for the authenticated user's tenant.
- Query param `?accountId=uuid` — filter by account

#### POST /api/deals
Creates a new deal. `tenantId` is auto-injected.
```json
Body: {
  "accountId": "uuid (required)",
  "dealName": "string (required)",
  "dealStageId": "uuid (required)",
  "primaryContactId": "uuid",
  "pipelineId": "uuid",
  "dealValue": "decimal",
  "currency": "string (default: USD)",
  "winProbability": "decimal",
  "expectedCloseDate": "ISO date",
  "ownerId": "uuid",
  "territoryId": "uuid",
  "brandId": "uuid",
  "dealType": "new_business|expansion|renewal",
  "lossReason": "string",
  "competitorAccountId": "uuid"
}
```

#### GET /api/deals/:id
Returns a single deal. Returns 403 if tenant mismatch.

#### PATCH /api/deals/:id
Updates a deal. Returns 403 if tenant mismatch.

### 4.7 Activity Endpoints (Protected)

#### GET /api/activities
Returns activities for the authenticated user's tenant.
- Query param `?contactId=uuid` — filter by contact
- Query param `?dealId=uuid` — filter by deal

#### POST /api/activities
Creates a new activity. `tenantId` is auto-injected.
```json
Body: {
  "activityType": "call|discovery_call|demo_call|meeting|task|email (required)",
  "contactId": "uuid",
  "accountId": "uuid",
  "dealId": "uuid",
  "ownerId": "uuid",
  "subject": "string",
  "notes": "string",
  "scheduledAt": "ISO timestamp",
  "completedAt": "ISO timestamp",
  "dueDate": "ISO date",
  "isOverdue": boolean,
  "outcome": "connected|voicemail|no_answer|completed|rescheduled",
  "durationSeconds": number
}
```

### 4.8 Engagement Event Endpoints (Protected)

#### GET /api/engagement-events
Returns engagement events for the authenticated user's tenant.
- Query param `?contactId=uuid` — filter by contact

#### POST /api/engagement-events
Creates a new engagement event. `tenantId` is auto-injected.
```json
Body: {
  "contactId": "uuid",
  "accountId": "uuid",
  "eventTypeId": "uuid (required)",
  "campaignId": "uuid",
  "campaignStepId": "uuid",
  "channelId": "uuid",
  "metadataJson": object,
  "scorePoints": number,
  "occurredAt": "ISO timestamp (required)"
}
```

### 4.9 Consent Endpoints (Protected)

#### GET /api/consent/:contactId
Returns consent records for a contact. Returns 403 if contact is in a different tenant.

#### POST /api/consent
Creates or updates a consent record (upsert on contact_id + channel_id).
```json
Body: {
  "contactId": "uuid (required)",
  "channelId": "uuid (required)",
  "consentStatus": "not_requested|pending|opted_in|opted_out|expired (required)",
  "jurisdictionId": "uuid",
  "consentGivenAt": "ISO timestamp",
  "consentExpiresAt": "ISO timestamp",
  "consentMethod": "string"
}
```

### 4.10 Campaign Endpoints (Protected)

#### GET /api/campaigns
Returns campaigns for the authenticated user's tenant.

#### POST /api/campaigns
Creates a new campaign. `tenantId` is auto-injected.
```json
Body: {
  "campaignName": "string (required)",
  "campaignType": "cold_email|newsletter|thematic|drip|abm|paid_media|webinar|referral (required)",
  "brandId": "uuid",
  "channelId": "uuid",
  "status": "draft|scheduled|active|paused|completed",
  "startDate": "ISO date",
  "endDate": "ISO date",
  "budget": "decimal",
  "segmentId": "uuid",
  "emailDomainId": "uuid"
}
```

#### GET /api/campaigns/:id
Returns a single campaign. Returns 403 if tenant mismatch.

#### PATCH /api/campaigns/:id
Updates a campaign. Returns 403 if tenant mismatch.

### 4.11 Campaign Steps Endpoints (Protected, Nested)

#### GET /api/campaigns/:campaignId/steps
Returns steps for a campaign, ordered by step_order.

#### POST /api/campaigns/:campaignId/steps
Creates a step. `campaignId` from URL path.
```json
Body: {
  "stepOrder": number (required),
  "stepType": "send_email|wait|condition_branch|ab_split",
  "triggerEventTypeId": "uuid",
  "delayHours": number,
  "contentAssetId": "uuid",
  "abVariantLabel": "string",
  "abSplitPct": "decimal"
}
```

#### PATCH /api/campaigns/:campaignId/steps/:stepId
Updates a step.

#### DELETE /api/campaigns/:campaignId/steps/:stepId
Deletes a step. Returns 204.

### 4.12 Campaign Recipients Endpoints (Protected, Nested)

#### GET /api/campaigns/:campaignId/recipients
Returns recipients enrolled in a campaign.

#### POST /api/campaigns/:campaignId/recipients
Enrolls a contact in a campaign.
```json
Body: {
  "contactId": "uuid (required)",
  "currentStepId": "uuid",
  "status": "string",
  "enrolledAt": "ISO timestamp"
}
```

#### PATCH /api/campaigns/:campaignId/recipients/:recipientId
Updates recipient status/progress.

### 4.13 Contract Endpoints (Protected)

#### GET /api/contracts
Returns contracts for the authenticated user's tenant.
- Query param `?accountId=uuid` — filter by account
- Query param `?dealId=uuid` — filter by deal

#### POST /api/contracts
Creates a new contract. `tenantId` is auto-injected.
```json
Body: {
  "accountId": "uuid (required)",
  "dealId": "uuid",
  "contractType": "string",
  "status": "draft|active|expired|terminated",
  "startDate": "ISO date",
  "endDate": "ISO date",
  "totalValue": "decimal",
  "currency": "string",
  "autoRenew": boolean,
  "renewalNoticeDays": number,
  "termsJson": object
}
```

#### GET /api/contracts/:id
Returns a single contract. Returns 403 if tenant mismatch.

#### PATCH /api/contracts/:id
Updates a contract. Returns 403 if tenant mismatch.

### 4.14 Territory Endpoints (Protected)

#### GET /api/territories
Returns territories for the authenticated user's tenant.

#### POST /api/territories
Creates a new territory. `tenantId` is auto-injected.
```json
Body: {
  "territoryName": "string (required)",
  "territoryType": "geographic|vertical|named|hybrid",
  "parentTerritoryId": "uuid",
  "assignedUserId": "uuid",
  "rulesJson": object
}
```

#### GET /api/territories/:id
Returns a single territory. Returns 403 if tenant mismatch.

#### PATCH /api/territories/:id
Updates a territory. Returns 403 if tenant mismatch.

### 4.15 Segment Endpoints (Protected)

#### GET /api/segments
Returns segments for the authenticated user's tenant.

#### POST /api/segments
Creates a new segment. `tenantId` is auto-injected.
```json
Body: {
  "segmentName": "string (required)",
  "segmentType": "tam|sam|icp|behavioral|abm_list|lookalike",
  "filterRulesJson": object,
  "brandId": "uuid",
  "isDynamic": boolean
}
```

### 4.16 Pipeline Endpoints (Protected)

#### GET /api/pipelines
Returns pipelines for the authenticated user's tenant.

#### POST /api/pipelines
Creates a new pipeline. `tenantId` is auto-injected.
```json
Body: {
  "pipelineName": "string (required)",
  "isDefault": boolean,
  "stagesJson": object
}
```

### 4.17 Content Asset Endpoints (Protected)

#### GET /api/content-assets
Returns content assets for the authenticated user's tenant.

#### POST /api/content-assets
Creates a new content asset. `tenantId` is auto-injected.
```json
Body: {
  "assetName": "string (required)",
  "assetType": "email_template|landing_page|pdf|image|video",
  "brandId": "uuid",
  "bodyHtml": "string",
  "bodyText": "string",
  "subjectLine": "string",
  "status": "draft|approved|archived"
}
```

#### GET /api/content-assets/:id
Returns a single content asset. Returns 403 if tenant mismatch.

#### PATCH /api/content-assets/:id
Updates a content asset. Returns 403 if tenant mismatch.

### 4.18 Auth User Endpoints (Protected)

#### GET /api/auth/me
Returns the current user's CRM profile + Replit OIDC profile.
```json
Response: {
  "user": { "id", "tenantId", "email", "roleId", "firstName", "lastName" },
  "replitProfile": { "email", "firstName", "lastName", "profileImage" }
}
```

#### GET /api/auth/users
Returns CRM users for the authenticated user's tenant.

#### POST /api/auth/users
Creates a CRM user manually.
```json
Body: {
  "tenantId": "uuid (required)",
  "email": "string (required)",
  "firstName": "string",
  "lastName": "string",
  "roleId": "uuid",
  "isActive": boolean,
  "isVerified": boolean
}
```

#### GET /api/auth/users/:id
Returns a single CRM user. Returns 403 if tenant mismatch.

#### GET /api/auth/roles
Returns roles (system roles + tenant-specific roles).

### 4.19 Audit Log Endpoints (Protected)

#### GET /api/audit-logs
Returns audit logs for the authenticated user's tenant (last 50 by default).
- Query param `?limit=number` — override default limit

#### POST /api/audit-logs
Creates an audit log entry.
```json
Body: {
  "userId": "uuid",
  "action": "string (required)",
  "entityType": "string (required)",
  "entityId": "uuid",
  "beforeJson": object,
  "afterJson": object,
  "ipAddress": "string"
}
```

### 4.20 Analytics Endpoints (Protected)

#### GET /api/analytics/lead-scores
Returns cached lead scores for the tenant, ordered by total_score descending.

#### GET /api/analytics/campaign-metrics/:campaignId
Returns cached campaign metrics for a specific campaign.

#### GET /api/analytics/pipeline-forecast
Returns cached pipeline forecast for the tenant.

#### POST /api/analytics/recompute
Triggers recomputation of all cache tables for the tenant.
```json
Response: {
  "message": "Cache recomputed",
  "results": {
    "leadScoresComputed": number,
    "campaignMetricsComputed": number,
    "pipelineForecastsComputed": number
  }
}
```

---

## 5. Complete Table Schema Reference

### 5.1 Tier 1: System Core

#### sys_tenants
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Tenant identifier |
| tenant_slug | varchar(100) | NOT NULL, UNIQUE | URL-safe tenant key |
| display_name | varchar(255) | NOT NULL | Human-readable name |
| plan_tier | varchar(20) | NOT NULL | free, starter, professional, enterprise |
| status | varchar(20) | NOT NULL | active, suspended, trial |
| created_at | timestamp(tz) | NOT NULL, default now | Creation time |
| settings_json | jsonb | nullable | Tenant config (timezone, locale, flags) |

#### sys_brands
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, default uuid |
| brand_name | varchar(100) | NOT NULL, UNIQUE |
| brand_code | varchar(20) | NOT NULL, UNIQUE |
| is_active | boolean | default true |

#### sys_products
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, default uuid |
| brand_id | varchar(36) | NOT NULL, FK → sys_brands |
| product_name | varchar(200) | NOT NULL |
| parent_product_id | varchar(36) | nullable (self-ref) |
| is_active | boolean | default true |

#### sys_channels
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, default uuid |
| channel_code | varchar(30) | NOT NULL, UNIQUE |
| display_name | varchar(100) | NOT NULL |

Seeded values: email, linkedin, whatsapp, sms, phone, web, social, chat

#### sys_compliance_jurisdictions
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, default uuid |
| code | varchar(30) | NOT NULL, UNIQUE |
| display_name | varchar(200) | NOT NULL |
| rules_json | jsonb | nullable |

Seeded values: GDPR, CAN-SPAM, DPDPA, CASL

#### sys_lifecycle_stages
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, default uuid |
| stage_code | varchar(30) | NOT NULL, UNIQUE |
| display_name | varchar(100) | NOT NULL |
| sort_order | integer | NOT NULL |

Seeded values (in order): anonymous, subscriber, lead, mql, sql, opportunity, customer, evangelist, recycled

#### sys_deal_stages
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, default uuid |
| stage_code | varchar(40) | NOT NULL, UNIQUE |
| display_name | varchar(100) | NOT NULL |
| default_probability | decimal(5,2) | nullable |
| sort_order | integer | NOT NULL |

Seeded values: proposal_requested (10%), proposal_shared (25%), revision (35%), it_dd (50%), negotiation (70%), won (100%), lost (0%), went_cold (0%)

#### sys_event_types
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, default uuid |
| event_code | varchar(40) | NOT NULL, UNIQUE |
| display_name | varchar(100) | NOT NULL |
| default_score_points | integer | default 0 |

Seeded values: email_open (1), email_click (3), email_reply (5), email_bounce (-2), page_visit (1), form_submit (10), demo_request (15), webinar_attend (8), content_download (5), social_engage (2), meeting_booked (20)

### 5.2 Tier 2: Tenant Core

#### accounts
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | varchar(36) | PK, uuid | Account ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| account_name | varchar(300) | NOT NULL | Company name |
| domain | varchar(255) | nullable | Company website |
| parent_account_id | varchar(36) | nullable | Hierarchy (self-ref) |
| industry | varchar(200) | nullable | Industry vertical |
| employee_count | integer | nullable | Company size |
| annual_revenue | decimal(15,2) | nullable | Revenue |
| country | varchar(100) | nullable | Country |
| region | varchar(100) | nullable | Region |
| city | varchar(100) | nullable | City |
| linkedin_url | text | nullable | LinkedIn profile |
| account_status | varchar(30) | default "prospect" | prospect, active, at_risk, churned |
| data_quality_score | decimal(5,2) | nullable | 0-100 quality score |
| ingestion_source | varchar(50) | nullable | How data was ingested |
| last_enriched_at | timestamp(tz) | nullable | Last AI enrichment |
| dedup_hash | varchar(64) | nullable | Deduplication hash |
| created_at | timestamp(tz) | NOT NULL, default now | Created |
| updated_at | timestamp(tz) | NOT NULL, default now | Last modified |

Indexes: tenant_id, domain, parent_account_id, account_status, dedup_hash

#### contacts
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | varchar(36) | PK, uuid | Contact ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| account_id | varchar(36) | FK → accounts | Company link |
| first_name | varchar(150) | nullable | First name |
| last_name | varchar(150) | nullable | Last name |
| email | varchar(320) | NOT NULL | Email address |
| phone | varchar(30) | nullable | Phone number |
| job_title | varchar(200) | nullable | Job title |
| linkedin_url | text | nullable | LinkedIn |
| email_verified | boolean | default false | Email verified |
| email_verified_at | timestamp(tz) | nullable | When verified |
| persona_id | varchar(36) | nullable | FK → tenant_personas |
| buyer_role | varchar(40) | nullable | economic_buyer, champion, end_user, tech_eval, blocker |
| lifecycle_stage_id | varchar(36) | FK → sys_lifecycle_stages | Current stage |
| lead_score | integer | default 0 | Computed lead score |
| lead_source_channel_id | varchar(36) | FK → sys_channels | How they found us |
| lead_source_detail | varchar(200) | nullable | Specific source detail |
| assigned_rep_id | varchar(36) | nullable | Sales rep assignment |
| last_contacted_at | timestamp(tz) | nullable | Last outreach |
| recycle_count | integer | default 0 | Times recycled |
| cooling_until | timestamp(tz) | nullable | Cooling period end |
| dedup_hash | varchar(64) | nullable | Dedup hash |
| created_at | timestamp(tz) | NOT NULL | Created |
| updated_at | timestamp(tz) | NOT NULL | Modified |

Indexes: tenant_id, account_id, lifecycle_stage_id, lead_score, assigned_rep_id, dedup_hash

#### deals
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | varchar(36) | PK, uuid | Deal ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| account_id | varchar(36) | NOT NULL, FK → accounts | Company |
| primary_contact_id | varchar(36) | FK → contacts | Primary contact |
| deal_name | varchar(300) | NOT NULL | Deal title |
| pipeline_id | varchar(36) | nullable | FK → tenant_pipelines |
| deal_stage_id | varchar(36) | NOT NULL, FK → sys_deal_stages | Current stage |
| deal_value | decimal(15,2) | nullable | Deal amount |
| currency | varchar(3) | default "USD" | Currency code |
| win_probability | decimal(5,2) | nullable | Override probability |
| expected_close_date | timestamp | nullable | Target close |
| actual_close_date | timestamp | nullable | Actual close |
| owner_id | varchar(36) | nullable | Sales owner |
| territory_id | varchar(36) | nullable | Territory assignment |
| brand_id | varchar(36) | FK → sys_brands | Brand |
| deal_type | varchar(30) | nullable | new_business, expansion, renewal |
| loss_reason | varchar(200) | nullable | Why lost |
| competitor_account_id | varchar(36) | FK → accounts | Competitor |
| created_at | timestamp(tz) | NOT NULL | Created |
| updated_at | timestamp(tz) | NOT NULL | Modified |

Indexes: tenant_id, account_id, deal_stage_id, owner_id, expected_close_date, deal_value

#### activities
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | varchar(36) | PK, uuid | Activity ID |
| tenant_id | varchar(36) | NOT NULL, FK | Tenant isolation |
| activity_type | varchar(30) | NOT NULL | call, discovery_call, demo_call, meeting, task, email |
| contact_id | varchar(36) | FK → contacts | Related contact |
| account_id | varchar(36) | FK → accounts | Related account |
| deal_id | varchar(36) | FK → deals | Related deal |
| owner_id | varchar(36) | nullable | Activity owner |
| subject | varchar(500) | nullable | Activity subject |
| notes | text | nullable | Activity notes |
| scheduled_at | timestamp(tz) | nullable | Scheduled time |
| completed_at | timestamp(tz) | nullable | Completion time |
| due_date | timestamp | nullable | Due date |
| is_overdue | boolean | default false | Overdue flag |
| outcome | varchar(50) | nullable | connected, voicemail, no_answer, completed, rescheduled |
| duration_seconds | integer | nullable | Duration |
| created_at | timestamp(tz) | NOT NULL | Created |

Indexes: tenant_id, contact_id, account_id, deal_id, owner_id, scheduled_at

#### consent_records
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| contact_id | varchar(36) | NOT NULL, FK → contacts |
| channel_id | varchar(36) | NOT NULL, FK → sys_channels |
| jurisdiction_id | varchar(36) | FK → sys_compliance_jurisdictions |
| consent_status | varchar(20) | NOT NULL: not_requested, pending, opted_in, opted_out, expired |
| consent_given_at | timestamp(tz) | nullable |
| consent_expires_at | timestamp(tz) | nullable |
| consent_method | varchar(50) | nullable |
| created_at | timestamp(tz) | NOT NULL |

Unique constraint: (contact_id, channel_id)

#### engagement_events
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| contact_id | varchar(36) | FK → contacts |
| account_id | varchar(36) | FK → accounts |
| event_type_id | varchar(36) | NOT NULL, FK → sys_event_types |
| campaign_id | varchar(36) | nullable |
| campaign_step_id | varchar(36) | nullable |
| channel_id | varchar(36) | FK → sys_channels |
| metadata_json | jsonb | nullable |
| score_points | integer | default 0 |
| occurred_at | timestamp(tz) | NOT NULL |

Indexes: tenant_id, contact_id, account_id, event_type_id, occurred_at, campaign_id

### 5.3 Tier 3: Variable Tables

#### campaigns
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| brand_id | varchar(36) | FK → sys_brands |
| campaign_name | varchar(300) | NOT NULL |
| campaign_type | varchar(40) | NOT NULL |
| channel_id | varchar(36) | FK → sys_channels |
| status | varchar(20) | default "draft" |
| start_date | timestamp | nullable |
| end_date | timestamp | nullable |
| budget | decimal(12,2) | nullable |
| segment_id | varchar(36) | nullable |
| email_domain_id | varchar(36) | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### campaign_steps
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| campaign_id | varchar(36) | NOT NULL, FK → campaigns |
| step_order | integer | NOT NULL |
| step_type | varchar(30) | nullable |
| trigger_event_type_id | varchar(36) | FK → sys_event_types |
| delay_hours | integer | nullable |
| content_asset_id | varchar(36) | nullable |
| ab_variant_label | varchar(10) | nullable |
| ab_split_pct | decimal(5,2) | nullable |

Unique constraint: (campaign_id, step_order)

#### campaign_recipients
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| campaign_id | varchar(36) | NOT NULL, FK → campaigns |
| contact_id | varchar(36) | NOT NULL, FK → contacts |
| current_step_id | varchar(36) | FK → campaign_steps |
| status | varchar(20) | nullable |
| enrolled_at | timestamp(tz) | nullable |

Unique constraint: (campaign_id, contact_id)

#### tenant_segments
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| segment_name | varchar(200) | NOT NULL |
| segment_type | varchar(30) | nullable: tam, sam, icp, behavioral, abm_list, lookalike |
| filter_rules_json | jsonb | nullable |
| brand_id | varchar(36) | FK → sys_brands |
| is_dynamic | boolean | default false |
| created_at | timestamp(tz) | NOT NULL |

#### tenant_personas
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| persona_name | varchar(200) | NOT NULL |
| description | text | nullable |
| icp_criteria_json | jsonb | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### tenant_pmf_matrix
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| persona_id | varchar(36) | FK → tenant_personas |
| product_id | varchar(36) | FK → sys_products |
| fit_score | decimal(5,2) | nullable |
| evidence_json | jsonb | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### tenant_pipelines
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| pipeline_name | varchar(200) | NOT NULL |
| is_default | boolean | default false |
| stages_json | jsonb | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### tenant_territories
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| territory_name | varchar(200) | NOT NULL |
| territory_type | varchar(30) | nullable: geographic, vertical, named, hybrid |
| parent_territory_id | varchar(36) | nullable (self-ref) |
| assigned_user_id | varchar(36) | nullable |
| rules_json | jsonb | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### tenant_email_domains
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| domain_name | varchar(255) | NOT NULL |
| is_verified | boolean | default false |
| dns_records_json | jsonb | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### content_assets
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| asset_name | varchar(300) | NOT NULL |
| asset_type | varchar(30) | nullable |
| brand_id | varchar(36) | FK → sys_brands |
| body_html | text | nullable |
| body_text | text | nullable |
| subject_line | varchar(500) | nullable |
| status | varchar(20) | default "draft" |
| created_at | timestamp(tz) | NOT NULL |

#### content_variants
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| content_asset_id | varchar(36) | NOT NULL, FK → content_assets |
| variant_label | varchar(10) | NOT NULL |
| subject_line | varchar(500) | nullable |
| body_html | text | nullable |
| send_pct | decimal(5,2) | nullable |
| performance_json | jsonb | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### contracts
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| account_id | varchar(36) | NOT NULL, FK → accounts |
| deal_id | varchar(36) | FK → deals |
| contract_type | varchar(30) | nullable |
| status | varchar(20) | default "draft": draft, active, expired, terminated |
| start_date | timestamp | nullable |
| end_date | timestamp | nullable |
| total_value | decimal(15,2) | nullable |
| currency | varchar(3) | default "USD" |
| auto_renew | boolean | default false |
| renewal_notice_days | integer | nullable |
| terms_json | jsonb | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### pricing_models
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| product_id | varchar(36) | FK → sys_products |
| model_type | varchar(30) | nullable: flat, per_seat, usage, tiered, custom |
| base_price | decimal(12,2) | nullable |
| currency | varchar(3) | default "USD" |
| tiers_json | jsonb | nullable |
| is_active | boolean | default true |
| created_at | timestamp(tz) | NOT NULL |

#### renewals
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| contract_id | varchar(36) | NOT NULL, FK → contracts |
| tenant_id | varchar(36) | NOT NULL, FK |
| renewal_date | timestamp | nullable |
| renewal_value | decimal(15,2) | nullable |
| status | varchar(20) | default "pending" |
| outcome | varchar(20) | nullable: renewed, churned, downgraded, expanded |
| notes | text | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### customer_health
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| account_id | varchar(36) | NOT NULL, FK → accounts |
| health_score | decimal(5,2) | nullable |
| trend | varchar(20) | nullable: improving, stable, declining |
| risk_factors_json | jsonb | nullable |
| last_assessed_at | timestamp(tz) | nullable |
| nps_score | integer | nullable |
| csat_score | decimal(5,2) | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### support_tickets
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| account_id | varchar(36) | FK → accounts |
| contact_id | varchar(36) | FK → contacts |
| subject | varchar(500) | NOT NULL |
| description | text | nullable |
| priority | varchar(20) | default "medium": low, medium, high, critical |
| status | varchar(20) | default "open": open, in_progress, waiting, resolved, closed |
| assigned_to | varchar(36) | nullable |
| resolved_at | timestamp(tz) | nullable |
| sla_breach | boolean | default false |
| created_at | timestamp(tz) | NOT NULL |

#### attribution_touches
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| deal_id | varchar(36) | FK → deals |
| contact_id | varchar(36) | FK → contacts |
| campaign_id | varchar(36) | FK → campaigns |
| channel_id | varchar(36) | FK → sys_channels |
| touch_type | varchar(30) | nullable: first_touch, last_touch, multi_touch |
| touch_date | timestamp(tz) | nullable |
| revenue_credit | decimal(15,2) | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### agent_workflows
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| workflow_name | varchar(200) | NOT NULL |
| workflow_type | varchar(30) | nullable: enrichment, scoring, outreach, routing, analysis |
| status | varchar(20) | default "pending": pending, running, completed, failed |
| trigger_type | varchar(30) | nullable: manual, scheduled, event_driven |
| trigger_config_json | jsonb | nullable |
| started_at | timestamp(tz) | nullable |
| completed_at | timestamp(tz) | nullable |
| result_json | jsonb | nullable |
| error_message | text | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### agent_actions
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| workflow_id | varchar(36) | NOT NULL, FK → agent_workflows |
| action_type | varchar(30) | NOT NULL |
| target_entity_type | varchar(30) | nullable |
| target_entity_id | varchar(36) | nullable |
| input_json | jsonb | nullable |
| output_json | jsonb | nullable |
| status | varchar(20) | default "pending" |
| started_at | timestamp(tz) | nullable |
| completed_at | timestamp(tz) | nullable |
| error_message | text | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### qualification_slabs
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| slab_name | varchar(200) | NOT NULL |
| min_score | integer | default 0 |
| max_score | integer | default 100 |
| lifecycle_stage_id | varchar(36) | FK → sys_lifecycle_stages |
| auto_assign | boolean | default false |
| rules_json | jsonb | nullable |
| created_at | timestamp(tz) | NOT NULL |

### 5.4 Tier 4: Auth & Access

#### auth_users
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants |
| email | varchar(320) | NOT NULL, UNIQUE |
| first_name | varchar(150) | nullable |
| last_name | varchar(150) | nullable |
| role_id | varchar(36) | FK → auth_roles |
| is_active | boolean | default true |
| is_verified | boolean | default false |
| last_login_at | timestamp(tz) | nullable |
| preferences_json | jsonb | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### auth_roles
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | FK → sys_tenants |
| role_name | varchar(100) | NOT NULL |
| role_code | varchar(50) | NOT NULL, UNIQUE |
| description | text | nullable |
| is_system_role | boolean | default false |
| created_at | timestamp(tz) | NOT NULL |

#### auth_permissions
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| permission_code | varchar(100) | NOT NULL, UNIQUE |
| description | text | nullable |

#### auth_role_permissions
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| role_id | varchar(36) | NOT NULL, FK → auth_roles |
| permission_id | varchar(36) | NOT NULL, FK → auth_permissions |

Unique constraint: (role_id, permission_id)

#### audit_log
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| user_id | varchar(36) | nullable |
| action | varchar(100) | NOT NULL |
| entity_type | varchar(50) | nullable |
| entity_id | varchar(36) | nullable |
| before_json | jsonb | nullable |
| after_json | jsonb | nullable |
| ip_address | varchar(45) | nullable |
| created_at | timestamp(tz) | NOT NULL |

#### auth_sessions
| Column | Type | Constraints |
|--------|------|-------------|
| sid | varchar(255) | PK |
| sess | jsonb | NOT NULL |
| expire | timestamp | NOT NULL |

### 5.5 Tier 5: Cache (Computed, Disposable)

#### cache_lead_scores
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| contact_id | varchar(36) | NOT NULL, UNIQUE |
| tenant_id | varchar(36) | NOT NULL, FK |
| total_score | integer | NOT NULL |
| score_breakdown_json | jsonb | nullable |
| last_computed_at | timestamp(tz) | NOT NULL |

#### cache_campaign_metrics
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| campaign_id | varchar(36) | NOT NULL, UNIQUE |
| tenant_id | varchar(36) | NOT NULL, FK |
| total_opens | integer | default 0 |
| total_clicks | integer | default 0 |
| total_replies | integer | default 0 |
| total_bounces | integer | default 0 |
| mqls_generated | integer | default 0 |
| last_computed_at | timestamp(tz) | NOT NULL |

#### cache_pipeline_forecast
| Column | Type | Constraints |
|--------|------|-------------|
| id | varchar(36) | PK, uuid |
| tenant_id | varchar(36) | NOT NULL, FK |
| pipeline_id | varchar(36) | nullable |
| forecast_period | timestamp | NOT NULL |
| total_pipeline_value | decimal(15,2) | nullable |
| weighted_pipeline_value | decimal(15,2) | nullable |
| deal_count | integer | default 0 |
| avg_deal_size | decimal(15,2) | nullable |
| computed_at | timestamp(tz) | NOT NULL |

---

## 6. Computation & Calculation Logic

### 6.1 Lead Score Computation (`server/cache.ts`)

**Algorithm**: For each contact in the tenant, sum engagement event points with recency weighting.

**Recency Multiplier**:
| Event Age | Multiplier | Bucket Key |
|-----------|-----------|------------|
| < 7 days | 2.0x | "7d" |
| 7-30 days | 1.5x | "30d" |
| 30-90 days | 1.0x | "90d" |
| > 90 days | 0.5x | "90d+" |

**Formula**: `totalScore = Σ (event.scorePoints × recencyMultiplier)` per contact

**Storage**: Upserts into `cache_lead_scores` on `contact_id` (one row per contact).

**Score Breakdown**: Stored as JSON: `{ "7d": 42, "30d": 15, "90d": 8 }`

### 6.2 Campaign Metrics Computation

**Algorithm**: For each campaign, count engagement events grouped by event type code, then map to metric columns.

**Mapping**:
| Event Code | Metric Column |
|-----------|---------------|
| email_open | totalOpens |
| email_click | totalClicks |
| email_reply | totalReplies |
| email_bounce | totalBounces |
| form_submit | mqlsGenerated |

**Storage**: Upserts into `cache_campaign_metrics` on `campaign_id`.

### 6.3 Pipeline Forecast Computation

**Algorithm**: For each tenant's deals, group by pipeline_id. Sum deal values and compute weighted values using deal stage probability.

**Formula**: `weightedValue = Σ (deal.dealValue × stage.defaultProbability / 100)` per pipeline

**Storage**: Clears existing rows for tenant, then inserts new forecast rows (one per pipeline).

---

## 7. External API Integration Accommodation

### 7.1 Design Philosophy

The platform assumes the user will provide their own API tokens and OAuth credentials for external service integrations. The platform accommodates this by:

1. **Settings Storage**: `sys_tenants.settings_json` and `auth_users.preferences_json` can store integration configuration
2. **Agent Workflows**: The `agent_workflows` and `agent_actions` tables track AI-driven operations that call external APIs
3. **Audit Trail**: All external API interactions can be logged in `audit_log`

### 7.2 Supported Integration Patterns

| Pattern | How the Platform Accommodates |
|---------|------------------------------|
| **API Key Auth** | User stores API key as a secret. Platform reads from environment or tenant settings. |
| **OAuth2 Token** | User completes OAuth flow externally. Platform stores access/refresh tokens in tenant settings_json. |
| **Webhook Inbound** | Platform exposes webhook endpoints. External services POST events that become engagement_events. |
| **Webhook Outbound** | Agent workflows can trigger outbound HTTP calls. Results stored in agent_actions.output_json. |
| **Service Account** | For MCP/LangGraph, a service account (api_service_account role) authenticates via token. |

### 7.3 External Services Anticipated

| Service | Integration Point | Tables Affected |
|---------|-------------------|-----------------|
| Email Provider (SendGrid, etc.) | Send campaign emails, track opens/clicks | campaigns, engagement_events |
| LinkedIn API | Enrich contacts, track social engagement | contacts, engagement_events |
| CRM Enrichment (Clearbit, Apollo) | Account/contact data enrichment | accounts, contacts |
| Calendar (Google, Outlook) | Sync meetings/activities | activities |
| Billing (Stripe) | Contract/pricing integration | contracts, pricing_models |
| Support (Zendesk, Intercom) | Sync support tickets | support_tickets |
| Analytics (Mixpanel, Amplitude) | Ingest behavioral events | engagement_events |

### 7.4 MCP Server Integration

The MCP Server (FastAPI, running on VS Code locally) communicates with this CRM API via:
1. REST calls to all `/api/*` endpoints
2. Uses `api_service_account` role for authentication
3. Exposes tools for LangGraph agent: `search_accounts`, `create_deal`, `update_contact`, `get_pipeline_forecast`, etc.
4. Jena Fuseki triple store synced via triple mapper scripts (PostgreSQL rows → RDF triples)

---

## 8. OWL Ontology Mapping (To Be Revised)

### 8.1 Current Entity-to-Class Mapping

Every CRM table maps to an OWL class. The ontology provides a semantic model that makes the CRM data machine-readable for AI agents.

| CRM Table | OWL Class | Namespace |
|-----------|-----------|-----------|
| sys_tenants | crm:Tenant | crm: |
| sys_brands | crm:Brand | crm: |
| sys_products | crm:Product | crm: |
| sys_channels | crm:Channel | crm: |
| sys_compliance_jurisdictions | crm:ComplianceJurisdiction | crm: |
| sys_lifecycle_stages | crm:LifecycleStage | crm: |
| sys_deal_stages | crm:DealStage | crm: |
| sys_event_types | crm:EventType | crm: |
| accounts | crm:Organization | crm: |
| contacts | crm:Person | crm: |
| deals | crm:Deal | crm: |
| activities | crm:Activity | crm: |
| consent_records | crm:ConsentRecord | crm: |
| engagement_events | crm:EngagementEvent | crm: |
| campaigns | crm:Campaign | crm: |
| campaign_steps | crm:CampaignStep | crm: |
| campaign_recipients | crm:CampaignRecipient | crm: |
| tenant_segments | crm:Segment | crm: |
| tenant_personas | crm:Persona | crm: |
| tenant_pipelines | crm:Pipeline | crm: |
| tenant_territories | crm:Territory | crm: |
| content_assets | crm:ContentAsset | crm: |
| contracts | crm:Contract | crm: |
| auth_users | crm:User | crm: |
| auth_roles | crm:Role | crm: |

### 8.2 Key Object Properties (Relationships)

| Property | Domain | Range | SQL FK |
|----------|--------|-------|--------|
| crm:belongsToTenant | crm:Organization | crm:Tenant | accounts.tenant_id |
| crm:worksAt | crm:Person | crm:Organization | contacts.account_id |
| crm:hasDeal | crm:Organization | crm:Deal | deals.account_id |
| crm:atStage | crm:Deal | crm:DealStage | deals.deal_stage_id |
| crm:hasLifecycleStage | crm:Person | crm:LifecycleStage | contacts.lifecycle_stage_id |
| crm:hasBuyerRole | crm:Person | xsd:string | contacts.buyer_role |
| crm:triggeredEvent | crm:Person | crm:EngagementEvent | engagement_events.contact_id |
| crm:partOfCampaign | crm:EngagementEvent | crm:Campaign | engagement_events.campaign_id |
| crm:usesChannel | crm:EngagementEvent | crm:Channel | engagement_events.channel_id |
| crm:consentFor | crm:ConsentRecord | crm:Channel | consent_records.channel_id |
| crm:enrolledIn | crm:CampaignRecipient | crm:Campaign | campaign_recipients.campaign_id |
| crm:hasRole | crm:User | crm:Role | auth_users.role_id |

### 8.3 Data Properties (Attributes)

| Property | Domain | XSD Type | SQL Column |
|----------|--------|----------|------------|
| crm:email | crm:Person | xsd:string | contacts.email |
| crm:dealValue | crm:Deal | xsd:decimal | deals.deal_value |
| crm:leadScore | crm:Person | xsd:integer | contacts.lead_score |
| crm:accountStatus | crm:Organization | xsd:string | accounts.account_status |
| crm:winProbability | crm:Deal | xsd:decimal | deals.win_probability |
| crm:scorePoints | crm:EngagementEvent | xsd:integer | engagement_events.score_points |
| crm:consentStatus | crm:ConsentRecord | xsd:string | consent_records.consent_status |

### 8.4 Ontology Revision Notes

The OWL ontology will be revised to include:
- Inference rules for lead qualification (score thresholds → lifecycle stage transitions)
- Campaign performance reasoning (engagement patterns → next best action)
- Account health inference (support tickets + engagement decay → health score)
- Territory assignment rules (account geography + vertical → territory)
- Pipeline velocity metrics (stage duration → forecast accuracy)

---

## 9. Key File Reference

| File | Purpose | Lines |
|------|---------|-------|
| `shared/schema.ts` | All 43+ Drizzle table definitions, insert schemas, types | ~965 |
| `shared/models/auth.ts` | Replit Auth users/sessions tables (DO NOT MODIFY) | — |
| `server/storage.ts` | DatabaseStorage class — all CRUD operations via IStorage interface | ~478 |
| `server/routes.ts` | All REST API endpoints (65+ routes) with Zod validation | ~1040 |
| `server/cache.ts` | Tier 5 cache computation (lead scores, campaign metrics, pipeline forecast) | ~190 |
| `server/db.ts` | Drizzle ORM database connection | — |
| `server/replit_integrations/auth/` | Replit Auth OIDC module (DO NOT MODIFY) | — |
| `tasks/agent.md` | Agent workflow orchestration rules | — |
| `tasks/user-stories.md` | This file — master reference document | — |
| `API_DOCS.md` | API documentation for frontend team | — |
| `replit.md` | Project architecture and developer preferences | — |

---

## 10. Running the Platform

| Command | Purpose |
|---------|---------|
| `npm run dev` | Start Express + Vite dev server |
| `npm run db:push` | Sync Drizzle schema to PostgreSQL |
