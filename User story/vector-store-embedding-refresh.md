# User Story: Vector Store Embeddings Updated When Contact Data Changes

> **Cross-referenced against**: `tasks/agent.md` (agent orchestration rules), `tasks/user-stories.md` (master codebase reference)
>
> This document maps every element of the user story to the existing codebase — what exists, what's new, what needs to change — covering tables, schemas, APIs, calculations, ontology, and implementation sequence.

---

## 1. User Story Summary

**Title**: As a user, I want Vector Store embeddings updated when contact data changes so that vector search stays current with enrichment

**Module**: Data Quality
**Initiative**: Marketing Automation
**Funnel Stage**: Top
**Criticality**: Core
**Intelligence Level**: Simple/Cron/Rules-Based
**Status**: Provided to Replit

**Core Mechanism**:
- Trigger the Workflow Engine embedding refresh workflow when contact enrichment updates critical fields (`job_title`, `company`, `seniority`)
- Debounced to prevent excessive embedding regeneration (default 5000ms)
- Maintains vector freshness in the Vector Store for accurate semantic retrieval in AI Engine personalization
- Monitors agent health and data quality compliance

**User Functions**:
- Monitor embedding refresh queue
- Review embedding staleness metrics
- Configure refresh trigger rules
- Validate embedding-data consistency

**Critical Fields That Trigger Refresh**:
- `job_title` — Role changes affect personalization targeting
- `company` — Company changes affect account-level embeddings
- `seniority` — Seniority changes affect scoring and prioritization

---

## 2. Codebase Gap Analysis

### 2.1 What Already Exists (Reuse These)

All line numbers verified against the live codebase.

#### Existing Tables in `shared/schema.ts`

| Existing Table | Line | Columns Relevant to This Story | How It's Used |
|---------------|------|-------------------------------|---------------|
| **contacts** | 189 | `firstName` (varchar 150), `lastName` (varchar 150), `email` (varchar 320), `jobTitle` (varchar 200), `linkedinUrl` (text), `emailVerified` (boolean), `accountId` (FK → accounts), `lastContactedAt` (timestamp tz), `updatedAt` (timestamp tz) | **Source entity** whose field changes trigger embedding refresh. `jobTitle` already exists (line 200). `updatedAt` is the trigger timestamp for change detection. **`company`** maps to `accounts.accountName` via `contacts.accountId` FK — NOT a contacts column. Trigger detects `accountId` changes on contacts OR `accountName` changes on the linked accounts table. **`seniority`** does NOT exist yet — must be added (see Section 4.1) |
| **accounts** | 157 | `accountName` (varchar 300), `domain` (varchar 255), `industry` (varchar 200), `accountStatus` (varchar 30) | Parent entity for contacts via `contacts.accountId`. Account-level embedding propagation: when a contact's parent account changes, embeddings for all contacts in that account may need refresh |
| **engagement_events** | 312 | `contactId`, `accountId`, `eventTypeId`, `channelId`, `metadataJson` (jsonb), `scorePoints`, `occurredAt` | Engagement signals that may co-trigger embedding refresh alongside field changes. Events can indicate behavioral changes that complement field changes |
| **agent_workflows** | 660 | `agentName` (varchar 200), `agentType` (varchar 40), `triggerType` (varchar 20), `triggerConfigJson` (jsonb), `inputSchemaJson` (jsonb), `outputSchemaJson` (jsonb), `operatesOnEntities` (varchar 500), `llmModel` (varchar 60), `maxTokenBudget` (integer), `timeoutSeconds` (integer, default 300), `retryPolicy` (varchar 20, default "exponential"), `isActive` (boolean, default true) | **Already matches OWL AgentWorkflow class almost perfectly**. `agentType` can store "enrichment_agent" or "scoring_agent". `triggerType` stores "field_change", "schedule", or "threshold". `triggerConfigJson` stores the trigger condition JSON. Missing: no `agentVersion` in user story OWL (but exists in schema — bonus) |
| **agent_actions** | 685 | `workflowId` (FK → agent_workflows), `actionName` (varchar 200), `actionType` (varchar 30), `targetEntityType` (varchar 40), `targetEntityId` (varchar 36), `inputJson` (jsonb), `outputJson` (jsonb), `status` (varchar 20), `startedAt` (timestamp tz), `completedAt` (timestamp tz), `errorMessage` (text), `tokenUsage` (integer, default 0), `costUsd` (decimal 8,4) | **Already matches OWL AgentAction class exactly**. `status` values map to the status model: queued → running → completed / failed / retrying. `tokenUsage` and `costUsd` track execution costs |
| **content_assets** | 511 | `assetName`, `assetType`, `bodyHtml`, `subjectLine` | Content assets that may have vector embeddings (ContentAsset is in the `hasVectorEmbedding` domain) |
| **tenant_pmf_matrix** | 457 | `personaId`, `productId`, `fitScore`, `evidenceJson` | PMF matrix is in the `hasVectorEmbedding` domain — PMF data can have vector representations |
| **cache_lead_scores** | 913 | `contactId`, `totalScore`, `scoreBreakdownJson`, `lastComputedAt` | Downstream from embedding refresh — ScoringAgent may re-score contacts after embedding refresh |
| **audit_log** | 849 | `userId`, `action`, `entityType`, `entityId`, `beforeJson`, `afterJson` | Audit trail for embedding refresh operations |

#### Existing API Endpoints in `server/routes.ts`

| Endpoint | Line | Middleware | Relevance to This Story |
|----------|------|-----------|------------------------|
| `PATCH /api/contacts/:id` | 313 | `isAuthenticated, resolveCrmUser` | **Primary trigger point** — when a contact is updated, this endpoint receives the field changes. Must detect critical field changes (job_title, seniority) and enqueue embedding refresh |
| `GET /api/contacts` | 263 | `isAuthenticated, resolveCrmUser` | List contacts — can be extended to show embedding staleness indicator |
| `GET /api/contacts/:id` | 300 | `isAuthenticated, resolveCrmUser` | Get contact details — can include embedding freshness status |
| `POST /api/contacts` | 287 | `isAuthenticated, resolveCrmUser` | New contact creation — triggers initial embedding generation |
| `POST /api/engagement-events` | 450 | `isAuthenticated, resolveCrmUser` | Engagement events that may co-trigger embedding refresh |
| `GET /api/analytics/lead-scores` | 983 | `isAuthenticated, resolveCrmUser` | Lead scores downstream from embedding-driven scoring |
| `POST /api/analytics/recompute` | 1018 | `isAuthenticated, resolveCrmUser` | Manual recompute trigger — can be extended to include embedding refresh |
| `POST /api/audit-logs` | 967 | `isAuthenticated, resolveCrmUser` | Audit trail for embedding operations |

