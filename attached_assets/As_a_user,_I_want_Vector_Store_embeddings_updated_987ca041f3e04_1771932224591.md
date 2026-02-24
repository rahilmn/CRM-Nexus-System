# As a user, I want Vector Store embeddings updated when contact data changes so that vector search stays current with enrichment

Description: Trigger the Workflow Engine embedding refresh workflow when contact enrichment updates critical fields (title, company, seniority); debounced to prevent excessive embedding regeneration; maintains vector freshness in the Vector Store for accurate semantic retrieval in AI Engine personalization
User Function: Monitor embedding refresh queue, Review embedding staleness metrics, Configure refresh trigger rules, Validate embedding-data consistency
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: platform_configuration, vector_knowledge_base
System DBs Tenant: enrichment_queue, personalization_cache, workflow_execution_logs
User DBs: contacts
Status: Provided to Replit
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Data Quality

## Execution Overview

<aside>
🎯

**User Story:** As a user, I want Vector Store embeddings updated when contact data changes so that vector search stays current with enrichment.

**Module:** Data Quality · **Criticality:** Core · **Intelligence Level:** Simple/Cron/Rules-Based

**Core Mechanism:** Trigger the Workflow Engine embedding refresh workflow when contact enrichment updates critical fields (title, company, seniority); debounced to prevent excessive embedding regeneration; maintains vector freshness in the Vector Store for accurate semantic retrieval in AI Engine personalization.

</aside>

### User Functions

- [ ]  Monitor embedding refresh queue
- [ ]  Review embedding staleness metrics
- [ ]  Configure refresh trigger rules
- [ ]  Validate embedding-data consistency

---

## OWL Class Taxonomy — Relevant Entities

### Data Management Classes

| **OWL Class** | **Parent Class** | **Purpose** |
| --- | --- | --- |
| `VectorStore` | DataManagement | Vector DB container — holds all embedding indices for semantic retrieval |
| `VectorEmbedding` | DataManagement | Individual embedding records linked to source entities (contacts, accounts, content) |
| `EnrichmentRecord` | DataManagement | Enrichment data payload from third-party providers; triggers downstream refresh |
| `DataQualityRule` | DataManagement | Validation rules that enforce data integrity and freshness constraints |
| `DataQualityScore` | DataManagement | Quality scoring output — measures compliance and data health |
| `SourceTokenMapping` | DataManagement | ETL pipeline — maps source tokens to canonical entity identifiers |
| `IngestionJob` | DataManagement | ETL pipeline — tracks data ingestion runs, statuses, and throughput |

### AI Agent Entity Classes

| **OWL Class** | **Parent Class** | **Purpose** |
| --- | --- | --- |
| `AgentWorkflow` | AIAgentEntity | Agent definition — orchestrates enrichment and scoring pipelines. Subtypes: **EnrichmentAgent**, **ScoringAgent** |
| `AgentAction` | AIAgentEntity | Individual agent execution action — tracks status, cost, tokens, errors |
| `AgentTrigger` | AIAgentEntity | Trigger definitions — what fires the agent (field change, schedule, threshold) |

### Source Entity Classes

| **OWL Class** | **Parent Class** | **Purpose** |
| --- | --- | --- |
| `Contact` | Person | Source entity whose field changes trigger the embedding refresh workflow |
| `EngagementEvent` | Engagement | Engagement signals that may co-trigger embedding refresh alongside field changes |

---

## Object Properties (Relationships)

| **Property** | **Domain** | **Range** | **Notes** |
| --- | --- | --- | --- |
| `hasVectorEmbedding` | Account, Contact, ContentAsset, PMFMatrix | VectorEmbedding | Links source entities to their vector representations |
| `storedInVectorStore` | VectorEmbedding | VectorStore | **Functional** — each embedding belongs to exactly one store |
| `executedByAgent` | owl:Thing | AgentWorkflow | Links any entity to the agent that processed it |
| `hasAgentAction` | AgentWorkflow | AgentAction | Agent → its execution actions |
| `agentTriggeredBy` | AgentAction | AgentTrigger | Action → the trigger that fired it |
| `agentOperatesOn` | AgentWorkflow | owl:Thing | Defines which entities the agent processes |
| `hasDataQualityRule` | owl:Thing | DataQualityRule | Attaches validation rules to any entity |
| `belongsToAccount` | Contact | Account | Contact-Account association for account-level embedding propagation |

---

## Data Properties (Attributes per Class)

