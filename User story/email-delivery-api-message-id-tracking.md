# User Story: Email Delivery API Message ID Tracking

> **Cross-referenced against**: `tasks/agent.md` (agent orchestration rules), `tasks/user-stories.md` (master codebase reference)
>
> This document maps every element of the user story to the existing codebase — what exists, what's new, what needs to change — covering tables, schemas, APIs, calculations, ontology, and implementation sequence.

---

## 1. User Story Summary

**Title**: As a user, I want Email Delivery API message ID tracking so that emails are traceable to the sending platform

**Module**: Data Integration
**Initiative**: Marketing Automation
**Funnel Stage**: Top
**Criticality**: Core
**Intelligence Level**: Simple/Cron/Rules-Based
**Status**: Not started

**Core Behavior**:
- Email Delivery API message IDs stored in `campaign_emails` for each sent email
- Bidirectional sync between CRM and Email Delivery API via Workflow Engine
- Webhook events matched to emails using message IDs
- Delivery/engagement events correlated to email records
- Message ID used for troubleshooting and auditing

---

## 2. Codebase Gap Analysis

### 2.1 What Already Exists (Reuse These)

The following tables, APIs, and logic from the current codebase directly support this user story:

| Existing Element | File | How It's Used |
|-----------------|------|---------------|
| **campaigns** table | `shared/schema.ts` (line 378) | Parent container — each campaign has steps that generate emails |
| **campaign_steps** table | `shared/schema.ts` (line 399) | Execution unit that triggers email sends |
| **campaign_recipients** table | `shared/schema.ts` (line 415) | Contacts enrolled in campaigns; tracks progress per step |
| **engagement_events** table | `shared/schema.ts` (line 312) | Stores opens, clicks, replies, bounces — already has `campaignId`, `campaignStepId`, `channelId` |
| **sys_channels** table | `shared/schema.ts` (line 68) | Already has `email` channel seeded (channel_code: "email") |
| **sys_event_types** table | `shared/schema.ts` (line 108) | Already has `email_open` (1pt), `email_click` (3pt), `email_reply` (5pt), `email_bounce` (-2pt) |
| **agent_workflows** table | `shared/schema.ts` (line 660) | Tracks workflow execution — supports the bidirectional sync agent |
| **agent_actions** table | `shared/schema.ts` (line 685) | Logs individual actions (api_call, webhook_process) within workflows |
| **audit_log** table | `shared/schema.ts` (line 849) | Compliance audit trail for all email sending actions |
| **tenant_email_domains** table | `shared/schema.ts` (line 497) | Sending domain configuration with DNS verification |
| **cache_campaign_metrics** table | `shared/schema.ts` (line 927) | Pre-computed campaign performance (opens, clicks, replies, bounces, MQLs) |
| **content_assets** table | `shared/schema.ts` (line 511) | Email templates linked to campaign steps |
| `POST /api/engagement-events` | `server/routes.ts` (line 450) | Already accepts events with `eventTypeId`, `campaignId`, `channelId` |
| `GET /api/engagement-events` | `server/routes.ts` (line 439) | Already filters by `contactId` |
| `GET/POST /api/campaigns` | `server/routes.ts` (lines 498-546) | Full CRUD for campaigns |
| `GET/POST /api/campaigns/:id/steps` | `server/routes.ts` (lines 553-612) | Full CRUD for campaign steps |
| `GET/POST /api/campaigns/:id/recipients` | `server/routes.ts` (lines 618-665) | Recipient enrollment and status tracking |
| `POST /api/audit-logs` | `server/routes.ts` (line 967) | Audit log creation |
| `POST /api/analytics/recompute` | `server/routes.ts` (line 1018) | Triggers cache recomputation including campaign metrics |
| Lead score computation | `server/cache.ts` (line 20) | Already uses engagement_events with recency weighting |
| Campaign metrics computation | `server/cache.ts` (line 95) | Already aggregates email_open, email_click, email_reply, email_bounce counts |

### 2.2 What's New (Must Be Built)

The user story introduces **8 new tables** and **1 existing table modification**:

| New Element | Tier | Purpose | Exists in Codebase? |
|------------|------|---------|---------------------|
| `campaign_emails` | Tier 3 (Variable) | Individual email send records with message IDs | **NO — NEW TABLE** |
| `sys_source_systems` | Tier 1 (System Core) | Registers external platforms (Email Delivery API) | **NO — NEW TABLE** |
| `sys_schema_field_map` | Tier 1 (System Core) | Maps webhook fields to internal schema | **NO — NEW TABLE** |
| `etl_token_map` | Tier 3 (Variable) | Maps external message IDs to internal record IDs | **NO — NEW TABLE** |
| `etl_ingestion_jobs` | Tier 3 (Variable) | Tracks webhook processing batches | **NO — NEW TABLE** |
| `etl_unresolved_tokens` | Tier 3 (Variable) | Stores unresolvable message IDs for retry | **NO — NEW TABLE** |
| `cache_token_lookup` | Tier 5 (Cache) | Caches frequently accessed token lookups | **NO — NEW TABLE** |
| `deliverability_metrics` | Tier 3 (Variable) | Domain/IP deliverability scoring | **NO — NEW TABLE** (referenced in user story) |

