# User Story: Prospecting API Company Data Synced with Contact Records — Account-Level Intelligence for Personalization

> **Cross-referenced against**: `tasks/agent.md` (agent orchestration rules), `tasks/user-stories.md` (master codebase reference)
>
> This document maps every element of the user story to the existing codebase — what exists, what's new, what needs to change — covering tables, schemas, APIs, calculations, ontology, and implementation sequence.

---

## 1. User Story Summary

**Title**: As a user, I want Prospecting API company data synced with contact records so that account-level intelligence informs personalization

**Module**: Prospect Discovery
**Initiative**: Marketing Automation
**Funnel Stage**: Top
**Criticality**: Core
**Intelligence Level**: Simple/Cron/Rules-Based
**Status**: OWL map generated

**Core Behavior**:
- Prospecting API company enrichment (industry, revenue, employee count, tech stack) is executed via the Workflow Engine during contact enrichment
- Enriched data writes to the CRM `accounts` table and links to `contacts` via the `contacts.accountId` FK (the `belongsToAccount` relationship)
- Displays unified company profile in CRM dashboard account pages
- ETL pipeline handles external ID resolution via `etl_token_map`, field mapping via `sys_schema_field_map`, and batch tracking via `etl_ingestion_jobs`
- Enrichment confidence is tracked per field, and enrichment queue manages pending enrichment requests

**User Functions**:
- Review company enrichment coverage
- Validate company data accuracy
- Configure company enrichment triggers
- Analyze company profile completeness

**Dependencies on Prior User Stories**:
- **Email Delivery API Contact List Sync Conflicts** (`email-delivery-api-contact-list-sync-conflicts.md`): Defines `sys_source_systems`, `sys_schema_field_map`, `platform_configuration`, `etl_unresolved_tokens` (Tier 1), `etl_token_map` (Tier 2), `etl_ingestion_jobs`, `conflict_detection` (Tier 3). This story reuses all ETL infrastructure tables — source system registry, field mapping, token resolution, ingestion job tracking.
- **Email Validation API Validation for New Contacts** (`email-validation-api-contact-blocking.md`): Defines `workflow_execution_logs` (Tier 3). This story reuses `workflow_execution_logs` for enrichment agent audit trail.

---

## 2. Codebase Gap Analysis

### 2.1 What Already Exists (Reuse These)

The following tables, APIs, and logic from the current codebase directly support this user story. All references verified against `shared/schema.ts` (965 lines), `server/storage.ts` (478 lines), `server/routes.ts` (1039 lines).

#### Existing Tables in `shared/schema.ts`

| Existing Table | Schema Line | Columns Relevant to This Story | How It's Used |
|---------------|-------------|-------------------------------|---------------|
| **accounts** | 157 | `accountName` (varchar 300, NOT NULL, line 160), `domain` (varchar 255, line 161), `industry` (varchar 200, line 163), `employeeCount` (integer, line 164), `annualRevenue` (decimal 15,2, line 165), `country` (varchar 100, line 166), `region` (varchar 100, line 167), `city` (varchar 100, line 168), `linkedinUrl` (text, line 169), `accountStatus` (varchar 30, default "prospect", line 170), `dataQualityScore` (decimal 5,2, line 171), `ingestionSource` (varchar 50, line 172), `lastEnrichedAt` (timestamp, line 173), `tenantId` (FK → sys_tenants, line 159), `createdAt` (line 174), `updatedAt` (line 175) | **Primary write target** — receives all enriched company data from Prospecting API. Already has enrichment-ready columns: `dataQualityScore`, `lastEnrichedAt`, `ingestionSource`. The `domain` column serves as the deduplication key (`HasKey(Account, accountDomain)`) |
| **contacts** | 189 | `accountId` (FK → accounts, line 192), `firstName` (varchar 150, line 193), `lastName` (varchar 150, line 194), `email` (varchar 320, NOT NULL, line 195), `phone` (varchar 30, line 196), `jobTitle` (varchar 200, line 197), `linkedinUrl` (text, line 198), `emailVerified` (boolean, default false, line 199), `emailVerifiedAt` (timestamp, line 200), `personaId` (varchar 36, line 201), `buyerRole` (varchar 40, line 202), `lifecycleStageId` (FK → sys_lifecycle_stages, line 203), `leadScore` (integer, default 0, line 204), `tenantId` (FK → sys_tenants, line 191), `createdAt` (line 212), `updatedAt` (line 213) | **Linked read** — contacts access account-level intelligence via `accountId` FK (the OWL `belongsToAccount` property). Personalization uses enriched account fields (industry, revenue, employee count) from the linked account. `HasKey(Contact, email)` for deduplication |
| **sys_tenants** | 28 | `tenantSlug` (varchar 50, unique, line 30), `displayName` (varchar 200, line 31), `planTier` (varchar 20, line 32), `status` (varchar 20, line 33), `settingsJson` (jsonb, line 34) | **Tenant isolation** — all enrichment operations scoped per tenant. `settingsJson` can store enrichment configuration (API keys, enrichment frequency, auto-enrich triggers) |
| **sys_channels** | 68 | `channelCode` (varchar 30, unique, line 70), `displayName` (varchar 100, line 71) | **Lead source reference** — tracks which channel the contact arrived through. Enrichment may update channel-attribution data |
| **sys_lifecycle_stages** | 87 | `stageCode` (varchar 30, unique, line 89), `displayName` (varchar 100, line 90), `sortOrder` (integer, line 91) | **Lifecycle progression** — enriched accounts may trigger lifecycle stage transitions (anonymous → subscriber → lead) based on ICP matching |
| **sys_event_types** | 108 | `eventCode` (varchar 40, unique, line 110), `displayName` (varchar 100, line 111), `defaultScorePoints` (integer, line 112) | **Event type reference** — enrichment events can be logged as engagement events for scoring |
| **deals** | 226 | `accountId` (FK → accounts, NOT NULL, line 229), `dealName` (line 230), `dealValue` (decimal, line 234) | **Downstream consumer** — deal pipeline uses enriched account data for qualification and forecasting. Phase 3 of ETL ingestion |
| **activities** | 260 | `accountId` (FK → accounts, line 265), `contactId` (FK → contacts, line 264), `activityType` (varchar 30, line 263) | **Activity context** — activities linked to enriched accounts gain company context for personalization |
| **tenant_personas** | 444 | `personaName` (varchar 200, line 447), `icpCriteriaJson` (jsonb, line 449) | **ICP matching** — enriched account attributes (industry, revenue, employee count) are scored against persona ICP criteria from `icpCriteriaJson` |
| **tenant_pmf_matrix** | 457 | `personaId` (FK → tenant_personas, line 460), `productId` (FK → sys_products, line 461), `fitScore` (decimal, line 462), `evidenceJson` (jsonb, line 463) | **PMF scoring** — post-enrichment, account attributes feed into product-market fit scoring against persona × product matrix |
| **tenant_segments** | 429 | `segmentName` (varchar 200, line 432), `segmentType` (varchar 30, line 433), `filterRulesJson` (jsonb, line 434) | **Segment evaluation** — enriched account attributes (industry, revenue, employee count, country) are used in segment filter rules for TAM/SAM/ICP segmentation |
| **agent_workflows** | 660 | `workflowName` (varchar 200, line 663), `workflowType` (varchar 30, line 664), `triggerType` (varchar 30, line 667), `triggerConfigJson` (jsonb, line 668), `operatesOnEntities` (varchar 500, line 671), `isActive` (boolean, line 676) | **Enrichment Agent entity** — the "CompanyEnrichmentAgent" is registered here with `workflowType = 'enrichment'`, `triggerType = 'scheduled'` or `'event_driven'`, `operatesOnEntities = 'Account, Contact'` |
| **agent_actions** | 685 | `workflowId` (FK → agent_workflows, line 688), `actionType` (varchar 30, line 690), `targetEntityType` (varchar 40, line 691), `targetEntityId` (varchar 36, line 692), `inputJson` (jsonb, line 693), `outputJson` (jsonb, line 694), `status` (varchar 20, line 695) | **Action log** — each enrichment API call is logged as an agent action: `actionType = 'api_call'`, `targetEntityType = 'account'`, input = API request, output = API response |
| **audit_log** | 849 | `tenantId` (line 851), `userId` (line 852), `action` (varchar 100, line 853), `entityType` (varchar 50, line 854), `entityId` (varchar 36, line 855), `beforeJson` (jsonb, line 856), `afterJson` (jsonb, line 857) | **Internal compliance trail** — all enrichment operations logged with before/after state for data governance |
| **cache_lead_scores** | 913 | `contactId` (PK, FK → contacts, line 914), `tenantId` (line 915), `totalScore` (integer, line 916), `scoreBreakdownJson` (jsonb, line 917) | **Lead score impact** — enrichment may trigger lead score recalculation (contacts at enriched accounts with ICP match get score boost) |
| **cache_campaign_metrics** | 927 | `campaignId` (PK, FK → campaigns, line 928) | **Campaign targeting** — enriched account data enables more precise campaign targeting and segment evaluation |
| **qualification_slabs** | 708 | `slabName` (varchar 200, line 711), `minScore` (integer, line 712), `maxScore` (integer, line 713), `lifecycleStageId` (FK → sys_lifecycle_stages, line 714), `autoAssign` (boolean, line 715) | **Auto-qualification** — after enrichment + ICP scoring, contacts may cross qualification slab thresholds triggering automatic lifecycle stage promotion |
| **attribution_touches** | 643 | `dealId` (FK → deals, line 646), `contactId` (FK → contacts, line 647), `channelId` (FK → sys_channels, line 649) | **Attribution context** — enriched account data provides company context for attribution analysis |
| **customer_health** | 602 | `accountId` (FK → accounts, NOT NULL, line 605), `healthScore` (decimal, line 607), `riskFactorsJson` (jsonb, line 609) | **Health scoring** — enriched account attributes (employee count trends, revenue changes) feed into customer health assessment |