#### Existing Storage Methods in `server/storage.ts`

| Method | Line (Interface) | Line (Implementation) | Usage in This Story |
|--------|------------------|-----------------------|--------------------|
| `updateContact(id, data)` | 62 | 226 | **Critical** — must detect which fields changed and enqueue embedding refresh if critical fields are among them |
| `createContact(data)` | 58 | 212 | Triggers initial embedding generation for new contacts |
| `getContact(id)` | 59 | 216 | Fetch contact data to generate embedding source text |
| `listContacts(tenantId)` | 60 | 220 | Batch embedding operations for all contacts in a tenant |
| `createEngagementEvent(data)` | 79 | 272 | Co-trigger for embedding refresh |
| `createAuditLog(data)` | 142 | 451 | Audit embedding operations |
| `getLeadScores(tenantId)` | 146 | 463 | Downstream scoring after embedding refresh |

#### Existing Computation Logic in `server/cache.ts`

| Function | Line | Relevance |
|----------|------|-----------|
| `computeLeadScores(tenantId)` | 20 | **Downstream** — ScoringAgent may call this after embedding refresh to re-score contacts based on updated embeddings |
| `computeCampaignMetrics(tenantId)` | 95 | Indirect — campaign targeting may use embeddings for personalization |
| `computePipelineForecast(tenantId)` | 155 | Indirect — forecast accuracy may improve with fresher embeddings |

### 2.2 What's New (Must Be Built)

The user story introduces **7 new tables**, **1 existing table modification**, and a trigger/debounce system:

#### New Tables

| New Table | Tier | OWL Class | Purpose |
|----------|------|-----------|---------|
| `vector_knowledge_base` | Tier 1 (System Core) | `VectorStore` | Vector DB registry — stores configuration for vector stores (provider, index, dimensions, distance metric). System-level, shared across tenants |
| `platform_configuration` | Tier 1 (System Core) | — | Platform-wide configuration key-value store. Stores settings like `embedding_refresh_debounce_ms`, `embedding_freshness_max_days` |
| `vector_embeddings` | Tier 3 (Variable) | `VectorEmbedding` | Individual embedding records linked to source entities. Tracks staleness, model used, last refresh time |
| `agent_triggers` | Tier 3 (Variable) | `AgentTrigger` | Trigger definitions for agent workflows — what fires the agent (field change, schedule, threshold). Tracks fire count and last fired timestamp |
| `enrichment_queue` | Tier 3 (Variable) | — | Queue for embedding refresh jobs. Supports debounce via `debounce_key`, priority ordering, and scheduled processing |
| `personalization_cache` | Tier 3 (Variable) | — | Cached personalization data for contacts/accounts. Invalidated when embeddings are refreshed |
| `data_quality_rules` | Tier 3 (Variable) | `DataQualityRule` | Validation rules that enforce data integrity and freshness constraints. Tracks last run result and records affected |

#### Existing Table Modification

| Modified Element | Change | Reason |
|-----------------|--------|--------|
| `contacts` table (line 189) | Add column: `seniority` (varchar 50, nullable) | **Critical field** — changes trigger embedding refresh. Currently missing from schema. The user story explicitly lists `seniority` as a trigger field |

**Note on `company` field**: The user story lists `company` as a critical trigger field. In the current schema, this maps to `accounts.accountName` via the `contacts.accountId` FK relationship. Rather than duplicating company name on the contacts table, the trigger should detect when a contact's `accountId` changes (which changes their company context) or when the linked `accounts.accountName` changes.

### 2.3 Existing Tables That Map to User Story Tables

Several tables mentioned in the user story already exist in the codebase under different names or as part of existing tables:

| User Story Table | Existing Codebase Equivalent | Notes |
|-----------------|-----------------------------|----|
| `contacts` | `contacts` (line 189) | Already exists. Needs `seniority` column added |
| `workflow_execution_logs` | `agent_actions` (line 685) | Agent actions already capture workflow name, action, status, tokens, cost, errors. No separate `workflow_execution_logs` table needed — `agent_actions` serves this purpose |
| `etl_token_map` | — | Defined in Email Delivery user story. Not directly needed for this story but referenced in OWL as `SourceTokenMapping` |
| `etl_ingestion_jobs` | — | Defined in Email Delivery user story. Not directly needed for this story but referenced in OWL as `IngestionJob` |

### 2.4 Tier Impact Summary

| Tier | Current Count | New Tables | Modified Tables | Updated Count |
|------|--------------|------------|----------------|---------------|
| Tier 1: System Core | 8 | +2 (vector_knowledge_base, platform_configuration) | 0 | 10 |
| Tier 2: Tenant Core | 6 | 0 | 1 (contacts: add seniority column) | 6 |
| Tier 3: Variable | 20 | +5 (vector_embeddings, agent_triggers, enrichment_queue, personalization_cache, data_quality_rules) | 0 | 25 |
| Tier 4: Auth & Access | 6 | 0 | 0 | 6 |
| Tier 5: Cache | 3 | 0 | 0 | 3 |
| **Total** | **43** | **+7** | **1 modified** | **50** |

**Note**: If the Referral Source user story (+4 tables) and this story (+7 tables) are both implemented, total rises to 43 + 4 + 7 = **54 tables**. However, if `etl_token_map` and `etl_ingestion_jobs` from the Email Delivery user story are already counted, adjust accordingly.

---

## 3. New Table Schemas (Mapped to Codebase Conventions)

All new tables follow codebase conventions from `shared/schema.ts`:
- `varchar(36)` with `gen_random_uuid()` for primary keys
- `tenant_id` FK on every tenant-scoped table (Tier 2+)
- `timestamp("...", { withTimezone: true })` for all timestamps
- `jsonb` for flexible JSON storage
- Indexes on frequently queried columns

### 3.1 `vector_knowledge_base` (Tier 1 — System Core)

Vector DB registry — system-level, **no tenant_id** (shared infrastructure). Maps to OWL class `VectorStore`.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Store ID |
| store_name | varchar(255) | NOT NULL, UNIQUE | Human-readable name (e.g., "contact-embeddings", "content-embeddings") |
| provider | varchar(100) | NOT NULL | Vector DB provider (pinecone, weaviate, qdrant, pgvector) |
| index_name | varchar(255) | NOT NULL | Index identifier within the provider |
| dimensions | integer | NOT NULL | Embedding dimension count (1536, 3072, etc.) |
| distance_metric | varchar(50) | NOT NULL, default "cosine" | Similarity metric: cosine, euclidean, dot_product |
| total_embeddings | integer | default 0 | Current count of stored embeddings |
| last_synced_at | timestamp(tz) | nullable | Last sync timestamp |
| created_at | timestamp(tz) | NOT NULL, default now | Created |