**Existing table modification**:

| Modified Table | Change | Reason |
|---------------|--------|--------|
| `cache_campaign_metrics` | Add columns: `total_sent`, `total_delivered`, `delivery_rate`, `open_rate`, `click_rate`, `reply_rate` | Campaign emails introduce sent/delivered counts; rates need these denominators |

### 2.3 Tier Impact Summary

| Tier | Current Table Count | New Tables | Updated Count |
|------|-------------------|------------|---------------|
| Tier 1: System Core | 8 | +2 (`sys_source_systems`, `sys_schema_field_map`) | 10 |
| Tier 2: Tenant Core | 6 | 0 | 6 |
| Tier 3: Variable | 20 | +5 (`campaign_emails`, `etl_token_map`, `etl_ingestion_jobs`, `etl_unresolved_tokens`, `deliverability_metrics`) | 25 |
| Tier 4: Auth & Access | 6 | 0 | 6 |
| Tier 5: Cache | 3 | +1 (`cache_token_lookup`) | 4 |
| **Total** | **43** | **+8** | **51** |

---

## 3. New Table Schemas (Mapped to Codebase Conventions)

All new tables follow the codebase conventions from `shared/schema.ts`:
- `varchar(36)` with `gen_random_uuid()` for primary keys
- `tenant_id` FK on every non-system table
- `timestamp("...", { withTimezone: true })` for timestamps
- `jsonb` for flexible JSON storage
- Indexes on frequently queried columns

### 3.1 `campaign_emails` (Tier 3 — Variable)

Individual email send records. One row per email sent per recipient per campaign step. This is the **central table** for message ID tracking.

**Field origins**: `campaign_id`, `campaign_step_id`, `recipient_id`, `contact_id`, `content_asset_id`, `email_domain_id` are FK references to existing tables in `shared/schema.ts`. `message_id` and `delivery_status` are defined by the user story. `from_address`, `to_address`, `subject_line`, `bounce_type`, `bounce_reason`, `metadata_json` are derived from standard email delivery API webhook payloads (SendGrid, Postmark, AWS SES all include these fields). Timestamps (`sent_at`, `delivered_at`, `opened_at`, `clicked_at`, `replied_at`, `bounced_at`) correspond to the engagement event types already seeded in `sys_event_types`.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Internal email record ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| campaign_id | varchar(36) | NOT NULL, FK → campaigns | Parent campaign |
| campaign_step_id | varchar(36) | FK → campaign_steps | Which step triggered the send |
| recipient_id | varchar(36) | NOT NULL, FK → campaign_recipients | Enrolled recipient |
| contact_id | varchar(36) | NOT NULL, FK → contacts | Target contact |
| content_asset_id | varchar(36) | FK → content_assets | Email template used |
| email_domain_id | varchar(36) | FK → tenant_email_domains | Sending domain |
| from_address | varchar(320) | NOT NULL | Sender email address |
| to_address | varchar(320) | NOT NULL | Recipient email address |
| subject_line | varchar(500) | nullable | Email subject |
| message_id | varchar(255) | UNIQUE, NOT NULL | **Email Delivery API message ID** |
| delivery_status | varchar(30) | default "queued" | queued, sent, delivered, bounced, failed |
| sent_at | timestamp(tz) | nullable | When the email was sent |
| delivered_at | timestamp(tz) | nullable | When delivery was confirmed |
| opened_at | timestamp(tz) | nullable | First open timestamp |
| clicked_at | timestamp(tz) | nullable | First click timestamp |
| replied_at | timestamp(tz) | nullable | Reply timestamp |
| bounced_at | timestamp(tz) | nullable | Bounce timestamp |
| bounce_type | varchar(20) | nullable | hard, soft |
| bounce_reason | varchar(500) | nullable | Bounce detail message |
| metadata_json | jsonb | nullable | Additional delivery metadata |
| created_at | timestamp(tz) | NOT NULL, default now | Record creation |

**Indexes**: tenant_id, campaign_id, contact_id, message_id, delivery_status, sent_at

**Relationships to existing tables**:
- `campaign_id` → `campaigns.id` (Tier 3, line 378 in schema.ts)
- `campaign_step_id` → `campaign_steps.id` (Tier 3, line 399)
- `recipient_id` → `campaign_recipients.id` (Tier 3, line 415)
- `contact_id` → `contacts.id` (Tier 2, line 189)
- `content_asset_id` → `content_assets.id` (Tier 3, line 511)
- `email_domain_id` → `tenant_email_domains.id` (Tier 3, line 497)

### 3.2 `sys_source_systems` (Tier 1 — System Core)