#### Tables From Prior User Stories (Not Yet in Codebase, But Prerequisites)

These tables are defined in earlier user stories and are **prerequisites** for this story's ETL pipeline.

| Table | Defined In | Role in This Story |
|-------|-----------|-------------------|
| **sys_source_systems** | `email-delivery-api-contact-list-sync-conflicts.md` | Registry for the Prospecting API as a source system (`sourceSystemCode = 'prospecting_api'`) |
| **sys_schema_field_map** | `email-delivery-api-contact-list-sync-conflicts.md` | Maps Prospecting API response fields to `accounts` table columns (industry → industry, domain → domain, etc.) |
| **platform_configuration** | `email-delivery-api-contact-list-sync-conflicts.md` | Global enrichment configuration (batch sizes, retry policies, rate limits) |
| **etl_token_map** | `email-delivery-api-contact-list-sync-conflicts.md` | **Core resolution table** — maps external Prospecting API company IDs (e.g., HubSpot `companyId`) to internal `account.id` UUIDs |
| **etl_unresolved_tokens** | `email-delivery-api-contact-list-sync-conflicts.md` | Queue for Prospecting API company IDs that couldn't be resolved to existing CRM accounts |
| **etl_ingestion_jobs** | `email-delivery-api-contact-list-sync-conflicts.md` | Tracks each enrichment batch/run — status, row counts, errors, timing |
| **workflow_execution_logs** | `email-validation-api-contact-blocking.md` | Audit trail for enrichment agent workflow executions |

#### Existing API Endpoints (from `server/routes.ts`)

| Endpoint | Method | Route Line | Relevance |
|----------|--------|-----------|-----------|
| List accounts | GET `/api/accounts` | ~600 | Returns accounts for tenant with optional `?search=` query. Enhanced to support enrichment status filtering |
| Create account | POST `/api/accounts` | ~622 | Creates new account. Used by enrichment agent to create new accounts from Prospecting API data |
| Get account | GET `/api/accounts/:id` | ~644 | Returns single account. Enhanced to include enrichment metadata |
| Update account | PATCH `/api/accounts/:id` | ~659 | Updates account fields. Used by enrichment agent to write enriched data to existing accounts |
| List contacts | GET `/api/contacts` | ~680 | Returns contacts with optional `?accountId=` filter. Used to find contacts linked to enriched accounts |
| Get contact | GET `/api/contacts/:id` | ~705 | Returns single contact with linked account data |
| Update contact | PATCH `/api/contacts/:id` | ~720 | Updates contact. May update `accountId` to link to enriched account |
| Create engagement event | POST `/api/engagement-events` | ~792 | Log enrichment events as engagement events for scoring |
| Create audit log | POST `/api/audit-logs` | ~990 | Log enrichment operations to internal audit trail |
| Recompute analytics | POST `/api/analytics/recompute` | ~1018 | Trigger cache recomputation after enrichment updates account/contact data |

#### Existing Storage Methods (from `server/storage.ts`)

| Method | Storage Line | Relevance |
|--------|-------------|-----------|
| `createAccount(data)` | 190 | Create new accounts from Prospecting API enrichment |
| `getAccount(id)` | 194 | Retrieve account for enrichment update |
| `listAccounts(tenantId)` | 198 | List accounts for enrichment status review |
| `updateAccount(id, data)` | 201 | Write enriched data (industry, revenue, employeeCount) to existing account |
| `searchAccounts(tenantId, query)` | 205 | Search accounts by name — used for deduplication during enrichment |
| `createContact(data)` | 212 | Create contacts linked to enriched accounts |
| `getContact(id)` | 216 | Retrieve contact for account linking |
| `listContacts(tenantId)` | 220 | List contacts for enrichment queue population |
| `listContactsByAccount(accountId)` | 223 | Find all contacts under an enriched account |
| `updateContact(id, data)` | 226 | Update contact `accountId` to link to enriched account |
| `searchContacts(tenantId, query)` | 230 | Search contacts by email — used for deduplication |
| `createEngagementEvent(data)` | 272 | Record enrichment events for scoring |
| `createAuditLog(data)` | 451 | Log enrichment operations |

### 2.2 What's New (Build These)

This story introduces **4 new tables**: 1 in Tier 1 (System Core) and 3 in Tier 3 (Variable). It also adds substantial storage methods, API endpoints, and enrichment orchestration logic.

**Note**: Several tables referenced in the original user story's "System DBs" (`industries`, `pmf_matrix`, `enrichment_confidence`, `enrichment_queue`) need to be mapped to the CRM's 5-tier architecture. `pmf_matrix` already exists as `tenant_pmf_matrix` (line 457). `industries` maps to a new reference table. `enrichment_confidence` and `enrichment_queue` are new feature tables.

| New Component | Tier | Purpose |
|--------------|------|---------|
| **`sys_industries`** table | Tier 1 — System Core | Reference table for industry classification validation. The Prospecting API returns industry strings that must be validated/normalized against this reference list |
| **`enrichment_queue`** table | Tier 3 — Variable | Queue of accounts/contacts pending enrichment. Manages batch scheduling, priority, retry logic |
| **`enrichment_confidence`** table | Tier 3 — Variable | Per-field confidence scores for enriched data. Tracks which fields were enriched, confidence level, source, timestamp |
| **`cohort_analysis`** table | Tier 3 — Variable | Downstream analytics on enriched account cohorts. Groups accounts by enrichment attributes for segment analysis |
| 20 new storage methods | `server/storage.ts` | CRUD for all 4 new tables + enrichment orchestration helpers — see Section 6.1 |
| 13 new API endpoints | `server/routes.ts` | REST endpoints for enrichment operations, queue management, confidence tracking, industry reference data — see Section 7.1 |
| 3 enhanced existing endpoints | `server/routes.ts` | `GET /api/accounts` (enrichment status filter), `GET /api/accounts/:id` (enrichment metadata), `PATCH /api/accounts/:id` (enrichment field validation) |
| 1 new seed data block | `server/seed.ts` | Industry classification reference data |

### 2.3 Seed Data Requirements

#### Tier 1 Seed Data (Platform-Level, Idempotent)

**`sys_industries`** (20 rows — standard NAICS-aligned industry classifications):

| industryCode | displayName | parentIndustryId | sortOrder |
|-------------|-------------|-----------------|-----------|
| `technology` | Technology | null | 1 |
| `saas` | SaaS | → technology | 2 |
| `fintech` | FinTech | → technology | 3 |
| `healthtech` | HealthTech | → technology | 4 |
| `edtech` | EdTech | → technology | 5 |
| `financial_services` | Financial Services | null | 6 |
| `banking` | Banking | → financial_services | 7 |
| `insurance` | Insurance | → financial_services | 8 |
| `healthcare` | Healthcare | null | 9 |
| `manufacturing` | Manufacturing | null | 10 |
| `retail` | Retail & E-Commerce | null | 11 |
| `media` | Media & Entertainment | null | 12 |
| `real_estate` | Real Estate | null | 13 |
| `professional_services` | Professional Services | null | 14 |
| `consulting` | Consulting | → professional_services | 15 |
| `legal` | Legal | → professional_services | 16 |
| `education` | Education | null | 17 |
| `government` | Government | null | 18 |
| `energy` | Energy & Utilities | null | 19 |
| `logistics` | Logistics & Transportation | null | 20 |

**`sys_source_systems`** (1 additional row — adds to existing seed from sync conflicts story):

| sourceSystemCode | displayName | apiBaseUrl | authType | connectionConfigJson | isActive |
|-----------------|-------------|-----------|----------|---------------------|----------|
| `prospecting_api` | Prospecting API | (configured per tenant) | `api_key` | `{ "rateLimitPerMinute": 60, "retryMaxAttempts": 3, "retryBackoffMs": 2000, "timeoutMs": 45000, "batchSize": 50 }` | true |

**`sys_schema_field_map`** (11 additional rows — Prospecting API field mappings):

| sourceSystemId (FK) | sourceEntityType | sourceFieldName | targetEntityType | targetFieldName | fieldType | transformRule |
|--------------------|-----------------|-----------------|-----------------|-----------------|-----------|--------------|
| → prospecting_api | `company` | `name` | `accounts` | `accountName` | `direct` | null |
| → prospecting_api | `company` | `domain` | `accounts` | `domain` | `direct` | null |
| → prospecting_api | `company` | `industry` | `accounts` | `industry` | `transform` | `{ "lookup": "sys_industries", "matchField": "display_name", "fallback": "other" }` |
| → prospecting_api | `company` | `numberofemployees` | `accounts` | `employeeCount` | `direct` | null |
| → prospecting_api | `company` | `annualrevenue` | `accounts` | `annualRevenue` | `direct` | null |
| → prospecting_api | `company` | `country` | `accounts` | `country` | `direct` | null |
| → prospecting_api | `company` | `state` | `accounts` | `region` | `direct` | null |
| → prospecting_api | `company` | `city` | `accounts` | `city` | `direct` | null |
| → prospecting_api | `company` | `linkedin_company_page` | `accounts` | `linkedinUrl` | `direct` | null |
| → prospecting_api | `company` | `companyId` | `accounts` | `id` | `token_ref` | null |
| → prospecting_api | `contact` | `associatedcompanyid` | `contacts` | `accountId` | `token_ref` | null |

