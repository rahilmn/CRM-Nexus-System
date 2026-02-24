# User Story: Email Validation API Validation for New Contacts

> **Cross-referenced against**: `tasks/agent.md` (agent orchestration rules), `tasks/user-stories.md` (master codebase reference)
>
> This document maps every element of the user story to the existing codebase — what exists, what's new, what needs to change — covering tables, schemas, APIs, calculations, ontology, and implementation sequence.

---

## 1. User Story Summary

**Title**: As a user, I want Email Validation API validation triggered for all new contacts so that invalid emails are blocked before campaign enrollment

**Module**: Data Quality
**Initiative**: Marketing Automation
**Funnel Stage**: Top
**Criticality**: Core
**Intelligence Level**: Simple/Cron/Rules-Based
**Status**: OWL map generated

**Core Behavior**:
- The Workflow Engine triggers Email Validation API validation for every contact upon creation or import
- Stores validation results (valid, invalid, catchall, unknown, disposable) in the CRM database `validation_results` table
- Blocks invalid/disposable emails from campaign contact lists automatically by adding to `suppression_lists`
- Updates `contacts.email_verified` and `contacts.email_verified_at` based on validation outcome

**User Functions**:
- Review validation results by status
- Monitor validation coverage rates
- Configure validation trigger rules
- Approve catchall/unknown handling policies

---

## 2. Codebase Gap Analysis

### 2.1 What Already Exists (Reuse These)

The following tables, APIs, and logic from the current codebase directly support this user story. All references verified against `shared/schema.ts` and `tasks/user-stories.md`.

#### Existing Tables in `shared/schema.ts`

| Existing Table | Schema Line | Columns Relevant to This Story | How It's Used |
|---------------|-------------|-------------------------------|---------------|
| **contacts** | 189 | `email` (varchar 320, NOT NULL), `emailVerified` (boolean, default false), `emailVerifiedAt` (timestamp), `accountId` (FK → accounts), `lifecycleStageId` (FK → sys_lifecycle_stages), `leadScore`, `tenantId` (FK → sys_tenants), `createdAt`, `updatedAt` | **Core entity** — email is validated. `emailVerified` and `emailVerifiedAt` set by the validation workflow. Already has these columns in the schema at line 199-200 |
| **accounts** | 157 | `accountName`, `domain` (varchar 255), `tenantId` | Parent account of the validated contact. `domain` used for cross-reference against `disposable_domains` system list |
| **engagement_events** | 312 | `contactId`, `eventTypeId` (FK → sys_event_types), `metadataJson` (jsonb), `scorePoints`, `occurredAt`, `channelId` | Downstream signal — `email_bounce` events indicate validation failures that bypassed initial check |
| **campaigns** | 378 | `campaignName`, `campaignType`, `status`, `segmentId`, `tenantId` | Campaign enrollment gating — invalid contacts must be blocked from campaign enrollment |
| **campaign_recipients** | 415 | `campaignId`, `contactId`, `status`, `enrolledAt` | Enrollment table — suppressed contacts must never appear here. Unique constraint on `(campaignId, contactId)` at line 425 |
| **consent_records** | 290 | `contactId`, `channelId`, `consentStatus`, `jurisdictionId`, `consentGivenAt`, `consentExpiresAt` | Post-validation check — contact must also have valid consent before campaign enrollment (`ConsentCompliant` OWL definition) |
| **sys_channels** | 68 | `channelCode`, `displayName` | Email channel reference — validation specifically targets email channel communications |
| **sys_compliance_jurisdictions** | 77 | `code`, `displayName`, `rulesJson` | Jurisdiction-specific rules (GDPR, CAN-SPAM) that affect which validated contacts can be emailed |
| **sys_lifecycle_stages** | 87 | `stageCode`, `displayName`, `sortOrder` | Validation outcome may affect lifecycle stage — invalid contacts should not progress beyond "anonymous" |
| **sys_event_types** | 108 | `eventCode`, `displayName`, `defaultScorePoints` | Already seeded with `email_bounce` event type — downstream validation signal |
| **agent_workflows** | 660 | `agentName`, `agentType`, `triggerType`, `triggerConfigJson`, `inputSchemaJson`, `outputSchemaJson`, `operatesOnEntities`, `isActive` | Defines the Email Validation Workflow as an IngestionAgent |
| **agent_actions** | 685 | `workflowId`, `actionName`, `actionType`, `targetEntityType`, `targetEntityId`, `inputJson`, `outputJson`, `status`, `startedAt`, `completedAt`, `errorMessage`, `tokenUsage` | Logs each validation action executed by the workflow |
| **audit_log** | 849 | `tenantId`, `userId`, `action`, `entityType`, `entityId`, `changesJson` | Compliance audit trail for validation operations |
| **cache_lead_scores** | 913 | `contactId`, `totalScore`, `scoreBreakdownJson` | Invalid contacts should have scores zeroed or excluded from computation |
| **cache_campaign_metrics** | 927 | `campaignId`, `totalBounces` | Campaign-level bounce tracking — correlates with validation misses |
| **qualification_slabs** | 708 | `minScore`, `maxScore`, `lifecycleStageId`, `autoPromote` | Invalid contacts should be excluded from auto-promotion |

#### Existing API Endpoints in `server/routes.ts`

| Endpoint | Middleware | Relevance to This Story |
|----------|-----------|------------------------|
| `POST /api/contacts` | `isAuthenticated, resolveCrmUser` | **Primary trigger** — contact creation fires the email validation workflow. Must detect new contact creation event and enqueue validation |
| `PATCH /api/contacts/:id` | `isAuthenticated, resolveCrmUser` | Email update also triggers re-validation — if `email` field changes, re-validate |
| `GET /api/contacts` | `isAuthenticated, resolveCrmUser` | List contacts — should expose `emailVerified` status for filtering |
| `GET /api/contacts/:id` | `isAuthenticated, resolveCrmUser` | Single contact — returns `emailVerified` and `emailVerifiedAt` fields |
| `GET /api/consent/:contactId` | `isAuthenticated, resolveCrmUser` | Must be checked alongside validation for campaign enrollment eligibility |
| `POST /api/engagement-events` | `isAuthenticated, resolveCrmUser` | Creates `email_bounce` events that correlate with validation misses |
| `GET /api/campaigns/:campaignId/recipients` | `isAuthenticated, resolveCrmUser` | Must filter out suppressed contacts |
| `POST /api/campaigns/:campaignId/recipients` | `isAuthenticated, resolveCrmUser` | Must reject enrollment if contact is on suppression list |
| `POST /api/analytics/recompute` | `isAuthenticated, resolveCrmUser` | Could include validation coverage metrics recomputation |