Registers external platforms (Email Delivery API, enrichment services, etc.). This is a **platform-level** table — shared across tenants for system-level integrations, or scoped to a tenant for tenant-specific integrations.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Source system ID |
| source_system_code | varchar(50) | NOT NULL, UNIQUE | e.g. "email_delivery_api", "clearbit" |
| source_system_name | varchar(200) | NOT NULL | Human-readable name |
| base_url | varchar(500) | nullable | API base URL |
| auth_method | varchar(30) | nullable | api_key, oauth2, bearer_token |
| is_active | boolean | default true | Whether this source is active |
| tenant_id | varchar(36) | FK → sys_tenants | Nullable for platform-level, set for tenant-specific |
| created_at | timestamp(tz) | NOT NULL, default now | Created |
| updated_at | timestamp(tz) | nullable | Last update |

**Indexes**: source_system_code, tenant_id

### 3.3 `sys_schema_field_map` (Tier 1 — System Core)

Maps external API webhook payload fields to internal CRM table columns. Enables dynamic field mapping without code changes.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Mapping ID |
| source_system_id | varchar(36) | NOT NULL, FK → sys_source_systems | Which external system |
| source_entity_type | varchar(50) | NOT NULL | e.g. "message", "event" |
| source_field_name | varchar(100) | NOT NULL | Field name in webhook payload |
| target_table | varchar(100) | NOT NULL | Internal table (e.g. "campaign_emails") |
| target_field_name | varchar(100) | NOT NULL | Internal column name |
| transform_rule | varchar(200) | nullable | Transformation logic (e.g. "lowercase", "parse_date") |
| is_active | boolean | default true | Whether this mapping is active |
| tenant_id | varchar(36) | FK → sys_tenants | Tenant scope |

**Indexes**: source_system_id, tenant_id

### 3.4 `etl_token_map` (Tier 3 — Variable)

Maps external tokens (Email Delivery API message IDs) to internal CRM record IDs. This is the **core resolution table** — given a message ID, find the internal `campaign_email` record.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Token map ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| source_system_id | varchar(36) | NOT NULL, FK → sys_source_systems | Link to Email Delivery API |
| source_entity_type | varchar(50) | NOT NULL | e.g. "message" |
| source_token | varchar(255) | NOT NULL | **The Email Delivery API message ID** |
| internal_entity_type | varchar(50) | NOT NULL | e.g. "campaign_email" |
| internal_entity_id | varchar(36) | NOT NULL | Internal CRM record ID |
| resolved_at | timestamp(tz) | nullable | When mapping was established |
| created_at | timestamp(tz) | NOT NULL, default now | Created |

**Indexes**: tenant_id, source_system_id, source_token
**Unique constraint**: (source_system_id, source_entity_type, source_token)

### 3.5 `etl_ingestion_jobs` (Tier 3 — Variable)

Tracks ETL jobs that process incoming webhook events from external systems.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Job ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| source_system_id | varchar(36) | NOT NULL, FK → sys_source_systems | Which external system |
| job_type | varchar(30) | NOT NULL | webhook_batch, full_sync, incremental |
| status | varchar(20) | NOT NULL, default "queued" | queued, running, completed, failed |
| records_processed | integer | default 0 | Success count |
| records_failed | integer | default 0 | Failure count |
| started_at | timestamp(tz) | nullable | Job start |
| completed_at | timestamp(tz) | nullable | Job end |
| error_log | text | nullable | Error details |
| created_at | timestamp(tz) | NOT NULL, default now | Created |

**Indexes**: tenant_id, source_system_id, status

### 3.6 `etl_unresolved_tokens` (Tier 3 — Variable)

Stores external tokens that could not be resolved to internal records. Enables retry logic.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Record ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| source_system_id | varchar(36) | NOT NULL, FK → sys_source_systems | Which external system |
| source_entity_type | varchar(50) | NOT NULL | e.g. "message" |
| source_token | varchar(255) | NOT NULL | The unresolved message ID |
| ingestion_job_id | varchar(36) | FK → etl_ingestion_jobs | Which job encountered this |
| unresolved_reason | varchar(200) | nullable | Why resolution failed |
| retry_count | integer | default 0 | Resolution attempts |
| created_at | timestamp(tz) | NOT NULL, default now | When first encountered |

**Indexes**: tenant_id, source_system_id, source_token

### 3.7 `cache_token_lookup` (Tier 5 — Cache)

Caches frequently accessed token-to-internal-ID lookups for performance. Disposable — can be rebuilt from `etl_token_map`.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Cache entry ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| source_system_id | varchar(36) | NOT NULL, FK → sys_source_systems | Which external system |
| source_token | varchar(255) | NOT NULL | The message ID |
| internal_entity_id | varchar(36) | NOT NULL | Resolved internal ID |
| cached_at | timestamp(tz) | NOT NULL, default now | Cache entry time |
| expires_at | timestamp(tz) | nullable | Cache expiry |

**Indexes**: source_token, tenant_id
**Unique constraint**: (source_system_id, source_token)

### 3.8 `deliverability_metrics` (Tier 3 — Variable)