### VectorStore

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `storeName` | xsd:string | Human-readable name of the vector store |
| `provider` | xsd:string | Vector DB provider (e.g., Pinecone, Weaviate, Qdrant) |
| `indexName` | xsd:string | Name of the vector index |
| `dimensions` | xsd:integer | Embedding dimension count (e.g., 1536, 3072) |
| `distanceMetric` | xsd:string | Similarity metric (cosine, euclidean, dot_product) |
| `totalEmbeddings` | xsd:integer | Current count of stored embeddings |
| `lastSyncedAt` | xsd:dateTime | Timestamp of last sync operation |

### VectorEmbedding

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `embeddingModel` | xsd:string | Model used for generation (e.g., text-embedding-3-large) |
| `embeddingDimension` | xsd:integer | Dimension of the embedding vector |
| `sourceText` | xsd:string | Original text that was embedded |
| `sourceEntityType` | xsd:string | Type of source entity (Contact, Account, etc.) |
| `sourceEntityId` | xsd:string | ID of the source entity |
| `createdAt` | xsd:dateTime | When the embedding was first created |
| `lastRefreshedAt` | xsd:dateTime | When the embedding was last regenerated |
| `isStale` | xsd:boolean | Whether the embedding is out of date with source data |

### Contact (Source Entity)

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `firstName` | xsd:string | Contact first name |
| `lastName` | xsd:string | Contact last name |
| `email` | xsd:string | Primary email address |
| `jobTitle` | xsd:string | **Critical field** — changes trigger embedding refresh |
| `linkedinProfileURL` | xsd:anyURI | LinkedIn profile URL |
| `emailVerified` | xsd:boolean | Email verification status |
| `lastContactedAt` | xsd:dateTime | Last outreach timestamp |
| `createdAt` | xsd:dateTime | Record creation timestamp |
| `updatedAt` | xsd:dateTime | Last update timestamp — used by trigger to detect changes |

### AgentWorkflow

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `agentName` | xsd:string | Name of the agent workflow |
| `agentType` | xsd:string | Agent category (EnrichmentAgent, ScoringAgent) |
| `triggerType` | xsd:string | How the agent is triggered (field_change, schedule, threshold) |
| `triggerConfig_json` | xsd:string | JSON config for trigger conditions |
| `inputSchema_json` | xsd:string | JSON schema for agent input payload |
| `outputSchema_json` | xsd:string | JSON schema for agent output payload |
| `operatesOnEntities` | xsd:string | Comma-separated entity types the agent processes |
| `llmModel` | xsd:string | LLM model used (if applicable) |
| `isActive` | xsd:boolean | Whether the agent is currently enabled |
| `maxTokenBudget` | xsd:integer | Max tokens per execution |
| `timeoutSeconds` | xsd:integer | Execution timeout limit |
| `retryPolicy` | xsd:string | Retry strategy on failure |

### AgentAction

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `actionName` | xsd:string | Name of the action |
| `actionType` | xsd:string | Type of action performed |
| `targetEntityType` | xsd:string | Entity type being acted upon |
| `statusValue` | xsd:string | Execution status: `queued` → `running` → `completed` / `failed` / `retrying` |
| `startedAt` | xsd:dateTime | Execution start timestamp |
| `completedAt` | xsd:dateTime | Execution completion timestamp |
| `tokenUsage` | xsd:integer | Tokens consumed during execution |
| `costUSD` | xsd:decimal | Cost in USD for the action |
| `errorMessage` | xsd:string | Error details if failed |

### AgentTrigger

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `triggerName` | xsd:string | Name of the trigger |
| `triggerSource` | xsd:string | Origin system (e.g., enrichment_pipeline, cron) |
| `triggerCondition` | xsd:string | Condition expression that fires the trigger |
| `lastFiredAt` | xsd:dateTime | Last trigger activation timestamp |
| `fireCount` | xsd:integer | Total times trigger has fired |
| `isEnabled` | xsd:boolean | Whether the trigger is active |

### DataQualityRule

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `ruleName` | xsd:string | Name of the quality rule |
| `ruleType` | xsd:string | Rule category (freshness, completeness, consistency) |
| `cadence` | xsd:string | Execution frequency (e.g., hourly, daily) |
| `targetEntityType` | xsd:string | Entity type the rule applies to |
| `conditionExpr` | xsd:string | Rule condition expression |
| `actionOnFail` | xsd:string | Action to take when rule fails (alert, quarantine, auto-fix) |
| `lastRunAt` | xsd:dateTime | Last execution timestamp |
| `lastRunResult` | xsd:string | Result of last run (passed, failed) |
| `recordsAffected` | xsd:integer | Number of records impacted by last run |

