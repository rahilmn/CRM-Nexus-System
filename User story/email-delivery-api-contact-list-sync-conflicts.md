# User Story: Email Delivery API Contact List Sync Conflicts Resolved Automatically — Suppression List Consistency

> **Cross-referenced against**: `tasks/agent.md` (agent orchestration rules), `tasks/user-stories.md` (master codebase reference)
>
> This document maps every element of the user story to the existing codebase — what exists, what's new, what needs to change — covering tables, schemas, APIs, calculations, ontology, and implementation sequence.

---

## 1. User Story Summary

**Title**: As a user, I want Email Delivery API contact list sync conflicts resolved automatically so that suppression lists stay consistent across systems

**Module**: Data Integration
**Initiative**: Marketing Automation
**Funnel Stage**: Top
**Criticality**: Core
**Intelligence Level**: Simple/Cron/Rules-Based
**Status**: OWL map generated

**Core Behavior**:
- Bi-directional sync between the Email Delivery API contact lists and CRM database `suppression_lists` via the Workflow Engine
- Conflict resolution rules with **CRM database as master for suppressions**
- Unsubscribes, bounces, and manual suppressions propagate from CRM → Email Delivery API to prevent compliance violations
- New bounces from Email Delivery API propagate to CRM `suppression_lists` with `reason = 'bounced'`
- Token resolution maps external Email Delivery API IDs to internal CRM UUIDs via `etl_token_map`
- Unresolved tokens are queued in `etl_unresolved_tokens` for manual or rule-based resolution
- All sync actions, conflict resolutions, and suppression changes are audited in `audit_logs_user_facing`

**User Functions**:
- Review sync conflict logs
- Approve conflict resolution rules
- Monitor suppression list accuracy
- Audit cross-system consistency

**Dependencies on Prior User Stories**:
- **Email Validation API Validation for New Contacts** (`email-validation-api-contact-blocking.md`): Defines `suppression_lists`, `validation_results`, and `workflow_execution_logs` tables. This story reuses `suppression_lists` as the primary sync target and `workflow_execution_logs` for sync execution tracking.
- **Bounce History Tracking & Permanent Suppression** (`bounce-history-tracking-permanent-suppression.md`): Defines `bounce_history`, `audit_logs_user_facing`, `sys_compliance_regulations`, and `sys_provider_behavior_rules` tables. This story reuses `bounce_history` for bounce-driven suppressions, `audit_logs_user_facing` for user-visible audit trail, and `sys_compliance_regulations` for jurisdiction-specific compliance rules during sync.

---

## 2. Codebase Gap Analysis

### 2.1 What Already Exists (Reuse These)

The following tables, APIs, and logic from the current codebase directly support this user story. All references verified against `shared/schema.ts` and `tasks/user-stories.md`.

#### Existing Tables in `shared/schema.ts`

| Existing Table | Schema Line | Columns Relevant to This Story | How It's Used |
|---------------|-------------|-------------------------------|---------------|
| **contacts** | 189 | `email` (varchar 320, NOT NULL, identity key, line 193), `emailVerified` (boolean, default false, line 199), `emailVerifiedAt` (timestamp, line 200), `leadScore` (integer, default 0, line 204), `lifecycleStageId` (FK → sys_lifecycle_stages, line 203), `tenantId` (FK → sys_tenants, line 191), `createdAt` (line 212), `updatedAt` (line 213) | **Core sync target** — suppression entries are matched to contacts by email. Email Delivery API contact IDs map to internal contact UUIDs via `etl_token_map`. Sync may update `emailVerified` when bounce suppressions propagate |
| **engagement_events** | 312 | `contactId` (FK → contacts, line 315), `eventTypeId` (FK → sys_event_types, line 317), `campaignId` (varchar, line 318), `channelId` (FK → sys_channels, line 320), `metadataJson` (jsonb, line 321), `scorePoints` (integer, line 322), `occurredAt` (timestamp, line 323) | **Bounce event source** — `email_bounce` events from the Email Delivery API are ingested as engagement events, then propagated to `bounce_history` and `suppression_lists` via the sync workflow |
| **sys_event_types** | 108 | `eventCode` (varchar 40, unique, line 110), `displayName` (varchar 100, line 111), `defaultScorePoints` (integer, line 112) | **Event type reference** — `email_bounce` event code triggers bounce-driven suppression during sync |
| **sys_channels** | 68 | `channelCode` (varchar 30, unique, line 70), `displayName` (varchar 100, line 71) | **Email channel reference** — sync operations scoped to email channel |
| **sys_tenants** | 28 | `tenantSlug` (varchar 50, unique, line 30), `displayName` (varchar 200, line 31), `planTier` (varchar 20, line 32), `status` (varchar 20, line 33), `settingsJson` (jsonb, line 34) | **Tenant isolation** — all sync operations are scoped per tenant. `settingsJson` stores sync configuration (intervals, conflict resolution defaults, retry policies) |
| **sys_compliance_jurisdictions** | 77 | `code` (varchar 30, unique, line 79), `displayName` (varchar 200, line 80), `rulesJson` (jsonb, line 81) | **Jurisdiction reference** — determines which compliance rules govern suppression handling during sync (GDPR, CAN-SPAM, CASL, DPDPA) |
| **campaigns** | 378 | `campaignName` (line 381), `campaignType` (line 382), `status` (line 383), `segmentId` (line 387), `tenantId` (FK → sys_tenants, line 380) | **Campaign context** — sync must ensure suppressed contacts are removed from active campaign enrollment |
| **campaign_recipients** | 415 | `campaignId` (FK → campaigns, line 417), `contactId` (FK → contacts, line 418), `status` (varchar 20, line 420), `enrolledAt` (timestamp, line 421) | **Enrollment gating** — suppressed contacts detected during sync must be removed from campaign recipient lists. Unique constraint on `(campaignId, contactId)` at line 425 |
| **consent_records** | 290 | `contactId` (FK → contacts, line 293), `channelId` (FK → sys_channels, line 294), `jurisdictionId` (FK → sys_compliance_jurisdictions, line 295), `consentStatus` (varchar 20, line 296), `consentGivenAt` (timestamp, line 297), `consentExpiresAt` (timestamp, line 298) | **Consent validation** — suppression changes during sync must respect `ConsentCompliant` status. A contact cannot be removed from suppression if consent is invalid for the applicable jurisdiction |
| **agent_workflows** | 660 | `workflowName` (varchar 200, line 663), `workflowType` (varchar 30, line 664), `triggerType` (varchar 30, line 667), `triggerConfigJson` (jsonb, line 668), `operatesOnEntities` (varchar 500, line 671), `isActive` (boolean, line 676) | **Workflow Engine entity** — the "Email Delivery API Sync Workflow" is registered here. `triggerType = 'scheduled'` or `'event_driven'`, `operatesOnEntities = 'Contact, SuppressionList, TokenMapping, ConflictDetection'` |
| **agent_actions** | 685 | `workflowId` (FK → agent_workflows, line 688), `actionType` (varchar 30, line 690), `targetEntityType` (varchar 40, line 691), `targetEntityId` (varchar 36, line 692), `inputJson` (jsonb, line 693), `outputJson` (jsonb, line 694), `status` (varchar 20, line 695) | **Action log** — each step of the sync workflow (token resolution → conflict detection → suppression propagation → audit) is recorded as an individual action |
| **audit_log** | 849 | `tenantId` (line 851), `userId` (line 852), `action` (varchar 100, line 853), `entityType` (varchar 50, line 854), `entityId` (varchar 36, line 855), `beforeJson` (jsonb, line 856), `afterJson` (jsonb, line 857), `ipAddress` (varchar 45, line 858), `createdAt` (line 859) | **Internal compliance trail** — all sync operations and conflict resolutions logged here for compliance. Distinct from `audit_logs_user_facing` which shows user-visible audit events |
| **cache_lead_scores** | 913 | `contactId` (PK, FK → contacts, line 914), `tenantId` (line 915), `totalScore` (integer, line 916), `scoreBreakdownJson` (jsonb, line 917) | **Lead score impact** — contacts suppressed during sync may need lead score recalculation (bounce penalty) |
| **cache_campaign_metrics** | 927 | `campaignId` (PK, FK → campaigns, line 928), `totalBounces` (integer, default 0, line 936) | **Campaign bounce metrics** — sync-imported bounces affect campaign-level bounce count aggregation |

#### Tables From Prior User Stories (Not Yet in Codebase, But Prerequisites)

These tables are defined in earlier user stories and are **prerequisites** for this story. They must be implemented before this story.

| Table | Defined In | Role in This Story |
|-------|-----------|-------------------|
| **suppression_lists** | `email-validation-api-contact-blocking.md` | **Primary sync target** — bi-directional sync keeps this table consistent with Email Delivery API suppression state. CRM is master. |
| **workflow_execution_logs** | `email-validation-api-contact-blocking.md` | Logs every sync workflow execution (start, end, status, records processed, errors) |
| **validation_results** | `email-validation-api-contact-blocking.md` | Cross-referenced — validation results provide context for whether a bounced email was expected (invalid email that slipped through validation) |
| **bounce_history** | `bounce-history-tracking-permanent-suppression.md` | **Bounce source** — hard bounces from Email Delivery API are recorded here, then propagated to `suppression_lists` |
| **audit_logs_user_facing** | `bounce-history-tracking-permanent-suppression.md` | **User-visible audit trail** — all sync conflict resolutions, suppression changes, and approval actions are surfaced to users in the CRM dashboard |
| **sys_compliance_regulations** | `bounce-history-tracking-permanent-suppression.md` | **Compliance rules** — jurisdiction-specific rules that govern suppression handling during sync (e.g., GDPR requires consent for suppression removal) |
| **sys_provider_behavior_rules** | `bounce-history-tracking-permanent-suppression.md` | **Bounce classification** — provider-specific bounce codes used when classifying Email Delivery API bounce events during sync |

#### Existing API Endpoints (from `server/routes.ts`)