**Indexes**: store_name (unique), provider

### 3.2 `platform_configuration` (Tier 1 — System Core)

Platform-wide configuration. **No tenant_id** — global settings.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Config ID |
| config_key | varchar(255) | NOT NULL, UNIQUE | Configuration key (e.g., `embedding_refresh_debounce_ms`, `embedding_freshness_max_days`) |
| config_value | jsonb | NOT NULL | Configuration value (JSON for flexibility) |
| description | text | nullable | Human-readable description of the config |
| updated_at | timestamp(tz) | NOT NULL, default now | Last modification time |

**Indexes**: config_key (unique)

**Initial Configuration Entries**:
| Key | Default Value | Description |
|-----|--------------|-------------|
| `embedding_refresh_debounce_ms` | `5000` | Debounce window for embedding refresh triggers |
| `embedding_freshness_max_days` | `30` | Max days before an embedding is considered stale even if not explicitly invalidated |
| `embedding_batch_size` | `50` | Max contacts per embedding refresh batch |
| `embedding_max_concurrent` | `10` | Max concurrent embedding refresh batches |

### 3.3 `vector_embeddings` (Tier 3 — Variable)

Individual embedding records linked to source entities. Maps to OWL class `VectorEmbedding`.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Embedding ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| vector_store_id | varchar(36) | NOT NULL, FK → vector_knowledge_base | Which vector store this embedding belongs to (maps OWL: `storedInVectorStore`, Functional) |
| source_entity_type | varchar(50) | NOT NULL | Entity type: "contact", "account", "content_asset", "pmf_matrix" |
| source_entity_id | varchar(36) | NOT NULL | ID of the source entity |
| embedding_model | varchar(100) | NOT NULL | Model used (e.g., "text-embedding-3-large", "text-embedding-3-small") |
| embedding_dimension | integer | NOT NULL | Dimension of the embedding vector |
| source_text | text | nullable | Original text that was embedded (for debugging/audit) |
| is_stale | boolean | default false | Whether the embedding is out of date (maps OWL: `StaleEmbedding` logical definition) |
| last_refreshed_at | timestamp(tz) | nullable | When the embedding was last regenerated (maps OWL: `FreshEmbedding` check) |
| created_at | timestamp(tz) | NOT NULL, default now | When the embedding was first created |

**Indexes**: tenant_id, vector_store_id, (source_entity_type + source_entity_id) composite, is_stale, last_refreshed_at

**Uniqueness**: Composite unique on (tenant_id, source_entity_type, source_entity_id) — each entity has exactly one embedding per tenant.

### 3.4 `agent_triggers` (Tier 3 — Variable)

Trigger definitions for agent workflows. Maps to OWL class `AgentTrigger`.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Trigger ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| workflow_id | varchar(36) | NOT NULL, FK → agent_workflows | Which agent workflow this trigger fires |
| trigger_name | varchar(200) | NOT NULL | Human-readable trigger name |
| trigger_source | varchar(100) | NOT NULL | Origin system: enrichment_pipeline, cron, user_action, webhook |
| trigger_condition | text | NOT NULL | Condition expression (e.g., "contacts.job_title OR contacts.seniority CHANGED") |
| debounce_ms | integer | default 5000 | Debounce window in milliseconds |
| batch_size | integer | default 50 | Max entities per trigger batch |
| max_concurrent | integer | default 10 | Max concurrent executions |
| last_fired_at | timestamp(tz) | nullable | Last trigger activation timestamp |
| fire_count | integer | default 0 | Total times trigger has fired |
| is_enabled | boolean | default true | Whether the trigger is active |
| created_at | timestamp(tz) | NOT NULL, default now | Created |

**Indexes**: tenant_id, workflow_id, trigger_source, is_enabled

### 3.5 `enrichment_queue` (Tier 3 — Variable)

Queue for embedding refresh and data enrichment jobs. Supports debounce, priority, and scheduling.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Queue entry ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| entity_type | varchar(50) | NOT NULL | Entity type to process: "contact", "account" |
| entity_id | varchar(36) | NOT NULL | Entity ID to process |
| enrichment_type | varchar(100) | NOT NULL | Type: embedding_refresh, data_append, full_enrichment |
| priority | integer | default 5 | Processing priority (1 = highest, 10 = lowest) |
| status | varchar(50) | NOT NULL, default "pending" | Queue status: pending, processing, completed, failed, debounced |
| debounce_key | varchar(255) | nullable | Debounce identifier: `embedding_refresh:{contact_id}`. Prevents duplicate requests within debounce window |
| scheduled_at | timestamp(tz) | nullable | When to process (supports debounce delay). If null, process immediately |
| error_message | text | nullable | Error details if failed |
| attempts | integer | default 0 | Number of processing attempts |
| created_at | timestamp(tz) | NOT NULL, default now | Queue entry creation |
| completed_at | timestamp(tz) | nullable | When processing completed |

**Indexes**: tenant_id, status, priority, debounce_key, scheduled_at, (entity_type + entity_id) composite

### 3.6 `personalization_cache` (Tier 3 — Variable)

Cached personalization data. Invalidated when embeddings are refreshed.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Cache entry ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| entity_type | varchar(50) | NOT NULL | Entity type: "contact", "account" |
| entity_id | varchar(36) | NOT NULL | Reference to source entity |
| cache_key | varchar(255) | NOT NULL | Cache lookup key (e.g., "email_personalization", "content_recommendation") |
| cached_value | jsonb | nullable | Cached personalization data |
| ttl_seconds | integer | NOT NULL | Time-to-live — entry expires after this many seconds. Invalidated on embedding refresh |
| expires_at | timestamp(tz) | nullable | Computed: created_at + ttl_seconds. For efficient expiry queries |
| created_at | timestamp(tz) | NOT NULL, default now | Cache entry creation |

**Indexes**: tenant_id, (entity_type + entity_id) composite, cache_key, expires_at

### 3.7 `data_quality_rules` (Tier 3 — Variable)

Validation rules for data integrity and freshness. Maps to OWL class `DataQualityRule`.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Rule ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| rule_name | varchar(200) | NOT NULL | Human-readable rule name |
| rule_type | varchar(50) | NOT NULL | Rule category: freshness, completeness, consistency, accuracy |
| cadence | varchar(30) | NOT NULL | Execution frequency: hourly, daily, weekly, manual |
| target_entity_type | varchar(50) | NOT NULL | Entity type the rule applies to: "contact", "vector_embedding", "account" |
| condition_expr | text | NOT NULL | Rule condition expression (e.g., "lastRefreshedAt > NOW() - 30 days") |
| action_on_fail | varchar(50) | NOT NULL, default "alert" | Action when rule fails: alert, quarantine, auto_fix, block |
| last_run_at | timestamp(tz) | nullable | Last execution timestamp |
| last_run_result | varchar(20) | nullable | Result: passed, failed |
| records_affected | integer | default 0 | Number of records impacted by last run |
| is_enabled | boolean | default true | Whether the rule is active |
| created_at | timestamp(tz) | NOT NULL, default now | Created |