Tracks domain/IP sending reputation. Correlated with bounce events via message IDs.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Metric ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| email_domain_id | varchar(36) | NOT NULL, FK → tenant_email_domains | Sending domain |
| period_start | timestamp(tz) | NOT NULL | Metric period start |
| period_end | timestamp(tz) | NOT NULL | Metric period end |
| total_sent | integer | default 0 | Emails sent |
| total_delivered | integer | default 0 | Successfully delivered |
| total_bounced | integer | default 0 | Bounced emails |
| total_complaints | integer | default 0 | Spam complaints |
| delivery_rate | decimal(5,2) | nullable | delivered/sent × 100 |
| bounce_rate | decimal(5,2) | nullable | bounced/sent × 100 |
| reputation_score | decimal(5,2) | nullable | 0-100 domain reputation |
| computed_at | timestamp(tz) | NOT NULL, default now | When metrics were computed |

**Indexes**: tenant_id, email_domain_id, period_start

---

## 4. New API Endpoints Required

**Auth convention** (matches existing codebase pattern from `server/routes.ts`):
- All protected endpoints use the middleware chain: `isAuthenticated, resolveCrmUser`
- `req.crmUser.tenantId` is used for tenant-safe filtering (same as all existing CRUD routes)
- Nested campaign routes follow the existing `/api/campaigns/:campaignId/steps` pattern
- Webhook endpoint uses signature-based validation (no session auth)

### 4.1 Campaign Emails (CRUD + Query)

Follows existing nested campaign route pattern (`/api/campaigns/:campaignId/steps`, `/api/campaigns/:campaignId/recipients`).

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/campaigns/:campaignId/emails` | `isAuthenticated, resolveCrmUser` | Filter by `req.crmUser.tenantId` | List sent emails for a campaign |
| GET | `/api/campaigns/:campaignId/emails/:emailId` | `isAuthenticated, resolveCrmUser` | Verify tenant match, return 403 if mismatch | Get single email with message ID and delivery status |
| POST | `/api/campaigns/:campaignId/emails` | `isAuthenticated, resolveCrmUser` | Auto-inject `tenantId` from session | Create email send record (stores message ID) |
| PATCH | `/api/campaigns/:campaignId/emails/:emailId` | `isAuthenticated, resolveCrmUser` | Verify tenant match, return 403 if mismatch | Update delivery status (from webhook) |
| GET | `/api/emails/by-message-id/:messageId` | `isAuthenticated, resolveCrmUser` | Filter by `req.crmUser.tenantId` | **Lookup email by message ID** — core troubleshooting endpoint |

### 4.2 Source Systems (Admin)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/source-systems` | `isAuthenticated, resolveCrmUser` | Filter by tenantId (+ platform-level where tenant_id IS NULL) | List registered source systems |
| POST | `/api/source-systems` | `isAuthenticated, resolveCrmUser` | Auto-inject tenantId | Register a new source system |
| PATCH | `/api/source-systems/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Update source system config |

### 4.3 Schema Field Mappings (Admin)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/schema-field-maps` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | List field mappings |
| POST | `/api/schema-field-maps` | `isAuthenticated, resolveCrmUser` | Auto-inject tenantId | Create field mapping |
| PATCH | `/api/schema-field-maps/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Update field mapping |

### 4.4 ETL / Token Resolution

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/etl/token-maps` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | List token mappings (filterable by source_system_id) |
| POST | `/api/etl/token-maps` | `isAuthenticated, resolveCrmUser` | Auto-inject tenantId | Create token mapping |
| GET | `/api/etl/token-maps/resolve/:token` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | Resolve a message ID to internal record |
| GET | `/api/etl/ingestion-jobs` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | List ingestion jobs |
| POST | `/api/etl/ingestion-jobs` | `isAuthenticated, resolveCrmUser` | Auto-inject tenantId | Create ingestion job |
| PATCH | `/api/etl/ingestion-jobs/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Update job status |
| GET | `/api/etl/unresolved-tokens` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | List unresolved tokens |

### 4.5 Webhook Receiver

| Method | Path | Auth Mechanism | Tenant Isolation | Description |
|--------|------|---------------|-----------------|-------------|
| POST | `/api/webhooks/email-delivery` | Webhook signature validation (no session) | Tenant resolved from `etl_token_map` via message ID | **Inbound webhook** — receives Email Delivery API events |

**Note**: The webhook endpoint does NOT use `isAuthenticated`/`resolveCrmUser`. Instead, it validates the webhook signature from the Email Delivery API and resolves the tenant from the token mapping. This follows the "Webhook Inbound" integration pattern from Section 7.2 of `tasks/user-stories.md`.

### 4.6 Deliverability Metrics

Follows existing analytics route pattern (`/api/analytics/lead-scores`, `/api/analytics/campaign-metrics/:campaignId`, `/api/analytics/pipeline-forecast`).

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/analytics/deliverability/:domainId` | `isAuthenticated, resolveCrmUser` | Filter by tenantId, verify domain belongs to tenant | Get deliverability metrics for a domain |
| POST | `/api/analytics/deliverability/recompute` | `isAuthenticated, resolveCrmUser` | Scope computation to tenantId | Recompute deliverability metrics |

---

## 5. Storage Layer Extensions

New methods to add to `IStorage` interface in `server/storage.ts`:

```
// Campaign Emails (all methods enforce tenantId scoping)
createCampaignEmail(data): Promise<CampaignEmail>
getCampaignEmail(id, tenantId): Promise<CampaignEmail | undefined>
getCampaignEmailByMessageId(messageId, tenantId): Promise<CampaignEmail | undefined>
listCampaignEmails(campaignId, tenantId): Promise<CampaignEmail[]>
updateCampaignEmail(id, tenantId, data): Promise<CampaignEmail | undefined>

// Source Systems (tenantId nullable for platform-level systems)
createSourceSystem(data): Promise<SysSourceSystem>
listSourceSystems(tenantId?): Promise<SysSourceSystem[]>
getSourceSystemByCode(code): Promise<SysSourceSystem | undefined>
updateSourceSystem(id, data): Promise<SysSourceSystem | undefined>

// Schema Field Maps (scoped by tenantId)
createSchemaFieldMap(data): Promise<SysSchemaFieldMap>
listSchemaFieldMaps(sourceSystemId, tenantId): Promise<SysSchemaFieldMap[]>

// ETL Token Maps (always tenant-scoped)
createTokenMap(data): Promise<EtlTokenMap>
resolveToken(sourceSystemId, sourceToken, tenantId): Promise<EtlTokenMap | undefined>
listTokenMaps(tenantId, sourceSystemId?): Promise<EtlTokenMap[]>

// ETL Ingestion Jobs (always tenant-scoped)
createIngestionJob(data): Promise<EtlIngestionJob>
updateIngestionJob(id, tenantId, data): Promise<EtlIngestionJob | undefined>
listIngestionJobs(tenantId): Promise<EtlIngestionJob[]>

// ETL Unresolved Tokens (always tenant-scoped)
createUnresolvedToken(data): Promise<EtlUnresolvedToken>
listUnresolvedTokens(tenantId): Promise<EtlUnresolvedToken[]>

// Cache Token Lookup (always tenant-scoped)
cacheTokenLookup(data): Promise<void>
getCachedToken(sourceSystemId, sourceToken, tenantId): Promise<string | undefined>

// Deliverability Metrics (always tenant-scoped)
upsertDeliverabilityMetrics(data): Promise<DeliverabilityMetric>
getDeliverabilityMetrics(domainId, tenantId): Promise<DeliverabilityMetric[]>
```

---

## 6. Computation & Calculation Extensions

### 6.1 Deliverability Metrics Computation (New — `server/cache.ts`)

**Algorithm**: For each tenant's email domains, aggregate sent/delivered/bounced counts from `campaign_emails` within a time period.

**Formulas**:
- `deliveryRate = (totalDelivered / totalSent) × 100`
- `bounceRate = (totalBounced / totalSent) × 100`
- `reputationScore` = weighted composite of delivery rate, bounce rate, complaint rate

**Storage**: Upserts into `deliverability_metrics` on (email_domain_id, period_start).

### 6.2 Campaign Metrics Enhancement (Existing — `server/cache.ts` line 95)

The existing `computeCampaignMetrics` function already maps `email_open`, `email_click`, `email_reply`, `email_bounce` event codes to metric columns. With the new `campaign_emails` table, an additional metric becomes available:

| New Metric | Source | Calculation |
|-----------|--------|-------------|
| totalSent | campaign_emails | COUNT WHERE campaign_id = X |
| deliveryRate | campaign_emails | delivered / sent × 100 |
| openRate | cache_campaign_metrics + campaign_emails | totalOpens / totalDelivered × 100 |
| clickRate | cache_campaign_metrics + campaign_emails | totalClicks / totalDelivered × 100 |
| replyRate | cache_campaign_metrics + campaign_emails | totalReplies / totalDelivered × 100 |

The `cache_campaign_metrics` table may need new columns: `total_sent`, `total_delivered`, `delivery_rate`, `open_rate`, `click_rate`, `reply_rate`.

### 6.3 Token Resolution Metrics (New)

**Competency questions answered by the data model**:

| CQ | Question | SQL Logic |
|----|----------|-----------|
| CQ-9 | Given a source system code and message ID, find the internal record | `SELECT internal_entity_id FROM etl_token_map WHERE source_system_id = X AND source_token = Y` |
| CQ-10 | Which tokens remain unresolved? | `SELECT * FROM etl_unresolved_tokens WHERE source_system_id = X AND retry_count < max_retries` |
| CQ-11 | Resolution rate per source system? | `resolved_count / (resolved_count + unresolved_count) × 100` |
| CQ-12 | Per-job success rate? | `records_processed / (records_processed + records_failed) × 100 FROM etl_ingestion_jobs WHERE id = X` |

---

## 7. ETL Ingestion Sequence (Mapped to Codebase)

### Phase 1 — Receive & Validate

```
POST /api/webhooks/email-delivery (NEW endpoint)
    ↓
Validate webhook signature (req.headers)
    ↓
Create etl_ingestion_jobs row (status: "queued")
    ↓
Extract message_id from payload
```

**Existing support**: The Express middleware chain already handles JSON parsing. The `handleError` function in `server/routes.ts` (line 46) provides error handling.

### Phase 2 — Token Resolution