| Endpoint | Method | Route Line | Relevance |
|----------|--------|-----------|-----------|
| Create engagement event | POST `/api/engagement-events` | ~450 | **Bounce ingestion** — Email Delivery API bounce events enter here. Enhanced to trigger bounce_history recording and sync conflict detection |
| Get engagement events | GET `/api/engagement-events` | ~439 | Query bounce events by `?contactId=uuid` for sync reconciliation |
| Create campaign recipient | POST `/api/campaigns/:campaignId/recipients` | ~567 | **Suppression check** — enhanced to verify contact is not sync-suppressed before enrollment |
| Get consent records | GET `/api/consent/:contactId` | ~467 | Used during sync to validate `ConsentCompliant` status before suppression changes |
| Create audit log | POST `/api/audit-logs` | routes.ts | Logs sync actions to internal audit trail |
| Recompute analytics | POST `/api/analytics/recompute` | ~1018 | Recomputation after sync imports new bounces or suppression changes |

#### Existing Storage Methods (from `server/storage.ts`)

| Method | Storage Line | Relevance |
|--------|-------------|-----------|
| `createEngagementEvent(data)` | 272 | Record `email_bounce` engagement events from Email Delivery API sync |
| `listEngagementEvents(tenantId, contactId?)` | 276 | Query existing bounce events for reconciliation |
| `updateContact(id, data)` | 222 | Set `emailVerified = false` when sync detects hard bounce |
| `createAuditLog(data)` | 442 | Log sync operations to internal audit trail |
| `listCampaignRecipients(campaignId)` | 320 | Check for suppressed contacts in campaign enrollment during sync |
| `getConsentByContact(contactId)` | 286 | Validate consent before suppression changes during sync |

### 2.2 What's New (Build These)

This story introduces **7 new tables**: 4 in Tier 1 (System Core), 1 in Tier 2 (Tenant Core), and 2 in Tier 3 (Variable). It also adds substantial storage methods, API endpoints, and sync orchestration logic.

| New Component | Location | Purpose |
|--------------|----------|---------|
| **`sys_source_systems`** table | Tier 1 — System Core | Registry of external data sources. The Email Delivery API is registered here with its API base URL, auth type, and connection config |
| **`sys_schema_field_map`** table | Tier 1 — System Core | Metadata-driven field mapping definitions between Email Delivery API schema and CRM schema (source_field → target_field, transform rules) |
| **`platform_configuration`** table | Tier 1 — System Core | Global platform configuration including sync intervals, conflict resolution defaults, retry policies, rate limits |
| **`etl_unresolved_tokens`** table | Tier 1 — System Core | Queue for Email Delivery API tokens that couldn't be resolved to internal CRM entities — requires manual or rule-based resolution |
| **`etl_token_map`** table | Tier 2 — Tenant Core | Core resolution table — maps Email Delivery API external IDs (tokens) to internal CRM UUIDs. Every sync operation resolves through this table |
| **`etl_ingestion_jobs`** table | Tier 3 — Variable | Tracks ingestion batches — each sync cycle creates a job record with batch size, status, records processed/failed, duration |
| **`conflict_detection`** table | Tier 3 — Variable | Records detected conflicts between Email Delivery API and CRM data with resolution status, applied rule, and outcome |
| 25 new storage methods | `server/storage.ts` | CRUD for all 7 new tables + sync orchestration helpers — see Section 6.1 |
| 17 new API endpoints | `server/routes.ts` | REST endpoints for sync operations, token management, conflict resolution, ingestion jobs, reference data — see Section 7.1 |
| 2 enhanced existing endpoints | `server/routes.ts` | `POST /api/engagement-events` (sync bounce detection), `POST /api/campaigns/:campaignId/recipients` (sync suppression check) |
| Sync orchestration workflow | `server/routes.ts` | Bi-directional sync engine: inbound (Email Delivery API → CRM) and outbound (CRM → Email Delivery API) |

### 2.3 Seed Data Requirements

#### Tier 1 Seed Data (Platform-Level, Idempotent)

**`sys_source_systems`** (1 row):

| sourceSystemCode | displayName | apiBaseUrl | authType | connectionConfigJson | isActive |
|-----------------|-------------|-----------|----------|---------------------|----------|
| `email_delivery_api` | Email Delivery API | (configured per tenant) | `api_key` | `{ "rateLimitPerMinute": 100, "retryMaxAttempts": 3, "retryBackoffMs": 1000, "timeoutMs": 30000 }` | true |

**`sys_schema_field_map`** (8 rows for Email Delivery API):

| sourceSystemId (FK) | sourceEntityType | sourceFieldName | targetEntityType | targetFieldName | fieldType | transformRule |
|--------------------|-----------------|-----------------|-----------------|-----------------|-----------|--------------| 
| → email_delivery_api | `contact` | `email_address` | `contacts` | `email` | `direct` | null |
| → email_delivery_api | `contact` | `first_name` | `contacts` | `firstName` | `direct` | null |
| → email_delivery_api | `contact` | `last_name` | `contacts` | `lastName` | `direct` | null |
| → email_delivery_api | `contact` | `external_id` | `contacts` | `id` | `token_ref` | null |
| → email_delivery_api | `suppression` | `email` | `suppression_lists` | `email` | `direct` | null |
| → email_delivery_api | `suppression` | `reason` | `suppression_lists` | `suppressionReason` | `transform` | `{ "map": { "unsubscribe": "unsubscribed", "bounce": "bounced", "spam_complaint": "complaint" } }` |
| → email_delivery_api | `suppression` | `created_at` | `suppression_lists` | `suppressedAt` | `transform` | `{ "format": "iso8601_to_timestamp" }` |
| → email_delivery_api | `bounce` | `bounce_type` | `bounce_history` | `bounceType` | `transform` | `{ "map": { "hard": "hard", "soft": "soft", "undetermined": "undetermined" } }` |

**`platform_configuration`** (5 rows):

| configKey | configValue (jsonb) | category | description |
|-----------|-------------------|----------|-------------|
| `sync_interval_minutes` | `15` | `sync` | Default sync interval in minutes |
| `conflict_resolution_default` | `"crm_master"` | `sync` | Default conflict resolution strategy |
| `max_batch_size` | `500` | `sync` | Maximum records per sync batch |
| `unresolved_token_retry_hours` | `24` | `sync` | Hours before retrying unresolved token resolution |
| `sync_enabled` | `true` | `sync` | Global sync enable/disable flag |

### 2.4 Tier Impact Summary

| Tier | Current Tables | Tables Added by This Story | New Total |
|------|---------------|---------------------------|-----------|
| Tier 1 — System Core | 8 | +4 (`sys_source_systems`, `sys_schema_field_map`, `platform_configuration`, `etl_unresolved_tokens`) | 12 |
| Tier 2 — Tenant Core | 6 | +1 (`etl_token_map`) | 7 |
| Tier 3 — Variable | 20 | +2 (`etl_ingestion_jobs`, `conflict_detection`) | 22 |
| Tier 4 — Auth & Access | 6 | 0 | 6 |
| Tier 5 — Cache | 3 | 0 | 3 |
| **Total** | **43** | **+7** | **50** |

**Note on implementation ordering**: This story has extensive prerequisites from two prior user stories:
- **email-validation-api-contact-blocking** adds 5 tables (suppression_lists, validation_results, workflow_execution_logs, sys_disposable_domains, sys_role_based_patterns) → 43 + 5 = **48**
- **bounce-history-tracking-permanent-suppression** adds 4 tables (bounce_history, audit_logs_user_facing, sys_compliance_regulations, sys_provider_behavior_rules) → 48 + 4 = **52**
- **This story** adds 7 more tables → 52 + 7 = **59 total**

If counting this story **in isolation against current codebase** (43 baseline): 43 + 7 = 50, but the prior story tables (`suppression_lists`, `bounce_history`, `audit_logs_user_facing`, `workflow_execution_logs`, `sys_compliance_regulations`) must be built first as prerequisites.

---

## 3. New Table Schemas (Mapped to Codebase Conventions)

All schemas follow the established patterns from `shared/schema.ts`:
- UUIDs via `varchar("id", { length: 36 }).primaryKey().default(sql\`gen_random_uuid()\`)`
- Tenant isolation via `tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id)` (for tenant-scoped tables)
- Indexes on `tenant_id` and all FK columns
- `createInsertSchema(...).omit({ id: true, ... })` for insert schemas
- Select types via `typeof table.$inferSelect`
- CHECK constraint values documented in comments (no PostgreSQL enums)

### 3.1 `sys_source_systems` (Tier 1 — System Core)

**Position**: After `sys_event_types` (line 108) and after `sys_compliance_regulations` / `sys_provider_behavior_rules` (from bounce-history story), in the Tier 1 section
**OWL Class**: `crm:SourceSystem` (subclass of `crm:DataIngestion`)

```typescript
// 1.11 sys_source_systems — Registry of external data sources for ETL integration
// Each source system represents an external API or data provider (Email Delivery API, CRM import, etc.)
// auth_type CHECK values: api_key, oauth2, basic, none
export const sysSourceSystems = pgTable("sys_source_systems", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  sourceSystemCode: varchar("source_system_code", { length: 50 }).notNull().unique(),
  displayName: varchar("display_name", { length: 200 }).notNull(),
  description: text("description"),
  apiBaseUrl: varchar("api_base_url", { length: 500 }),
  authType: varchar("auth_type", { length: 20 }),
  connectionConfigJson: jsonb("connection_config_json"),
  isActive: boolean("is_active").default(true),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
});
```

**Column rationale**:
- `sourceSystemCode` — unique identifier for programmatic lookups (e.g., `email_delivery_api`, `crm_import`, `linkedin_api`)
- `apiBaseUrl` — base URL for the external API (tenant-level overrides possible via `settingsJson`)
- `authType` — how the platform authenticates with this source system
- `connectionConfigJson` — rate limits, retry config, timeout settings: `{ rateLimitPerMinute, retryMaxAttempts, retryBackoffMs, timeoutMs }`