**Indexes**: tenant_id, rule_type, target_entity_type, is_enabled, cadence

---

## 4. Existing Table Modifications

### 4.1 `contacts` Table (line 189 in `shared/schema.ts`)

Add one new column:

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| seniority | varchar(50) | nullable | Seniority level: c_level, vp, director, manager, individual_contributor, intern. **Critical field** — changes trigger embedding refresh |

**Rationale**: The user story lists three critical trigger fields: `job_title`, `company`, and `seniority`. `job_title` already exists (line 200). `company` maps to `accounts.accountName` via the `accountId` FK (no duplication needed). `seniority` does not exist and must be added.

---

## 5. New API Endpoints Required

**Auth convention** (matches existing codebase pattern from `server/routes.ts`):
- All protected endpoints use middleware chain: `isAuthenticated, resolveCrmUser`
- `req.crmUser.tenantId` used for tenant-safe filtering
- Tenant mismatch returns 403

### 5.1 Vector Knowledge Base (System-Level, Admin Only)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/vector-stores` | `isAuthenticated, resolveCrmUser` | None (system-level) | List registered vector stores |
| POST | `/api/vector-stores` | `isAuthenticated, resolveCrmUser` | None (system-level) | Register a new vector store |
| GET | `/api/vector-stores/:id` | `isAuthenticated, resolveCrmUser` | None | Get vector store details |
| PATCH | `/api/vector-stores/:id` | `isAuthenticated, resolveCrmUser` | None | Update vector store config |

### 5.2 Platform Configuration (System-Level, Admin Only)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/platform-config` | `isAuthenticated, resolveCrmUser` | None (system-level) | List all platform configuration entries |
| GET | `/api/platform-config/:key` | `isAuthenticated, resolveCrmUser` | None | Get specific config by key |
| PUT | `/api/platform-config/:key` | `isAuthenticated, resolveCrmUser` | None | Set/update a config value |

### 5.3 Vector Embeddings (Tenant-Scoped)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/vector-embeddings` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | List embeddings (filterable by `sourceEntityType`, `isStale`, `vectorStoreId`) |
| GET | `/api/vector-embeddings/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Get embedding details |
| GET | `/api/vector-embeddings/by-entity/:entityType/:entityId` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Get embedding for a specific entity |
| POST | `/api/vector-embeddings/refresh` | `isAuthenticated, resolveCrmUser` | Scope to tenantId | Manually trigger embedding refresh for specific contacts |
| POST | `/api/vector-embeddings/refresh-all` | `isAuthenticated, resolveCrmUser` | Scope to tenantId | Trigger full embedding refresh for all stale embeddings |

### 5.4 Agent Triggers (Tenant-Scoped)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/agent-triggers` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | List triggers (filterable by `workflowId`, `isEnabled`) |
| POST | `/api/agent-triggers` | `isAuthenticated, resolveCrmUser` | Auto-inject tenantId | Create a trigger |
| GET | `/api/agent-triggers/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Get trigger details |
| PATCH | `/api/agent-triggers/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Update trigger config |

### 5.5 Enrichment Queue (Tenant-Scoped)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/enrichment-queue` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | List queue entries (filterable by `status`, `enrichmentType`, `priority`) |
| POST | `/api/enrichment-queue` | `isAuthenticated, resolveCrmUser` | Auto-inject tenantId | Enqueue an enrichment job |
| PATCH | `/api/enrichment-queue/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Update queue entry status |
| DELETE | `/api/enrichment-queue/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Cancel/remove a queue entry |
| GET | `/api/enrichment-queue/stats` | `isAuthenticated, resolveCrmUser` | Scope to tenantId | Queue depth, pending count, average wait time |

### 5.6 Data Quality Rules (Tenant-Scoped)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/data-quality-rules` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | List rules (filterable by `ruleType`, `targetEntityType`, `isEnabled`) |
| POST | `/api/data-quality-rules` | `isAuthenticated, resolveCrmUser` | Auto-inject tenantId | Create a data quality rule |
| GET | `/api/data-quality-rules/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Get rule details |
| PATCH | `/api/data-quality-rules/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Update rule config |
| POST | `/api/data-quality-rules/:id/run` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Manually execute a rule |

### 5.7 Analytics Extensions (Embedding Health)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/analytics/embedding-health` | `isAuthenticated, resolveCrmUser` | Scope to tenantId | Embedding staleness rate, refresh queue depth, agent success rate, average refresh latency |

### 5.8 Enhanced Existing Endpoints

| Existing Endpoint | Enhancement | Description |
|-------------------|------------|-------------|
| `PATCH /api/contacts/:id` (line 313) | After updating, detect if `jobTitle`, `seniority`, or `accountId` changed → enqueue embedding refresh in `enrichment_queue` with `debounce_key = embedding_refresh:{contactId}` | Trigger-side integration |
| `PATCH /api/accounts/:id` (line 245) | After updating, detect if `accountName` changed → enqueue embedding refresh for ALL contacts linked to this account (handles the `company` critical field) | Secondary trigger for company changes |
| `POST /api/analytics/recompute` (line 1018) | Add `?include=embeddings` query param to also refresh stale embeddings | Extend manual recompute |

---

## 6. Storage Layer Extensions

New methods to add to `IStorage` interface in `server/storage.ts`:

```
// Vector Knowledge Base (system-level, no tenantId)
createVectorStore(data): Promise<VectorKnowledgeBase>
getVectorStore(id): Promise<VectorKnowledgeBase | undefined>
listVectorStores(): Promise<VectorKnowledgeBase[]>
updateVectorStore(id, data): Promise<VectorKnowledgeBase | undefined>

// Platform Configuration (system-level, no tenantId)
getConfigByKey(key: string): Promise<PlatformConfiguration | undefined>
listConfigs(): Promise<PlatformConfiguration[]>
upsertConfig(key: string, value: any, description?: string): Promise<PlatformConfiguration>

// Vector Embeddings (tenant-scoped)
createVectorEmbedding(data): Promise<VectorEmbedding>
getVectorEmbedding(id, tenantId): Promise<VectorEmbedding | undefined>
getVectorEmbeddingByEntity(entityType, entityId, tenantId): Promise<VectorEmbedding | undefined>
listVectorEmbeddings(tenantId, filters?: { sourceEntityType?, isStale?, vectorStoreId? }): Promise<VectorEmbedding[]>
updateVectorEmbedding(id, tenantId, data): Promise<VectorEmbedding | undefined>
markEmbeddingsStale(tenantId, entityType, entityIds: string[]): Promise<number>

// Agent Triggers (tenant-scoped)
createAgentTrigger(data): Promise<AgentTrigger>
getAgentTrigger(id, tenantId): Promise<AgentTrigger | undefined>
listAgentTriggers(tenantId, filters?: { workflowId?, isEnabled? }): Promise<AgentTrigger[]>
updateAgentTrigger(id, tenantId, data): Promise<AgentTrigger | undefined>

// Enrichment Queue (tenant-scoped)
enqueueEnrichment(data): Promise<EnrichmentQueueEntry>
getQueueEntry(id, tenantId): Promise<EnrichmentQueueEntry | undefined>
listQueueEntries(tenantId, filters?: { status?, enrichmentType?, priority? }): Promise<EnrichmentQueueEntry[]>
updateQueueEntry(id, tenantId, data): Promise<EnrichmentQueueEntry | undefined>
deleteQueueEntry(id, tenantId): Promise<boolean>
findByDebounceKey(debounceKey, tenantId): Promise<EnrichmentQueueEntry | undefined>
getQueueStats(tenantId): Promise<{ pending: number, processing: number, completed: number, failed: number }>

// Personalization Cache (tenant-scoped)
getCacheEntry(entityType, entityId, cacheKey, tenantId): Promise<PersonalizationCache | undefined>
upsertCacheEntry(data): Promise<PersonalizationCache>
invalidateCacheByEntity(entityType, entityId, tenantId): Promise<number>
invalidateExpiredCache(tenantId): Promise<number>

// Data Quality Rules (tenant-scoped)
createDataQualityRule(data): Promise<DataQualityRule>
getDataQualityRule(id, tenantId): Promise<DataQualityRule | undefined>
listDataQualityRules(tenantId, filters?: { ruleType?, targetEntityType?, isEnabled? }): Promise<DataQualityRule[]>
updateDataQualityRule(id, tenantId, data): Promise<DataQualityRule | undefined>
```

---

## 7. Computation & Trigger Logic

### 7.1 Contact Update → Embedding Refresh Trigger

**Location**: Hooks into `PATCH /api/contacts/:id` route handler (line 313 in `server/routes.ts`).

**Algorithm**:
1. **Before update**: Fetch current contact record via `storage.getContact(id)`
2. **After update**: Compare old vs new values for critical fields:
   - `jobTitle` changed? → trigger
   - `seniority` changed? → trigger
   - `accountId` changed? → trigger (company context changed — contact moved to a different account)
3. **If any critical field changed**:
   a. Generate `debounce_key = "embedding_refresh:{contactId}"`
   b. Check `enrichment_queue` for existing entry with same `debounce_key` and status = "pending"
   c. If exists and `scheduled_at > NOW()` (within debounce window) → skip (set status = "debounced")
   d. If not → create new `enrichment_queue` entry with:
      - `enrichment_type = "embedding_refresh"`
      - `priority = 3` (higher than default)
      - `scheduled_at = NOW() + debounce_ms` (from `platform_configuration` key `embedding_refresh_debounce_ms`)
   e. Mark existing `vector_embeddings` record as `is_stale = true` via `storage.markEmbeddingsStale(tenantId, "contact", [contactId])`
   f. Create audit log entry with `beforeJson` and `afterJson` showing field diff

**Secondary trigger**: `PATCH /api/accounts/:id` (line 245) — when `accountName` changes:
1. Fetch all contacts linked to this account via `storage.listContactsByAccount(accountId)`
2. For each contact:
   a. Enqueue embedding refresh with `debounce_key = "embedding_refresh:{contactId}"`
   b. Mark contact's embedding as stale
3. This handles the `company` critical field without duplicating `accountName` on the contacts table

### 7.2 Embedding Refresh Processor

**Location**: New function in `server/cache.ts` or new file `server/embedding-refresh.ts`.

**Algorithm** (processes enrichment_queue entries):
1. Fetch next batch of pending `enrichment_queue` entries (ordered by priority, then scheduled_at)
2. For each entry where `scheduled_at <= NOW()`:
   a. Set status = "processing"
   b. Fetch the contact record
   c. Generate source text from critical fields: `"${firstName} ${lastName}, ${jobTitle} at ${accountName}, ${seniority} level, ${industry}"`
   d. Call embedding API (OpenAI `text-embedding-3-small` or configured model)
   e. Upsert `vector_embeddings` record:
      - Set `source_text`, `embedding_model`, `embedding_dimension`
      - Set `is_stale = false`, `last_refreshed_at = NOW()`
   f. Invalidate `personalization_cache` for this contact AND parent account
   g. Set queue entry status = "completed"
   h. Create `agent_actions` record for audit trail
3. Update `vector_knowledge_base.total_embeddings` count
4. Update `agent_triggers.last_fired_at` and increment `fire_count`

### 7.3 Staleness Check (Cron/Scheduled)

**Algorithm**: Run periodically (e.g., daily) to enforce the 30-day freshness policy.

1. Query `vector_embeddings` WHERE `last_refreshed_at < NOW() - 30 days` AND `is_stale = false`
2. Mark all matching as `is_stale = true`
3. Create `enrichment_queue` entries for each stale embedding with:
   - `enrichment_type = "embedding_refresh"`
   - `priority = 7` (lower priority — scheduled refresh, not triggered)
4. Fire `DataQualityRule` for freshness check
5. Log results

### 7.4 Embedding Health Metrics Computation

**Algorithm**: For the `/api/analytics/embedding-health` endpoint.

```
staleness_rate = COUNT(vector_embeddings WHERE is_stale = true) / COUNT(vector_embeddings) × 100
queue_depth = COUNT(enrichment_queue WHERE status = "pending")
agent_success_rate = COUNT(agent_actions WHERE status = "completed" AND completed_at > NOW() - 24h) / 
                     COUNT(agent_actions WHERE completed_at > NOW() - 24h) × 100
avg_refresh_latency = AVG(enrichment_queue.completed_at - enrichment_queue.created_at) WHERE status = "completed" AND completed_at > NOW() - 24h
debounce_drop_rate = COUNT(enrichment_queue WHERE status = "debounced") /
                     COUNT(enrichment_queue) × 100
```

### 7.5 Competency Questions Answered