#### Existing Storage Methods in `server/storage.ts`

| Method | Line | Relevance |
|--------|------|-----------|
| `createContact(data)` | 212 | After contact creation, validation workflow must be triggered |
| `getContact(id)` | 216 | Fetch contact to read email for validation |
| `updateContact(id, data)` | 226 | Update `emailVerified`, `emailVerifiedAt` after validation completes |
| `getContactsByTenant(tenantId)` | 220 | List contacts for bulk validation runs |
| `createEngagementEvent(data)` | 272 | Create `email_bounce` events for correlation |
| `createCampaignRecipient(data)` | 316 | Must check suppression before enrollment |
| `createAuditLog(data)` | 451 | Log validation actions for compliance |

#### Existing Computation Logic in `server/cache.ts`

| Function | Relevance |
|----------|-----------|
| `computeLeadScores(tenantId)` | Must exclude invalid/suppressed contacts from scoring |
| `computeCampaignMetrics(campaignId)` | `email_bounce` metric tracks validation misses |

### 2.2 What's New (Must Be Built)

| New Element | Tier | Reason |
|-------------|------|--------|
| **`validation_results`** table | Tier 3 — Variable | Stores per-contact Email Validation API response (valid/invalid/catchall/unknown/disposable) |
| **`suppression_lists`** table | Tier 3 — Variable | Manages global and scoped suppression entries for blocked contacts |
| **`workflow_execution_logs`** table | Tier 3 — Variable | Audit trail for agent workflow runs (input/output/status per execution) |
| **`sys_disposable_domains`** table | Tier 1 — System Core | Platform-level list of known disposable email domains (reference data) |
| **`sys_role_based_patterns`** table | Tier 1 — System Core | Platform-level regex patterns for role-based emails (info@, admin@) |
| 20 new storage methods | `server/storage.ts` | CRUD for validation results (5), suppression lists (8), workflow execution logs (3), system reference data (4) — see Section 6.1 |
| 11 new API endpoints | `server/routes.ts` | REST endpoints for validation results (4), suppression lists (5), workflow execution logs (2) |
| 3 enhanced existing endpoints | `server/routes.ts` | `POST /api/contacts` (validation trigger), `PATCH /api/contacts/:id` (re-validation), `POST /api/campaigns/:campaignId/recipients` (suppression check) |
| Validation trigger logic | `server/routes.ts` | Detection of contact create/import events → enqueue validation |
| Suppression check middleware | `server/routes.ts` | Block campaign enrollment for suppressed contacts |

### 2.3 Seed Data Requirements

The following Tier 1 reference data must be seeded:

| Seed Data | Table | Values |
|-----------|-------|--------|
| Disposable domains | `sys_disposable_domains` | Common disposable providers: `mailinator.com`, `guerrillamail.com`, `tempmail.com`, `throwaway.email`, `yopmail.com`, `sharklasers.com`, `trashmail.com`, `10minutemail.com` |
| Role-based patterns | `sys_role_based_patterns` | Regex patterns: `^info@`, `^admin@`, `^support@`, `^noreply@`, `^no-reply@`, `^postmaster@`, `^webmaster@`, `^abuse@`, `^sales@`, `^help@` |
| Email channel | `sys_channels` | Verify `channelCode = "email"` exists in seed data (already seeded with 8 channels) |

### 2.4 Tier Impact Summary

| Tier | Current Tables | Tables Added by This Story | New Total |
|------|---------------|---------------------------|-----------|
| Tier 1 — System Core | 8 | +2 (`sys_disposable_domains`, `sys_role_based_patterns`) | 10 |
| Tier 2 — Tenant Core | 6 | 0 (contacts already has `emailVerified` fields) | 6 |
| Tier 3 — Variable | 20 | +3 (`validation_results`, `suppression_lists`, `workflow_execution_logs`) | 23 |
| Tier 4 — Auth & Access | 6 | 0 | 6 |
| Tier 5 — Cache | 3 | 0 | 3 |
| **Total** | **43** | **+5** | **48** |

---

## 3. New Table Schemas (Mapped to Codebase Conventions)

All schemas follow the established patterns from `shared/schema.ts`:
- UUIDs via `varchar("id", { length: 36 }).primaryKey().default(sql\`gen_random_uuid()\`)`
- Tenant isolation via `tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id)`
- Indexes on `tenant_id` and all FK columns
- `createInsertSchema(...).omit({ id: true, ... })` for insert schemas
- Timestamps with timezone using `timestamp(..., { withTimezone: true })`

### 3.1 `validation_results` (Tier 3 — Variable)

Stores per-contact Email Validation API response data. One row per validation attempt.

```typescript
export const validationResults = pgTable("validation_results", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  contactId: varchar("contact_id", { length: 36 }).notNull().references(() => contacts.id),
  email: varchar("email", { length: 320 }).notNull(),
  result: varchar("result", { length: 20 }).notNull(),
  subResult: varchar("sub_result", { length: 50 }),
  validationSource: varchar("validation_source", { length: 100 }),
  responseJson: jsonb("response_json"),
  validatedAt: timestamp("validated_at", { withTimezone: true }).defaultNow().notNull(),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_validation_results_tenant").on(table.tenantId),
  index("idx_validation_results_contact").on(table.contactId),
  index("idx_validation_results_result").on(table.result),
  index("idx_validation_results_email").on(table.email),
  index("idx_validation_results_validated_at").on(table.validatedAt),
]);
```

**Column details**:

| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | varchar(36) | PK, uuid | Primary key |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Multi-tenant isolation |
| contact_id | varchar(36) | NOT NULL, FK → contacts | The contact whose email was validated |
| email | varchar(320) | NOT NULL | The email address that was validated (snapshot — contact email may change later) |
| result | varchar(20) | NOT NULL | Validation outcome: `valid`, `invalid`, `catchall`, `unknown`, `disposable` |
| sub_result | varchar(50) | nullable | Provider-specific sub-result (e.g., "mailbox_not_found", "dns_error") |
| validation_source | varchar(100) | nullable | API provider identifier (e.g., "zerobounce", "neverbounce", "millionverifier") |
| response_json | jsonb | nullable | Full raw API response for debugging and audit |
| validated_at | timestamp(tz) | NOT NULL | When the validation was performed |
| created_at | timestamp(tz) | NOT NULL | Record creation timestamp |

**CHECK constraint on `result`**: `valid`, `invalid`, `catchall`, `unknown`, `disposable`

### 3.2 `suppression_lists` (Tier 3 — Variable)

Manages contact suppression entries. Suppressed contacts are blocked from campaign enrollment and Email Delivery API contact lists.