### 3.2 `sys_schema_field_map` (Tier 1 — System Core)

**Position**: After `sys_source_systems`, in the Tier 1 section
**OWL Class**: `crm:SchemaFieldMap` (subclass of `crm:DataIngestion`)

```typescript
// 1.12 sys_schema_field_map — Metadata-driven field mapping between external and CRM schemas
// Maps source system fields to CRM entity fields with optional transform rules.
// field_type CHECK values: direct, token_ref, transform
export const sysSchemaFieldMap = pgTable("sys_schema_field_map", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  sourceSystemId: varchar("source_system_id", { length: 36 }).notNull().references(() => sysSourceSystems.id),
  sourceEntityType: varchar("source_entity_type", { length: 50 }).notNull(),
  sourceFieldName: varchar("source_field_name", { length: 100 }).notNull(),
  targetEntityType: varchar("target_entity_type", { length: 50 }).notNull(),
  targetFieldName: varchar("target_field_name", { length: 100 }).notNull(),
  fieldType: varchar("field_type", { length: 20 }).notNull(),
  transformRule: jsonb("transform_rule"),
  isActive: boolean("is_active").default(true),
}, (table) => [
  index("idx_schema_field_map_source").on(table.sourceSystemId),
  index("idx_schema_field_map_source_entity").on(table.sourceEntityType),
  index("idx_schema_field_map_target_entity").on(table.targetEntityType),
]);
```

**Column rationale**:
- `sourceEntityType` — entity type in the external system (e.g., `contact`, `suppression`, `bounce`)
- `fieldType` — how to handle the mapping:
  - `direct` — straight copy (e.g., `email_address` → `email`)
  - `token_ref` — the source field is an external ID that needs token resolution via `etl_token_map`
  - `transform` — apply a transformation rule (e.g., value mapping, date format conversion)
- `transformRule` — JSON configuration for transforms: `{ "map": { "sourceValue": "targetValue" } }` or `{ "format": "iso8601_to_timestamp" }`

### 3.3 `platform_configuration` (Tier 1 — System Core)

**Position**: After `sys_schema_field_map`, in the Tier 1 section
**OWL Class**: `crm:PlatformConfiguration`

```typescript
// 1.13 platform_configuration — Global platform settings and defaults
// Key-value configuration store for platform-level settings.
// category CHECK values: sync, security, limits, feature_flags, defaults
export const platformConfiguration = pgTable("platform_configuration", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  configKey: varchar("config_key", { length: 100 }).notNull().unique(),
  configValue: jsonb("config_value"),
  category: varchar("category", { length: 30 }).notNull(),
  description: text("description"),
  isEditable: boolean("is_editable").default(true),
  updatedAt: timestamp("updated_at", { withTimezone: true }).defaultNow().notNull(),
});
```

**Column rationale**:
- `configKey` — unique key for programmatic access (e.g., `sync_interval_minutes`, `conflict_resolution_default`)
- `configValue` — JSONB for flexible value storage (numbers, strings, objects, arrays)
- `category` — groups config keys for admin UI filtering
- `isEditable` — some platform configs should not be changed by tenant admins (security, core limits)

### 3.4 `etl_unresolved_tokens` (Tier 1 — System Core)

**Position**: After `platform_configuration`, in the Tier 1 section
**OWL Class**: `crm:UnresolvedToken` (subclass of `crm:DataIngestion`)

```typescript
// 1.14 etl_unresolved_tokens — Queue for external tokens that couldn't be resolved to CRM entities
// Tokens from source systems (Email Delivery API) that failed resolution during sync.
// resolution_status CHECK values: pending, resolved, failed, skipped
// unresolved_reason CHECK values: no_match, ambiguous, invalid_format, source_deleted, timeout
export const etlUnresolvedTokens = pgTable("etl_unresolved_tokens", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  sourceSystemId: varchar("source_system_id", { length: 36 }).notNull().references(() => sysSourceSystems.id),
  sourceEntityType: varchar("source_entity_type", { length: 50 }).notNull(),
  sourceToken: varchar("source_token", { length: 500 }).notNull(),
  unresolvedReason: varchar("unresolved_reason", { length: 30 }).notNull(),
  resolutionStatus: varchar("resolution_status", { length: 20 }).notNull().default("pending"),
  resolutionNotes: text("resolution_notes"),
  ingestionJobId: varchar("ingestion_job_id", { length: 36 }),
  rawPayloadJson: jsonb("raw_payload_json"),
  retryCount: integer("retry_count").default(0),
  lastRetryAt: timestamp("last_retry_at", { withTimezone: true }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
  resolvedAt: timestamp("resolved_at", { withTimezone: true }),
}, (table) => [
  index("idx_unresolved_tokens_tenant").on(table.tenantId),
  index("idx_unresolved_tokens_source").on(table.sourceSystemId),
  index("idx_unresolved_tokens_status").on(table.resolutionStatus),
  index("idx_unresolved_tokens_entity_type").on(table.sourceEntityType),
  index("idx_unresolved_tokens_created").on(table.createdAt),
]);
```

**Column rationale**:
- `sourceToken` — the external ID from the Email Delivery API that couldn't be matched
- `unresolvedReason` — why resolution failed (no matching CRM entity, ambiguous match, invalid format, source deleted, timeout)
- `rawPayloadJson` — the full ingested payload for debugging and manual resolution
- `retryCount` / `lastRetryAt` — automatic retry tracking for periodic re-resolution attempts
- `ingestionJobId` — FK back to the ingestion batch that created this unresolved token (not a DB FK to avoid circular dependency with Tier 3)

**Note on tier placement**: While `etl_unresolved_tokens` has a `tenantId`, it's placed in Tier 1 because it serves as a system-level resolution queue that operates across the ingestion pipeline, similar to how `sys_compliance_jurisdictions` has data that applies at a system level. The `tenantId` provides filtering but the table's purpose is platform-level ETL infrastructure.

### 3.5 `etl_token_map` (Tier 2 — Tenant Core)

**Position**: After `engagement_events` (line 312), in the Tier 2 section
**OWL Class**: `crm:SourceTokenMapping` (subclass of `crm:DataIngestion`)

```typescript
// 2.7 etl_token_map — Maps external source system IDs to internal CRM UUIDs
// Core resolution table for bi-directional sync. Every sync operation resolves through this table.
// entity_type CHECK values: contact, account, campaign, suppression, bounce
export const etlTokenMap = pgTable("etl_token_map", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  sourceSystemId: varchar("source_system_id", { length: 36 }).notNull().references(() => sysSourceSystems.id),
  sourceEntityType: varchar("source_entity_type", { length: 50 }).notNull(),
  sourceToken: varchar("source_token", { length: 500 }).notNull(),
  internalEntityType: varchar("internal_entity_type", { length: 50 }).notNull(),
  internalEntityId: varchar("internal_entity_id", { length: 36 }).notNull(),
  resolvedAt: timestamp("resolved_at", { withTimezone: true }).defaultNow().notNull(),
  lastSyncedAt: timestamp("last_synced_at", { withTimezone: true }),
  isActive: boolean("is_active").default(true),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_token_map_tenant").on(table.tenantId),
  index("idx_token_map_source").on(table.sourceSystemId),
  index("idx_token_map_source_token").on(table.sourceSystemId, table.sourceToken),
  index("idx_token_map_internal").on(table.internalEntityType, table.internalEntityId),
  uniqueIndex("idx_token_map_unique_mapping").on(table.sourceSystemId, table.sourceToken, table.tenantId),
]);
```

**Column rationale**:
- `sourceToken` — the external ID from the Email Delivery API (e.g., Sendgrid contact ID, Mailgun recipient ID)
- `internalEntityType` + `internalEntityId` — the resolved CRM entity (e.g., `contact` + UUID, `suppression_list` + UUID)
- `lastSyncedAt` — tracks when this mapping was last used in a sync operation (stale mappings can be flagged)
- **Unique constraint**: `(sourceSystemId, sourceToken, tenantId)` — one external token maps to exactly one internal entity per tenant per source system

### 3.6 `etl_ingestion_jobs` (Tier 3 — Variable)

**Position**: After `qualification_slabs` (line 708), in the Tier 3 section (after tables from prior stories)
**OWL Class**: `crm:IngestionJob` (subclass of `crm:DataIngestion`)

```typescript
// 3.25 etl_ingestion_jobs — Tracks sync batches for traceability
// Each sync cycle creates a job record. Links to workflow_execution_logs for full audit.
// direction CHECK values: inbound, outbound, bidirectional
// status CHECK values: pending, running, completed, failed, partial
export const etlIngestionJobs = pgTable("etl_ingestion_jobs", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  sourceSystemId: varchar("source_system_id", { length: 36 }).notNull().references(() => sysSourceSystems.id),
  workflowExecutionId: varchar("workflow_execution_id", { length: 36 }),
  direction: varchar("direction", { length: 20 }).notNull(),
  status: varchar("status", { length: 20 }).notNull().default("pending"),
  totalRecords: integer("total_records").default(0),
  processedRecords: integer("processed_records").default(0),
  failedRecords: integer("failed_records").default(0),
  skippedRecords: integer("skipped_records").default(0),
  conflictsDetected: integer("conflicts_detected").default(0),
  conflictsResolved: integer("conflicts_resolved").default(0),
  errorMessage: text("error_message"),
  summaryJson: jsonb("summary_json"),
  startedAt: timestamp("started_at", { withTimezone: true }),
  completedAt: timestamp("completed_at", { withTimezone: true }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_ingestion_jobs_tenant").on(table.tenantId),
  index("idx_ingestion_jobs_source").on(table.sourceSystemId),
  index("idx_ingestion_jobs_status").on(table.status),
  index("idx_ingestion_jobs_direction").on(table.direction),
  index("idx_ingestion_jobs_started").on(table.startedAt),
]);
```