| CQ | Question | SQL/Logic Path |
|----|----------|---------------|
| 1 | Which embeddings are stale? | `SELECT * FROM vector_embeddings WHERE is_stale = true AND tenant_id = ?` |
| 2 | Is the embedding refresh agent healthy? | `SELECT COUNT(*) FROM agent_actions WHERE workflow_id = [refresh_agent_id] AND status = 'completed' AND completed_at > NOW() - INTERVAL '24 hours'` → count > 0 = healthy |
| 3 | Is the agent failing? | Same query but `status = 'failed'` → count > 0 = failing |
| 4 | Are contacts data-quality compliant? | `SELECT * FROM data_quality_rules WHERE target_entity_type = 'contact' AND last_run_result = 'passed' AND last_run_at > NOW() - cadence_interval` |
| 5 | Which contacts need embedding refresh? | `SELECT c.* FROM contacts c JOIN vector_embeddings ve ON ve.source_entity_id = c.id WHERE ve.is_stale = true AND ve.tenant_id = ?` |
| 6 | Average embedding freshness? | `SELECT AVG(EXTRACT(EPOCH FROM (NOW() - last_refreshed_at)) / 86400) as avg_staleness_days FROM vector_embeddings WHERE vector_store_id = ? AND tenant_id = ?` |

---

## 8. End-to-End Data Flow

### 8.1 Contact Field Change → Embedding Refresh

```
User updates contact via PATCH /api/contacts/:id
  ↓
Route handler detects critical field change (jobTitle, seniority, or accountId)
  ↓
Check debounce: findByDebounceKey("embedding_refresh:{contactId}")
  ↓ (if no recent pending entry)
Enqueue: enrichment_queue entry created with scheduled_at = NOW() + debounce_ms
  ↓
Mark vector_embeddings.is_stale = true for this contact
  ↓
[Debounce window passes]
  ↓
Embedding Refresh Processor picks up queue entry
  ↓
Fetch contact + account data → generate source text
  ↓
Call OpenAI text-embedding API → get embedding vector
  ↓
Upsert vector_embeddings (is_stale = false, last_refreshed_at = NOW())
  ↓
Invalidate personalization_cache for contact + parent account
  ↓
Create agent_actions record (status = "completed", tokenUsage, costUsd)
  ↓
Update agent_triggers.fire_count, last_fired_at
  ↓
Update vector_knowledge_base.total_embeddings
  ↓
[Optional] ScoringAgent re-scores contact via computeLeadScores()
  ↓
audit_log entry for the operation
```

### 8.2 Scheduled Staleness Check

```
Cron job runs daily
  ↓
Query vector_embeddings WHERE last_refreshed_at < NOW() - 30 days AND is_stale = false
  ↓
Mark all as is_stale = true
  ↓
Enqueue embedding_refresh entries (priority = 7, low urgency)
  ↓
DataQualityRule freshness check → update last_run_result
  ↓
[Processor picks up entries in next batch]
```

### 8.3 Cache Invalidation Chain

```
Embedding refreshed for contact C
  ↓
1. DELETE FROM personalization_cache WHERE entity_type = 'contact' AND entity_id = C.id
  ↓
2. Lookup C.accountId → DELETE FROM personalization_cache WHERE entity_type = 'account' AND entity_id = C.accountId
  ↓
3. [Optional] ScoringAgent re-evaluates lead score for C
```

---

## 9. Status Models

### 9.1 Agent Action Status (Already Exists)

`agent_actions.status` (line 697 in `shared/schema.ts`):

```
queued → running → completed (terminal)
                → failed → retrying → running (retry loop)
```

| Status | Description | Transitions To |
|--------|-------------|----------------|
| queued | Action waiting to be processed | running |
| running | Action currently executing | completed, failed |
| completed | Action finished successfully | *(terminal)* |
| failed | Action failed with error | retrying |
| retrying | Action being retried per retry policy | running |

This maps exactly to the OWL status model in the user story.

### 9.2 Enrichment Queue Status (New)

```
pending → processing → completed (terminal)
                     → failed → pending (re-enqueue)
pending → debounced (terminal — silently dropped)
```

| Status | Description |
|--------|-------------|
| pending | Entry waiting to be processed |
| processing | Currently being processed |
| completed | Successfully processed |
| failed | Processing failed — may be re-enqueued |
| debounced | Silently dropped due to duplicate debounce key within window |

### 9.3 Data Quality Rule Results (New)

| Result | Description |
|--------|-------------|
| passed | All records met the rule condition |
| failed | Some records violated the rule condition |

### 9.4 Embedding Freshness Classification (OWL Logical Definitions)

| Classification | OWL Definition | SQL Equivalent |
|---------------|---------------|----------------|
| StaleEmbedding | `VectorEmbedding AND (isStale value true)` | `is_stale = true` |
| FreshEmbedding | `VectorEmbedding AND (isStale value false) AND (lastRefreshedAt > NOW - 30days)` | `is_stale = false AND last_refreshed_at > NOW() - INTERVAL '30 days'` |
| AgentHealthy | Agent has completed action in last 24h | `EXISTS(agent_actions WHERE status = 'completed' AND completed_at > NOW() - '24h')` |
| AgentFailing | Agent has failed action in last 24h | `EXISTS(agent_actions WHERE status = 'failed' AND completed_at > NOW() - '24h')` |

---

## 10. OWL Ontology Extensions

### 10.1 New OWL Classes

| CRM Table | OWL Class | Namespace | Superclass |
|-----------|-----------|-----------|------------|
| vector_knowledge_base | crm:VectorStore | crm: | crm:DataManagement |
| vector_embeddings | crm:VectorEmbedding | crm: | crm:DataManagement |
| agent_triggers | crm:AgentTrigger | crm: | crm:AIAgentEntity |
| enrichment_queue | crm:EnrichmentRecord | crm: | crm:DataManagement |
| personalization_cache | (no OWL class) | — | Cache-only, not ontology-relevant |
| data_quality_rules | crm:DataQualityRule | crm: | crm:DataManagement |
| platform_configuration | (no OWL class) | — | System config, not ontology-relevant |

### 10.2 New Object Properties

| Property | Domain → Range | SQL FK | Purpose |
|----------|---------------|--------|---------|
| crm:hasVectorEmbedding | crm:Person, crm:Organization, crm:ContentAsset, crm:PMFMatrix → crm:VectorEmbedding | vector_embeddings.source_entity_id → {contacts,accounts,content_assets,tenant_pmf_matrix}.id | Links source entities to their vector representations |
| crm:storedInVectorStore | crm:VectorEmbedding → crm:VectorStore | vector_embeddings.vector_store_id → vector_knowledge_base.id | **Functional** — each embedding belongs to exactly one store |
| crm:agentTriggeredBy | crm:AgentAction → crm:AgentTrigger | agent_actions.workflow_id → agent_triggers.workflow_id (indirect) | Action → trigger association |
| crm:hasAgentTrigger | crm:AgentWorkflow → crm:AgentTrigger | agent_triggers.workflow_id → agent_workflows.id | Workflow → its trigger definitions |
| crm:hasDataQualityRule | owl:Thing → crm:DataQualityRule | data_quality_rules.target_entity_type matches entity | Attaches validation rules to entity types |