**`platform_configuration`** (3 additional rows — enrichment settings):

| configKey | configValue (jsonb) | category | description |
|-----------|-------------------|----------|-------------|
| `enrichment_batch_size` | `50` | `enrichment` | Maximum accounts per enrichment batch |
| `enrichment_auto_trigger` | `true` | `enrichment` | Auto-trigger enrichment on new account creation |
| `enrichment_confidence_threshold` | `0.7` | `enrichment` | Minimum confidence score to auto-accept enriched field values |

### 2.4 Tier Impact Summary

| Tier | Current Tables | Tables Added by This Story | New Total (Isolation) |
|------|---------------|---------------------------|----------------------|
| Tier 1 — System Core | 8 | +1 (`sys_industries`) | 9 |
| Tier 2 — Tenant Core | 6 | 0 | 6 |
| Tier 3 — Variable | 20 | +3 (`enrichment_queue`, `enrichment_confidence`, `cohort_analysis`) | 23 |
| Tier 4 — Auth & Access | 6 | 0 | 6 |
| Tier 5 — Cache | 3 | 0 | 3 |
| **Total** | **43** | **+4** | **47** |

**Note on cumulative count**: This story depends on ETL tables from the sync conflicts story (+7) and email validation story (+5) and bounce-history story (+4). Cumulative total: 43 + 5 + 4 + 7 + 4 = **63 tables** (if all prerequisites are implemented first).

**Note on the `cache_token_lookup` table**: The original user story mentions a `cache_token_lookup` table for caching frequent token lookups. This is **not included** in this implementation because the `etl_token_map` table (from the sync conflicts story) already serves this purpose with its `uniqueIndex("idx_token_map_unique_mapping")` on `(source_system_id, source_token, tenant_id)`. Token resolution queries are inherently fast with this index. If performance profiling reveals the need, `cache_token_lookup` can be added later as a Tier 5 cache table.

---

## 3. New Table Schemas (Mapped to Codebase Conventions)

All schemas follow the established patterns from `shared/schema.ts`:
- UUIDs via `varchar("id", { length: 36 }).primaryKey().default(sql\`gen_random_uuid()\`)`
- Tenant isolation via `tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id)` (for tenant-scoped tables)
- Indexes on `tenant_id` and all FK columns
- `createInsertSchema(...).omit({ id: true, ... })` for insert schemas
- Select types via `typeof table.$inferSelect`
- CHECK constraint values documented in comments (no PostgreSQL enums)

### 3.1 `sys_industries` (Tier 1 — System Core)