**Column rationale**:
- `direction` — whether this is an inbound (Email Delivery API → CRM), outbound (CRM → Email Delivery API), or bidirectional sync
- `workflowExecutionId` — FK back to `workflow_execution_logs` (from prior story) for full execution audit trail
- `totalRecords` / `processedRecords` / `failedRecords` / `skippedRecords` — batch processing metrics
- `conflictsDetected` / `conflictsResolved` — conflict counts per sync cycle
- `summaryJson` — detailed breakdown: `{ "newSuppressions": 5, "removedSuppressions": 1, "bouncesImported": 3, "tokensResolved": 12, "tokensUnresolved": 2 }`

### 3.7 `conflict_detection` (Tier 3 — Variable)

**Position**: After `etl_ingestion_jobs`, in the Tier 3 section
**OWL Class**: `crm:ConflictDetection`

```typescript
// 3.26 conflict_detection — Records sync conflicts between external and CRM data
// Each row represents a detected conflict with its resolution status and applied rule.
// conflict_type CHECK values: suppression_mismatch, consent_conflict, data_divergence, token_ambiguity
// resolution_status CHECK values: pending, auto_resolved, manually_resolved, escalated, ignored
// resolution_rule CHECK values: crm_master, email_api_master, conservative, flag_for_review
export const conflictDetection = pgTable("conflict_detection", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  ingestionJobId: varchar("ingestion_job_id", { length: 36 }).references(() => etlIngestionJobs.id),
  sourceSystemId: varchar("source_system_id", { length: 36 }).references(() => sysSourceSystems.id),
  conflictType: varchar("conflict_type", { length: 30 }).notNull(),
  entityType: varchar("entity_type", { length: 50 }).notNull(),
  entityId: varchar("entity_id", { length: 36 }),
  contactId: varchar("contact_id", { length: 36 }).references(() => contacts.id),
  sourceValue: text("source_value"),
  crmValue: text("crm_value"),
  fieldName: varchar("field_name", { length: 100 }),
  resolutionStatus: varchar("resolution_status", { length: 20 }).notNull().default("pending"),
  resolutionRule: varchar("resolution_rule", { length: 30 }),
  resolutionNotes: text("resolution_notes"),
  resolvedByUserId: varchar("resolved_by_user_id", { length: 36 }),
  resolvedAt: timestamp("resolved_at", { withTimezone: true }),
  metadataJson: jsonb("metadata_json"),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_conflict_detection_tenant").on(table.tenantId),
  index("idx_conflict_detection_job").on(table.ingestionJobId),
  index("idx_conflict_detection_type").on(table.conflictType),
  index("idx_conflict_detection_status").on(table.resolutionStatus),
  index("idx_conflict_detection_contact").on(table.contactId),
  index("idx_conflict_detection_created").on(table.createdAt),
]);
```

**Column rationale**:
- `conflictType` — categorizes the conflict for rule matching:
  - `suppression_mismatch` — Email API says "active" but CRM says "suppressed" (or vice versa)
  - `consent_conflict` — Email API says "opted-out" but CRM says "opted-in" (DisjointClasses axiom violation)
  - `data_divergence` — field values differ (e.g., name, email format)
  - `token_ambiguity` — external token matches multiple internal entities
- `sourceValue` / `crmValue` — the conflicting values from each system for human review
- `resolutionRule` — which rule was applied to resolve: `crm_master` (CRM wins), `email_api_master` (external wins), `conservative` (suppress in both), `flag_for_review` (needs human)
- `resolvedByUserId` — set when a human manually resolves a flagged conflict

### 3.8 Insert Schemas & Types

```typescript
// Source Systems
export const insertSysSourceSystemSchema = createInsertSchema(sysSourceSystems).omit({ id: true, createdAt: true });
export type InsertSysSourceSystem = z.infer<typeof insertSysSourceSystemSchema>;
export type SysSourceSystem = typeof sysSourceSystems.$inferSelect;

// Schema Field Map
export const insertSysSchemaFieldMapSchema = createInsertSchema(sysSchemaFieldMap).omit({ id: true });
export type InsertSysSchemaFieldMap = z.infer<typeof insertSysSchemaFieldMapSchema>;
export type SysSchemaFieldMap = typeof sysSchemaFieldMap.$inferSelect;

// Platform Configuration
export const insertPlatformConfigurationSchema = createInsertSchema(platformConfiguration).omit({ id: true, updatedAt: true });
export type InsertPlatformConfiguration = z.infer<typeof insertPlatformConfigurationSchema>;
export type PlatformConfiguration = typeof platformConfiguration.$inferSelect;

// ETL Unresolved Tokens
export const insertEtlUnresolvedTokenSchema = createInsertSchema(etlUnresolvedTokens).omit({ id: true, createdAt: true, resolvedAt: true, retryCount: true, lastRetryAt: true });
export type InsertEtlUnresolvedToken = z.infer<typeof insertEtlUnresolvedTokenSchema>;
export type EtlUnresolvedToken = typeof etlUnresolvedTokens.$inferSelect;

// ETL Token Map
export const insertEtlTokenMapSchema = createInsertSchema(etlTokenMap).omit({ id: true, createdAt: true, resolvedAt: true, lastSyncedAt: true });
export type InsertEtlTokenMap = z.infer<typeof insertEtlTokenMapSchema>;
export type EtlTokenMap = typeof etlTokenMap.$inferSelect;

// ETL Ingestion Jobs
export const insertEtlIngestionJobSchema = createInsertSchema(etlIngestionJobs).omit({ id: true, createdAt: true, startedAt: true, completedAt: true, processedRecords: true, failedRecords: true, skippedRecords: true, conflictsDetected: true, conflictsResolved: true });
export type InsertEtlIngestionJob = z.infer<typeof insertEtlIngestionJobSchema>;
export type EtlIngestionJob = typeof etlIngestionJobs.$inferSelect;

// Conflict Detection
export const insertConflictDetectionSchema = createInsertSchema(conflictDetection).omit({ id: true, createdAt: true, resolvedAt: true });
export type InsertConflictDetection = z.infer<typeof insertConflictDetectionSchema>;
export type ConflictDetection = typeof conflictDetection.$inferSelect;
```

---

## 4. OWL Ontology Extension

### 4.1 New OWL Classes

| OWL Class | Taxonomy Path | CRM Table | Namespace |
|-----------|--------------|-----------|-----------|
| `crm:SourceSystem` | `owl:Thing > DataIngestion > SourceSystem` | `sys_source_systems` | crm: |
| `crm:SchemaFieldMap` | `owl:Thing > DataIngestion > SchemaFieldMap` | `sys_schema_field_map` | crm: |
| `crm:PlatformConfiguration` | `owl:Thing > Configuration > PlatformConfiguration` | `platform_configuration` | crm: |
| `crm:SourceTokenMapping` | `owl:Thing > DataIngestion > SourceTokenMapping` | `etl_token_map` | crm: |
| `crm:UnresolvedToken` | `owl:Thing > DataIngestion > UnresolvedToken` | `etl_unresolved_tokens` | crm: |
| `crm:IngestionJob` | `owl:Thing > DataIngestion > IngestionJob` | `etl_ingestion_jobs` | crm: |
| `crm:ConflictDetection` | `owl:Thing > DataIngestion > ConflictDetection` | `conflict_detection` | crm: |
| `crm:APISync` | `owl:Thing > DataIngestion > APISync` | (logical — orchestration class, no dedicated table) | crm: |

### 4.2 New Object Properties

| Property | Domain → Range | Inverse | SQL FK/Join |
|----------|---------------|---------|------------|
| `mapsToInternal` | SourceTokenMapping → owl:Thing | — | `etl_token_map.internal_entity_type + internal_entity_id` (polymorphic) |
| `belongsToSourceSystem` | SourceTokenMapping → SourceSystem | — | `etl_token_map.source_system_id → sys_source_systems.id` |
| `partOfIngestionJob` | SourceTokenMapping → IngestionJob | — | join via `etl_token_map.created_at` within job window, or `etl_ingestion_jobs.id` cross-reference |
| `fieldMapsTo` | SchemaFieldMap → owl:DatatypeProperty | — | `sys_schema_field_map.target_entity_type + target_field_name` |
| `detectedInJob` | ConflictDetection → IngestionJob | — | `conflict_detection.ingestion_job_id → etl_ingestion_jobs.id` |
| `conflictForContact` | ConflictDetection → Contact | — | `conflict_detection.contact_id → contacts.id` |
| `executedByAgent` | IngestionJob → AgentWorkflow | — | `etl_ingestion_jobs.workflow_execution_id → workflow_execution_logs.id` |
| `hasUnresolvedToken` | IngestionJob → UnresolvedToken | — | `etl_unresolved_tokens.ingestion_job_id → etl_ingestion_jobs.id` |

### 4.3 New Data Properties

#### SourceSystem (sys_source_systems)

| Property | Type | SQL Column |
|----------|------|-----------|
| `sourceSystemCode` | xsd:string | `sys_source_systems.source_system_code` |
| `apiBaseUrl` | xsd:string | `sys_source_systems.api_base_url` |
| `authType` | xsd:string | `sys_source_systems.auth_type` |
| `connectionConfig` | xsd:string (JSON) | `sys_source_systems.connection_config_json` |
| `isActive` | xsd:boolean | `sys_source_systems.is_active` |

#### SchemaFieldMap (sys_schema_field_map)

| Property | Type | SQL Column |
|----------|------|-----------|
| `sourceFieldName` | xsd:string | `sys_schema_field_map.source_field_name` |
| `targetFieldName` | xsd:string | `sys_schema_field_map.target_field_name` |
| `fieldType` | xsd:string | `sys_schema_field_map.field_type` |
| `transformRule` | xsd:string (JSON) | `sys_schema_field_map.transform_rule` |

#### SourceTokenMapping (etl_token_map)

