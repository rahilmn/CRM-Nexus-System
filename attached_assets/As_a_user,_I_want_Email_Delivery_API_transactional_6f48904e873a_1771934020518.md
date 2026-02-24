# As a user, I want Email Delivery API transactional webhooks ingested in real-time so that engagement events update contact records immediately

Description: Stream Email Delivery API webhook events (opens, clicks, bounces, spam complaints, unsubscribes) via the Workflow Engine to CRM database engagement_events table in real-time; enriches contact engagement history in CRM dashboards and triggers sequence state updates for immediate response to engagement signals
User Function: Monitor webhook delivery status, Review real-time engagement feeds, Configure webhook retry logic, Troubleshoot failed webhook ingestion
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: platform_configuration, sys_source_systems
System DBs Tenant: email_send_log, engagement_events, etl_ingestion_jobs, etl_token_map, etl_unresolved_tokens, sequence_state, workflow_execution_logs
User DBs: campaign_analytics, contacts, engagement_history_view, sequences
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Data Integration

## Execution Reference — OWL Ontology & Schema Data

> **Source**: [OWL Ontology & Database Schema — B2B CRM Function-Level Breakdown](https://www.notion.so/OWL-Ontology-Database-Schema-B2B-CRM-Function-Level-Breakdown-792663446b2949588cad6ad45a1f27ff?pvs=21)
> 

> **User Story**: As a user, I want Email Delivery API transactional webhooks ingested in real-time so that engagement events update contact records immediately
> 

> **Module**: Data Integration | **Criticality**: Core | **Intelligence Level**: Simple/Cron/Rules-Based
> 

---

## 1. OWL Class Taxonomy (Relevant Hierarchy)

### 1.1 Engagement Domain

```
EngagementEvent (Abstract)
  ├── EmailOpen
  ├── EmailClick
  ├── EmailReply
  ├── EmailBounce
  ├── EmailUnsubscribe
  └── SpamComplaint
AttributionTouch
LeadScore
NotificationEvent
```

- **EngagementEvent** is the core class for all webhook-ingested events
- Each subclass represents a distinct webhook event type from the Email Delivery API
- All subclasses inherit the `engagement_events` table schema and add type-specific fields

### 1.2 Data Management / Ingestion Domain

```
DataIngestion (Abstract)
  └── APISync
SourceSystem
SourceTokenMapping
  ├── ResolvedToken (Defined Class)
  └── UnresolvedToken (Defined Class)
SchemaFieldMap
IngestionJob
```

- **APISync** — the webhook ingestion workflow is an instance of this class
- **SourceSystem** — the Email Delivery API platform registered in `sys_source_systems`
- **SourceTokenMapping** — maps external webhook IDs (e.g., `message_id`, `recipient_email`) to internal CRM entity IDs
- **IngestionJob** — tracks each webhook batch processing run

### 1.3 AI Agent Domain

```
AgentWorkflow
  └── IngestionAgent
AgentAction
AgentTrigger
```

- **IngestionAgent** — the agent workflow that orchestrates webhook event processing
- **AgentAction** — individual processing steps (validate, resolve tokens, upsert, update sequence state)
- **AgentTrigger** — the webhook endpoint trigger that fires the ingestion agent

### 1.4 Domain Management

```
EmailDomain
WarmupSchedule
DeliverabilityScore
```

- Relevant for enriching bounce/spam complaint events with domain-level deliverability context

### 1.5 Compliance

```
ConsentRecord
DataSubjectRequest
AuditEntry
SuppressionList
SuppressionEntry
```

- **SuppressionList / SuppressionEntry** — must be checked during ingestion to suppress events for opted-out contacts
- **SuppressedContact ≡ Contact and (suppressedBy some SuppressionList)** — defined class for filtering

---

## 2. Object Properties (Relationships)

| **Property** | **Domain → Range** | **Characteristics** | **Relevance** |
| --- | --- | --- | --- |
| `triggeredByEvent` | CampaignStep → EngagementEvent | — | Links sequence steps to incoming webhook events |
| `belongsToTenant` | Account/Contact/Deal/Campaign → Tenant | Functional | Every ingested event must be tenant-scoped |
| `hasAgentAction` | AgentWorkflow → AgentAction | — | Links IngestionAgent to its processing actions |
| `agentTriggeredBy` | AgentAction → AgentTrigger | — | Connects actions to the webhook trigger event |
| `partOfIngestionJob` | SourceTokenMapping → IngestionJob | — | Associates token resolution with the batch job |
| `mapsToInternal` | SourceTokenMapping → owl:Thing | Functional | Core token resolution — maps external ID to internal entity |
| `belongsToSourceSystem` | SourceTokenMapping → SourceSystem | Functional | Scopes token to the Email Delivery API source system |
| `executedByAgent` | owl:Thing → AgentWorkflow | — | Marks ingested events as processed by the IngestionAgent |
| `triggersNotification` | EngagementEvent → NotificationRule | — | Fires notifications on bounce/spam events |
| `agentOperatesOn` | AgentWorkflow → owl:Thing | — | Declares the IngestionAgent operates on EngagementEvent entities |
| `suppressedBy` | Contact → SuppressionList | — | Suppression check before writing engagement events |

---

## 3. Data Properties (Per Entity)

### 3.1 EngagementEvent (→ `engagement_events` table)

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| event_id | UUID PK | Unique engagement event identifier |
| tenant_id | UUID FK | Tenant scope (→ [tenants.id](http://tenants.id)) |
| contact_id | UUID FK | Resolved contact (→ [contacts.id](http://contacts.id)) |
| event_type | VARCHAR | One of: `email_open`, `email_click`, `email_reply`, `email_bounce`, `email_unsubscribe`, `spam_complaint` |
| event_source | VARCHAR | Source system identifier (e.g., `sendgrid`, `mailgun`) |
| event_timestamp | TIMESTAMPTZ | When the event occurred at the email provider |
| campaign_id | UUID FK NULL | Associated campaign if applicable |
| sequence_id | UUID FK NULL | Associated sequence if applicable |
| sequence_step_id | UUID FK NULL | Specific sequence step |
| email_send_log_id | UUID FK NULL | Link to original send record (→ email_send_[log.id](http://log.id)) |
| metadata_json | JSONB | Raw webhook payload and provider-specific metadata |
| ip_address | INET NULL | IP of the engagement action (opens/clicks) |
| user_agent | TEXT NULL | Browser/client user agent string |
| link_url | TEXT NULL | Clicked URL (for click events) |
| bounce_type | VARCHAR NULL | `hard` or `soft` (for bounce events) |
| bounce_reason | TEXT NULL | Provider bounce reason message |
| is_processed | BOOLEAN | Whether downstream updates (sequence state, lead score) have been applied |
| created_at | TIMESTAMPTZ | Record creation timestamp |

### 3.2 AgentWorkflow (→ `agent_workflows` table)

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| agentName | VARCHAR | e.g., `email_webhook_ingestion_agent` |
| agentType | VARCHAR | `ingestion` |
| triggerType | VARCHAR | `webhook` |
| triggerConfig_json | JSONB | Webhook endpoint config, retry policy, auth headers |
| inputSchema_json | JSONB | Expected webhook payload schema |
| outputSchema_json | JSONB | Output schema (engagement_events record) |
| operatesOnEntities | VARCHAR[] | `["EngagementEvent", "SourceTokenMapping", "SequenceState"]` |
| retryPolicy | JSONB | Retry config: max_retries, backoff_strategy, dead_letter_queue |
| isActive | BOOLEAN | Whether this agent is currently enabled |
| llmModel | VARCHAR NULL | Not applicable for rules-based ingestion (NULL) |
| maxTokenBudget | INTEGER NULL | NULL for non-LLM agent |
| timeoutSeconds | INTEGER | Max processing time per webhook batch |

### 3.3 AgentAction (→ `agent_actions` table)

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| actionName | VARCHAR | e.g., `validate_webhook`, `resolve_tokens`, `upsert_event`, `update_sequence_state` |
| actionType | VARCHAR | `transform`, `resolve`, `upsert`, `update` |
| targetEntityType | VARCHAR | Entity being acted on |
| statusValue | VARCHAR | `queued` → `running` → `completed` | `failed` | `retrying` |
| startedAt | TIMESTAMPTZ | Action start time |
| completedAt | TIMESTAMPTZ | Action completion time |
| errorMessage | TEXT NULL | Error details on failure |
| tokenUsage | INTEGER NULL | NULL for rules-based |
| costUSD | DECIMAL NULL | NULL for rules-based |

### 3.4 AgentTrigger (→ `agent_triggers` table)

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| triggerName | VARCHAR | `email_delivery_webhook_trigger` |
| triggerSource | VARCHAR | `webhook_endpoint` |
| triggerCondition | JSONB | Webhook event type filter and validation rules |
| lastFiredAt | TIMESTAMPTZ | Last webhook received timestamp |
| fireCount | BIGINT | Total webhooks received |
| isEnabled | BOOLEAN | Whether trigger is active |

### 3.5 NotificationRule (→ `notification_rules` table)

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| ruleName | VARCHAR | e.g., `hard_bounce_alert`, `spam_complaint_alert` |
| triggerEventType | VARCHAR | `email_bounce`, `spam_complaint` |
| conditionExpr | JSONB | e.g., `{"bounce_type": "hard"}` or `{"event_count_threshold": 3}` |
| notifyChannel | VARCHAR | `email`, `slack`, `in_app` |
| notifyRecipient | VARCHAR | Target user/channel for notification |
| messageTemplate | TEXT | Notification message template with variable substitution |
| isEnabled | BOOLEAN | Whether rule is active |

### 3.6 SuppressionList & SuppressionEntry

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| suppressionListName | VARCHAR | e.g., `global_unsubscribe`, `bounce_suppression` |
| suppressionReason | VARCHAR | `hard_bounce`, `spam_complaint`, `manual_unsubscribe` |
| suppressedEntity | UUID FK | Contact or email address being suppressed |
| suppressedAt | TIMESTAMPTZ | When suppression was applied |
| suppressionScope | VARCHAR | `tenant`, `global` |

---

## 4. Logical Definitions (OWL Defined Classes)

<aside>
🔑

These defined classes are critical for automated classification and query logic during ingestion.

</aside>

### Token Resolution

```
ResolvedToken ≡ SourceTokenMapping 
  AND (mapsToInternal SOME owl:Thing) 
  AND (resolvedAt SOME xsd:dateTime)
```

```
UnresolvedToken ≡ SourceTokenMapping 
  AND (NOT (mapsToInternal SOME owl:Thing)) 
  AND (unresolvedReason SOME xsd:string)
```

### Agent Health

```
HealthyAgent ≡ AgentWorkflow 
  AND (isActive VALUE true) 
  AND (hasAgentAction SOME (AgentAction 
    AND (statusValue VALUE "completed") 
    AND (completedAt SOME xsd:dateTime[> NOW - 24hours])))
```

```
FailingAgent ≡ AgentWorkflow 
  AND (isActive VALUE true) 
  AND (hasAgentAction SOME (AgentAction 
    AND (statusValue VALUE "failed") 
    AND (completedAt SOME xsd:dateTime[> NOW - 24hours])))
```

### Contact Suppression

```
SuppressedContact ≡ Contact 
  AND (suppressedBy SOME SuppressionList)
```

---

## 5. Database Tables — Full Schemas

### 5.1 Tier 1: Source System Registration

**`sys_source_systems`** — Registers the Email Delivery API as a known source

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK, DEFAULT gen_random_uuid() | Unique source system ID |
| tenant_id | UUID | FK → [tenants.id](http://tenants.id), NOT NULL | Owning tenant |
| system_code | VARCHAR(50) | NOT NULL | e.g., `sendgrid`, `mailgun`, `ses` |
| system_name | VARCHAR(255) | NOT NULL | Human-readable name |
| base_url | TEXT | NULL | API base URL |
| auth_method | VARCHAR(50) | NOT NULL | `api_key`, `oauth2`, `webhook_secret` |
| auth_credentials_vault_key | TEXT | NOT NULL | Vault reference for credentials (never plaintext) |
| is_active | BOOLEAN | DEFAULT true | Whether source is enabled |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | Registration timestamp |
| updated_at | TIMESTAMPTZ | DEFAULT NOW() | Last update timestamp |

**`sys_schema_field_map`** — Maps external webhook fields to internal schema

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Unique mapping ID |
| source_system_id | UUID | FK → sys_source_[systems.id](http://systems.id) | Which source system |
| source_entity_type | VARCHAR | NOT NULL | e.g., `webhook_event` |
| source_field_name | VARCHAR | NOT NULL | Field name in webhook payload |
| internal_table | VARCHAR | NOT NULL | `engagement_events` |
| internal_column | VARCHAR | NOT NULL | Target column in engagement_events |
| field_type | VARCHAR | NOT NULL | `direct` | `token_ref` | `transform` |
| transform_function | TEXT | NULL | Transformation expression if field_type = `transform` |
| is_required | BOOLEAN | DEFAULT false | Whether field is required for valid ingestion |

### 5.2 Tier 2: Token Mapping

**`etl_token_map`** — Core token resolution table

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Unique token mapping ID |
| tenant_id | UUID | FK → [tenants.id](http://tenants.id), NOT NULL | Tenant scope |
| source_system_id | UUID | FK → sys_source_[systems.id](http://systems.id), NOT NULL | Source system reference |
| source_entity_type | VARCHAR | NOT NULL | e.g., `contact`, `message`, `campaign` |
| source_token | VARCHAR | NOT NULL | External system ID (e.g., provider's message_id) |
| internal_entity_type | VARCHAR | NOT NULL | Target CRM entity type |
| internal_entity_id | UUID | NULL | Resolved internal ID (NULL if unresolved) |
| resolved_at | TIMESTAMPTZ | NULL | When resolution occurred |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | Token mapping creation time |

**Unique constraint**: `(tenant_id, source_system_id, source_entity_type, source_token)`

### 5.3 Tier 3: Operational Tables

**`etl_ingestion_jobs`** — Tracks webhook batch processing runs

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Job ID |
| tenant_id | UUID | FK → [tenants.id](http://tenants.id) | Tenant scope |
| source_system_id | UUID | FK → sys_source_[systems.id](http://systems.id) | Source system |
| job_type | VARCHAR | NOT NULL | `webhook_ingestion` |
| entity_type | VARCHAR | NOT NULL | `engagement_event` |
| status | VARCHAR | NOT NULL | `pending` → `running` → `completed` | `failed` | `partial` |
| total_records | INTEGER | DEFAULT 0 | Total events in batch |
| records_created | INTEGER | DEFAULT 0 | New events inserted |
| records_updated | INTEGER | DEFAULT 0 | Existing events updated |
| records_skipped | INTEGER | DEFAULT 0 | Duplicate/suppressed events |
| records_unresolved | INTEGER | DEFAULT 0 | Events with unresolvable tokens |
| error_log_json | JSONB | NULL | Structured error log for failures |
| started_at | TIMESTAMPTZ | NULL | Job start time |
| completed_at | TIMESTAMPTZ | NULL | Job end time |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | Record creation |

**`etl_unresolved_tokens`** — Queue for tokens that failed resolution

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| id | UUID | PK | Unresolved token record ID |
| tenant_id | UUID | FK → [tenants.id](http://tenants.id) | Tenant scope |
| ingestion_job_id | UUID | FK → etl_ingestion_[jobs.id](http://jobs.id) | Originating job |
| source_system_id | UUID | FK → sys_source_[systems.id](http://systems.id) | Source system |
| source_entity_type | VARCHAR | NOT NULL | Entity type that couldn't be resolved |
| source_token | VARCHAR | NOT NULL | The unresolvable external ID |
| unresolved_reason | VARCHAR | NOT NULL | `not_found`, `ambiguous_match`, `invalid_format` |
| retry_count | INTEGER | DEFAULT 0 | Resolution retry attempts |
| resolved_at | TIMESTAMPTZ | NULL | When eventually resolved (NULL if still pending) |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | Record creation |

### 5.4 Tier 5: Performance Cache

**`cache_token_lookup`** — Hot cache for frequently resolved tokens

| **Column** | **Type** | **Constraints** | **Description** |
| --- | --- | --- | --- |
| cache_key | VARCHAR | PK | Composite: `{tenant_id}:{source_system}:{entity_type}:{token}` |
| internal_entity_id | UUID | NOT NULL | Resolved internal ID |
| internal_entity_type | VARCHAR | NOT NULL | Target entity type |
| hit_count | BIGINT | DEFAULT 0 | Cache hit counter |
| last_accessed_at | TIMESTAMPTZ | DEFAULT NOW() | Last cache access |
| expires_at | TIMESTAMPTZ | NOT NULL | Cache TTL expiration |

### 5.5 Supporting Tables (Referenced)

- **`email_send_log`** — Original outbound email records; webhook events link back via `email_send_log_id`
- **`workflow_execution_logs`** — Logs for the Workflow Engine orchestration layer
- **`sequence_state`** — Current state of active sequences; updated when engagement events indicate opens/clicks/replies
- **`contacts`** — User-facing contact records enriched by engagement data
- **`engagement_history_view`** — Materialized or virtual view aggregating engagement events per contact
- **`sequences`** — Sequence definitions; referenced by engagement events for attribution
- **`campaign_analytics`** — Aggregated campaign performance updated by engagement event counts

---

## 6. ETL Ingestion Pipeline — Webhook Flow

<aside>
⚙️

**Pipeline Type**: Real-time webhook → Workflow Engine → engagement_events

**field_type Logic**: `direct` (copy as-is), `token_ref` (resolve via etl_token_map), `transform` (apply function)

</aside>

### 6.1 Ingestion Sequence

```mermaid
sequenceDiagram
    participant ESP as Email Service Provider
    participant WH as Webhook Endpoint
    participant WE as Workflow Engine
    participant IA as Ingestion Agent
    participant TM as etl_token_map
    participant EE as engagement_events
    participant SS as sequence_state
    participant UT as etl_unresolved_tokens

    ESP->>WH: POST webhook event payload
    WH->>WE: Validate signature & queue event
    WE->>IA: Trigger IngestionAgent
    IA->>IA: 1. Parse & validate payload against inputSchema
    IA->>IA: 2. Map fields via sys_schema_field_map (direct/token_ref/transform)
    IA->>TM: 3. Resolve token_ref fields (contact email → contact_id, message_id → email_send_log_id)
    alt Token resolved
        TM-->>IA: Return internal_entity_id
        IA->>EE: 4. INSERT engagement_event with resolved FKs
        IA->>SS: 5. Update sequence_state if sequence-linked
    else Token unresolved
        TM-->>IA: No match found
        IA->>UT: 4b. Queue to etl_unresolved_tokens
    end
    IA->>IA: 6. Check suppression list
    IA->>IA: 7. Fire notification rules (bounces/spam)
    IA->>WE: 8. Log to workflow_execution_logs & etl_ingestion_jobs
```

### 6.2 Field Mapping Strategy (sys_schema_field_map entries)

| **Source Field (Webhook)** | **field_type** | **Internal Column** | **Notes** |
| --- | --- | --- | --- |
| event_type | `direct` | event_type | Map provider enum to internal enum |
| timestamp | `transform` | event_timestamp | Convert to UTC TIMESTAMPTZ |
| recipient_email | `token_ref` | contact_id | Resolve email → contact via etl_token_map |
| message_id | `token_ref` | email_send_log_id | Resolve provider message_id → email_send_[log.id](http://log.id) |
| campaign_id | `token_ref` | campaign_id | Resolve external campaign ID → internal |
| ip | `direct` | ip_address | Copy as-is |
| useragent | `direct` | user_agent | Copy as-is |
| url | `direct` | link_url | For click events only |
| bounce_classification | `transform` | bounce_type | Map provider codes to `hard`/`soft` |
| bounce_description | `direct` | bounce_reason | Copy provider description |
| raw_payload | `transform` | metadata_json | Store full original webhook as JSONB |

### 6.3 Token Resolution Sequence (from OWL ETL Phases)

1. **Cache check** → Query `cache_token_lookup` with composite key `{tenant_id}:{source_system}:{entity_type}:{token}`
2. **Cache hit** → Return `internal_entity_id`, increment `hit_count`
3. **Cache miss** → Query `etl_token_map` with `(tenant_id, source_system_id, source_entity_type, source_token)`
4. **Token found** → Return `internal_entity_id`, write to `cache_token_lookup`
5. **Token not found** → Write to `etl_unresolved_tokens` with reason `not_found`, increment `records_unresolved` on ingestion job

---

## 7. Competency Questions (from OWL Ontology)

<aside>
🧪

These questions validate correct implementation of this user story.

</aside>

**CQ #9**: *"Which external tokens from source system X are still unresolved?"*

```sql
SELECT source_token, source_entity_type, unresolved_reason, retry_count
FROM etl_unresolved_tokens
WHERE source_system_id = :source_system_id
  AND tenant_id = :tenant_id
  AND resolved_at IS NULL
ORDER BY created_at DESC;
```

**CQ #10**: *"What is the resolution rate for tokens from a given source system?"*

```sql
SELECT 
  COUNT(*) FILTER (WHERE internal_entity_id IS NOT NULL) AS resolved,
  COUNT(*) FILTER (WHERE internal_entity_id IS NULL) AS unresolved,
  ROUND(COUNT(*) FILTER (WHERE internal_entity_id IS NOT NULL)::decimal / COUNT(*) * 100, 2) AS resolution_rate_pct
FROM etl_token_map
WHERE source_system_id = :source_system_id
  AND tenant_id = :tenant_id;
```

**CQ #11**: *"What engagement events were ingested in the last N hours?"*

```sql
SELECT event_id, event_type, contact_id, event_timestamp, is_processed
FROM engagement_events
WHERE tenant_id = :tenant_id
  AND created_at >= NOW() - INTERVAL ':n hours'
ORDER BY event_timestamp DESC;
```

**CQ #12**: *"What is the status of the latest ingestion job for webhook events?"*

```sql
SELECT id, status, total_records, records_created, records_updated, 
       records_skipped, records_unresolved, error_log_json,
       started_at, completed_at
FROM etl_ingestion_jobs
WHERE tenant_id = :tenant_id
  AND source_system_id = :source_system_id
  AND job_type = 'webhook_ingestion'
ORDER BY created_at DESC
LIMIT 1;
```

---

## 8. Status Models & Lifecycle

### 8.1 AgentAction Status Flow

```mermaid
stateDiagram-v2
    [*] --> queued
    queued --> running
    running --> completed
    running --> failed
    failed --> retrying
    retrying --> running
    retrying --> failed: max retries exceeded
    completed --> [*]
    failed --> [*]: dead letter queue
```

### 8.2 Ingestion Job Status Flow

```mermaid
stateDiagram-v2
    [*] --> pending
    pending --> running
    running --> completed: all records processed
    running --> partial: some records unresolved
    running --> failed: critical error
    partial --> [*]
    completed --> [*]
    failed --> [*]
```

---

## 9. Automated Policy Enforcement (OWL Rules)

| **Policy** | **Trigger** | **Action** |
| --- | --- | --- |
| Hard bounce suppression | `event_type = 'email_bounce' AND bounce_type = 'hard'` | Add contact to suppression list with reason `hard_bounce` |
| Spam complaint suppression | `event_type = 'spam_complaint'` | Add contact to suppression list with reason `spam_complaint`, pause active sequences |
| Unsubscribe processing | `event_type = 'email_unsubscribe'` | Update consent record, add to suppression list with reason `manual_unsubscribe` |
| Sequence state update | `event_type IN ('email_open', 'email_click', 'email_reply')` | Update `sequence_state` to reflect engagement, trigger next step evaluation |
| Tenant isolation | Every ingested event | Validate `tenant_id` exists and matches source system registration; reject if mismatch |
| Duplicate detection | Every ingested event | Check idempotency key (`source_system + message_id + event_type + timestamp`); skip if duplicate |

---

## 10. User Functions & Downstream Impact

| **User Function** | **Tables Read** | **Depends On** |
| --- | --- | --- |
| Monitor webhook delivery status | etl_ingestion_jobs, workflow_execution_logs | Job status tracking, error_log_json |
| Review real-time engagement feeds | engagement_events, engagement_history_view, contacts | Successful event ingestion with resolved contact_id |
| Configure webhook retry logic | agent_workflows (triggerConfig_json, retryPolicy) | AgentWorkflow configuration |
| Troubleshoot failed webhook ingestion | etl_unresolved_tokens, etl_ingestion_jobs, workflow_execution_logs | Unresolved token queue, error logs |

---

## 11. Implementation Checklist

- [ ]  Register Email Delivery API in `sys_source_systems` with webhook auth method
- [ ]  Configure `sys_schema_field_map` entries for all webhook payload fields (see Section 6.2)
- [ ]  Deploy webhook endpoint with signature validation
- [ ]  Create `IngestionAgent` workflow with webhook trigger
- [ ]  Implement field mapping engine (direct / token_ref / transform)
- [ ]  Implement token resolution with cache-first strategy (cache → etl_token_map → unresolved queue)
- [ ]  Wire up `engagement_events` INSERT with all resolved foreign keys
- [ ]  Implement `sequence_state` update logic on open/click/reply events
- [ ]  Implement suppression check against `SuppressionList` before final write
- [ ]  Implement automated suppression for hard bounces, spam complaints, unsubscribes
- [ ]  Configure notification rules for bounce/spam alert events
- [ ]  Implement idempotency / duplicate detection logic
- [ ]  Implement `etl_ingestion_jobs` tracking with record counts
- [ ]  Implement dead-letter queue for permanently failed events
- [ ]  Create/update `engagement_history_view` to include new event types
- [ ]  Validate tenant isolation on all ingested events