```
message_id from webhook payload
    ↓
Check cache_token_lookup (fast path)
    ↓ miss
Query etl_token_map (source_system_id + source_token)
    ↓ found
    ↓→ Update cache_token_lookup (cache hit for next time)
    ↓→ Return internal_entity_id (campaign_email record)
    ↓ not found
    ↓→ Insert into etl_unresolved_tokens (retry later)
```

### Phase 3 — Event Processing & Correlation

```
Resolved message_id → campaign_emails record
    ↓
Update campaign_emails (delivery_status, opened_at, clicked_at, etc.)
    ↓
Create engagement_events row (existing table + API)
    ↓
Update deliverability_metrics (bounce/delivery stats)
    ↓
Create audit_log entry (existing table + API)
    ↓
Update etl_ingestion_jobs (status: "completed")
```

**Existing support**:
- `storage.createEngagementEvent()` — `server/storage.ts` line 272
- `storage.createAuditLog()` — `server/storage.ts` line 451
- `computeCampaignMetrics()` — `server/cache.ts` line 95 (recompute after events)

---

## 8. Status Models

### 8.1 Campaign Status (Already Exists)

The campaigns table already supports: `draft → scheduled → active → paused → completed`

Defined in `shared/schema.ts` (line 385): `status: varchar("status", { length: 20 }).default("draft")`

Values match the user story exactly.

### 8.2 Email Delivery Status (New — `campaign_emails.delivery_status`)

```
queued → sent → delivered → [opened/clicked/replied]
  ↓
  → bounced (hard/soft)
  → failed
```

| Status | Description |
|--------|-------------|
| queued | Email created, not yet sent to Email Delivery API |
| sent | Sent to Email Delivery API, message_id received |
| delivered | Email Delivery API confirmed delivery |
| bounced | Email bounced (hard or soft) |
| failed | Send failed (API error, etc.) |

### 8.3 Agent Action Status (Already Exists)

The `agent_actions` table already supports: `pending → running → completed/failed`

Defined in `shared/schema.ts` (line 699): `status: varchar("status", { length: 20 }).default("pending")`

The user story adds `retrying` as an additional status for failed actions.

### 8.4 Ingestion Job Status (New — `etl_ingestion_jobs.status`)

```
queued → running → completed
              ↓
           → failed
```

---

## 9. OWL Ontology Extensions

### 9.1 New OWL Classes

| CRM Table | OWL Class | Namespace | Relationship to Existing |
|-----------|-----------|-----------|-------------------------|
| campaign_emails | crm:CampaignEmail | crm: | Subclass of crm:Activity |
| sys_source_systems | crm:SourceSystem | crm: | New top-level class |
| sys_schema_field_map | crm:SchemaFieldMap | crm: | Links SourceSystem to internal schema |
| etl_token_map | crm:SourceTokenMapping | crm: | Maps external tokens to internal entities |
| etl_ingestion_jobs | crm:IngestionJob | crm: | New top-level class |
| etl_unresolved_tokens | crm:UnresolvedToken | crm: | Subclass of SourceTokenMapping |
| cache_token_lookup | (no OWL class) | — | Cache-only, not ontology-relevant |
| deliverability_metrics | crm:DeliverabilityScore | crm: | New top-level class |

### 9.2 New Object Properties

| Property | Domain → Range | SQL FK |
|----------|---------------|--------|
| crm:sentViaChannel | crm:CampaignEmail → crm:Channel | campaign_emails → sys_channels (via email_domain_id) |
| crm:hasMessageId | crm:CampaignEmail → xsd:string | campaign_emails.message_id |
| crm:mapsToInternal | crm:SourceTokenMapping → crm:CampaignEmail | etl_token_map.internal_entity_id |
| crm:belongsToSourceSystem | crm:SourceTokenMapping → crm:SourceSystem | etl_token_map.source_system_id |
| crm:fieldMapsTo | crm:SchemaFieldMap → xsd:string | sys_schema_field_map.target_field_name |
| crm:partOfIngestionJob | crm:SourceTokenMapping → crm:IngestionJob | etl_unresolved_tokens.ingestion_job_id |
| crm:triggeredByEvent | crm:AgentAction → crm:EngagementEvent | Existing: agent_actions → engagement_events |
| crm:measuresDomain | crm:DeliverabilityScore → crm:EmailDomain | deliverability_metrics.email_domain_id |

### 9.3 New Data Properties

| Property | Domain | XSD Type | SQL Column |
|----------|--------|----------|------------|
| crm:messageId | crm:CampaignEmail | xsd:string | campaign_emails.message_id |
| crm:deliveryStatus | crm:CampaignEmail | xsd:string | campaign_emails.delivery_status |
| crm:sentAt | crm:CampaignEmail | xsd:dateTime | campaign_emails.sent_at |
| crm:sourceToken | crm:SourceTokenMapping | xsd:string | etl_token_map.source_token |
| crm:resolvedAt | crm:SourceTokenMapping | xsd:dateTime | etl_token_map.resolved_at |
| crm:sourceSystemCode | crm:SourceSystem | xsd:string | sys_source_systems.source_system_code |
| crm:deliveryRate | crm:DeliverabilityScore | xsd:decimal | deliverability_metrics.delivery_rate |
| crm:bounceRate | crm:DeliverabilityScore | xsd:decimal | deliverability_metrics.bounce_rate |
| crm:reputationScore | crm:DeliverabilityScore | xsd:decimal | deliverability_metrics.reputation_score |