| Property | Type | SQL Column |
|----------|------|-----------|
| `sourceToken` | xsd:string | `etl_token_map.source_token` |
| `sourceEntityType` | xsd:string | `etl_token_map.source_entity_type` |
| `internalEntityType` | xsd:string | `etl_token_map.internal_entity_type` |
| `resolvedAt` | xsd:dateTime | `etl_token_map.resolved_at` |
| `lastSyncedAt` | xsd:dateTime | `etl_token_map.last_synced_at` |

#### UnresolvedToken (etl_unresolved_tokens)

| Property | Type | SQL Column |
|----------|------|-----------|
| `sourceToken` | xsd:string | `etl_unresolved_tokens.source_token` |
| `unresolvedReason` | xsd:string | `etl_unresolved_tokens.unresolved_reason` |
| `resolutionStatus` | xsd:string | `etl_unresolved_tokens.resolution_status` |
| `retryCount` | xsd:integer | `etl_unresolved_tokens.retry_count` |

#### IngestionJob (etl_ingestion_jobs)

| Property | Type | SQL Column |
|----------|------|-----------|
| `direction` | xsd:string | `etl_ingestion_jobs.direction` |
| `totalRecords` | xsd:integer | `etl_ingestion_jobs.total_records` |
| `processedRecords` | xsd:integer | `etl_ingestion_jobs.processed_records` |
| `failedRecords` | xsd:integer | `etl_ingestion_jobs.failed_records` |
| `conflictsDetected` | xsd:integer | `etl_ingestion_jobs.conflicts_detected` |
| `conflictsResolved` | xsd:integer | `etl_ingestion_jobs.conflicts_resolved` |

#### ConflictDetection (conflict_detection)

| Property | Type | SQL Column |
|----------|------|-----------|
| `conflictType` | xsd:string | `conflict_detection.conflict_type` |
| `sourceValue` | xsd:string | `conflict_detection.source_value` |
| `crmValue` | xsd:string | `conflict_detection.crm_value` |
| `resolutionStatus` | xsd:string | `conflict_detection.resolution_status` |
| `resolutionRule` | xsd:string | `conflict_detection.resolution_rule` |

### 4.4 Logical Definitions (OWL DL)

#### SuppressedContact (reused from prior stories)

```
SuppressedContact ≡ Contact
  AND (suppressedBy some SuppressionList)
  AND (not (suppressedAt some xsd:dateTime[< NOW]))
```

**SQL Equivalent**:
```sql
SELECT c.* FROM contacts c
JOIN suppression_lists sl ON sl.contact_id = c.id
WHERE sl.is_active = true
AND (sl.expires_at IS NULL OR sl.expires_at > NOW());
```

**Relevance to this story**: The bi-directional sync must ensure this class is consistent across CRM and Email Delivery API. If the Email Delivery API shows a contact as active but CRM classifies them as `SuppressedContact`, the sync must propagate the CRM suppression to the Email Delivery API (CRM is master).

#### ConsentCompliant (reused from prior stories)

```
ConsentCompliant ≡ Contact
  AND (hasConsent some (ConsentRecord
    AND (consentGiven value true)
    AND (consentExpiry some xsd:dateTime[> NOW])))
```

**SQL Equivalent**:
```sql
SELECT c.* FROM contacts c
JOIN consent_records cr ON cr.contact_id = c.id
WHERE cr.consent_status = 'opted_in'
AND (cr.consent_expires_at IS NULL OR cr.consent_expires_at > NOW());
```