### 10.3 New Data Properties

| Property | Domain | XSD Type | SQL Column |
|----------|--------|----------|------------|
| crm:storeName | crm:VectorStore | xsd:string | vector_knowledge_base.store_name |
| crm:provider | crm:VectorStore | xsd:string | vector_knowledge_base.provider |
| crm:indexName | crm:VectorStore | xsd:string | vector_knowledge_base.index_name |
| crm:dimensions | crm:VectorStore | xsd:integer | vector_knowledge_base.dimensions |
| crm:distanceMetric | crm:VectorStore | xsd:string | vector_knowledge_base.distance_metric |
| crm:totalEmbeddings | crm:VectorStore | xsd:integer | vector_knowledge_base.total_embeddings |
| crm:embeddingModel | crm:VectorEmbedding | xsd:string | vector_embeddings.embedding_model |
| crm:embeddingDimension | crm:VectorEmbedding | xsd:integer | vector_embeddings.embedding_dimension |
| crm:sourceText | crm:VectorEmbedding | xsd:string | vector_embeddings.source_text |
| crm:isStale | crm:VectorEmbedding | xsd:boolean | vector_embeddings.is_stale |
| crm:lastRefreshedAt | crm:VectorEmbedding | xsd:dateTime | vector_embeddings.last_refreshed_at |
| crm:triggerName | crm:AgentTrigger | xsd:string | agent_triggers.trigger_name |
| crm:triggerSource | crm:AgentTrigger | xsd:string | agent_triggers.trigger_source |
| crm:triggerCondition | crm:AgentTrigger | xsd:string | agent_triggers.trigger_condition |
| crm:lastFiredAt | crm:AgentTrigger | xsd:dateTime | agent_triggers.last_fired_at |
| crm:fireCount | crm:AgentTrigger | xsd:integer | agent_triggers.fire_count |
| crm:seniority | crm:Person | xsd:string | contacts.seniority |

### 10.4 Logical Definitions

**StaleEmbedding**:
```
EquivalentClasses(
  StaleEmbedding,
  VectorEmbedding AND (isStale value true)
)
```
SQL equivalent:
```sql
SELECT ve.* FROM vector_embeddings ve
WHERE ve.is_stale = true AND ve.tenant_id = :tenantId;
```

**FreshEmbedding**:
```
EquivalentClasses(
  FreshEmbedding,
  VectorEmbedding AND (isStale value false) AND (lastRefreshedAt SOME xsd:dateTime[> NOW - 30days])
)
```
SQL equivalent:
```sql
SELECT ve.* FROM vector_embeddings ve
WHERE ve.is_stale = false
  AND ve.last_refreshed_at > NOW() - INTERVAL '30 days'
  AND ve.tenant_id = :tenantId;
```

**HealthyAgent**:
```
EquivalentClasses(
  HealthyAgent,
  AgentWorkflow AND (isActive value true) AND (hasAgentAction SOME (AgentAction AND (statusValue value "completed") AND (completedAt SOME xsd:dateTime[> NOW - 24hours])))
)
```
SQL equivalent:
```sql
SELECT aw.* FROM agent_workflows aw
WHERE aw.is_active = true
  AND aw.tenant_id = :tenantId
  AND EXISTS (
    SELECT 1 FROM agent_actions aa
    WHERE aa.workflow_id = aw.id
      AND aa.status = 'completed'
      AND aa.completed_at > NOW() - INTERVAL '24 hours'
  );
```

**FailingAgent**:
```
EquivalentClasses(
  FailingAgent,
  AgentWorkflow AND (isActive value true) AND (hasAgentAction SOME (AgentAction AND (statusValue value "failed") AND (completedAt SOME xsd:dateTime[> NOW - 24hours])))
)
```
SQL equivalent:
```sql
SELECT aw.* FROM agent_workflows aw
WHERE aw.is_active = true
  AND aw.tenant_id = :tenantId
  AND EXISTS (
    SELECT 1 FROM agent_actions aa
    WHERE aa.workflow_id = aw.id
      AND aa.status = 'failed'
      AND aa.completed_at > NOW() - INTERVAL '24 hours'
  );
```

**DataQualityCompliant**:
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
Returns contacts that pass ALL enabled data quality rules within their defined cadence.

---

## 11. Policy Enforcement & Constraints

### 11.1 Debounce Policy

| Aspect | Detail |
|--------|--------|
| **Constraint** | Prevent excessive embedding regeneration from rapid field changes |
| **Mechanism** | `debounce_key` in `enrichment_queue` with configurable delay |
| **Default** | 5000ms (stored in `platform_configuration.embedding_refresh_debounce_ms`) |
| **On Violation** | Duplicate requests silently dropped (status = "debounced"); only latest change processed |
| **Implementation** | Before enqueue: `findByDebounceKey(key)` → if pending entry exists within window → skip |

### 11.2 Embedding Freshness Policy

| Aspect | Detail |
|--------|--------|
| **Constraint** | All embeddings must be refreshed within 30 days |
| **Mechanism** | `FreshEmbedding` logical definition with temporal check |
| **Default** | 30 days (stored in `platform_configuration.embedding_freshness_max_days`) |
| **Graduated Response** | Alert at 25 days → force-refresh at 30 days |
| **Implementation** | Daily cron: query `last_refreshed_at < NOW() - 30 days` → mark stale → enqueue |

### 11.3 Agent Health Policy

| Aspect | Detail |
|--------|--------|
| **Constraint** | Embedding refresh agent must complete at least one action every 24 hours |
| **Mechanism** | `HealthyAgent` / `FailingAgent` OWL classification |
| **Graduated Response** | Alert → retry → escalate → disable |
| **Implementation** | `/api/analytics/embedding-health` endpoint reports agent health status |

### 11.4 Data Quality Policy

| Aspect | Detail |
|--------|--------|
| **Constraint** | All entities must pass attached quality rules within cadence |
| **Mechanism** | `DataQualityCompliant` OWL classification |
| **Graduated Response** | Flag → quarantine → block downstream processing |
| **Implementation** | `POST /api/data-quality-rules/:id/run` executes rule and updates `last_run_result` |

---

## 12. Implementation Checklist

Based on the gap analysis. Each phase follows the agent orchestration rules from `tasks/agent.md`:
- **Plan First** (Section 1): Write plan to `tasks/todo.md` with checkable items before starting
- **Simplicity First** (Core Principles): Make every change as simple as possible
- **Minimal Impact** (Core Principles): Changes should only touch what is necessary
- **Verification Before Done** (Section 4): Never mark a task complete without proving it works
- **Track Progress** (Task Management): Mark items complete as you go