---

## Logical Definitions (OWL Reasoning Rules)

<aside>
🧠

These OWL defined classes enable **automated classification** via reasoner inference. They are central to this user story's monitoring and alerting logic.

</aside>

### Embedding Freshness

```
StaleEmbedding ≡ VectorEmbedding 
  AND (isStale value true)
```

```
FreshEmbedding ≡ VectorEmbedding 
  AND (isStale value false) 
  AND (lastRefreshedAt some xsd:dateTime[> NOW - 30days])
```

> **Implementation:** When a contact's critical field changes, the system marks the associated `VectorEmbedding` as `isStale = true`. The refresh workflow regenerates the embedding and sets `isStale = false` with updated `lastRefreshedAt`. Embeddings not refreshed within 30 days are no longer classified as `FreshEmbedding` even if `isStale = false`.
> 

### Agent Health Monitoring

```
HealthyAgent ≡ AgentWorkflow 
  AND (isActive value true) 
  AND (hasAgentAction some (AgentAction 
    AND (statusValue value "completed") 
    AND (completedAt some xsd:dateTime[> NOW - 24hours])))
```

```
FailingAgent ≡ AgentWorkflow 
  AND (isActive value true) 
  AND (hasAgentAction some (AgentAction 
    AND (statusValue value "failed") 
    AND (completedAt some xsd:dateTime[> NOW - 24hours])))
```

> **Implementation:** The embedding refresh agent must maintain `HealthyAgent` classification. If it falls into `FailingAgent`, automated alerts fire and escalation policies engage.
> 

### Data Quality Compliance

```
DataQualityCompliant ≡ owl:Thing 
  AND (hasDataQualityRule some (DataQualityRule 
    AND (lastRunResult value "passed") 
    AND (lastRunAt some xsd:dateTime[> NOW - cadenceInterval])))
```

> **Implementation:** Contacts and their embeddings must pass all attached `DataQualityRule` checks within the defined cadence to be classified as `DataQualityCompliant`.
> 

### Agent Action Status Model

```
Status Flow: queued → running → completed | failed | retrying
```

| **Status** | **Description** | **Transitions To** |
| --- | --- | --- |
| `queued` | Action is waiting to be processed | running |
| `running` | Action is currently executing | completed, failed |
| `completed` | Action finished successfully | *(terminal)* |
| `failed` | Action failed with error | retrying |
| `retrying` | Action is being retried per retry policy | running |

---

## Database Schema — 5-Tier Architecture

### Tier 1 — System Core (Shared, Read-Heavy)

#### `vector_knowledge_base`

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Unique identifier |
| store_name | VARCHAR(255) | NOT NULL, UNIQUE | Name of the vector store |
| provider | VARCHAR(100) | NOT NULL | Vector DB provider |
| index_name | VARCHAR(255) | NOT NULL | Index identifier |
| dimensions | INTEGER | NOT NULL | Embedding dimension count |
| distance_metric | VARCHAR(50) | NOT NULL, DEFAULT 'cosine' | Similarity metric |
| total_embeddings | BIGINT | DEFAULT 0 | Current embedding count |
| last_synced_at | TIMESTAMP WITH TZ |  | Last sync timestamp |
| created_at | TIMESTAMP WITH TZ | NOT NULL, DEFAULT NOW() | Record creation time |

#### `platform_configuration`

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Unique identifier |
| config_key | VARCHAR(255) | NOT NULL, UNIQUE | Configuration key (e.g., `embedding_refresh_debounce_ms`) |
| config_value | JSONB | NOT NULL | Configuration value |
| description | TEXT |  | Human-readable description |
| updated_at | TIMESTAMP WITH TZ | NOT NULL | Last modification time |

### Tier 3 — Tenant Variable (Per-Tenant, High Write)