**Relevance to this story**: Suppression removal during sync must validate `ConsentCompliant` status. A contact cannot be removed from suppression (even if Email Delivery API says they're active) unless consent is valid for the applicable jurisdiction.

#### ResolvedToken (new)

```
ResolvedToken ≡ SourceTokenMapping
  AND (mapsToInternal some owl:Thing)
  AND (resolvedAt some xsd:dateTime)
```

**SQL Equivalent**:
```sql
SELECT * FROM etl_token_map
WHERE internal_entity_id IS NOT NULL
AND resolved_at IS NOT NULL
AND is_active = true;
```

**Relevance to this story**: Only `ResolvedToken` instances can participate in bi-directional sync. Unresolved tokens are queued in `etl_unresolved_tokens` and sync cannot proceed for those entities until they're resolved.

#### UnresolvedToken (new)

```
UnresolvedToken ≡ SourceTokenMapping
  AND (not (mapsToInternal some owl:Thing))
  AND (unresolvedReason some xsd:string)
```

**SQL Equivalent**:
```sql
SELECT * FROM etl_unresolved_tokens
WHERE resolution_status IN ('pending', 'failed')
AND unresolved_reason IS NOT NULL;
```

**Relevance to this story**: Entities in the Email Delivery API that cannot be matched to CRM entities. Sync is blocked for these until resolved (manually or by rule).

#### SyncConsistentContact (new — composite)

```
SyncConsistentContact ≡ Contact
  AND (
    (SuppressedContact AND mapsToInternal some (SourceTokenMapping
      AND (belongsToSourceSystem some (SourceSystem AND (sourceSystemCode value "email_delivery_api")))
      AND (lastSyncedAt some xsd:dateTime[> NOW - syncInterval])))
    OR
    (not SuppressedContact AND ConsentCompliant
      AND mapsToInternal some (SourceTokenMapping
        AND (belongsToSourceSystem some (SourceSystem AND (sourceSystemCode value "email_delivery_api")))
        AND (lastSyncedAt some xsd:dateTime[> NOW - syncInterval])))
  )
```

**SQL Equivalent**:
```sql
SELECT c.* FROM contacts c
JOIN etl_token_map tm ON tm.internal_entity_id = c.id
  AND tm.internal_entity_type = 'contact'
JOIN sys_source_systems ss ON ss.id = tm.source_system_id
  AND ss.source_system_code = 'email_delivery_api'
WHERE tm.is_active = true
AND tm.last_synced_at > (NOW() - INTERVAL '15 minutes')
AND NOT EXISTS (
  SELECT 1 FROM conflict_detection cd
  WHERE cd.contact_id = c.id
  AND cd.resolution_status = 'pending'
);
```

**Interpretation**: A Contact whose suppression state has been successfully synced with the Email Delivery API within the configured sync interval, with no pending unresolved conflicts.

### 4.5 Disjointness Axioms

```
DisjointClasses(ResolvedToken, UnresolvedToken)
```

A token mapping **cannot** be both resolved and unresolved simultaneously. Once resolved (moved from `etl_unresolved_tokens` to `etl_token_map`), it is no longer an `UnresolvedToken`.

```
DisjointClasses(OptedIn, OptedOut)
```

A contact **cannot** be both OptedIn and OptedOut simultaneously (from user story). This constraint is critical for conflict resolution — if the Email Delivery API reports a contact as opted-out while CRM shows opted-in, the conflict must be flagged for human review.

---

## 5. Data Flow & Business Rules

### 5.1 End-to-End Bi-Directional Sync Flow

```
┌─────────────────────────────────────────────────────────────────┐
│ PHASE 1: Entity Ingestion & Field Mapping (Inbound)             │
│                                                                 │
│ 1. Sync Workflow triggers (scheduled or event-driven)           │
│ 2. Create etl_ingestion_jobs record (direction: "inbound")      │
│ 3. Fetch entities from Email Delivery API:                      │
│    - Contacts (new, updated, deleted)                           │
│    - Suppression entries (unsubscribes, bounces, complaints)    │
│    - Bounce events                                              │
│ 4. Look up sys_schema_field_map for email_delivery_api          │
│ 5. Apply field mappings and transform rules:                    │
│    - direct: straight copy                                      │
│    - token_ref: resolve external ID via etl_token_map           │
│    - transform: apply value mapping or format conversion        │
│ 6. Log to workflow_execution_logs                               │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 2: Token Resolution                                       │
│                                                                 │
│ For each ingested entity:                                       │
│ 1. Look up etl_token_map:                                       │
│    WHERE source_system_id = email_delivery_api                  │
│    AND source_token = external_id                               │
│    AND tenant_id = current_tenant                               │
│                                                                 │
│ 2. IF FOUND → mark as ResolvedToken:                            │
│    - Link to internal CRM entity                                │
│    - Update last_synced_at = NOW()                              │
│    - Proceed to Phase 4 (Conflict Detection)                    │
│                                                                 │
│ 3. IF NOT FOUND → attempt resolution:                           │
│    a. Match by email (contacts.email = source.email_address)    │
│    b. If match found → create etl_token_map entry               │
│    c. If no match → Phase 3 (Unresolved Token)                  │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 3: Unresolved Token Handling                              │
│                                                                 │
│ 1. Create entry in etl_unresolved_tokens:                       │
│    { sourceToken, unresolvedReason, rawPayloadJson,             │
│      resolutionStatus: "pending" }                              │
│ 2. Increment ingestion_jobs.skippedRecords                      │
│ 3. Sync CANNOT proceed for these entities                       │
│ 4. Queue for:                                                   │
│    a. Periodic retry (configurable: unresolved_token_retry_hours)│
│    b. Manual resolution by user                                 │
│    c. Rule-based resolution (fuzzy email matching, etc.)        │
│ 5. Log to audit_logs_user_facing (action: "token_unresolved")   │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 4: Conflict Detection & Resolution                        │
│                                                                 │
│ For each resolved entity, compare against CRM state:            │
│                                                                 │
│ SCENARIO 1: Email API active, CRM suppressed                    │
│   → Resolution: SUPPRESS IN EMAIL API (CRM is master)          │
│   → Rule: crm_master                                            │
│   → Auto-resolved: YES                                          │
│                                                                 │
│ SCENARIO 2: Email API suppressed, CRM active                    │
│   → Resolution: ADD TO CRM SUPPRESSION                          │
│   → Rule: conservative (honour external suppression signals)    │
│   → Auto-resolved: YES                                          │
│   → Side effect: create suppression_lists entry,                │
│     update contacts.emailVerified = false                       │
│                                                                 │
│ SCENARIO 3: Email API bounced, CRM no bounce record             │
│   → Resolution: ADD BOUNCE TO CRM                               │
│   → Rule: email_api_master (bounce data is authoritative)       │
│   → Auto-resolved: YES                                          │
│   → Side effect: create bounce_history entry,                   │
│     check hard bounce threshold for auto-suppression            │
│                                                                 │
│ SCENARIO 4: Email API opted-out, CRM opted-in                   │
│   → Resolution: FLAG FOR REVIEW                                 │
│   → Rule: flag_for_review (DisjointClasses axiom)               │
│   → Auto-resolved: NO (consent conflict requires human decision)│
│   → Side effect: create conflict_detection with                 │
│     resolutionStatus = "pending"                                │
│                                                                 │
│ SCENARIO 5: Unresolved token                                    │
│   → Resolution: QUEUE (no sync)                                 │
│   → Rule: N/A                                                   │
│   → Side effect: etl_unresolved_tokens entry                    │
│                                                                 │
│ For each conflict:                                               │
│   1. Create conflict_detection record                           │
│   2. Apply resolution rule                                      │
│   3. Log to audit_logs_user_facing                              │
│   4. Update ingestion_jobs.conflictsDetected / conflictsResolved│
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 5: Suppression Propagation (Outbound)                     │
│                                                                 │
│ CRM → Email Delivery API:                                       │
│                                                                 │
│ 1. Query suppression_lists for changes since last sync:         │
│    WHERE updated_at > last_sync_timestamp                       │
│    OR created_at > last_sync_timestamp                          │
│                                                                 │
│ 2. For each suppression change:                                 │
│    a. Resolve contact → Email Delivery API token via            │
│       etl_token_map (reverse lookup)                            │
│    b. Push suppression to Email Delivery API                    │
│       (unsubscribe, bounce, complaint)                          │
│    c. Update etl_token_map.last_synced_at = NOW()               │
│                                                                 │
│ 3. For new bounces from Email Delivery API:                     │
│    a. Add to CRM suppression_lists: reason = "bounced"          │
│    b. Create bounce_history entry                               │
│    c. Validate ConsentCompliant before any removal              │
│                                                                 │
│ 4. Log all changes in workflow_execution_logs                   │
│ 5. Create audit_logs_user_facing entries for user visibility    │
│ 6. Update ingestion_jobs counters                               │
│ 7. Complete etl_ingestion_jobs (status: "completed")            │
└─────────────────────────────────────────────────────────────────┘
```

### 5.2 Conflict Resolution Rules

**Master Rule**: CRM database is the authoritative source for suppressions.

| Conflict Scenario | Email Delivery API State | CRM State | Resolution | Rule | Auto-Resolved? | Rationale |
|-------------------|------------------------|-----------|-----------|------|---------------|-----------|
| Active vs Suppressed | Active | Suppressed | **Suppress in Email API** | `crm_master` | YES | CRM is master; prevents compliance violations |
| Suppressed vs Active | Suppressed | Active | **Add to CRM suppression** | `conservative` | YES | Conservative approach; honour external suppression signals (bounces, complaints) |
| Bounced (no record) | Bounced | No bounce record | **Add bounce to CRM** | `email_api_master` | YES | Bounce data from Email API is authoritative for deliverability |
| Consent conflict | Opted-out | Opted-in | **Flag for review** | `flag_for_review` | NO | DisjointClasses axiom — consent conflicts require human decision due to legal implications |
| Unresolved token | — | — | **Queue** | N/A | NO | Cannot sync without valid entity mapping |

### 5.3 Sync Configuration (Tenant-Level)

Stored in `sys_tenants.settingsJson` (extending tenant settings from existing schema):

```json
{
  "syncConfig": {
    "emailDeliveryApi": {
      "enabled": true,
      "syncIntervalMinutes": 15,
      "conflictResolutionDefault": "crm_master",
      "maxBatchSize": 500,
      "unresolvedTokenRetryHours": 24,
      "autoResolveSuppressionConflicts": true,
      "autoResolveConsentConflicts": false,
      "suppressionScopeDefault": "global",
      "auditAllSyncActions": true
    }
  }
}
```

### 5.4 Status Models Referenced

#### ConsentStatus (from `tasks/user-stories.md`)
`NotRequested` → `Pending` → `OptedIn` → `OptedOut` → `Expired`

**Sync impact**: 
- `OptedOut` in Email Delivery API while CRM shows `OptedIn` → flag for human review (DisjointClasses axiom)
- `OptedOut` in CRM → must propagate to Email Delivery API immediately (compliance requirement)

#### IngestionJob Status
`pending` → `running` → `completed` | `failed` | `partial`

**Transitions**:
- `pending` → `running`: sync workflow starts processing
- `running` → `completed`: all records processed successfully
- `running` → `partial`: some records processed, some failed/skipped
- `running` → `failed`: critical error, sync aborted

#### ConflictDetection Resolution Status
`pending` → `auto_resolved` | `manually_resolved` | `escalated` | `ignored`

**Transitions**:
- `pending` → `auto_resolved`: rule-based resolution applied automatically
- `pending` → `escalated`: requires admin approval (consent conflicts)
- `escalated` → `manually_resolved`: admin resolves the conflict
- `pending` → `ignored`: conflict deemed non-critical, skipped

#### UnresolvedToken Resolution Status
`pending` → `resolved` | `failed` | `skipped`

**Transitions**:
- `pending` → `resolved`: token matched on retry or manual resolution
- `pending` → `failed`: max retries exceeded, token cannot be resolved
- `pending` → `skipped`: admin decides to skip (entity doesn't exist in CRM)

---

## 6. Storage Methods (IStorage Interface)

### 6.1 New Methods

All methods follow the established pattern in `server/storage.ts`. The `IStorage` interface gets extended with these methods, and `DatabaseStorage` implements them.

#### Source System Methods (3)

```typescript
getSourceSystems(): Promise<SysSourceSystem[]>;
getSourceSystemByCode(code: string): Promise<SysSourceSystem | undefined>;
createSourceSystem(data: InsertSysSourceSystem): Promise<SysSourceSystem>;
```

#### Schema Field Map Methods (3)

```typescript
getSchemaFieldMaps(sourceSystemId: string): Promise<SysSchemaFieldMap[]>;
getSchemaFieldMapsByEntityType(sourceSystemId: string, sourceEntityType: string): Promise<SysSchemaFieldMap[]>;
createSchemaFieldMap(data: InsertSysSchemaFieldMap): Promise<SysSchemaFieldMap>;
```

#### Platform Configuration Methods (3)

```typescript
getPlatformConfig(key: string): Promise<PlatformConfiguration | undefined>;
getPlatformConfigByCategory(category: string): Promise<PlatformConfiguration[]>;
upsertPlatformConfig(data: InsertPlatformConfiguration): Promise<PlatformConfiguration>;
```

#### ETL Token Map Methods (5)

```typescript
resolveToken(sourceSystemId: string, sourceToken: string, tenantId: string): Promise<EtlTokenMap | undefined>;
createTokenMapping(data: InsertEtlTokenMap): Promise<EtlTokenMap>;
updateTokenLastSynced(id: string): Promise<void>;
getTokenMappingsByEntity(internalEntityType: string, internalEntityId: string): Promise<EtlTokenMap[]>;
getTokenMappingsBySourceSystem(sourceSystemId: string, tenantId: string): Promise<EtlTokenMap[]>;
```

**Implementation notes**:
- `resolveToken` — `SELECT * FROM etl_token_map WHERE source_system_id = $1 AND source_token = $2 AND tenant_id = $3 AND is_active = true`
- `updateTokenLastSynced` — `UPDATE etl_token_map SET last_synced_at = NOW() WHERE id = $1`

#### ETL Unresolved Token Methods (4)

```typescript
createUnresolvedToken(data: InsertEtlUnresolvedToken): Promise<EtlUnresolvedToken>;
getUnresolvedTokens(tenantId: string, filters?: { resolutionStatus?: string; sourceSystemId?: string; limit?: number }): Promise<EtlUnresolvedToken[]>;
resolveUnresolvedToken(id: string, internalEntityType: string, internalEntityId: string): Promise<void>;
retryUnresolvedTokens(tenantId: string): Promise<{ resolved: number; stillUnresolved: number }>;
```

**Implementation notes**:
- `resolveUnresolvedToken` — updates status to `resolved`, sets `resolvedAt = NOW()`, creates a corresponding `etl_token_map` entry
- `retryUnresolvedTokens` — re-attempts email-based matching for all `pending` tokens with `retry_count < maxRetries`

#### Ingestion Job Methods (3)

```typescript
createIngestionJob(data: InsertEtlIngestionJob): Promise<EtlIngestionJob>;
updateIngestionJob(id: string, updates: Partial<EtlIngestionJob>): Promise<EtlIngestionJob>;
getIngestionJobs(tenantId: string, filters?: { sourceSystemId?: string; status?: string; direction?: string; limit?: number }): Promise<EtlIngestionJob[]>;
```

#### Conflict Detection Methods (4)

```typescript
createConflict(data: InsertConflictDetection): Promise<ConflictDetection>;
getConflicts(tenantId: string, filters?: { conflictType?: string; resolutionStatus?: string; contactId?: string; ingestionJobId?: string; limit?: number }): Promise<ConflictDetection[]>;
resolveConflict(id: string, resolution: { resolutionRule: string; resolutionNotes?: string; resolvedByUserId?: string }): Promise<ConflictDetection>;
getConflictSummary(tenantId: string): Promise<{ total: number; pending: number; autoResolved: number; manuallyResolved: number; escalated: number }>;
```

**Implementation notes**:
- `resolveConflict` — sets `resolutionStatus`, `resolutionRule`, `resolutionNotes`, `resolvedByUserId`, and `resolvedAt = NOW()`
- `getConflictSummary` — aggregates counts by `resolution_status` for dashboard display

**Total new storage methods: 25**

### 6.2 Enhanced Existing Methods

| Existing Method | Enhancement |
|----------------|-------------|
| `createEngagementEvent(data)` | After insert, if `eventTypeId` resolves to `email_bounce` and source is Email Delivery API sync, trigger token resolution + bounce_history recording |
| `updateContact(id, data)` | No change needed — already supports setting `emailVerified` |

---

## 7. API Endpoints

### 7.1 New Endpoints (17)

#### Sync Operations (3)

```
POST /api/sync/trigger
     Body: { sourceSystemCode: string, direction: "inbound" | "outbound" | "bidirectional", tenantId?: string }
     Returns: { ingestionJobId: string, status: "running" }
     Auth: isAuthenticated, resolveCrmUser
     Side effects: creates etl_ingestion_jobs record, starts sync workflow

GET  /api/sync/status/:jobId
     Returns: EtlIngestionJob with full counters
     Auth: isAuthenticated, resolveCrmUser

GET  /api/sync/history
     Query params: ?sourceSystemCode=email_delivery_api&direction=inbound&status=completed&limit=20
     Returns: EtlIngestionJob[]
     Auth: isAuthenticated, resolveCrmUser
     Tenant isolation: filter by req.crmUser.tenantId
```

#### Token Management (4)

```
GET  /api/tokens/resolved
     Query params: ?sourceSystemId=uuid&entityType=contact&limit=50
     Returns: EtlTokenMap[]
     Auth: isAuthenticated, resolveCrmUser

POST /api/tokens/resolve
     Body: { sourceSystemId: string, sourceToken: string, internalEntityType: string, internalEntityId: string }
     Returns: EtlTokenMap (created mapping)
     Auth: isAuthenticated, resolveCrmUser

GET  /api/tokens/unresolved
     Query params: ?resolutionStatus=pending&sourceSystemId=uuid&limit=50
     Returns: EtlUnresolvedToken[]
     Auth: isAuthenticated, resolveCrmUser

PATCH /api/tokens/unresolved/:id/resolve
      Body: { internalEntityType: string, internalEntityId: string }
      Returns: { resolved: true, tokenMapId: string }
      Auth: isAuthenticated, resolveCrmUser
      Side effects: creates etl_token_map entry, updates etl_unresolved_tokens status
```

#### Conflict Management (4)

```
GET  /api/conflicts
     Query params: ?conflictType=suppression_mismatch&resolutionStatus=pending&contactId=uuid&limit=50
     Returns: ConflictDetection[]
     Auth: isAuthenticated, resolveCrmUser
     Tenant isolation: filter by req.crmUser.tenantId

GET  /api/conflicts/summary
     Returns: { total, pending, autoResolved, manuallyResolved, escalated }
     Auth: isAuthenticated, resolveCrmUser

PATCH /api/conflicts/:id/resolve
      Body: { resolutionRule: string, resolutionNotes?: string }
      Returns: ConflictDetection (updated)
      Auth: isAuthenticated, resolveCrmUser
      Side effects:
        - Applies resolution action (suppress, remove, etc.)
        - Creates audit_logs_user_facing entry
        - Updates ingestion_jobs.conflictsResolved counter

GET  /api/conflicts/contact/:contactId
     Returns: ConflictDetection[] for specific contact
     Auth: isAuthenticated, resolveCrmUser
```

#### Reference Data (4)

```
GET  /api/ref/source-systems
     Returns: SysSourceSystem[]
     Auth: none (public reference data, same pattern as /api/ref/channels)

GET  /api/ref/schema-field-maps
     Query params: ?sourceSystemId=uuid&sourceEntityType=contact
     Returns: SysSchemaFieldMap[]
     Auth: none (public reference data)

GET  /api/ref/platform-config
     Query params: ?category=sync
     Returns: PlatformConfiguration[]
     Auth: none (public reference data)

GET  /api/ref/platform-config/:key
     Returns: PlatformConfiguration (single config entry)
     Auth: none (public reference data)
```

#### Ingestion Job Management (2)

```
GET  /api/ingestion-jobs
     Query params: ?sourceSystemId=uuid&status=completed&direction=inbound&limit=20
     Returns: EtlIngestionJob[]
     Auth: isAuthenticated, resolveCrmUser
     Tenant isolation: filter by req.crmUser.tenantId

GET  /api/ingestion-jobs/:id
     Returns: EtlIngestionJob with full details
     Auth: isAuthenticated, resolveCrmUser
```

### 7.2 Enhanced Existing Endpoints (2)

#### POST /api/engagement-events (Enhanced)

**Current behavior** (routes.ts ~450): Creates engagement event, returns created record.

**Enhanced behavior**: After creating the engagement event, if the event source metadata indicates it came from an Email Delivery API sync:

```
IF metadataJson.syncSource === "email_delivery_api":
  1. Attempt token resolution for the contact
  2. If bounce event: create bounce_history entry
  3. Run conflict detection against existing CRM state
  4. Log sync action in audit_logs_user_facing
```

#### POST /api/campaigns/:campaignId/recipients (Enhanced)

**Current behavior** (routes.ts ~567): Enrolls contact in campaign.

**Enhanced behavior**: Before enrollment, check sync-related suppression:

```
1. Check suppression_lists for contact (any active suppression)
2. Check conflict_detection for pending consent conflicts
3. If suppressed OR has pending consent conflict:
   → Return 409: "Contact has unresolved sync status — cannot enroll"
```

---

## 8. Computation & Calculation Logic

### 8.1 Sync Interval Timing

**When**: Configurable via `platform_configuration.sync_interval_minutes` (default: 15 minutes) or `sys_tenants.settingsJson.syncConfig.emailDeliveryApi.syncIntervalMinutes` (tenant override)

**Algorithm**:
```sql
-- Determine if sync is due
SELECT CASE
  WHEN last_synced_at IS NULL THEN true
  WHEN NOW() - last_synced_at > (sync_interval || ' minutes')::interval THEN true
  ELSE false
END as sync_due
FROM (
  SELECT MAX(completed_at) as last_synced_at
  FROM etl_ingestion_jobs
  WHERE tenant_id = $1
  AND source_system_id = $2
  AND status = 'completed'
) sub,
(
  SELECT COALESCE(
    (SELECT config_value::text::int FROM platform_configuration WHERE config_key = 'sync_interval_minutes'),
    15
  ) as sync_interval
) config;
```

### 8.2 Token Resolution Hit Rate

**When**: Computed per ingestion job for monitoring dashboard

**Algorithm**:
```sql
SELECT
  ij.id as job_id,
  ij.total_records,
  ij.processed_records,
  ij.skipped_records,
  ROUND(
    (ij.processed_records::decimal / NULLIF(ij.total_records, 0)) * 100, 2
  ) as resolution_rate_pct,
  (SELECT COUNT(*) FROM etl_unresolved_tokens ut
   WHERE ut.ingestion_job_id = ij.id) as unresolved_count
FROM etl_ingestion_jobs ij
WHERE ij.tenant_id = $1
ORDER BY ij.started_at DESC;
```

### 8.3 Conflict Resolution Rate

**When**: Dashboard metric — computed on-demand

**Algorithm**:
```sql
SELECT
  COUNT(*) as total_conflicts,
  COUNT(*) FILTER (WHERE resolution_status = 'auto_resolved') as auto_resolved,
  COUNT(*) FILTER (WHERE resolution_status = 'manually_resolved') as manually_resolved,
  COUNT(*) FILTER (WHERE resolution_status = 'pending') as pending,
  COUNT(*) FILTER (WHERE resolution_status = 'escalated') as escalated,
  ROUND(
    COUNT(*) FILTER (WHERE resolution_status IN ('auto_resolved', 'manually_resolved'))::decimal
    / NULLIF(COUNT(*), 0) * 100, 2
  ) as resolution_rate_pct
FROM conflict_detection
WHERE tenant_id = $1
AND created_at > (NOW() - INTERVAL '30 days');
```

### 8.4 Suppression Consistency Score

**When**: Computed after each sync cycle to measure cross-system accuracy

**Algorithm**:
```sql
-- Count contacts with consistent state across CRM and Email Delivery API
SELECT
  COUNT(DISTINCT c.id) as total_synced_contacts,
  COUNT(DISTINCT c.id) FILTER (
    WHERE NOT EXISTS (
      SELECT 1 FROM conflict_detection cd
      WHERE cd.contact_id = c.id
      AND cd.resolution_status = 'pending'
    )
  ) as consistent_contacts,
  ROUND(
    COUNT(DISTINCT c.id) FILTER (
      WHERE NOT EXISTS (
        SELECT 1 FROM conflict_detection cd
        WHERE cd.contact_id = c.id
        AND cd.resolution_status = 'pending'
      )
    )::decimal / NULLIF(COUNT(DISTINCT c.id), 0) * 100, 2
  ) as consistency_score_pct
FROM contacts c
JOIN etl_token_map tm ON tm.internal_entity_id = c.id
  AND tm.internal_entity_type = 'contact'
JOIN sys_source_systems ss ON ss.id = tm.source_system_id
  AND ss.source_system_code = 'email_delivery_api'
WHERE c.tenant_id = $1
AND tm.is_active = true;
```

---

## 9. Implementation Checklist

Following `tasks/agent.md` principles:
- **Plan First** (Section 1): Full gap analysis completed above
- **Verify Plan** (Section 4): Cross-referenced against codebase line numbers
- **Demand Elegance** (Section 5): Reuses existing engagement event pipeline, token-based resolution avoids tight coupling with external API schema
- **Minimal Impact** (Core Principles): New tables are self-contained in the ETL/sync layer, no modifications to existing table structures

### Phase 1: Schema & Types (shared/schema.ts)

- [ ] Add `sysSourceSystems` table definition in Tier 1 section (after prior stories' Tier 1 additions)
- [ ] Add `sysSchemaFieldMap` table definition after `sysSourceSystems`
- [ ] Add `platformConfiguration` table definition after `sysSchemaFieldMap`
- [ ] Add `etlUnresolvedTokens` table definition after `platformConfiguration`
- [ ] Add `etlTokenMap` table definition in Tier 2 section (after `engagementEvents`, line 312)
- [ ] Add `etlIngestionJobs` table definition in Tier 3 section (after prior stories' Tier 3 additions)
- [ ] Add `conflictDetection` table definition after `etlIngestionJobs`
- [ ] Add insert schemas for all 7 new tables
- [ ] Add TypeScript types (Insert + Select) for all 7 new tables
- [ ] Run `npm run db:push` to sync schema to PostgreSQL

### Phase 2: Storage Methods (server/storage.ts)

- [ ] Add 3 source system methods to `IStorage` interface
- [ ] Add 3 schema field map methods to `IStorage` interface
- [ ] Add 3 platform configuration methods to `IStorage` interface
- [ ] Add 5 ETL token map methods to `IStorage` interface
- [ ] Add 4 ETL unresolved token methods to `IStorage` interface
- [ ] Add 3 ingestion job methods to `IStorage` interface
- [ ] Add 4 conflict detection methods to `IStorage` interface
- [ ] Implement all 25 methods in `DatabaseStorage` class

### Phase 3: Seed Data (server/seed.ts)

- [ ] Add 1 `sys_source_systems` row (email_delivery_api)
- [ ] Add 8 `sys_schema_field_map` rows (contact + suppression + bounce field mappings)
- [ ] Add 5 `platform_configuration` rows (sync settings)
- [ ] Verify idempotent upsert pattern (same as existing Tier 1 seed data)

### Phase 4: API Endpoints (server/routes.ts)

- [ ] Add 3 sync operation endpoints
- [ ] Add 4 token management endpoints
- [ ] Add 4 conflict management endpoints
- [ ] Add 4 reference data endpoints
- [ ] Add 2 ingestion job endpoints
- [ ] Enhance `POST /api/engagement-events` with sync bounce detection
- [ ] Enhance `POST /api/campaigns/:campaignId/recipients` with sync suppression check

### Phase 5: Documentation Updates

- [ ] Update `tasks/user-stories.md` Section 1.2 (tier counts: Tier 1 → 12, Tier 2 → 7, Tier 3 → 22, total → 50 in isolation / 59 cumulative)
- [ ] Update `tasks/user-stories.md` Section 5 (add new table schemas)
- [ ] Update `tasks/user-stories.md` Section 4 (add new API endpoints)
- [ ] Update `tasks/user-stories.md` Section 8 (add new OWL classes and properties)
- [ ] Update `replit.md` (table counts, API route map)
- [ ] Update `API_DOCS.md` (new endpoints for frontend team)

### Phase 6: Verification

- [ ] All 7 new tables created in PostgreSQL (verify via `execute_sql_tool`)
- [ ] All 25 new storage methods pass TypeScript compilation
- [ ] All 17 new API endpoints return expected responses
- [ ] Token resolution flow: external token → etl_token_map lookup → internal entity
- [ ] Unresolved token flow: no match → etl_unresolved_tokens → retry → resolve
- [ ] Conflict detection flow: compare states → create conflict record → apply resolution rule
- [ ] Suppression propagation: CRM suppression change → outbound sync to Email Delivery API
- [ ] Seed data loaded for source systems, field maps, and platform config
- [ ] No TypeScript errors in `shared/schema.ts`, `server/storage.ts`, `server/routes.ts`

---

## 10. File Impact Summary

| File | Changes |
|------|---------|
| `shared/schema.ts` | +7 new tables (sysSourceSystems, sysSchemaFieldMap, platformConfiguration, etlUnresolvedTokens, etlTokenMap, etlIngestionJobs, conflictDetection), +7 insert schemas, +14 types |
| `server/storage.ts` | +25 new methods in IStorage interface, +25 implementations in DatabaseStorage |
| `server/routes.ts` | +17 new endpoints, +2 enhanced existing endpoints |
| `server/seed.ts` | +3 seed data blocks (source systems, field maps, platform config) |
| `tasks/user-stories.md` | Update tier counts, add new tables to Section 5, add API endpoints to Section 4, add OWL classes to Section 8 |
| `replit.md` | Update table counts, add new API routes |
| `API_DOCS.md` | Add sync operations, token management, conflict management, reference data, ingestion job endpoints |

---

## 11. Cross-Reference: Competency Questions

These competency questions validate that the implementation correctly serves the user story's requirements. Each question maps to a specific query path through the schema.

| CQ # | Question | Query Path | Expected Answer |
|------|----------|-----------|----------------|
| CQ-1 | Given an Email Delivery API token, which internal entity does it map to? | `etl_token_map WHERE source_system_id = email_delivery_api AND source_token = $1 → internal_entity_type + internal_entity_id` | Entity type + UUID |
| CQ-2 | Which contacts can we legally email in the EU? | `contacts JOIN consent_records WHERE consent_status = 'opted_in' AND jurisdiction_id = GDPR_EU AND (consent_expires_at IS NULL OR consent_expires_at > NOW()) AND NOT EXISTS (suppression_lists WHERE is_active = true)` | Contact list |
| CQ-3 | Which contacts were ingested but couldn't be linked? | `etl_unresolved_tokens WHERE resolution_status = 'pending' AND source_system_id = email_delivery_api` | Unresolved token list |
| CQ-4 | What conflicts exist between CRM and Email Delivery API? | `conflict_detection WHERE tenant_id = $1 AND resolution_status = 'pending' ORDER BY created_at DESC` | Conflict list with types |
| CQ-5 | When was the last successful sync for this tenant? | `etl_ingestion_jobs WHERE tenant_id = $1 AND status = 'completed' ORDER BY completed_at DESC LIMIT 1` | Timestamp |
| CQ-6 | What is the suppression consistency score? | See Section 8.4 computation | Percentage |
| CQ-7 | Which field mappings exist for the Email Delivery API? | `sys_schema_field_map WHERE source_system_id = email_delivery_api → list of source_field → target_field` | Field mapping list |
| CQ-8 | How many tokens are unresolved for this tenant? | `etl_unresolved_tokens WHERE tenant_id = $1 AND resolution_status = 'pending' → COUNT(*)` | Integer count |
| CQ-9 | What conflict resolution rules are applied by default? | `platform_configuration WHERE config_key = 'conflict_resolution_default' → config_value` | Rule name |
| CQ-10 | Is this contact's suppression state consistent across systems? | `SyncConsistentContact` OWL definition — `etl_token_map.last_synced_at > (NOW() - interval) AND NOT EXISTS (conflict_detection WHERE status = 'pending')` | Boolean |

---

## 12. Relationship to Other User Stories

| User Story | Relationship | Shared Tables |
|-----------|-------------|---------------|
| **Email Validation API Validation for New Contacts** | **Prerequisite** — defines `suppression_lists`, `validation_results`, `workflow_execution_logs` tables. This sync story uses `suppression_lists` as the primary sync target and `workflow_execution_logs` for execution tracking. | suppression_lists, workflow_execution_logs, contacts, campaigns, campaign_recipients |
| **Bounce History Tracking & Permanent Suppression** | **Prerequisite** — defines `bounce_history`, `audit_logs_user_facing`, `sys_compliance_regulations`, `sys_provider_behavior_rules`. This sync story uses `bounce_history` for bounce propagation, `audit_logs_user_facing` for user-visible audit, and `sys_compliance_regulations` for jurisdiction compliance during sync. | bounce_history, audit_logs_user_facing, sys_compliance_regulations, contacts |
| **Email Delivery API Message ID Tracking** | **Parallel** — message ID tracking provides correlation between sent emails and bounce events. During sync, message IDs enable matching Email Delivery API bounce reports to specific CRM sends. | engagement_events, contacts, campaigns |
| **Referral Source Tracking & Attribution** | **Independent** — no direct dependency. Attribution touches are not affected by sync conflicts (attribution is captured at engagement time, not modified retroactively). | contacts |
| **Vector Store Embedding Refresh** | **Independent** — contact embeddings should reflect sync-updated suppression status. Suppressed contacts may be excluded from semantic search results after sync. | contacts |

---

## 13. Identity Keys & Constraints

**`HasKey(Contact email)`** — The `email` property is the identity key for Contact (from `tasks/user-stories.md` Section 8.3). Token resolution uses email as the primary match key when no existing `etl_token_map` entry exists.

**`etl_token_map` uniqueness**: Unique constraint on `(source_system_id, source_token, tenant_id)` — one external token maps to exactly one internal entity per tenant per source system.

**`conflict_detection` uniqueness**: No unique constraint — multiple conflicts can exist for the same entity across different sync cycles.

**`etl_unresolved_tokens` uniqueness**: No unique constraint — the same token can fail resolution multiple times (retry tracking via `retry_count`).

**`platform_configuration` uniqueness**: Unique constraint on `config_key` — one config value per key globally.

**`sys_source_systems` uniqueness**: Unique constraint on `source_system_code` — one registry entry per source system.

**`sys_schema_field_map` uniqueness**: No DB-level unique constraint, but application logic enforces one mapping per `(source_system_id, source_entity_type, source_field_name)` combination.

---

## 14. Security & Compliance Considerations

### 14.1 Token Security

- External API tokens/keys for the Email Delivery API are stored as Replit secrets (not in database)
- `sys_source_systems.connectionConfigJson` stores non-sensitive config (rate limits, timeouts) — NOT credentials
- Token mappings in `etl_token_map` contain only UUIDs, no PII

### 14.2 Compliance

- All suppression changes during sync are logged in both `audit_log` (internal) and `audit_logs_user_facing` (dashboard)
- Consent conflicts are never auto-resolved — they require human approval (DisjointClasses axiom enforcement)
- GDPR right-to-erasure: if a contact requests deletion, their `etl_token_map` entries must also be deactivated (`is_active = false`)
- Sync respects jurisdiction-specific rules from `sys_compliance_regulations` — e.g., GDPR requires explicit consent before removing any suppression

### 14.3 Data Integrity

- CRM is master for suppressions — the sync never overrides a CRM suppression with an Email Delivery API "active" state
- Unresolved tokens block sync for those entities — orphaned records are prevented
- Ingestion jobs provide full batch-level traceability (records processed/failed/skipped)