### Phase 1 — Schema Changes
- [ ] Add `seniority` column to `contacts` table in `shared/schema.ts`
- [ ] Add `vector_knowledge_base` table definition (Tier 1, no tenant_id)
- [ ] Add `platform_configuration` table definition (Tier 1, no tenant_id)
- [ ] Add `vector_embeddings` table definition (Tier 3, with tenant_id)
- [ ] Add `agent_triggers` table definition (Tier 3, with tenant_id)
- [ ] Add `enrichment_queue` table definition (Tier 3, with tenant_id)
- [ ] Add `personalization_cache` table definition (Tier 3, with tenant_id)
- [ ] Add `data_quality_rules` table definition (Tier 3, with tenant_id)
- [ ] Add insert schemas + types for all 7 new tables
- [ ] Run `npm run db:push` to sync schema
- [ ] **Verify**: Query each new/modified table via SQL to confirm creation

### Phase 2 — Storage Layer
- [ ] Add vector store CRUD methods (system-level, no tenantId)
- [ ] Add platform config CRUD methods (system-level, no tenantId)
- [ ] Add vector embeddings CRUD methods (tenant-scoped)
- [ ] Add agent triggers CRUD methods (tenant-scoped)
- [ ] Add enrichment queue methods (tenant-scoped, including debounce)
- [ ] Add personalization cache methods (tenant-scoped, including invalidation)
- [ ] Add data quality rules CRUD methods (tenant-scoped)
- [ ] **Verify**: Unit test each storage method

### Phase 3 — API Routes
- [ ] Add vector store endpoints (GET/POST/GET:id/PATCH:id)
- [ ] Add platform config endpoints (GET/GET:key/PUT:key)
- [ ] Add vector embeddings endpoints (GET/GET:id/GET:by-entity/POST:refresh/POST:refresh-all)
- [ ] Add agent triggers endpoints (GET/POST/GET:id/PATCH:id)
- [ ] Add enrichment queue endpoints (GET/POST/PATCH:id/DELETE:id/GET:stats)
- [ ] Add data quality rules endpoints (GET/POST/GET:id/PATCH:id/POST:id/run)
- [ ] Add `/api/analytics/embedding-health` endpoint
- [ ] Enhance `PATCH /api/contacts/:id` with critical field change detection (jobTitle, seniority, accountId) and enqueue
- [ ] Enhance `PATCH /api/accounts/:id` with accountName change detection → enqueue for all linked contacts
- [ ] **Verify**: Test each endpoint for 200/201/401/403 responses

### Phase 4 — Trigger & Processing Logic
- [ ] Implement contact update trigger detection (compare old vs new for jobTitle, seniority, accountId)
- [ ] Implement account update trigger detection (compare old vs new for accountName → enqueue for all linked contacts)
- [ ] Implement debounce check logic (findByDebounceKey → if pending entry with scheduled_at > NOW() → set status "debounced" and skip; otherwise enqueue)
- [ ] Implement embedding refresh processor function
- [ ] Implement staleness check function (30-day policy)
- [ ] Implement embedding health metrics computation
- [ ] Wire into `/api/analytics/recompute` with `?include=embeddings`
- [ ] **Verify**: End-to-end: update contact → queue entry created → embedding marked stale

### Phase 5 — Seed Data & Initial Configuration
- [ ] Seed `platform_configuration` with default values (debounce_ms, freshness_max_days, batch_size, max_concurrent)
- [ ] Seed a default `vector_knowledge_base` entry (provider, dimensions, metric)
- [ ] Create sample `data_quality_rules` for embedding freshness
- [ ] Create sample `agent_triggers` for the embedding refresh workflow
- [ ] **Verify**: Configuration values are queryable via `/api/platform-config`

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
| `shared/schema.ts` | **MODIFY** | Add 7 new table definitions + 1 new column on contacts + insert schemas + types |
| `server/storage.ts` | **MODIFY** | Add ~25 new storage methods to IStorage + DatabaseStorage |
| `server/routes.ts` | **MODIFY** | Add ~25 new API endpoints + enhance PATCH /api/contacts/:id |
| `server/cache.ts` | **MODIFY** | Add embedding refresh processor + staleness check + health metrics |
| `tasks/user-stories.md` | **UPDATE** | Add new tables to master reference, update table counts |
| `API_DOCS.md` | **UPDATE** | Document new endpoints |
| `replit.md` | **UPDATE** | Update table counts and architecture notes |

---

## 14. Cross-Reference Index

### Tables Referenced in This User Story → Codebase Location

All line numbers verified against `shared/schema.ts`, `server/routes.ts`, and `server/storage.ts` as of the current codebase state.

| Table | schema.ts Line | Storage Methods (Interface Lines) | Route Lines | Tier | Status |
|-------|---------------|-----------------------------------|-------------|------|--------|
| contacts | 189 | 58-62 | 263, 287, 300, 313 | 2 | EXISTS (add seniority column) |
| accounts | 157 | 51-54 | 204, 219, 232, 245 | 2 | EXISTS |
| engagement_events | 312 | 79-80 | 439, 450 | 2 | EXISTS |
| agent_workflows | 660 | — | — | 3 | EXISTS (matches OWL AgentWorkflow) |
| agent_actions | 685 | — | — | 3 | EXISTS (matches OWL AgentAction) |
| content_assets | 511 | 112-115 | 845, 855, 868, 881 | 3 | EXISTS |
| tenant_pmf_matrix | 457 | — | — | 3 | EXISTS |
| cache_lead_scores | 913 | 146 | 983 | 5 | EXISTS |
| cache_campaign_metrics | 927 | 147 | 993 | 5 | EXISTS |
| audit_log | 849 | 142-143 | 956, 967 | 4 | EXISTS |
| vector_knowledge_base | — | — | — | 1 | **NEW** |
| platform_configuration | — | — | — | 1 | **NEW** |
| vector_embeddings | — | — | — | 3 | **NEW** |
| agent_triggers | — | — | — | 3 | **NEW** |
| enrichment_queue | — | — | — | 3 | **NEW** |
| personalization_cache | — | — | — | 3 | **NEW** |
| data_quality_rules | — | — | — | 3 | **NEW** |

### Agent Workflow Pre-Configuration

The embedding refresh agent should be configured in `agent_workflows` (line 660) with these values:

| Field | Value |
|-------|-------|
| agent_name | "Embedding Refresh Agent" |
| agent_type | "enrichment_agent" |
| trigger_type | "field_change" |
| trigger_config_json | `{"fields": ["job_title", "seniority", "account_id"], "debounce_ms": 5000, "batch_size": 50}` |
| operates_on_entities | "contact,vector_embedding" |
| llm_model | "text-embedding-3-small" |
| is_active | true |
| max_token_budget | 100000 |
| timeout_seconds | 300 |
| retry_policy | "exponential" |