**Position**: After `sys_event_types` (line 108), in the Tier 1 section (or after prior stories' Tier 1 additions)
**OWL Class**: `crm:Industry` (subclass of `crm:ReferenceData`)

```typescript
// 1.9 sys_industries — Industry classification reference table
// Hierarchical industry taxonomy for validating Prospecting API enrichment data.
// Industry codes are normalized from NAICS/SIC classification systems.
// Used for ICP matching, segment filtering, and territory assignment.
export const sysIndustries = pgTable("sys_industries", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  industryCode: varchar("industry_code", { length: 50 }).notNull().unique(),
  displayName: varchar("display_name", { length: 200 }).notNull(),
  parentIndustryId: varchar("parent_industry_id", { length: 36 }),
  sortOrder: integer("sort_order").default(0),
  isActive: boolean("is_active").default(true),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
});
```

**Column rationale**:
- `industryCode` — unique code for programmatic lookups and API integration (e.g., `saas`, `fintech`, `healthcare`)
- `parentIndustryId` — self-referential FK enabling hierarchical taxonomy (e.g., `saas` → `technology`). Not a DB FK to keep Tier 1 simple; application logic enforces hierarchy
- `sortOrder` — display ordering in dropdowns and reference lists
- **No tenantId** — this is platform-level reference data shared across all tenants (Tier 1 pattern)

### 3.2 `enrichment_queue` (Tier 3 — Variable)

**Position**: After `qualification_slabs` (line 708), in the Tier 3 section (or after prior stories' Tier 3 additions)
**OWL Class**: `crm:EnrichmentQueue` (subclass of `crm:DataManagement`)

```typescript
// 3.21 enrichment_queue — Queue of entities pending Prospecting API enrichment
// Manages batch scheduling, priority ordering, and retry logic for enrichment requests.
// entity_type CHECK values: account, contact
// status CHECK values: pending, in_progress, completed, failed, skipped
// priority CHECK values: high, medium, low
// trigger_source CHECK values: auto_create, manual, scheduled, re_enrichment, import
export const enrichmentQueue = pgTable("enrichment_queue", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  entityType: varchar("entity_type", { length: 20 }).notNull(),
  entityId: varchar("entity_id", { length: 36 }).notNull(),
  priority: varchar("priority", { length: 10 }).notNull().default("medium"),
  status: varchar("status", { length: 20 }).notNull().default("pending"),
  triggerSource: varchar("trigger_source", { length: 30 }).notNull(),
  sourceSystemId: varchar("source_system_id", { length: 36 }),
  enrichmentFieldsRequested: jsonb("enrichment_fields_requested"),
  retryCount: integer("retry_count").default(0),
  maxRetries: integer("max_retries").default(3),
  lastAttemptAt: timestamp("last_attempt_at", { withTimezone: true }),
  errorMessage: text("error_message"),
  scheduledAt: timestamp("scheduled_at", { withTimezone: true }),
  completedAt: timestamp("completed_at", { withTimezone: true }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_enrichment_queue_tenant").on(table.tenantId),
  index("idx_enrichment_queue_status").on(table.status),
  index("idx_enrichment_queue_priority").on(table.priority),
  index("idx_enrichment_queue_entity").on(table.entityType, table.entityId),
  index("idx_enrichment_queue_scheduled").on(table.scheduledAt),
]);
```

**Column rationale**:
- `entityType` + `entityId` — polymorphic reference to the entity being enriched (account or contact)
- `priority` — high-priority items (e.g., manually triggered by user) processed first
- `triggerSource` — why this enrichment was queued:
  - `auto_create` — automatically queued when a new account is created
  - `manual` — user explicitly requested enrichment
  - `scheduled` — periodic re-enrichment cron
  - `re_enrichment` — data quality score dropped below threshold
  - `import` — bulk import triggered enrichment
- `enrichmentFieldsRequested` — JSON array of specific fields to enrich: `["industry", "employeeCount", "annualRevenue"]` (null = all fields)
- `retryCount` / `maxRetries` — automatic retry management
- `scheduledAt` — future-dated enrichment (e.g., re-enrich in 30 days)

### 3.3 `enrichment_confidence` (Tier 3 — Variable)

**Position**: After `enrichment_queue`, in the Tier 3 section
**OWL Class**: `crm:EnrichmentRecord` (subclass of `crm:DataManagement`)

```typescript
// 3.22 enrichment_confidence — Per-field confidence scores for enriched data
// Tracks which fields were enriched, confidence level, source, and whether the value was accepted.
// Each row represents one enriched field for one entity in one enrichment run.
// acceptance_status CHECK values: auto_accepted, manually_accepted, rejected, pending_review
export const enrichmentConfidence = pgTable("enrichment_confidence", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  entityType: varchar("entity_type", { length: 20 }).notNull(),
  entityId: varchar("entity_id", { length: 36 }).notNull(),
  fieldName: varchar("field_name", { length: 100 }).notNull(),
  enrichedValue: text("enriched_value"),
  previousValue: text("previous_value"),
  confidenceScore: decimal("confidence_score", { precision: 5, scale: 4 }),
  sourceSystemId: varchar("source_system_id", { length: 36 }),
  ingestionJobId: varchar("ingestion_job_id", { length: 36 }),
  acceptanceStatus: varchar("acceptance_status", { length: 20 }).notNull().default("auto_accepted"),
  reviewedByUserId: varchar("reviewed_by_user_id", { length: 36 }),
  reviewedAt: timestamp("reviewed_at", { withTimezone: true }),
  enrichedAt: timestamp("enriched_at", { withTimezone: true }).defaultNow().notNull(),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_enrichment_confidence_tenant").on(table.tenantId),
  index("idx_enrichment_confidence_entity").on(table.entityType, table.entityId),
  index("idx_enrichment_confidence_field").on(table.fieldName),
  index("idx_enrichment_confidence_score").on(table.confidenceScore),
  index("idx_enrichment_confidence_status").on(table.acceptanceStatus),
  index("idx_enrichment_confidence_enriched").on(table.enrichedAt),
]);
```

**Column rationale**:
- `fieldName` — the CRM column that was enriched (e.g., `industry`, `employeeCount`, `annualRevenue`, `country`)
- `enrichedValue` / `previousValue` — what the field was changed to/from (stored as text for universal compatibility)
- `confidenceScore` — 0.0000 to 1.0000, provided by the Prospecting API or computed based on source reliability
- `acceptanceStatus` — how the enriched value was handled:
  - `auto_accepted` — confidence ≥ threshold (default 0.7), value written to entity
  - `manually_accepted` — user reviewed and approved
  - `rejected` — user reviewed and rejected; previous value preserved
  - `pending_review` — confidence below threshold; awaiting human review
- `ingestionJobId` — links to the batch that produced this enrichment (cross-reference to `etl_ingestion_jobs` from sync conflicts story)

### 3.4 `cohort_analysis` (Tier 3 — Variable)

**Position**: After `enrichment_confidence`, in the Tier 3 section
**OWL Class**: `crm:CohortAnalysis` (subclass of `crm:Analytics`)

```typescript
// 3.23 cohort_analysis — Account cohort groupings for enrichment-driven analytics
// Groups accounts by enrichment attributes (industry, revenue range, employee range, geography)
// for segment analysis, ICP validation, and market sizing.
// cohort_type CHECK values: industry, revenue_range, employee_range, geography, icp_tier, custom
export const cohortAnalysis = pgTable("cohort_analysis", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  cohortName: varchar("cohort_name", { length: 200 }).notNull(),
  cohortType: varchar("cohort_type", { length: 30 }).notNull(),
  filterCriteriaJson: jsonb("filter_criteria_json"),
  accountCount: integer("account_count").default(0),
  contactCount: integer("contact_count").default(0),
  totalDealValue: decimal("total_deal_value", { precision: 15, scale: 2 }),
  avgDealSize: decimal("avg_deal_size", { precision: 15, scale: 2 }),
  avgLeadScore: decimal("avg_lead_score", { precision: 5, scale: 2 }),
  conversionRate: decimal("conversion_rate", { precision: 5, scale: 4 }),
  metricsJson: jsonb("metrics_json"),
  computedAt: timestamp("computed_at", { withTimezone: true }).defaultNow().notNull(),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_cohort_analysis_tenant").on(table.tenantId),
  index("idx_cohort_analysis_type").on(table.cohortType),
  index("idx_cohort_analysis_computed").on(table.computedAt),
]);
```

**Column rationale**:
- `cohortType` — categorizes how accounts are grouped:
  - `industry` — grouped by enriched industry (e.g., "All SaaS accounts")
  - `revenue_range` — grouped by revenue bracket ($1M-$10M, $10M-$50M, etc.)
  - `employee_range` — grouped by company size (1-50, 51-200, 201-1000, etc.)
  - `geography` — grouped by country/region
  - `icp_tier` — grouped by ICP fit score tiers
  - `custom` — user-defined cohort criteria
- `filterCriteriaJson` — the rules that define cohort membership: `{ "industry": "saas", "revenueMin": 1000000, "revenueMax": 10000000, "country": "US" }`
- `metricsJson` — extended analytics: `{ "avgEnrichmentCoverage": 0.85, "avgDataQuality": 0.92, "topPersonas": ["enterprise_buyer", "mid_market"] }`
- `accountCount` / `contactCount` / `totalDealValue` / `avgDealSize` — pre-computed aggregate metrics refreshed periodically

### 3.5 Insert Schemas & Types

```typescript
// Industries
export const insertSysIndustrySchema = createInsertSchema(sysIndustries).omit({ id: true, createdAt: true });
export type InsertSysIndustry = z.infer<typeof insertSysIndustrySchema>;
export type SysIndustry = typeof sysIndustries.$inferSelect;

// Enrichment Queue
export const insertEnrichmentQueueSchema = createInsertSchema(enrichmentQueue).omit({ id: true, createdAt: true, completedAt: true, lastAttemptAt: true, retryCount: true });
export type InsertEnrichmentQueue = z.infer<typeof insertEnrichmentQueueSchema>;
export type EnrichmentQueue = typeof enrichmentQueue.$inferSelect;

// Enrichment Confidence
export const insertEnrichmentConfidenceSchema = createInsertSchema(enrichmentConfidence).omit({ id: true, createdAt: true, enrichedAt: true, reviewedAt: true });
export type InsertEnrichmentConfidence = z.infer<typeof insertEnrichmentConfidenceSchema>;
export type EnrichmentConfidence = typeof enrichmentConfidence.$inferSelect;

// Cohort Analysis
export const insertCohortAnalysisSchema = createInsertSchema(cohortAnalysis).omit({ id: true, createdAt: true, computedAt: true });
export type InsertCohortAnalysis = z.infer<typeof insertCohortAnalysisSchema>;
export type CohortAnalysis = typeof cohortAnalysis.$inferSelect;
```

---

## 4. OWL Ontology Extension

### 4.1 New OWL Classes

| OWL Class | Taxonomy Path | CRM Table | Namespace |
|-----------|--------------|-----------|-----------|
| `crm:Industry` | `owl:Thing > ReferenceData > Industry` | `sys_industries` | crm: |
| `crm:EnrichmentQueue` | `owl:Thing > DataManagement > EnrichmentQueue` | `enrichment_queue` | crm: |
| `crm:EnrichmentRecord` | `owl:Thing > DataManagement > EnrichmentRecord` | `enrichment_confidence` | crm: |
| `crm:DataQualityScore` | `owl:Thing > DataManagement > DataQualityScore` | computed from `enrichment_confidence` | crm: |
| `crm:CohortAnalysis` | `owl:Thing > Analytics > CohortAnalysis` | `cohort_analysis` | crm: |
| `crm:EnrichmentAgent` | `owl:Thing > AIAgentEntity > AgentWorkflow > EnrichmentAgent` | `agent_workflows` (type=enrichment) | crm: |
| `crm:ProspectAccount` | `owl:Thing > Organization > Account > ProspectAccount` | `accounts` (status=prospect) | crm: |
| `crm:CustomerAccount` | `owl:Thing > Organization > Account > CustomerAccount` | `accounts` (status=active) | crm: |

### 4.2 New Object Properties

| Property | Domain → Range | Inverse | SQL FK/Join |
|----------|---------------|---------|------------|
| `belongsToAccount` | Contact → Account | `hasContact` | `contacts.account_id → accounts.id` (existing FK, line 192) |
| `hasContact` | Account → Contact | `belongsToAccount` | reverse of `contacts.account_id` |
| `hasParentAccount` | Account → Account | — | `accounts.parent_account_id` (self-referential, line 162) |
| `matchesICP` | Account → ICP (Segment) | — | join via `tenant_segments.filter_rules_json` evaluated against account attributes |
| `hasIndustry` | Account → Industry | — | `accounts.industry` matched to `sys_industries.industry_code` |
| `hasEnrichmentRecord` | Account/Contact → EnrichmentRecord | — | `enrichment_confidence.entity_type + entity_id` → account/contact |
| `executedByAgent` | EnrichmentRecord → EnrichmentAgent | — | `enrichment_confidence.ingestion_job_id` → `etl_ingestion_jobs.workflow_execution_id` → `agent_workflows.id` |
| `queuedForEnrichment` | Account/Contact → EnrichmentQueue | — | `enrichment_queue.entity_type + entity_id` |
| `inCohort` | Account → CohortAnalysis | — | evaluated via `cohort_analysis.filter_criteria_json` against account attributes |
| `hasVectorEmbedding` | Account/Contact → VectorEmbedding | — | (future — from vector-store-embedding-refresh story) |

### 4.3 New Data Properties

#### Industry (sys_industries)

| Property | Type | SQL Column |
|----------|------|-----------|
| `industryCode` | xsd:string | `sys_industries.industry_code` |
| `displayName` | xsd:string | `sys_industries.display_name` |
| `parentIndustry` | xsd:string | `sys_industries.parent_industry_id` (self-ref) |
| `sortOrder` | xsd:integer | `sys_industries.sort_order` |

#### EnrichmentRecord (enrichment_confidence)

| Property | Type | SQL Column |
|----------|------|-----------|
| `fieldName` | xsd:string | `enrichment_confidence.field_name` |
| `enrichedValue` | xsd:string | `enrichment_confidence.enriched_value` |
| `previousValue` | xsd:string | `enrichment_confidence.previous_value` |
| `confidenceScore` | xsd:float | `enrichment_confidence.confidence_score` |
| `acceptanceStatus` | xsd:string | `enrichment_confidence.acceptance_status` |
| `enrichedAt` | xsd:dateTime | `enrichment_confidence.enriched_at` |

#### EnrichmentQueue (enrichment_queue)

| Property | Type | SQL Column |
|----------|------|-----------|
| `entityType` | xsd:string | `enrichment_queue.entity_type` |
| `priority` | xsd:string | `enrichment_queue.priority` |
| `status` | xsd:string | `enrichment_queue.status` |
| `triggerSource` | xsd:string | `enrichment_queue.trigger_source` |
| `retryCount` | xsd:integer | `enrichment_queue.retry_count` |

#### Account Enrichment Properties (existing columns, new semantic meaning)

| Property | Type | SQL Column | Enrichment Source |
|----------|------|-----------|------------------|
| `accountDomain` | xsd:string | `accounts.domain` (line 161) | Prospecting API — **HasKey** (dedup key) |
| `industry` | xsd:string | `accounts.industry` (line 163) | Prospecting API |
| `employeeCount` | xsd:integer | `accounts.employee_count` (line 164) | Prospecting API |
| `annualRevenue` | xsd:decimal | `accounts.annual_revenue` (line 165) | Prospecting API |
| `country` | xsd:string | `accounts.country` (line 166) | Prospecting API |
| `region` | xsd:string | `accounts.region` (line 167) | Prospecting API |
| `city` | xsd:string | `accounts.city` (line 168) | Prospecting API |
| `linkedinURL` | xsd:anyURI | `accounts.linkedin_url` (line 169) | Prospecting API |
| `dataQualityScore` | xsd:float | `accounts.data_quality_score` (line 171) | **Computed post-enrichment** |
| `lastEnrichedAt` | xsd:dateTime | `accounts.last_enriched_at` (line 173) | Set on each enrichment run |
| `ingestionSource` | xsd:string | `accounts.ingestion_source` (line 172) | Set to `prospecting_api` |

### 4.4 Logical Definitions (OWL DL)

#### ProspectAccount (new — subclass definition)

```
ProspectAccount ≡ Account 
  AND (accountStatus value "prospect")
```

**SQL Equivalent**:
```sql
SELECT * FROM accounts WHERE account_status = 'prospect';
```

**Relevance**: Default status for accounts created via Prospecting API enrichment. Transitions to `active` after ICP qualification.

#### EnrichedAccount (new — enrichment coverage)

```
EnrichedAccount ≡ Account
  AND (lastEnrichedAt some xsd:dateTime)
  AND (dataQualityScore some xsd:float[>= 0.5])
```

**SQL Equivalent**:
```sql
SELECT * FROM accounts
WHERE last_enriched_at IS NOT NULL
AND data_quality_score >= 0.5;
```

**Relevance**: Accounts that have been enriched with sufficient data quality. Used for segment filtering and ICP matching.

#### FullyEnrichedAccount (new — complete enrichment)

```
FullyEnrichedAccount ≡ Account
  AND (industry some xsd:string)
  AND (employeeCount some xsd:integer)
  AND (annualRevenue some xsd:decimal)
  AND (country some xsd:string)
  AND (lastEnrichedAt some xsd:dateTime)
  AND (dataQualityScore some xsd:float[>= 0.8])
```

**SQL Equivalent**:
```sql
SELECT * FROM accounts
WHERE industry IS NOT NULL
AND employee_count IS NOT NULL
AND annual_revenue IS NOT NULL
AND country IS NOT NULL
AND last_enriched_at IS NOT NULL
AND data_quality_score >= 0.8;
```

**Relevance**: Accounts with all key enrichment fields populated at high confidence. These accounts are ready for ICP matching and campaign targeting.

#### ICPQualifiedAccount (new — composite ICP matching)

```
ICPQualifiedAccount ≡ EnrichedAccount
  AND (matchesICP some ICP)
  AND (hasContact some (Contact AND (emailVerified value true)))
```

**SQL Equivalent**:
```sql
SELECT DISTINCT a.* FROM accounts a
JOIN tenant_segments ts ON ts.tenant_id = a.tenant_id
  AND ts.segment_type = 'icp'
JOIN contacts c ON c.account_id = a.id
  AND c.email_verified = true
WHERE a.last_enriched_at IS NOT NULL
AND a.data_quality_score >= 0.5
-- ICP criteria evaluated via application logic against ts.filter_rules_json
-- e.g., a.industry IN ('saas', 'fintech') AND a.employee_count BETWEEN 50 AND 500
```

**Relevance**: Validates CQ #5 — "Which accounts match the ICP and have contacts with verified emails?" This is the highest-value output of the enrichment pipeline.

#### ResolvedToken & UnresolvedToken (reused from sync conflicts story)

```
ResolvedToken ≡ SourceTokenMapping AND (mapsToInternal some CRMEntity)
UnresolvedToken ≡ SourceTokenMapping AND (NOT (mapsToInternal some CRMEntity))
DisjointClasses(ResolvedToken, UnresolvedToken)
```

**Relevance**: Token resolution for Prospecting API company IDs follows the same pattern as Email Delivery API tokens.

### 4.5 Account Status Model

From the user story, with OWL mapping:

| Status | OWL Class | Definition | Enrichment Relevance |
|--------|-----------|-----------|---------------------|
| `prospect` | `ProspectAccount` | Newly enriched, not yet qualified | Default status for accounts created via Prospecting API |
| `active` | `CustomerAccount` (or `ActiveAccount`) | Engaged, qualified account | Post-qualification via ICP matching |
| `at_risk` | — | Declining engagement signals | Triggered by downstream scoring |
| `churned` | — | Lost/inactive account | — |

---

## 5. Data Flow & Business Rules

### 5.1 End-to-End Enrichment Pipeline (3-Phase)

```
┌─────────────────────────────────────────────────────────────────┐
│ PHASE 1: Company Enrichment (Accounts First)                    │
│                                                                 │
│ 1. Enrichment trigger fires:                                    │
│    - New account created (auto_create)                          │
│    - Manual enrichment request (manual)                         │
│    - Scheduled cron (scheduled)                                 │
│    - Data quality score dropped (re_enrichment)                 │
│ 2. Create enrichment_queue entry:                               │
│    { entityType: "account", entityId: accountId,                │
│      priority, triggerSource, status: "pending" }               │
│ 3. Enrichment Agent processes queue (batch):                    │
│    a. Create agent_workflows record (type: enrichment)          │
│    b. Create etl_ingestion_jobs record (direction: inbound)     │
│    c. For each account in batch:                                │
│       i.  Look up sys_schema_field_map for prospecting_api      │
│       ii. Call Prospecting API with account domain              │
│       iii. Apply field mappings and transforms                  │
│       iv. Validate industry against sys_industries              │
│       v.  Upsert enriched data to accounts table                │
│       vi. Set lastEnrichedAt = NOW(), ingestionSource = 'prospecting_api' │
│       vii. Create enrichment_confidence entries per field       │
│       viii. Compute dataQualityScore from confidence scores     │
│       ix. Create etl_token_map entry (domain → account_id)     │
│       x.  Log agent_action per API call                         │
│    d. Update enrichment_queue status                            │
│    e. Update etl_ingestion_jobs counters                        │
│    f. Log to workflow_execution_logs                            │
│    g. Log to audit_log (before/after)                           │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 2: Contact Linking (Contacts to Enriched Accounts)        │
│                                                                 │
│ For contacts with Prospecting API data:                         │
│ 1. Resolve associatedcompanyid via etl_token_map:               │
│    WHERE source_system_id = prospecting_api                     │
│    AND source_token = associatedcompanyid                       │
│    AND tenant_id = current_tenant                               │
│                                                                 │
│ 2. IF FOUND → set contacts.accountId = resolved account UUID    │
│    (establishes belongsToAccount OWL relationship)              │
│                                                                 │
│ 3. IF NOT FOUND → create etl_unresolved_tokens entry            │
│    { sourceToken: associatedcompanyid,                          │
│      unresolvedReason: "no_match",                              │
│      sourceEntityType: "contact" }                              │
│                                                                 │
│ 4. Contact now inherits account-level intelligence:             │
│    - Industry context for email personalization                 │
│    - Company size for pricing recommendations                   │
│    - Revenue for deal value estimation                          │
│    - Geography for territory assignment                         │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 3: Downstream Analytics & Qualification                   │
│                                                                 │
│ After enrichment completes:                                     │
│ 1. ICP matching:                                                │
│    - Evaluate enriched account against tenant_segments           │
│      WHERE segment_type = 'icp'                                 │
│    - Check filter_rules_json against account attributes         │
│    - If match → flag as ICPQualifiedAccount                     │
│                                                                 │
│ 2. Lead score boost:                                            │
│    - Contacts at ICP-matched accounts get score adjustment       │
│    - Trigger cache_lead_scores recomputation                    │
│                                                                 │
│ 3. Qualification slab evaluation:                               │
│    - Check if contact's updated lead score crosses              │
│      qualification_slabs thresholds                             │
│    - If autoAssign = true → promote lifecycle stage             │
│                                                                 │
│ 4. PMF matrix update:                                           │
│    - Cross-reference enriched account attributes with           │
│      tenant_pmf_matrix for product-market fit scoring           │
│                                                                 │
│ 5. Cohort analysis refresh:                                     │
│    - Recompute cohort_analysis aggregates for affected cohorts  │
│                                                                 │
│ 6. Campaign targeting:                                          │
│    - Enriched accounts may now match segment filters            │
│      for active campaigns → auto-enroll contacts                │
└─────────────────────────────────────────────────────────────────┘
```

### 5.2 Token Resolution Flow (Domain-Based)

Unlike the Email Delivery API sync (which uses arbitrary external IDs), the Prospecting API uses **account domain** as the primary resolution key:

```
1. Prospecting API returns company data with:
   - domain: "acme.com"
   - companyId: "12345" (external ID)

2. PRIMARY resolution — domain match:
   SELECT id FROM accounts
   WHERE domain = 'acme.com' AND tenant_id = $1
   
   → If found: this is an existing account → UPSERT enriched data

3. SECONDARY resolution — token lookup:
   SELECT internal_entity_id FROM etl_token_map
   WHERE source_system_id = prospecting_api_id
   AND source_token = '12345'
   AND tenant_id = $1
   
   → If found: use mapped account_id

4. NO MATCH — create new account:
   INSERT INTO accounts (domain, account_name, ..., account_status, ingestion_source)
   VALUES ('acme.com', 'Acme Corp', ..., 'prospect', 'prospecting_api')
   
   → Create etl_token_map entry: companyId → new account UUID
   → Queue for ICP matching
```

### 5.3 Enrichment Configuration (Tenant-Level)

Stored in `sys_tenants.settingsJson` (extending tenant settings from existing schema at line 34):

```json
{
  "enrichmentConfig": {
    "prospectingApi": {
      "enabled": true,
      "autoEnrichOnCreate": true,
      "enrichmentFrequencyDays": 90,
      "confidenceThreshold": 0.7,
      "batchSize": 50,
      "fieldsToEnrich": ["industry", "employeeCount", "annualRevenue", "country", "region", "city", "linkedinUrl"],
      "icpAutoMatch": true,
      "autoQualify": true
    }
  }
}
```

### 5.4 Status Models

#### Enrichment Queue Status
`pending` → `in_progress` → `completed` | `failed` | `skipped`

**Transitions**:
- `pending` → `in_progress`: enrichment agent picks up from queue
- `in_progress` → `completed`: enrichment successful, data written
- `in_progress` → `failed`: API error, retry count incremented
- `pending` → `skipped`: entity already enriched recently (within frequency window)

#### Enrichment Confidence Acceptance Status
`auto_accepted` | `pending_review` | `manually_accepted` | `rejected`

**Logic**:
- Confidence ≥ threshold (0.7 default) → `auto_accepted`: value written directly
- Confidence < threshold → `pending_review`: value staged, awaiting human review
- User approves → `manually_accepted`
- User rejects → `rejected`: previous value preserved

---

## 6. Storage Methods (IStorage Interface)

### 6.1 New Methods

All methods follow the established pattern in `server/storage.ts`. The `IStorage` interface gets extended with these methods, and `DatabaseStorage` implements them.

#### Industry Methods (3)

```typescript
getIndustries(): Promise<SysIndustry[]>;
getIndustryByCode(code: string): Promise<SysIndustry | undefined>;
createIndustry(data: InsertSysIndustry): Promise<SysIndustry>;
```

#### Enrichment Queue Methods (6)

```typescript
createEnrichmentQueueEntry(data: InsertEnrichmentQueue): Promise<EnrichmentQueue>;
getEnrichmentQueue(tenantId: string, filters?: { status?: string; entityType?: string; priority?: string; limit?: number }): Promise<EnrichmentQueue[]>;
getEnrichmentQueueEntry(id: string): Promise<EnrichmentQueue | undefined>;
updateEnrichmentQueueEntry(id: string, updates: Partial<EnrichmentQueue>): Promise<EnrichmentQueue>;
getNextEnrichmentBatch(tenantId: string, batchSize: number): Promise<EnrichmentQueue[]>;
getEnrichmentQueueStats(tenantId: string): Promise<{ pending: number; inProgress: number; completed: number; failed: number }>;
```

**Implementation notes**:
- `getNextEnrichmentBatch` — `SELECT * FROM enrichment_queue WHERE tenant_id = $1 AND status = 'pending' ORDER BY priority DESC, created_at ASC LIMIT $2` then updates status to `in_progress`
- `getEnrichmentQueueStats` — aggregates counts by status for dashboard display

#### Enrichment Confidence Methods (5)

```typescript
createEnrichmentConfidence(data: InsertEnrichmentConfidence): Promise<EnrichmentConfidence>;
getEnrichmentConfidence(entityType: string, entityId: string): Promise<EnrichmentConfidence[]>;
getEnrichmentConfidenceByField(entityType: string, entityId: string, fieldName: string): Promise<EnrichmentConfidence | undefined>;
updateEnrichmentConfidenceAcceptance(id: string, acceptance: { acceptanceStatus: string; reviewedByUserId?: string }): Promise<EnrichmentConfidence>;
getEnrichmentCoverageStats(tenantId: string): Promise<{ totalEntities: number; enrichedEntities: number; avgConfidence: number; coveragePercent: number }>;
```

**Implementation notes**:
- `getEnrichmentConfidence` — returns all confidence records for an entity (all fields enriched in all runs)
- `getEnrichmentCoverageStats` — `SELECT COUNT(DISTINCT entity_id) as enriched_entities, AVG(confidence_score) as avg_confidence FROM enrichment_confidence WHERE tenant_id = $1`

#### Cohort Analysis Methods (4)

```typescript
createCohort(data: InsertCohortAnalysis): Promise<CohortAnalysis>;
getCohorts(tenantId: string, filters?: { cohortType?: string; limit?: number }): Promise<CohortAnalysis[]>;
updateCohort(id: string, updates: Partial<CohortAnalysis>): Promise<CohortAnalysis>;
computeCohortMetrics(tenantId: string, cohortId: string): Promise<CohortAnalysis>;
```

**Implementation notes**:
- `computeCohortMetrics` — evaluates `filterCriteriaJson` against `accounts` table, computes aggregate metrics (account count, contact count, total deal value, avg deal size, avg lead score, conversion rate), updates the cohort record

#### Account Enrichment Methods (2)

```typescript
findAccountByDomain(tenantId: string, domain: string): Promise<Account | undefined>;
getAccountsNeedingEnrichment(tenantId: string, enrichmentAgeDays: number, limit: number): Promise<Account[]>;
```

**Implementation notes**:
- `findAccountByDomain` — `SELECT * FROM accounts WHERE tenant_id = $1 AND domain = $2 LIMIT 1` — used for domain-based deduplication during enrichment
- `getAccountsNeedingEnrichment` — `SELECT * FROM accounts WHERE tenant_id = $1 AND (last_enriched_at IS NULL OR last_enriched_at < NOW() - ($2 || ' days')::interval) ORDER BY created_at ASC LIMIT $3`

**Total new storage methods: 20**

### 6.2 Enhanced Existing Methods

| Existing Method | Enhancement |
|----------------|-------------|
| `createAccount(data)` (line 190) | After insert, if tenant has `autoEnrichOnCreate` enabled, automatically create `enrichment_queue` entry with `triggerSource = 'auto_create'` |
| `updateAccount(id, data)` (line 201) | After update, if enrichment-relevant fields changed (industry, employeeCount, annualRevenue), log to `enrichment_confidence` with previous values |

---

## 7. API Endpoints

### 7.1 New Endpoints (13)

#### Enrichment Operations (4)

```
POST /api/enrichment/trigger
     Body: { entityType: "account" | "contact", entityId?: string, tenantId?: string, priority?: string, triggerSource?: string }
     Returns: { queueEntryId: string, status: "pending" } or { batchSize: number, status: "queued" } (if entityId is null, queues all accounts needing enrichment)
     Auth: isAuthenticated, resolveCrmUser
     Side effects: creates enrichment_queue entries

GET  /api/enrichment/queue
     Query params: ?status=pending&entityType=account&priority=high&limit=50
     Returns: EnrichmentQueue[]
     Auth: isAuthenticated, resolveCrmUser
     Tenant isolation: filter by req.crmUser.tenantId

GET  /api/enrichment/queue/stats
     Returns: { pending, inProgress, completed, failed }
     Auth: isAuthenticated, resolveCrmUser

PATCH /api/enrichment/queue/:id
      Body: { status?: string, priority?: string }
      Returns: EnrichmentQueue (updated)
      Auth: isAuthenticated, resolveCrmUser
```

#### Enrichment Confidence (4)

```
GET  /api/enrichment/confidence/:entityType/:entityId
     Returns: EnrichmentConfidence[] (all confidence records for entity)
     Auth: isAuthenticated, resolveCrmUser

PATCH /api/enrichment/confidence/:id/review
      Body: { acceptanceStatus: "manually_accepted" | "rejected" }
      Returns: EnrichmentConfidence (updated)
      Auth: isAuthenticated, resolveCrmUser
      Side effects: if accepted, writes enriched value to entity; if rejected, preserves previous value

GET  /api/enrichment/coverage
     Returns: { totalEntities, enrichedEntities, avgConfidence, coveragePercent }
     Auth: isAuthenticated, resolveCrmUser

GET  /api/enrichment/confidence/pending-review
     Query params: ?entityType=account&limit=50
     Returns: EnrichmentConfidence[] (only pending_review items)
     Auth: isAuthenticated, resolveCrmUser
```

#### Cohort Analysis (3)

```
GET  /api/cohorts
     Query params: ?cohortType=industry&limit=20
     Returns: CohortAnalysis[]
     Auth: isAuthenticated, resolveCrmUser
     Tenant isolation: filter by req.crmUser.tenantId

POST /api/cohorts
     Body: { cohortName: string, cohortType: string, filterCriteriaJson?: object }
     Returns: CohortAnalysis (created)
     Auth: isAuthenticated, resolveCrmUser

POST /api/cohorts/:id/compute
     Returns: CohortAnalysis (with recomputed metrics)
     Auth: isAuthenticated, resolveCrmUser
     Side effects: evaluates filter criteria against accounts, computes aggregates
```

#### Reference Data (2)

```
GET  /api/ref/industries
     Returns: SysIndustry[] (with hierarchy)
     Auth: none (public reference data, same pattern as /api/ref/channels)

GET  /api/ref/industries/:code
     Returns: SysIndustry (single industry by code)
     Auth: none (public reference data)
```

### 7.2 Enhanced Existing Endpoints (3)

#### GET /api/accounts (Enhanced)

**Current behavior** (routes.ts ~600): Returns accounts for tenant with optional `?search=` query.

**Enhanced behavior**: Add enrichment-specific query filters:
```
?enrichmentStatus=enriched|not_enriched|stale
?minDataQuality=0.7
?industry=saas
```
- `enriched` → `WHERE last_enriched_at IS NOT NULL`
- `not_enriched` → `WHERE last_enriched_at IS NULL`
- `stale` → `WHERE last_enriched_at < NOW() - INTERVAL '90 days'`

#### GET /api/accounts/:id (Enhanced)

**Current behavior** (routes.ts ~644): Returns single account.

**Enhanced behavior**: Include enrichment metadata in response:
```json
{
  ...account,
  "enrichmentMetadata": {
    "isEnriched": true,
    "lastEnrichedAt": "2025-02-24T10:00:00Z",
    "dataQualityScore": 0.92,
    "enrichmentCoverage": {
      "industry": { "confidence": 0.95, "status": "auto_accepted" },
      "employeeCount": { "confidence": 0.88, "status": "auto_accepted" },
      "annualRevenue": { "confidence": 0.65, "status": "pending_review" }
    },
    "ingestionSource": "prospecting_api"
  }
}
```

#### PATCH /api/accounts/:id (Enhanced)

**Current behavior** (routes.ts ~659): Updates account fields.

**Enhanced behavior**: When enrichment-relevant fields are updated:
1. If the update is from the enrichment agent (detectable via request headers or body flag), create `enrichment_confidence` entries
2. Validate `industry` against `sys_industries` reference table
3. Recompute `dataQualityScore` based on field completeness

---

## 8. Computation & Calculation Logic

### 8.1 Data Quality Score

**When**: Computed after each enrichment run, stored in `accounts.dataQualityScore`

**Algorithm**: Weighted average of field completeness and enrichment confidence

```sql
-- Fields and their weights for data quality scoring
WITH field_weights AS (
  SELECT unnest(ARRAY['industry', 'employee_count', 'annual_revenue', 'country', 'region', 'city', 'linkedin_url', 'domain']) as field_name,
         unnest(ARRAY[0.20, 0.15, 0.15, 0.15, 0.05, 0.05, 0.10, 0.15]) as weight
),
field_values AS (
  SELECT
    fw.field_name,
    fw.weight,
    CASE
      WHEN fw.field_name = 'industry' AND a.industry IS NOT NULL THEN 1.0
      WHEN fw.field_name = 'employee_count' AND a.employee_count IS NOT NULL THEN 1.0
      WHEN fw.field_name = 'annual_revenue' AND a.annual_revenue IS NOT NULL THEN 1.0
      WHEN fw.field_name = 'country' AND a.country IS NOT NULL THEN 1.0
      WHEN fw.field_name = 'region' AND a.region IS NOT NULL THEN 1.0
      WHEN fw.field_name = 'city' AND a.city IS NOT NULL THEN 1.0
      WHEN fw.field_name = 'linkedin_url' AND a.linkedin_url IS NOT NULL THEN 1.0
      WHEN fw.field_name = 'domain' AND a.domain IS NOT NULL THEN 1.0
      ELSE 0.0
    END as completeness,
    COALESCE(ec.confidence_score, 0) as confidence
  FROM accounts a
  CROSS JOIN field_weights fw
  LEFT JOIN enrichment_confidence ec
    ON ec.entity_type = 'account'
    AND ec.entity_id = a.id
    AND ec.field_name = fw.field_name
    AND ec.acceptance_status IN ('auto_accepted', 'manually_accepted')
  WHERE a.id = $1
)
SELECT ROUND(
  SUM(weight * completeness * GREATEST(confidence, completeness)) / SUM(weight),
  2
) as data_quality_score
FROM field_values;
```

**Simplified TypeScript formula**:
```
dataQualityScore = Σ (fieldWeight × fieldCompleteness × max(confidence, completeness)) / Σ fieldWeight
```

Where:
- `fieldCompleteness` = 1.0 if field is non-null, 0.0 if null
- `confidence` = confidence score from enrichment_confidence (0.0 if no enrichment record)
- `fieldWeight` = predefined weight per field (industry = 0.20, employeeCount = 0.15, etc.)

### 8.2 Enrichment Coverage Statistics

**When**: Dashboard metric — computed on-demand via `GET /api/enrichment/coverage`

**Algorithm**:
```sql
SELECT
  COUNT(DISTINCT a.id) as total_accounts,
  COUNT(DISTINCT a.id) FILTER (WHERE a.last_enriched_at IS NOT NULL) as enriched_accounts,
  COUNT(DISTINCT a.id) FILTER (
    WHERE a.last_enriched_at IS NOT NULL
    AND a.data_quality_score >= 0.8
  ) as fully_enriched_accounts,
  ROUND(
    COUNT(DISTINCT a.id) FILTER (WHERE a.last_enriched_at IS NOT NULL)::decimal
    / NULLIF(COUNT(DISTINCT a.id), 0) * 100, 2
  ) as coverage_percent,
  ROUND(AVG(a.data_quality_score) FILTER (WHERE a.last_enriched_at IS NOT NULL), 4) as avg_quality_score
FROM accounts a
WHERE a.tenant_id = $1;
```

### 8.3 Cohort Metrics Computation

**When**: Triggered via `POST /api/cohorts/:id/compute`

**Algorithm**:
```sql
-- Given cohort filter_criteria_json like:
-- { "industry": "saas", "revenueMin": 1000000, "revenueMax": 10000000, "country": "US" }

SELECT
  COUNT(DISTINCT a.id) as account_count,
  COUNT(DISTINCT c.id) as contact_count,
  COALESCE(SUM(d.deal_value), 0) as total_deal_value,
  ROUND(AVG(d.deal_value), 2) as avg_deal_size,
  ROUND(AVG(c.lead_score), 2) as avg_lead_score,
  ROUND(
    COUNT(DISTINCT d.id) FILTER (WHERE ds.stage_code = 'won')::decimal
    / NULLIF(COUNT(DISTINCT d.id), 0), 4
  ) as conversion_rate
FROM accounts a
LEFT JOIN contacts c ON c.account_id = a.id
LEFT JOIN deals d ON d.account_id = a.id
LEFT JOIN sys_deal_stages ds ON ds.id = d.deal_stage_id
WHERE a.tenant_id = $1
AND a.industry = 'saas'
AND a.annual_revenue BETWEEN 1000000 AND 10000000
AND a.country = 'US';
```

### 8.4 ICP Match Scoring

**When**: After enrichment, evaluated against `tenant_segments` where `segment_type = 'icp'`

**Algorithm** (evaluated in application logic):
```typescript
function evaluateICPMatch(account: Account, icpCriteria: ICPCriteria): { matches: boolean; score: number } {
  let score = 0;
  let maxScore = 0;
  
  if (icpCriteria.industries?.length) {
    maxScore += 1;
    if (icpCriteria.industries.includes(account.industry)) score += 1;
  }
  if (icpCriteria.employeeCountMin !== undefined) {
    maxScore += 1;
    if (account.employeeCount >= icpCriteria.employeeCountMin &&
        account.employeeCount <= (icpCriteria.employeeCountMax ?? Infinity)) score += 1;
  }
  if (icpCriteria.revenueMin !== undefined) {
    maxScore += 1;
    if (account.annualRevenue >= icpCriteria.revenueMin &&
        account.annualRevenue <= (icpCriteria.revenueMax ?? Infinity)) score += 1;
  }
  if (icpCriteria.countries?.length) {
    maxScore += 1;
    if (icpCriteria.countries.includes(account.country)) score += 1;
  }
  
  const matchPercent = maxScore > 0 ? score / maxScore : 0;
  return { matches: matchPercent >= 0.75, score: matchPercent };
}
```

---

## 9. Implementation Checklist

Following `tasks/agent.md` principles:
- **Plan First** (Section 1): Full gap analysis completed above
- **Verify Plan** (Section 4): Cross-referenced against codebase line numbers
- **Demand Elegance** (Section 5): Reuses existing account schema enrichment columns, leverages ETL infrastructure from sync conflicts story
- **Minimal Impact** (Core Principles): 4 new tables only, no modifications to existing table structures; enrichment writes to existing account columns

### Phase 1: Schema & Types (shared/schema.ts)

- [ ] Add `sysIndustries` table definition in Tier 1 section (after `sysEventTypes`, line 108)
- [ ] Add `enrichmentQueue` table definition in Tier 3 section (after `qualificationSlabs`, line 708)
- [ ] Add `enrichmentConfidence` table definition after `enrichmentQueue`
- [ ] Add `cohortAnalysis` table definition after `enrichmentConfidence`
- [ ] Add insert schemas for all 4 new tables
- [ ] Add TypeScript types (Insert + Select) for all 4 new tables
- [ ] Run `npm run db:push` to sync schema to PostgreSQL

### Phase 2: Storage Methods (server/storage.ts)

- [ ] Add 3 industry methods to `IStorage` interface
- [ ] Add 6 enrichment queue methods to `IStorage` interface
- [ ] Add 5 enrichment confidence methods to `IStorage` interface
- [ ] Add 4 cohort analysis methods to `IStorage` interface
- [ ] Add 2 account enrichment methods to `IStorage` interface
- [ ] Implement all 20 methods in `DatabaseStorage` class

### Phase 3: Seed Data (server/seed.ts)

- [ ] Add 20 `sys_industries` rows (industry classification reference)
- [ ] Add 1 `sys_source_systems` row (prospecting_api)
- [ ] Add 11 `sys_schema_field_map` rows (Prospecting API field mappings)
- [ ] Add 3 `platform_configuration` rows (enrichment settings)
- [ ] Verify idempotent upsert pattern

### Phase 4: API Endpoints (server/routes.ts)

- [ ] Add 4 enrichment operation endpoints
- [ ] Add 4 enrichment confidence endpoints
- [ ] Add 3 cohort analysis endpoints
- [ ] Add 2 industry reference data endpoints
- [ ] Enhance `GET /api/accounts` with enrichment status filters
- [ ] Enhance `GET /api/accounts/:id` with enrichment metadata
- [ ] Enhance `PATCH /api/accounts/:id` with industry validation and confidence logging

### Phase 5: Documentation Updates

- [ ] Update `tasks/user-stories.md` Section 1.2 (tier counts: Tier 1 → 9, Tier 3 → 23, total → 47 in isolation)
- [ ] Update `tasks/user-stories.md` Section 5 (add new table schemas)
- [ ] Update `tasks/user-stories.md` Section 4 (add new API endpoints)
- [ ] Update `tasks/user-stories.md` Section 8 (add new OWL classes and properties)
- [ ] Update `replit.md` (table counts, API route map)
- [ ] Update `API_DOCS.md` (new endpoints for frontend team)

### Phase 6: Verification

- [ ] All 4 new tables created in PostgreSQL
- [ ] All 20 new storage methods pass TypeScript compilation
- [ ] All 13 new API endpoints return expected responses
- [ ] Enrichment queue flow: trigger → queue → process → write → confidence
- [ ] Domain-based deduplication: existing account found by domain → upsert
- [ ] Token resolution: companyId → etl_token_map → account UUID
- [ ] Industry validation: enriched industry validated against sys_industries
- [ ] Data quality score computation correct for various field completeness scenarios
- [ ] Cohort analysis: filter criteria evaluated correctly against accounts
- [ ] Seed data loaded for industries, source systems, field maps, platform config
- [ ] No TypeScript errors in `shared/schema.ts`, `server/storage.ts`, `server/routes.ts`

---

## 10. File Impact Summary

| File | Changes |
|------|---------|
| `shared/schema.ts` | +4 new tables (sysIndustries, enrichmentQueue, enrichmentConfidence, cohortAnalysis), +4 insert schemas, +8 types |
| `server/storage.ts` | +20 new methods in IStorage interface, +20 implementations in DatabaseStorage |
| `server/routes.ts` | +13 new endpoints, +3 enhanced existing endpoints |
| `server/seed.ts` | +4 seed data blocks (industries, source system, field maps, platform config) |
| `tasks/user-stories.md` | Update tier counts, add new tables to Section 5, add API endpoints to Section 4, add OWL classes to Section 8 |
| `replit.md` | Update table counts, add new API routes |
| `API_DOCS.md` | Add enrichment operations, confidence tracking, cohort analysis, industry reference endpoints |

---

## 11. Cross-Reference: Competency Questions

These competency questions validate that the implementation correctly serves the user story's requirements. Each question maps to a specific query path through the schema.

| CQ # | Question | Query Path | Expected Answer |
|------|----------|-----------|----------------|
| CQ-5 | Which accounts match the ICP and have contacts with verified emails? | `accounts JOIN tenant_segments (type='icp') → evaluate filter_rules_json → JOIN contacts WHERE email_verified = true` | List of ICPQualifiedAccount entities with verified contacts |
| CQ-9 | Given a Prospecting API companyId, can the system resolve it to an internal account_id? | `etl_token_map WHERE source_system_id = prospecting_api AND source_token = $1 → internal_entity_id` | Account UUID |
| CQ-10 | What happens when a source token cannot be resolved? | `etl_unresolved_tokens WHERE resolution_status = 'pending' AND source_system_id = prospecting_api` | Unresolved token list with reasons |
| CQ-11 | Are all source fields correctly mapped to internal columns? | `sys_schema_field_map WHERE source_system_id = prospecting_api → list of source_field → target_field` | 11 field mappings (company + contact) |
| CQ-12 | Can the system report on enrichment batch status, row counts, and errors? | `etl_ingestion_jobs WHERE source_system_id = prospecting_api → status, total_records, processed_records, failed_records` | Ingestion job summary |
| CQ-13 | What is the enrichment coverage for this tenant? | `GET /api/enrichment/coverage → { totalEntities, enrichedEntities, avgConfidence, coveragePercent }` | Coverage statistics |
| CQ-14 | Which fields have low confidence and need human review? | `enrichment_confidence WHERE acceptance_status = 'pending_review' AND tenant_id = $1 ORDER BY confidence_score ASC` | List of pending-review fields with confidence scores |
| CQ-15 | What is the data quality score for a specific account? | `accounts WHERE id = $1 → data_quality_score` (or computed via Section 8.1 algorithm) | Float 0.00–1.00 |
| CQ-16 | Which accounts belong to a specific industry cohort? | `accounts WHERE industry = $1 AND tenant_id = $2` (or via `cohort_analysis.filter_criteria_json`) | Account list |
| CQ-17 | How does enrichment affect lead scoring? | `cache_lead_scores WHERE contact_id IN (SELECT id FROM contacts WHERE account_id IN enriched_accounts)` | Score impact analysis |

---

## 12. Relationship to Other User Stories

| User Story | Relationship | Shared Tables/Concepts |
|-----------|-------------|----------------------|
| **Email Delivery API Contact List Sync Conflicts** | **Prerequisite** — defines ETL infrastructure (`sys_source_systems`, `sys_schema_field_map`, `platform_configuration`, `etl_token_map`, `etl_unresolved_tokens`, `etl_ingestion_jobs`). This story reuses all ETL tables for Prospecting API enrichment. Adds a new source system (`prospecting_api`) and new field mappings. | sys_source_systems, sys_schema_field_map, etl_token_map, etl_unresolved_tokens, etl_ingestion_jobs, platform_configuration |
| **Email Validation API Validation for New Contacts** | **Prerequisite** — defines `workflow_execution_logs`. Reused for enrichment agent audit trail. Also relevant: email validation results inform whether contacts at enriched accounts have verified emails (CQ-5). | workflow_execution_logs, contacts |
| **Bounce History Tracking & Permanent Suppression** | **Related** — bounce history may affect enrichment decisions. Accounts with high bounce rates may need re-enrichment or data quality flag. | contacts, accounts |
| **Email Delivery API Message ID Tracking** | **Independent** — no direct dependency. Message tracking operates on contact/campaign level, not account enrichment. | — |
| **Referral Source Tracking & Attribution** | **Related** — enriched account data provides company context for attribution analysis. Referral sources from enriched accounts can be correlated with deal conversion. | accounts, attribution_touches |
| **Vector Store Embedding Refresh** | **Related** — enriched account data (industry, revenue, employee count) should be included in vector embeddings for semantic search. Enrichment events trigger embedding refresh. | accounts, contacts |

---

## 13. Identity Keys & Constraints

**`HasKey(Account, accountDomain)`** — The `domain` property (line 161) is the identity key for Account. The Prospecting API uses this for deduplication during upsert operations. Domain-based matching is the primary resolution strategy (before token lookup).

**`HasKey(Contact, email)`** — The `email` property (line 195) is the identity key for Contact. Used to link contacts to accounts without creating duplicates.

**`sys_industries.industry_code`** — Unique constraint on `industry_code`. Industry validation during enrichment checks the enriched industry value against this reference table.

**`enrichment_queue` uniqueness** — No DB-level unique constraint on `(entity_type, entity_id)` — multiple queue entries can exist for the same entity (re-enrichment). Application logic prevents duplicate `pending` entries.

**`enrichment_confidence` uniqueness** — No DB-level unique constraint — multiple confidence records can exist for the same entity × field combination across different enrichment runs (historical tracking).

**`cohort_analysis` uniqueness** — No DB-level unique constraint — multiple cohorts with the same type but different criteria can coexist.

---

## 14. Security & Compliance Considerations

### 14.1 API Key Security

- Prospecting API credentials are stored as Replit secrets (not in database)
- `sys_source_systems.connectionConfigJson` stores non-sensitive config (rate limits, timeouts) — NOT API keys
- Enrichment requests via the Prospecting API are logged in `agent_actions.inputJson` with API keys redacted

### 14.2 Data Governance

- All enrichment operations are logged in `audit_log` with before/after state
- Enrichment confidence records provide full provenance: which source, what confidence, who reviewed
- Low-confidence enriched values require human review (`pending_review` status)
- Industry validation against `sys_industries` prevents arbitrary/invalid industry values

### 14.3 Multi-Tenant Isolation

- Every enrichment operation is scoped to `tenantId`
- Queue entries, confidence records, and cohort analyses all have `tenant_id` FK
- Cross-tenant enrichment data access returns 403
- Token resolution via `etl_token_map` includes `tenant_id` in the unique constraint

### 14.4 Rate Limiting

- `sys_source_systems.connectionConfigJson` defines rate limits per source system
- Enrichment queue processes in batches (configurable batch size)
- Failed enrichments are retried with exponential backoff (configurable retry policy)