```typescript
export const suppressionLists = pgTable("suppression_lists", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  contactId: varchar("contact_id", { length: 36 }).notNull().references(() => contacts.id),
  email: varchar("email", { length: 320 }).notNull(),
  suppressionReason: varchar("suppression_reason", { length: 30 }).notNull(),
  suppressionScope: varchar("suppression_scope", { length: 20 }).notNull().default("global"),
  campaignId: varchar("campaign_id", { length: 36 }).references(() => campaigns.id),
  brandId: varchar("brand_id", { length: 36 }).references(() => sysBrands.id),
  suppressedAt: timestamp("suppressed_at", { withTimezone: true }).defaultNow().notNull(),
  expiresAt: timestamp("expires_at", { withTimezone: true }),
  isActive: boolean("is_active").default(true),
  source: varchar("source", { length: 50 }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_suppression_lists_tenant").on(table.tenantId),
  index("idx_suppression_lists_contact").on(table.contactId),
  index("idx_suppression_lists_email").on(table.email),
  index("idx_suppression_lists_reason").on(table.suppressionReason),
  index("idx_suppression_lists_scope").on(table.suppressionScope),
  index("idx_suppression_lists_active").on(table.isActive),
  index("idx_suppression_lists_expires").on(table.expiresAt),
]);
```

**Column details**:

| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | varchar(36) | PK, uuid | Primary key |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Multi-tenant isolation |
| contact_id | varchar(36) | NOT NULL, FK → contacts | Suppressed contact reference |
| email | varchar(320) | NOT NULL | The suppressed email (snapshot) |
| suppression_reason | varchar(30) | NOT NULL | Reason: `unsubscribed`, `bounced`, `complaint`, `competitor`, `internal`, `disposable`, `invalid` |
| suppression_scope | varchar(20) | NOT NULL, default "global" | Scope: `global`, `brand`, `campaign` |
| campaign_id | varchar(36) | nullable, FK → campaigns | Only set when `suppression_scope = "campaign"` |
| brand_id | varchar(36) | nullable, FK → sys_brands | Only set when `suppression_scope = "brand"` |
| suppressed_at | timestamp(tz) | NOT NULL | When suppression was applied |
| expires_at | timestamp(tz) | nullable | For temporary suppressions (catchall/unknown) — null means permanent |
| is_active | boolean | default true | Whether this suppression is currently active |
| source | varchar(50) | nullable | How suppression was created: `email_validation`, `manual`, `bounce_handler`, `unsubscribe` |
| created_at | timestamp(tz) | NOT NULL | Record creation timestamp |

**CHECK constraint on `suppression_reason`**: `unsubscribed`, `bounced`, `complaint`, `competitor`, `internal`, `disposable`, `invalid`

**CHECK constraint on `suppression_scope`**: `global`, `brand`, `campaign`

### 3.3 `workflow_execution_logs` (Tier 3 — Variable)

Audit trail for agent workflow runs. More detailed than `agent_actions` — captures the full input/output payload per workflow execution.

```typescript
export const workflowExecutionLogs = pgTable("workflow_execution_logs", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  workflowId: varchar("workflow_id", { length: 36 }).references(() => agentWorkflows.id),
  workflowName: varchar("workflow_name", { length: 200 }).notNull(),
  triggerType: varchar("trigger_type", { length: 30 }).notNull(),
  triggerSource: varchar("trigger_source", { length: 100 }),
  inputPayload: jsonb("input_payload"),
  outputPayload: jsonb("output_payload"),
  status: varchar("status", { length: 20 }).notNull(),
  errorMessage: text("error_message"),
  executionDurationMs: integer("execution_duration_ms"),
  executedAt: timestamp("executed_at", { withTimezone: true }).defaultNow().notNull(),
  completedAt: timestamp("completed_at", { withTimezone: true }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_workflow_exec_logs_tenant").on(table.tenantId),
  index("idx_workflow_exec_logs_workflow").on(table.workflowId),
  index("idx_workflow_exec_logs_status").on(table.status),
  index("idx_workflow_exec_logs_trigger").on(table.triggerType),
  index("idx_workflow_exec_logs_executed").on(table.executedAt),
]);
```

**Column details**:

| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | varchar(36) | PK, uuid | Primary key |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Multi-tenant isolation |
| workflow_id | varchar(36) | nullable, FK → agent_workflows | Link to agent workflow definition (nullable for ad-hoc executions) |
| workflow_name | varchar(200) | NOT NULL | Workflow identifier (e.g., "Email Validation Workflow") |
| trigger_type | varchar(30) | NOT NULL | Trigger: `event`, `schedule`, `manual`, `webhook` |
| trigger_source | varchar(100) | nullable | Specific event source (e.g., "contact_created", "contact_imported", "email_changed") |
| input_payload | jsonb | nullable | Contact data passed to validation: `{ email, contactId, tenantId }` |
| output_payload | jsonb | nullable | Validation result + actions taken: `{ result, suppressionCreated, emailVerifiedUpdated }` |
| status | varchar(20) | NOT NULL | Execution status: `success`, `failure`, `partial`, `timeout` |
| error_message | text | nullable | Error details on failure |
| execution_duration_ms | integer | nullable | How long the execution took |
| executed_at | timestamp(tz) | NOT NULL | When execution started |
| completed_at | timestamp(tz) | nullable | When execution completed |
| created_at | timestamp(tz) | NOT NULL | Record creation timestamp |

### 3.4 `sys_disposable_domains` (Tier 1 — System Core)

Platform-level list of known disposable email domains. Checked during validation to confirm `disposable` result.

```typescript
export const sysDisposableDomains = pgTable("sys_disposable_domains", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  domain: varchar("domain", { length: 255 }).notNull().unique(),
  source: varchar("source", { length: 100 }),
  addedAt: timestamp("added_at", { withTimezone: true }).defaultNow().notNull(),
});
```

| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | varchar(36) | PK, uuid | Primary key |
| domain | varchar(255) | NOT NULL, UNIQUE | The disposable domain (e.g., "mailinator.com") |
| source | varchar(100) | nullable | Where this domain was sourced from (e.g., "manual", "api_sync") |
| added_at | timestamp(tz) | NOT NULL | When the domain was added to the list |

### 3.5 `sys_role_based_patterns` (Tier 1 — System Core)

Platform-level regex patterns for role-based email addresses that may require special handling.

```typescript
export const sysRoleBasedPatterns = pgTable("sys_role_based_patterns", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  pattern: varchar("pattern", { length: 255 }).notNull().unique(),
  description: varchar("description", { length: 300 }),
  severity: varchar("severity", { length: 20 }).default("warning"),
  isActive: boolean("is_active").default(true),
});
```

| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | varchar(36) | PK, uuid | Primary key |
| pattern | varchar(255) | NOT NULL, UNIQUE | Regex pattern (e.g., `^info@`, `^admin@`, `^noreply@`) |
| description | varchar(300) | nullable | What this pattern catches (e.g., "Generic info address") |
| severity | varchar(20) | default "warning" | How to treat matches: `warning`, `block` |
| is_active | boolean | default true | Whether this pattern is actively checked |

---

## 4. Existing Table Modifications

### 4.1 `contacts` Table (line 189 in `shared/schema.ts`)

**No schema changes required.** The contacts table already has the necessary columns:

| Column | Line | Type | Already Exists? | Notes |
|--------|------|------|----------------|-------|
| `email` | 195 | varchar(320) NOT NULL | Yes | Identity key — validated by Email Validation API |
| `emailVerified` | 199 | boolean, default false | Yes | Set to `true` when validation returns "valid" |
| `emailVerifiedAt` | 200 | timestamp(tz) | Yes | Set when validation returns "valid" |

The workflow updates these columns via the existing `updateContact(id, data)` storage method at line 226.

### 4.2 `campaign_recipients` Table (line 415 in `shared/schema.ts`)

**No schema changes required.** The suppression check happens at the API route level — before inserting a recipient, the route checks `suppression_lists` for the contact. The existing unique constraint `(campaignId, contactId)` at line 425 prevents duplicate enrollment.

---

## 5. New API Endpoints Required

### 5.1 Validation Results (Read + Trigger)

| Method | Endpoint | Auth | Request | Response | Description |
|--------|----------|------|---------|----------|-------------|
| `GET` | `/api/validation-results` | `isAuthenticated, resolveCrmUser` | Query: `?contactId=uuid` | `ValidationResult[]` | List validation results, filterable by contact |
| `GET` | `/api/validation-results/:id` | `isAuthenticated, resolveCrmUser` | — | `ValidationResult` | Get single validation result |
| `POST` | `/api/validation-results` | `isAuthenticated, resolveCrmUser` | `{ contactId, email, result, subResult?, validationSource?, responseJson? }` | `ValidationResult` | Manually record a validation result (e.g., from external API callback) |
| `POST` | `/api/validation-results/trigger` | `isAuthenticated, resolveCrmUser` | `{ contactId }` or `{ contactIds: uuid[] }` | `{ triggered: number, skipped: number }` | Manually trigger validation for specific contacts |

### 5.2 Suppression Lists (CRUD)

| Method | Endpoint | Auth | Request | Response | Description |
|--------|----------|------|---------|----------|-------------|
| `GET` | `/api/suppression-lists` | `isAuthenticated, resolveCrmUser` | Query: `?reason=bounced&scope=global&isActive=true` | `SuppressionEntry[]` | List suppression entries with filters |
| `POST` | `/api/suppression-lists` | `isAuthenticated, resolveCrmUser` | `{ contactId, email, suppressionReason, suppressionScope, campaignId?, brandId?, expiresAt? }` | `SuppressionEntry` | Manually suppress a contact |
| `PATCH` | `/api/suppression-lists/:id` | `isAuthenticated, resolveCrmUser` | `{ isActive?, expiresAt? }` | `SuppressionEntry` | Update suppression (deactivate, extend expiry) |
| `DELETE` | `/api/suppression-lists/:id` | `isAuthenticated, resolveCrmUser` | — | 204 | Remove a suppression entry (hard delete) |
| `GET` | `/api/suppression-lists/check/:contactId` | `isAuthenticated, resolveCrmUser` | Query: `?scope=global&campaignId=uuid` | `{ isSuppressed: boolean, reasons: string[] }` | Check if a contact is currently suppressed |

### 5.3 Workflow Execution Logs (Read-Only)

| Method | Endpoint | Auth | Request | Response | Description |
|--------|----------|------|---------|----------|-------------|
| `GET` | `/api/workflow-execution-logs` | `isAuthenticated, resolveCrmUser` | Query: `?workflowName=string&status=success&limit=50` | `WorkflowExecutionLog[]` | List workflow execution logs with filters |
| `GET` | `/api/workflow-execution-logs/:id` | `isAuthenticated, resolveCrmUser` | — | `WorkflowExecutionLog` | Get single workflow execution log |

### 5.4 Enhanced Existing Endpoints

| Existing Endpoint | Enhancement |
|-------------------|-------------|
| `POST /api/contacts` | After successful creation, check if email validation workflow is active for tenant → enqueue validation (non-blocking) |
| `PATCH /api/contacts/:id` | If `email` field changes, re-trigger validation for the new email |
| `POST /api/campaigns/:campaignId/recipients` | Before enrollment, check `suppression_lists` for the contact. Return `403` with reason if suppressed |
| `GET /api/contacts` | Add query param `?emailVerified=true|false` to filter by verification status |

---

## 6. Storage Layer Extensions

### 6.1 New Interface Methods (add to `IStorage` in `server/storage.ts`)

```typescript
// Validation Results
createValidationResult(data: InsertValidationResult): Promise<ValidationResult>;
getValidationResult(id: string): Promise<ValidationResult | undefined>;
getValidationResultsByContact(contactId: string): Promise<ValidationResult[]>;
getValidationResultsByTenant(tenantId: string, filters?: { result?: string; limit?: number }): Promise<ValidationResult[]>;
getLatestValidationResult(contactId: string): Promise<ValidationResult | undefined>;

// Suppression Lists
createSuppressionEntry(data: InsertSuppressionEntry): Promise<SuppressionEntry>;
getSuppressionEntry(id: string): Promise<SuppressionEntry | undefined>;
getSuppressionsByTenant(tenantId: string, filters?: { reason?: string; scope?: string; isActive?: boolean }): Promise<SuppressionEntry[]>;
getSuppressionsByContact(contactId: string): Promise<SuppressionEntry[]>;
isContactSuppressed(contactId: string, scope?: string, campaignId?: string): Promise<boolean>;
updateSuppressionEntry(id: string, data: Partial<InsertSuppressionEntry>): Promise<SuppressionEntry | undefined>;
deleteSuppressionEntry(id: string): Promise<boolean>;
deactivateExpiredSuppressions(): Promise<number>;

// Workflow Execution Logs
createWorkflowExecutionLog(data: InsertWorkflowExecutionLog): Promise<WorkflowExecutionLog>;
getWorkflowExecutionLog(id: string): Promise<WorkflowExecutionLog | undefined>;
getWorkflowExecutionLogs(tenantId: string, filters?: { workflowName?: string; status?: string; limit?: number }): Promise<WorkflowExecutionLog[]>;

// System Reference Data
getDisposableDomains(): Promise<SysDisposableDomain[]>;
isDisposableDomain(domain: string): Promise<boolean>;
getRoleBasedPatterns(): Promise<SysRoleBasedPattern[]>;
isRoleBasedEmail(email: string): Promise<boolean>;
```