#### `contacts` (User DB)

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Contact identifier |
| first_name | VARCHAR(100) |  | First name |
| last_name | VARCHAR(100) |  | Last name |
| email | VARCHAR(255) | NOT NULL, UNIQUE | Primary email |
| job_title | VARCHAR(255) |  | **Critical field** — triggers embedding refresh on change |
| company | VARCHAR(255) |  | **Critical field** — triggers embedding refresh on change |
| seniority | VARCHAR(100) |  | **Critical field** — triggers embedding refresh on change |
| linkedin_profile_url | TEXT |  | LinkedIn profile |
| email_verified | BOOLEAN | DEFAULT false | Verification status |
| account_id | UUID | FK → [accounts.id](http://accounts.id) | Parent account |
| last_contacted_at | TIMESTAMP WITH TZ |  | Last outreach |
| created_at | TIMESTAMP WITH TZ | NOT NULL, DEFAULT NOW() | Record creation |
| updated_at | TIMESTAMP WITH TZ | NOT NULL, DEFAULT NOW() | Last update — watched by trigger |

#### `personalization_cache`

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Cache entry identifier |
| entity_type | VARCHAR(50) | NOT NULL | Entity type (Contact, Account) |
| entity_id | UUID | NOT NULL | Reference to source entity |
| cache_key | VARCHAR(255) | NOT NULL | Cache lookup key |
| cached_value | JSONB |  | Cached personalization data |
| ttl_seconds | INTEGER | NOT NULL | Time-to-live — invalidated on embedding refresh |
| created_at | TIMESTAMP WITH TZ | NOT NULL | Cache entry creation |

#### `enrichment_queue`

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Queue entry identifier |
| entity_type | VARCHAR(50) | NOT NULL | Entity type to enrich |
| entity_id | UUID | NOT NULL | Entity to process |
| enrichment_type | VARCHAR(100) | NOT NULL | Type of enrichment (embedding_refresh, data_append) |
| priority | INTEGER | DEFAULT 5 | Processing priority (1=highest) |
| status | VARCHAR(50) | NOT NULL, DEFAULT 'pending' | Queue status: pending, processing, completed, failed |
| debounce_key | VARCHAR(255) |  | Debounce identifier — prevents duplicate refresh requests |
| scheduled_at | TIMESTAMP WITH TZ |  | When to process (supports debounce delay) |
| created_at | TIMESTAMP WITH TZ | NOT NULL | Queue entry creation |

#### `workflow_execution_logs`

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Log entry identifier |
| workflow_name | VARCHAR(255) | NOT NULL | Agent workflow name |
| action_name | VARCHAR(255) |  | Specific action executed |
| status | VARCHAR(50) | NOT NULL | Execution status |
| entity_type | VARCHAR(50) |  | Target entity type |
| entity_id | UUID |  | Target entity ID |
| input_payload | JSONB |  | Input data snapshot |
| output_payload | JSONB |  | Output data snapshot |
| token_usage | INTEGER |  | Tokens consumed |
| cost_usd | DECIMAL(10,6) |  | Cost in USD |
| error_message | TEXT |  | Error details |
| started_at | TIMESTAMP WITH TZ |  | Execution start |
| completed_at | TIMESTAMP WITH TZ |  | Execution end |

### ETL Pipeline Tables

#### `etl_token_map`

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Mapping identifier |
| source_token | VARCHAR(255) | NOT NULL, UNIQUE | External source token |
| canonical_entity_type | VARCHAR(50) | NOT NULL | Mapped entity type |
| canonical_entity_id | UUID | NOT NULL | Mapped entity ID |
| source_system | VARCHAR(100) | NOT NULL | Origin system identifier |
| created_at | TIMESTAMP WITH TZ | NOT NULL | Mapping creation |

#### `etl_ingestion_jobs`

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Job identifier |
| job_name | VARCHAR(255) | NOT NULL | Ingestion job name |
| source_system | VARCHAR(100) | NOT NULL | Data source system |
| status | VARCHAR(50) | NOT NULL | Job status |
| records_processed | BIGINT | DEFAULT 0 | Records processed in this run |
| records_failed | BIGINT | DEFAULT 0 | Records that failed processing |
| started_at | TIMESTAMP WITH TZ |  | Job start time |
| completed_at | TIMESTAMP WITH TZ |  | Job completion time |

---

## Agent Workflow Specification

<aside>
🤖

**Agent Type:** EnrichmentAgent (subtype of AgentWorkflow)

**Trigger:** `field_change` on Contact critical fields (job_title, company, seniority)

**Operates On:** Contact, VectorEmbedding, VectorStore

</aside>

### Workflow Sequence

1. **Trigger Detection** — `AgentTrigger` monitors `contacts.updated_at` for changes to critical fields
2. **Debounce Check** — Queue entry created in `enrichment_queue` with `debounce_key` = `embedding_refresh:{contact_id}`; if duplicate exists within debounce window, skip
3. **Embedding Invalidation** — Mark existing `VectorEmbedding` as `isStale = true` via `hasVectorEmbedding` relationship
4. **Embedding Regeneration** — Generate new embedding using configured `embeddingModel`; update `sourceText` with current contact data
5. **Vector Store Upsert** — Write refreshed embedding to `VectorStore` via `storedInVectorStore` relationship
6. **Freshness Update** — Set `isStale = false`, update `lastRefreshedAt` to current timestamp
7. **Cache Invalidation** — Invalidate related entries in `personalization_cache`
8. **Logging** — Write execution details to `workflow_execution_logs`

### Trigger Configuration

```json
{
  "triggerType": "field_change",
  "triggerSource": "enrichment_pipeline",
  "triggerCondition": "contacts.job_title OR contacts.company OR contacts.seniority CHANGED",
  "debounce_ms": 5000,
  "batch_size": 50,
  "max_concurrent": 10
}
```

### Agent Types Involved

| **Agent Subtype** | **Role in This Story** | **Trigger** |
| --- | --- | --- |
| **EnrichmentAgent** | Primary — detects contact field changes, regenerates embeddings, updates vector store | field_change on Contact |
| **ScoringAgent** | Secondary — may re-score contacts after embedding refresh to update personalization relevance | embedding_refreshed event |

---

## Competency Questions

These OWL competency questions validate that the ontology can answer the queries required by this user story:

1. **Which embeddings are stale?** → Query all instances classified as `StaleEmbedding`
2. **Is the embedding refresh agent healthy?** → Check if the agent is classified as `HealthyAgent` (completed action in last 24h)
3. **Is the agent failing?** → Check if the agent is classified as `FailingAgent` (failed action in last 24h)
4. **Are contacts data-quality compliant?** → Check if contacts are classified as `DataQualityCompliant` (all rules passed within cadence)
5. **Which contacts need embedding refresh?** → Join Contact → hasVectorEmbedding → VectorEmbedding where `isStale = true`
6. **What is the average embedding freshness?** → Aggregate `lastRefreshedAt` across all `VectorEmbedding` instances for a given `VectorStore`

---

## Policy Enforcement & Constraints

<aside>
🛡️

**Multi-Layered Defense** — Automated policy enforcement with graduated responses for constraint violations.

</aside>

### Debounce Policy

- **Constraint:** Prevent excessive embedding regeneration from rapid field changes
- **Mechanism:** `debounce_key` in `enrichment_queue` with configurable delay (default: 5000ms)
- **On Violation:** Duplicate requests are silently dropped; only the latest change is processed

### Embedding Freshness Policy

- **Constraint:** All embeddings must be refreshed within 30 days
- **Mechanism:** `FreshEmbedding` logical definition with temporal check
- **On Violation:** Graduated response — alert at 25 days, force-refresh at 30 days

### Agent Health Policy

- **Constraint:** Embedding refresh agent must complete at least one action every 24 hours
- **Mechanism:** `HealthyAgent` / `FailingAgent` classification
- **On Violation:** Graduated response — alert → retry → escalate → disable

### Data Quality Policy

- **Constraint:** All entities must pass attached quality rules within cadence
- **Mechanism:** `DataQualityCompliant` classification
- **On Violation:** Graduated response — flag → quarantine → block downstream processing

---

## Implementation Notes

### Critical Fields That Trigger Refresh

Fields on the `contacts` table that trigger embedding refresh when changed:

- `job_title` — Role changes affect personalization targeting
- `company` — Company changes affect account-level embeddings
- `seniority` — Seniority changes affect scoring and prioritization

### Debounce Strategy

- Use `debounce_key` pattern: `embedding_refresh:{contact_id}`
- Default debounce window: 5000ms (configurable via `platform_configuration`)
- Batch processing: up to 50 contacts per batch, max 10 concurrent batches

### Cache Invalidation Chain

When an embedding is refreshed:

1. Invalidate `personalization_cache` entries for the contact
2. Invalidate `personalization_cache` entries for the parent account (via `belongsToAccount`)
3. Downstream `ScoringAgent` may re-evaluate scores

### Monitoring Metrics

- **Embedding staleness rate** — % of embeddings where `isStale = true`
- **Refresh queue depth** — count of pending entries in `enrichment_queue`
- **Agent success rate** — ratio of `completed` to `failed` actions in last 24h
- **Average refresh latency** — time from trigger to embedding update
- **Debounce drop rate** — % of requests silently dropped by debounce

---

*Source: [OWL Ontology & Database Schema — B2B CRM Function-Level Breakdown](https://www.notion.so/OWL-Ontology-Database-Schema-B2B-CRM-Function-Level-Breakdown-792663446b2949588cad6ad45a1f27ff?pvs=21)*