### 9.4 Logical Definitions

**ResolvedToken**: A `SourceTokenMapping` where `resolvedAt` is NOT NULL — the message ID has been successfully mapped.
```
EquivalentClasses(
  ResolvedToken,
  SourceTokenMapping AND (resolvedAt SOME xsd:dateTime)
)
```

**UnresolvedToken**: A `SourceTokenMapping` where `resolvedAt` IS NULL and `unresolvedReason` EXISTS.
```
EquivalentClasses(
  UnresolvedToken,
  SourceTokenMapping AND (NOT (resolvedAt SOME xsd:dateTime)) AND (unresolvedReason SOME xsd:string)
)
```

### 9.5 OWL Keys (Uniqueness)

| Key | Constraint | Purpose |
|-----|-----------|---------|
| `HasKey(Campaign campaignName, belongsToTenant)` | Campaign unique within tenant | Scoping for message ID aggregation |
| `HasKey(SourceTokenMapping sourceSystemCode, sourceEntityType, sourceToken)` | Token unique per source system | **Ensures each message ID maps to exactly one internal record** |

### 9.6 Disjointness Axiom

```
DisjointClasses(EmailChannel, LinkedInChannel, WhatsAppChannel, SMSChannel)
```

Email message IDs can only be associated with the email channel — prevents cross-channel contamination.

This maps to `sys_channels` where `channel_code = "email"` is a distinct, seeded record.

---

## 10. Workflow Engine Integration

### 10.1 Bidirectional Sync Workflow

Uses existing `agent_workflows` table:

| Field | Value |
|-------|-------|
| workflow_name | "EmailDeliverySync" |
| workflow_type | "bidirectional_sync" (new type, extends existing: enrichment, scoring, outreach, routing, analysis) |
| trigger_type | "webhook" or "cron" |
| trigger_config_json | `{ "webhook_url": "/api/webhooks/email-delivery", "cron_schedule": "*/5 * * * *" }` |

### 10.2 Agent Actions for Email Operations

Uses existing `agent_actions` table:

| Action Type | Description |
|------------|-------------|
| send_email | Trigger email send via Email Delivery API |
| sync_message_id | Store returned message ID in campaign_emails |
| process_webhook | Process incoming webhook event |
| resolve_token | Resolve message ID to internal record |
| retry_resolution | Retry unresolved token |
| update_deliverability | Update deliverability metrics |

---

## 11. External API Integration Accommodation

### 11.1 User's Responsibility

Per the platform design (Section 7.1 of `tasks/user-stories.md`), the user provides:
- Email Delivery API key or OAuth credentials
- Webhook signing secret for signature validation
- API base URL and configuration

### 11.2 Platform's Responsibility

The platform accommodates by:
1. Storing API credentials in `sys_tenants.settings_json` or as environment secrets
2. Registering the Email Delivery API in `sys_source_systems`
3. Configuring field mappings in `sys_schema_field_map`
4. Exposing webhook endpoint at `/api/webhooks/email-delivery`
5. Processing webhook events through the 3-phase ETL pipeline
6. Logging all operations in `audit_log`

### 11.3 Supported Email Delivery APIs

The design is provider-agnostic. The `sys_source_systems` + `sys_schema_field_map` pattern supports any email delivery API:

| Provider | source_system_code | Notes |
|---------|-------------------|-------|
| SendGrid | sendgrid | Most common, webhook-based |
| Postmark | postmark | Message streams with message IDs |
| AWS SES | aws_ses | SNS-based webhook delivery |
| Mailgun | mailgun | Event-based webhooks |
| Resend | resend | Modern API, webhook support |

---

## 12. Implementation Checklist

Based on the gap analysis. Each phase follows the agent orchestration rules from `tasks/agent.md`:
- **Plan First** (Section 1): Write plan to `tasks/todo.md` with checkable items before starting
- **Simplicity First** (Core Principles): Make every change as simple as possible, impact minimal code
- **Minimal Impact** (Core Principles): Changes should only touch what is necessary
- **Verification Before Done** (Section 4): Never mark a task complete without proving it works
- **Track Progress** (Task Management): Mark items complete as you go

### Phase 1 — Schema & Storage
**Plan**: Write table definitions in `tasks/todo.md` before coding. Verify each table follows codebase conventions.

- [ ] Add 8 new table definitions to `shared/schema.ts` (with insert schemas + types)
- [ ] Add 6 new columns to `cache_campaign_metrics` table (`total_sent`, `total_delivered`, `delivery_rate`, `open_rate`, `click_rate`, `reply_rate`)
- [ ] Add new storage methods to `IStorage` interface in `server/storage.ts` (all tenant-scoped)
- [ ] Implement `DatabaseStorage` methods for all new tables
- [ ] Run `npm run db:push` to sync schema
- [ ] **Verify**: Query each new table via `execute_sql` to confirm creation