### 6.2 Key Implementation Notes

**`isContactSuppressed(contactId, scope?, campaignId?)`**:
```sql
SELECT EXISTS (
  SELECT 1 FROM suppression_lists
  WHERE contact_id = :contactId
    AND is_active = true
    AND (expires_at IS NULL OR expires_at > NOW())
    AND (
      suppression_scope = 'global'
      OR (suppression_scope = :scope AND (:campaignId IS NULL OR campaign_id = :campaignId))
    )
    AND tenant_id = :tenantId
);
```

**`deactivateExpiredSuppressions()`** — Cron/periodic job:
```sql
UPDATE suppression_lists
SET is_active = false
WHERE expires_at IS NOT NULL
  AND expires_at <= NOW()
  AND is_active = true;
```

**`isDisposableDomain(domain)`**:
```sql
SELECT EXISTS (
  SELECT 1 FROM sys_disposable_domains
  WHERE domain = :domain
);
```

**`isRoleBasedEmail(email)`** — Check all active patterns:
```sql
SELECT pattern FROM sys_role_based_patterns
WHERE is_active = true;
-- Then match email against each pattern in application code
```

---

## 7. Email Validation Workflow — End-to-End Data Flow

### 7.1 Trigger → Validation → Enforcement Chain

```
Step 1: Contact Created
├─ POST /api/contacts → createContact() → contact row inserted
├─ contacts.emailVerified = false, contacts.emailVerifiedAt = null
└─ Event: "contact_created" → triggers Email Validation Workflow

Step 2: Workflow Engine Fires
├─ agent_workflows lookup: agentName = "Email Validation Workflow", isActive = true
├─ triggerConfigJson: {"event": "contact_created OR contact_imported OR email_changed"}
├─ workflow_execution_logs: INSERT with status = "running", inputPayload = {email, contactId}
└─ agent_actions: INSERT with actionType = "email_validation", status = "pending"

Step 3: Pre-Validation Checks
├─ Extract domain from email: email.split("@")[1]
├─ Check sys_disposable_domains: isDisposableDomain(domain)
│   └─ If match → result = "disposable" (skip external API call, save cost)
├─ Check sys_role_based_patterns: isRoleBasedEmail(email)
│   └─ If match → flag as "role_based" in subResult (still validate, but warn)
└─ If neither → proceed to external API call

Step 4: Email Validation API Call
├─ Call external validation API (provider stored in tenant settings)
├─ Response: { result: "valid|invalid|catchall|unknown|disposable", subResult, ... }
└─ validation_results: INSERT with result, validationSource, responseJson

Step 5: Apply Validation Outcome
├─ If result = "valid":
│   ├─ updateContact(contactId, { emailVerified: true, emailVerifiedAt: NOW() })
│   └─ No suppression created
├─ If result = "invalid":
│   ├─ updateContact(contactId, { emailVerified: false })
│   ├─ createSuppressionEntry({ reason: "bounced", scope: "global", source: "email_validation" })
│   └─ Contact blocked from all campaign enrollment
├─ If result = "disposable":
│   ├─ updateContact(contactId, { emailVerified: false })
│   ├─ createSuppressionEntry({ reason: "disposable", scope: "global", source: "email_validation" })
│   └─ Contact blocked from all campaign enrollment
├─ If result = "catchall":
│   ├─ updateContact(contactId, { emailVerified: false })
│   ├─ createSuppressionEntry({ reason: "internal", scope: "global", expiresAt: NOW() + 30 days, source: "email_validation" })
│   └─ Temporarily suppressed — auto-expires for re-validation
├─ If result = "unknown":
│   ├─ updateContact(contactId, { emailVerified: false })
│   ├─ createSuppressionEntry({ reason: "internal", scope: "global", expiresAt: NOW() + 14 days, source: "email_validation" })
│   └─ Temporarily suppressed — shorter expiry for retry
└─ Update workflow_execution_logs: status = "success", outputPayload = { result, actions }

Step 6: Campaign Enrollment Gating (Downstream)
├─ POST /api/campaigns/:campaignId/recipients → { contactId }
├─ Check 1: isContactSuppressed(contactId, "global") → if true, return 403
├─ Check 2: isContactSuppressed(contactId, "campaign", campaignId) → if true, return 403
├─ Check 3: ConsentCompliant check → consentStatus = "opted_in" AND consentExpiresAt > NOW()
└─ All checks pass → createCampaignRecipient()
```

### 7.2 Email Change Re-Validation

```
PATCH /api/contacts/:id → { email: "new@example.com" }
├─ Compare old email vs new email
├─ If email changed:
│   ├─ Reset: emailVerified = false, emailVerifiedAt = null
│   ├─ Deactivate existing suppressions for old email (set isActive = false)
│   ├─ Trigger Email Validation Workflow for new email
│   └─ workflow_execution_logs: triggerSource = "email_changed"
└─ If email unchanged: no validation action
```

---

## 8. Automated Policy Enforcement Rules

| Validation Result | Contact Update | Suppression Action | Scope | Expiry | Campaign Eligible? |
|-------------------|---------------|-------------------|-------|--------|-------------------|
| **valid** | `emailVerified = true`, `emailVerifiedAt = NOW()` | None | — | — | Yes (if ConsentCompliant) |
| **invalid** | `emailVerified = false` | Create: reason = `bounced` | global | Permanent (null) | No |
| **disposable** | `emailVerified = false` | Create: reason = `disposable` | global | Permanent (null) | No |
| **catchall** | `emailVerified = false` | Create: reason = `internal` | global | 30 days | Pending (auto-re-validate on expiry) |
| **unknown** | `emailVerified = false` | Create: reason = `internal` | global | 14 days | Pending (auto-re-validate on expiry) |

### Role-Based Email Handling

| Pattern Match | Action | Suppression? | Notes |
|---------------|--------|-------------|-------|
| Role-based email detected (`^info@`, `^admin@`, etc.) | Flag in `subResult` + proceed with validation | Not suppressed, but `severity = "warning"` | Admins notified via audit log |
| Role-based + `severity = "block"` | Skip validation, treat as invalid | Yes: reason = `internal`, scope = `global` | Admin-configurable per pattern |

---

## 9. Competency Questions This Story Must Satisfy

From the OWL ontology's competency question set:

| CQ # | Question | How This Story Answers It |
|------|----------|--------------------------|
| **CQ #2** | "Which contacts can we legally email in the EU?" | Requires: `ConsentCompliant = true` AND `jurisdictionCode = GDPR_EU` AND `email validation result = valid` (not on suppression list). This story ensures the **email validation** component is populated |
| **CQ #10** | "Which contacts were ingested but couldn't be linked to an account?" | Related: contacts where `account_id` is null. These contacts should still undergo email validation even if account linking fails |
| **New CQ** | "What is the validation coverage rate for this tenant?" | Count of contacts with at least one validation result / total contacts: `SELECT COUNT(DISTINCT vr.contact_id)::float / COUNT(DISTINCT c.id) FROM contacts c LEFT JOIN validation_results vr ON c.id = vr.contact_id WHERE c.tenant_id = :tenantId` |
| **New CQ** | "How many contacts are currently suppressed and why?" | `SELECT suppression_reason, COUNT(*) FROM suppression_lists WHERE tenant_id = :tenantId AND is_active = true GROUP BY suppression_reason` |

---

## 10. OWL Ontology Extensions

### 10.1 New OWL Classes

| CRM Table | OWL Class | Namespace | Parent Class |
|-----------|-----------|-----------|-------------|
| validation_results | crm:ValidationResult | crm: | crm:DataManagement |
| suppression_lists | crm:SuppressionEntry | crm: | crm:DataManagement |
| workflow_execution_logs | crm:WorkflowExecutionLog | crm: | crm:AIAgentEntity |
| sys_disposable_domains | crm:DisposableDomain | crm: | crm:SystemReference |
| sys_role_based_patterns | crm:RoleBasedPattern | crm: | crm:SystemReference |

### 10.2 New Object Properties

| Property | Domain → Range | SQL FK | Purpose |
|----------|---------------|--------|---------|
| crm:hasValidationResult | crm:Person → crm:ValidationResult | validation_results.contact_id → contacts.id | Links contact to their email validation results |
| crm:suppressedBy | crm:Person → crm:SuppressionEntry | suppression_lists.contact_id → contacts.id | Links contact to their suppression entries |
| crm:executedByWorkflow | crm:WorkflowExecutionLog → crm:AgentWorkflow | workflow_execution_logs.workflow_id → agent_workflows.id | Links execution log to workflow definition |
| crm:hasWorkflowExecution | crm:AgentWorkflow → crm:WorkflowExecutionLog | workflow_execution_logs.workflow_id → agent_workflows.id | Inverse: workflow to its execution history |
| crm:scopedToCampaign | crm:SuppressionEntry → crm:Campaign | suppression_lists.campaign_id → campaigns.id | Campaign-scoped suppression |
| crm:scopedToBrand | crm:SuppressionEntry → crm:Brand | suppression_lists.brand_id → sys_brands.id | Brand-scoped suppression |

### 10.3 New Data Properties

| Property | Domain | XSD Type | SQL Column |
|----------|--------|----------|------------|
| crm:validationResult | crm:ValidationResult | xsd:string | validation_results.result |
| crm:validationSubResult | crm:ValidationResult | xsd:string | validation_results.sub_result |
| crm:validationSource | crm:ValidationResult | xsd:string | validation_results.validation_source |
| crm:validatedAt | crm:ValidationResult | xsd:dateTime | validation_results.validated_at |
| crm:suppressionReason | crm:SuppressionEntry | xsd:string | suppression_lists.suppression_reason |
| crm:suppressionScope | crm:SuppressionEntry | xsd:string | suppression_lists.suppression_scope |
| crm:suppressedAt | crm:SuppressionEntry | xsd:dateTime | suppression_lists.suppressed_at |
| crm:expiresAt | crm:SuppressionEntry | xsd:dateTime | suppression_lists.expires_at |
| crm:isActiveSuppression | crm:SuppressionEntry | xsd:boolean | suppression_lists.is_active |
| crm:workflowExecutionStatus | crm:WorkflowExecutionLog | xsd:string | workflow_execution_logs.status |
| crm:triggerType | crm:WorkflowExecutionLog | xsd:string | workflow_execution_logs.trigger_type |
| crm:triggerSource | crm:WorkflowExecutionLog | xsd:string | workflow_execution_logs.trigger_source |
| crm:executionDurationMs | crm:WorkflowExecutionLog | xsd:integer | workflow_execution_logs.execution_duration_ms |
| crm:patternSeverity | crm:RoleBasedPattern | xsd:string | sys_role_based_patterns.severity |
| crm:domainName | crm:DisposableDomain | xsd:string | sys_disposable_domains.domain |

### 10.4 Logical Definitions

**ConsentCompliant** (referenced by this story):
```
EquivalentClasses(
  ConsentCompliant,
  Contact AND (hasConsent SOME (ConsentRecord AND (consentGiven value true) AND (consentExpiry SOME xsd:dateTime[> NOW])))
)
```
SQL equivalent:
```sql
SELECT c.* FROM contacts c
WHERE c.tenant_id = :tenantId
  AND EXISTS (
    SELECT 1 FROM consent_records cr
    WHERE cr.contact_id = c.id
      AND cr.consent_status = 'opted_in'
      AND (cr.consent_expires_at IS NULL OR cr.consent_expires_at > NOW())
  );
```
A contact with at least one active, non-expired consent record. Must be satisfied in addition to email validation before campaign enrollment.

---

**SuppressedContact**:
```
EquivalentClasses(
  SuppressedContact,
  Contact AND (suppressedBy SOME SuppressionEntry)
)
```
SQL equivalent:
```sql
SELECT c.* FROM contacts c
WHERE c.tenant_id = :tenantId
  AND EXISTS (
    SELECT 1 FROM suppression_lists sl
    WHERE sl.contact_id = c.id
      AND sl.is_active = true
      AND (sl.expires_at IS NULL OR sl.expires_at > NOW())
  );
```
A contact on any active suppression list. Invalid/disposable emails trigger automatic creation of this classification.

---

**CampaignEligibleContact** (composite definition):
```
EquivalentClasses(
  CampaignEligibleContact,
  Contact AND (emailVerified value true) AND NOT SuppressedContact AND ConsentCompliant
)
```
SQL equivalent:
```sql
SELECT c.* FROM contacts c
WHERE c.tenant_id = :tenantId
  AND c.email_verified = true
  AND NOT EXISTS (
    SELECT 1 FROM suppression_lists sl
    WHERE sl.contact_id = c.id
      AND sl.is_active = true
      AND (sl.expires_at IS NULL OR sl.expires_at > NOW())
  )
  AND EXISTS (
    SELECT 1 FROM consent_records cr
    WHERE cr.contact_id = c.id
      AND cr.consent_status = 'opted_in'
      AND (cr.consent_expires_at IS NULL OR cr.consent_expires_at > NOW())
  );
```
The full campaign enrollment eligibility check — email verified + not suppressed + consent granted.

---

**DataQualityCompliant** (referenced from vector-store-embedding-refresh story):
```
EquivalentClasses(
  DataQualityCompliant,
  owl:Thing AND (hasDataQualityRule SOME (DataQualityRule AND (lastRunResult value "passed") AND (lastRunAt SOME xsd:dateTime[> NOW - cadenceInterval])))
)
```
SQL equivalent (for contacts):
```sql
SELECT c.* FROM contacts c
WHERE c.tenant_id = :tenantId
  AND NOT EXISTS (
    SELECT 1 FROM data_quality_rules dqr
    WHERE dqr.target_entity_type = 'contact'
      AND dqr.tenant_id = c.tenant_id
      AND dqr.is_enabled = true
      AND (
        dqr.last_run_result IS NULL
        OR dqr.last_run_result = 'failed'
        OR dqr.last_run_at < NOW() - (dqr.cadence || ' hours')::INTERVAL
      )
  );
```
This story's validation rule must update `lastRunResult` to "passed" for contacts with valid emails.

---

### 10.5 OWL Keys

| Class | Key Properties | SQL Equivalent |
|-------|---------------|----------------|
| Contact | `HasKey(Contact email)` | `contacts.email` — UNIQUE per tenant context |
| ValidationResult | `HasKey(ValidationResult contactId validatedAt)` | Composite: `(contact_id, validated_at)` |
| SuppressionEntry | `HasKey(SuppressionEntry contactId suppressionScope campaignId)` | Composite: `(contact_id, suppression_scope, campaign_id)` |
| DisposableDomain | `HasKey(DisposableDomain domainName)` | `sys_disposable_domains.domain` — UNIQUE |
| RoleBasedPattern | `HasKey(RoleBasedPattern pattern)` | `sys_role_based_patterns.pattern` — UNIQUE |

### 10.6 Disjointness

```
DisjointClasses(SuppressedContact, CampaignEligibleContact)
```
A contact cannot be both suppressed and campaign-eligible simultaneously.

---

## 11. Agent Workflow Specification

| Property | Value |
|----------|-------|
| `agentName` | Email Validation Workflow |
| `agentType` | IngestionAgent |
| `triggerType` | event |
| `triggerConfigJson` | `{"events": ["contact_created", "contact_imported", "email_changed"], "entity": "Contact"}` |
| `inputSchemaJson` | `{"type": "object", "properties": {"email": {"type": "string"}, "contactId": {"type": "string"}, "tenantId": {"type": "string"}}, "required": ["email", "contactId", "tenantId"]}` |
| `outputSchemaJson` | `{"type": "object", "properties": {"result": {"type": "string", "enum": ["valid", "invalid", "catchall", "unknown", "disposable"]}, "suppressionCreated": {"type": "boolean"}, "emailVerifiedUpdated": {"type": "boolean"}}}` |
| `operatesOnEntities` | Contact |
| `llmModel` | null (rules-based, no LLM required) |
| `isActive` | true |

---

## 12. ETL Contact Ingestion Integration

This story integrates with the existing ETL Contact Ingestion pattern (Phase 2):

```
1. Contacts ingested from source system
2. associatedcompanyid resolved via etl_token_map → internal account FK
3. email field undergoes transform (lowercase normalization) via sys_schema_field_map
4. Contact upserted into contacts table
5. ──► NEW: On create/import event → Email Validation Workflow triggers
6. ──► NEW: Validation result written to validation_results
7. ──► NEW: contacts.email_verified and email_verified_at updated
8. ──► NEW: If invalid/disposable → auto-add to suppression_lists (global scope)
9. Contact ready for downstream processing (scoring, segmentation, campaign enrollment)
```

**Note**: Steps 5-8 are non-blocking — the contact is inserted first, then validated asynchronously. This ensures the ingestion pipeline is not slowed by external API calls.

---

## 13. Implementation Checklist

> Following `tasks/agent.md` principles: Plan first, verify plan, track progress, explain changes, document results.

### Phase 1 — Schema & Seed Data
- [ ] Add `validationResults` table to `shared/schema.ts` (Tier 3 section, after `qualificationSlabs`)
- [ ] Add `suppressionLists` table to `shared/schema.ts` (Tier 3 section)
- [ ] Add `workflowExecutionLogs` table to `shared/schema.ts` (Tier 3 section)
- [ ] Add `sysDisposableDomains` table to `shared/schema.ts` (Tier 1 section, after `sysEventTypes`)
- [ ] Add `sysRoleBasedPatterns` table to `shared/schema.ts` (Tier 1 section)
- [ ] Create insert schemas: `insertValidationResultSchema`, `insertSuppressionEntrySchema`, `insertWorkflowExecutionLogSchema`, `insertSysDisposableDomainSchema`, `insertSysRoleBasedPatternSchema`
- [ ] Create types: `InsertValidationResult`, `ValidationResult`, `InsertSuppressionEntry`, `SuppressionEntry`, `InsertWorkflowExecutionLog`, `WorkflowExecutionLog`, `InsertSysDisposableDomain`, `SysDisposableDomain`, `InsertSysRoleBasedPattern`, `SysRoleBasedPattern`
- [ ] Add seed data for `sys_disposable_domains` (8+ known domains)
- [ ] Add seed data for `sys_role_based_patterns` (10+ regex patterns)
- [ ] Run `npm run db:push` to sync schema
- [ ] **Verify**: All 5 new tables created in PostgreSQL

### Phase 2 — Storage Layer
- [ ] Add validation result methods to `IStorage` interface
- [ ] Add suppression list methods to `IStorage` interface (including `isContactSuppressed`)
- [ ] Add workflow execution log methods to `IStorage` interface
- [ ] Add system reference data methods (`getDisposableDomains`, `isDisposableDomain`, `getRoleBasedPatterns`, `isRoleBasedEmail`)
- [ ] Implement all methods in `DatabaseStorage` class
- [ ] **Verify**: Unit-test each storage method against PostgreSQL

### Phase 3 — API Routes
- [ ] Add `GET /api/validation-results` with contact filter
- [ ] Add `GET /api/validation-results/:id`
- [ ] Add `POST /api/validation-results` for manual recording
- [ ] Add `POST /api/validation-results/trigger` for manual trigger
- [ ] Add `GET /api/suppression-lists` with reason/scope/active filters
- [ ] Add `POST /api/suppression-lists` for manual suppression
- [ ] Add `PATCH /api/suppression-lists/:id` for update
- [ ] Add `DELETE /api/suppression-lists/:id` for removal
- [ ] Add `GET /api/suppression-lists/check/:contactId` for eligibility check
- [ ] Add `GET /api/workflow-execution-logs` with filters
- [ ] Add `GET /api/workflow-execution-logs/:id`
- [ ] Enhance `POST /api/contacts` with validation trigger detection
- [ ] Enhance `PATCH /api/contacts/:id` with email change → re-validation trigger
- [ ] Enhance `POST /api/campaigns/:campaignId/recipients` with suppression check (return 403 if suppressed)
- [ ] **Verify**: Test each endpoint for 200/201/401/403 responses