### Phase 2 — API Routes
**Plan**: Follow existing route patterns (Zod validation, tenant-safe filtering, 401/403 error handling).

- [ ] Add campaign emails CRUD endpoints to `server/routes.ts`
- [ ] Add message ID lookup endpoint (`GET /api/emails/by-message-id/:messageId`)
- [ ] Add source systems CRUD endpoints
- [ ] Add schema field map CRUD endpoints
- [ ] Add ETL token map and resolution endpoints
- [ ] Add ingestion job tracking endpoints
- [ ] Add webhook receiver endpoint with signature validation
- [ ] Add deliverability metrics endpoints
- [ ] **Verify**: Test each endpoint with `curl` or similar to confirm 200/201/401/403 responses

### Phase 3 — ETL Pipeline
**Plan**: Implement 3-phase ingestion sequence. Each phase is independently testable.

- [ ] Implement token resolution pipeline (cache → token_map → unresolved)
- [ ] Implement webhook event processing (Phase 1-2-3 sequence)
- [ ] Implement deliverability metrics computation in `server/cache.ts`
- [ ] Enhance existing `computeCampaignMetrics` with sent/delivered counts from `campaign_emails`
- [ ] **Verify**: Process a test webhook and trace resolution through all phases

### Phase 4 — Workflow Engine
- [ ] Register "EmailDeliverySync" agent workflow
- [ ] Implement bidirectional sync agent actions
- [ ] Set up retry logic for unresolved tokens
- [ ] **Verify**: Run end-to-end sync cycle and check audit trail

### Phase 5 — Audit & Compliance
- [ ] Create audit trail entries for all message ID operations
- [ ] Expose message ID per email in user-facing views
- [ ] Build troubleshooting query by message ID
- [ ] **Verify**: Confirm audit log entries exist for every email send and webhook event

### Post-Implementation
- [ ] Update `tasks/user-stories.md` with new tables, APIs, and computation logic
- [ ] Update `API_DOCS.md` with new endpoints
- [ ] Update `replit.md` with updated table counts
- [ ] Document results in `tasks/todo.md` review section
- [ ] Capture lessons learned in `tasks/lessons.md`

---

## 13. File Impact Summary

| File | Change Type | What Changes |
|------|------------|--------------|
| `shared/schema.ts` | **MODIFY** | Add 8 new table definitions + insert schemas + types |
| `server/storage.ts` | **MODIFY** | Add ~15 new storage methods to IStorage + DatabaseStorage |
| `server/routes.ts` | **MODIFY** | Add ~15 new API endpoints |
| `server/cache.ts` | **MODIFY** | Add deliverability metrics computation, enhance campaign metrics |
| `tasks/user-stories.md` | **UPDATE** | Add new tables to master reference, update table counts |
| `API_DOCS.md` | **UPDATE** | Document new endpoints |
| `replit.md` | **UPDATE** | Update table counts and architecture notes |

---

## 14. Cross-Reference Index

### Tables Referenced in This User Story → Codebase Location

| Table | schema.ts Line | storage.ts Method | routes.ts Line | Tier | Status |
|-------|---------------|-------------------|---------------|------|--------|
| campaigns | 378 | createCampaign, getCampaign, listCampaigns, updateCampaign | 498-546 | 3 | EXISTS |
| campaign_steps | 399 | createCampaignStep, listCampaignSteps, updateCampaignStep, deleteCampaignStep | 553-612 | 3 | EXISTS |
| campaign_recipients | 415 | createCampaignRecipient, listCampaignRecipients, updateCampaignRecipient | 618-665 | 3 | EXISTS |
| engagement_events | 312 | createEngagementEvent, listEngagementEvents | 439-461 | 2 | EXISTS |
| sys_channels | 68 | getChannels | 142 | 1 | EXISTS |
| sys_event_types | 108 | getEventTypes | 157 | 1 | EXISTS |
| agent_workflows | 660 | — (no CRUD yet) | — | 3 | EXISTS (no API) |
| agent_actions | 685 | — (no CRUD yet) | — | 3 | EXISTS (no API) |
| audit_log | 849 | createAuditLog, listAuditLogs | 956-980 | 4 | EXISTS |
| tenant_email_domains | 497 | — (no CRUD yet) | — | 3 | EXISTS (no API) |
| content_assets | 511 | createContentAsset, listContentAssets, getContentAsset, updateContentAsset | 845-900 | 3 | EXISTS |
| cache_campaign_metrics | 927 | getCampaignMetrics | 993 | 5 | EXISTS |
| campaign_emails | — | — | — | 3 | **NEW** |
| sys_source_systems | — | — | — | 1 | **NEW** |
| sys_schema_field_map | — | — | — | 1 | **NEW** |
| etl_token_map | — | — | — | 3 | **NEW** |
| etl_ingestion_jobs | — | — | — | 3 | **NEW** |
| etl_unresolved_tokens | — | — | — | 3 | **NEW** |
| cache_token_lookup | — | — | — | 5 | **NEW** |
| deliverability_metrics | — | — | — | 3 | **NEW** |