### Phase 4 — Validation Logic
- [ ] Implement pre-validation checks (disposable domain check, role-based pattern check)
- [ ] Implement validation result processing (map API response → policy enforcement actions)
- [ ] Implement suppression creation based on validation outcome
- [ ] Implement `emailVerified` / `emailVerifiedAt` update flow
- [ ] Implement email change detection in contact update (compare old vs new email)
- [ ] Implement temporary suppression expiry logic (`deactivateExpiredSuppressions()`)
- [ ] **Verify**: End-to-end flow: create contact → validation → suppression → campaign enrollment blocked

### Phase 5 — Integration & Audit
- [ ] Log all validation actions to `audit_log` via existing `createAuditLog()` method
- [ ] Create workflow execution log entries for each validation run
- [ ] Create `agent_actions` entries for each validation action
- [ ] Wire validation trigger into `POST /api/analytics/recompute` with `?include=validation_coverage`
- [ ] **Verify**: Audit trail complete for validation operations

### Post-Implementation
- [ ] Update `tasks/user-stories.md` with new table count (43 → 48)
- [ ] Update `replit.md` with new tables and endpoints
- [ ] Update `API_DOCS.md` with new endpoints
- [ ] Verify zero TypeScript errors across all files

---

## 14. File Impact Summary

| File | Changes |
|------|---------|
| `shared/schema.ts` | +5 new tables (validationResults, suppressionLists, workflowExecutionLogs, sysDisposableDomains, sysRoleBasedPatterns), +5 insert schemas, +10 types |
| `server/storage.ts` | +20 new methods in IStorage interface, +20 implementations in DatabaseStorage |
| `server/routes.ts` | +11 new endpoints, +3 enhanced existing endpoints |
| `server/seed.ts` | +2 seed data blocks (disposable domains, role-based patterns) |
| `tasks/user-stories.md` | Update tier counts, add new tables to Section 5 |
| `replit.md` | Update table counts, add new API routes |
| `API_DOCS.md` | Document all new endpoints |

---

## 15. Cross-Reference Index

### Tables Referenced in This User Story → Codebase Location

| Table | Schema Line | Tier | Role in Story |
|-------|-------------|------|---------------|
| contacts | 189 | 2 | Core entity validated |
| accounts | 157 | 2 | Parent account for domain check |
| campaigns | 378 | 3 | Campaign enrollment gating |
| campaign_recipients | 415 | 3 | Enrollment table — suppression check |
| engagement_events | 312 | 2 | Downstream bounce correlation |
| consent_records | 290 | 2 | Consent check for campaign eligibility |
| agent_workflows | 660 | 3 | Defines Email Validation Workflow |
| agent_actions | 685 | 3 | Logs validation actions |
| audit_log | 849 | 4 | Compliance audit trail |
| cache_lead_scores | 913 | 5 | Exclude invalid contacts from scoring |
| cache_campaign_metrics | 927 | 5 | Bounce metric correlation |
| qualification_slabs | 708 | 3 | Exclude invalid from auto-promotion |
| sys_channels | 68 | 1 | Email channel reference |
| sys_compliance_jurisdictions | 77 | 1 | Jurisdiction-specific rules |
| sys_lifecycle_stages | 87 | 1 | Lifecycle gating for invalid contacts |
| sys_event_types | 108 | 1 | email_bounce event type |
| **validation_results** | NEW | 3 | Stores validation API responses |
| **suppression_lists** | NEW | 3 | Manages contact suppression |
| **workflow_execution_logs** | NEW | 3 | Workflow execution audit |
| **sys_disposable_domains** | NEW | 1 | Disposable domain reference |
| **sys_role_based_patterns** | NEW | 1 | Role-based email patterns |

### Storage Methods → IStorage Interface

| Method | New/Existing | Section |
|--------|-------------|---------|
| `createContact` | Existing (line 212) | Trigger point |
| `updateContact` | Existing (line 226) | Sets emailVerified |
| `getContact` | Existing (line 216) | Fetch for validation |
| `createEngagementEvent` | Existing (line 272) | Bounce correlation |
| `createCampaignRecipient` | Existing (line 316) | Suppression check before enrollment |
| `createAuditLog` | Existing (line 451) | Validation audit |
| `createValidationResult` | **New** | Section 6.1 |
| `getValidationResultsByContact` | **New** | Section 6.1 |
| `getLatestValidationResult` | **New** | Section 6.1 |
| `createSuppressionEntry` | **New** | Section 6.1 |
| `isContactSuppressed` | **New** | Section 6.1 |
| `updateSuppressionEntry` | **New** | Section 6.1 |
| `deleteSuppressionEntry` | **New** | Section 6.1 |
| `deactivateExpiredSuppressions` | **New** | Section 6.1 |
| `createWorkflowExecutionLog` | **New** | Section 6.1 |
| `getDisposableDomains` | **New** | Section 6.1 |
| `isDisposableDomain` | **New** | Section 6.1 |
| `getRoleBasedPatterns` | **New** | Section 6.1 |
| `isRoleBasedEmail` | **New** | Section 6.1 |

### API Endpoints → Route File

| Endpoint | New/Existing | Enhancement |
|----------|-------------|-------------|
| `GET /api/validation-results` | **New** | Section 5.1 |
| `GET /api/validation-results/:id` | **New** | Section 5.1 |
| `POST /api/validation-results` | **New** | Section 5.1 |
| `POST /api/validation-results/trigger` | **New** | Section 5.1 |
| `GET /api/suppression-lists` | **New** | Section 5.2 |
| `POST /api/suppression-lists` | **New** | Section 5.2 |
| `PATCH /api/suppression-lists/:id` | **New** | Section 5.2 |
| `DELETE /api/suppression-lists/:id` | **New** | Section 5.2 |
| `GET /api/suppression-lists/check/:contactId` | **New** | Section 5.2 |
| `GET /api/workflow-execution-logs` | **New** | Section 5.3 |
| `GET /api/workflow-execution-logs/:id` | **New** | Section 5.3 |
| `POST /api/contacts` | Enhanced | Trigger validation |
| `PATCH /api/contacts/:id` | Enhanced | Re-trigger on email change |
| `POST /api/campaigns/:campaignId/recipients` | Enhanced | Suppression check |
