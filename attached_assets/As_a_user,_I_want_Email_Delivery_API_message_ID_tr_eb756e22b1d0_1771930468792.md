# As a user, I want Email Delivery API message ID tracking so that emails are traceable to the sending platform

Description: Email Delivery API message IDs stored in campaign_emails database for each sent email; bidirectional sync between the CRM dashboard/CRM database and the Email Delivery API via the Workflow Engine; webhook events from the Email Delivery API matched to emails using message IDs; delivery and engagement events correlated to email records; Email Delivery API queries use message IDs for detailed delivery status; message ID used for troubleshooting delivery issues
User Function: View Email Delivery API message IDs per email, Query delivery status, Troubleshoot delivery issues, Match webhook events to emails, Audit email sending
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: platform_configuration, sys_schema_field_map, sys_source_systems
System DBs Tenant: deliverability_metrics, email_send_log, engagement_events, etl_ingestion_jobs, etl_token_map, workflow_execution_logs
User DBs: audit_logs_user_facing, campaign_emails
Status: Not started
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Data Integration

## Overview

This user story enables **Email Delivery API message ID tracking** so that every sent email is traceable back to the sending platform. Message IDs are stored in `campaign_emails`, synchronized bidirectionally between the CRM dashboard/database and the Email Delivery API via the Workflow Engine. Webhook events are matched using message IDs, and delivery/engagement events are correlated for troubleshooting and auditing.

---

## Relevant OWL Classes

### Core Campaign & Messaging Classes

| Class | Description | Relevance |
| --- | --- | --- |
| **Campaign** | Top-level marketing campaign entity | Parent container — each campaign has steps that generate emails with message IDs |
| **CampaignStep** | Individual step within a campaign (e.g. send email) | The execution unit that triggers email sends and generates message IDs |
| **EmailChannel** | Communication channel for email delivery | Defines the channel through which message IDs are issued by the Email Delivery API |

### Engagement Event Classes

| Class | Description | Relevance |
| --- | --- | --- |
| **EngagementEvent** *(superclass)* | Any engagement interaction | Parent class for all email delivery events tracked via message ID |
| **EmailOpen** | Email was opened | Matched to sent email via message ID |
| **EmailClick** | Link in email was clicked | Matched to sent email via message ID |
| **EmailReply** | Recipient replied to email | Matched to sent email via message ID |
| **EmailBounce** | Email bounced | Matched to sent email via message ID; critical for deliverability metrics |

### System & Integration Classes

| Class | Description | Relevance |
| --- | --- | --- |
| **SourceSystem** | External platform (e.g. Email Delivery API) | Represents the Email Delivery API as a registered source system |
| **SourceTokenMapping** | Maps external tokens to internal IDs | Maps Email Delivery API message IDs (external tokens) to internal CRM record IDs |
| **SchemaFieldMap** | Maps source fields to internal schema fields | Maps Email Delivery API webhook payload fields to internal `campaign_emails` and `engagement_events` columns |
| **IngestionJob** | ETL batch/streaming job | Processes incoming webhook events from the Email Delivery API |

### Workflow & Audit Classes

| Class | Description | Relevance |
| --- | --- | --- |
| **AgentWorkflow** | Automated workflow definition | Defines the bidirectional sync workflow between CRM and Email Delivery API |
| **AuditEntry** | Audit log record | Logs all email sending actions and message ID assignments for compliance |

### Domain Management Classes

| Class | Description | Relevance |
| --- | --- | --- |
| **EmailDomain** | Registered sending domain | Domain authentication for email deliverability |
| **DeliverabilityScore** | Domain/IP deliverability rating | Tracks sending reputation; correlated with bounce events via message IDs |

---

## Relevant Object Properties

| Object Property | Domain → Range | Relevance |
| --- | --- | --- |
| **usesChannel** | CampaignStep → EmailChannel | Links each campaign step to the email channel that issues message IDs |
| **triggeredByEvent** | AgentAction → EngagementEvent | Links workflow actions to the engagement events (opens, clicks, bounces) matched via message ID |
| **belongsToTenant** | *(multiple)* → Tenant | Tenant isolation — ensures message ID tracking is scoped per tenant |
| **executedByAgent** | AgentAction → AgentWorkflow | Links execution records to the sync workflow agent |
| **auditedBy** | *(multiple)* → AuditEntry | Connects email send actions and message ID assignments to audit trail |
| **mapsToInternal** | SourceTokenMapping → *(internal entity)* | Resolves an Email Delivery API message ID to its internal CRM record |
| **belongsToSourceSystem** | SourceTokenMapping → SourceSystem | Associates the token mapping with the Email Delivery API source system |
| **fieldMapsTo** | SchemaFieldMap → *(internal field)* | Maps Email Delivery API webhook fields to internal schema columns |
| **partOfIngestionJob** | *(event record)* → IngestionJob | Associates incoming webhook events with their ETL ingestion batch |

---

## Relevant Data Properties

### Campaign Data Properties

| Data Property | Type | Description |
| --- | --- | --- |
| `campaignName` | string | Name of the campaign |
| `startDate` | dateTime | Campaign start date |
| `endDate` | dateTime | Campaign end date |
| `totalSent` | integer | Count of emails sent (each with a unique message ID) |
| `totalOpens` | integer | Count of opens tracked via message ID webhook events |
| `totalClicks` | integer | Count of clicks tracked via message ID webhook events |
| `totalReplies` | integer | Count of replies tracked via message ID webhook events |
| `totalBounces` | integer | Count of bounces tracked via message ID webhook events |

### AgentAction Data Properties

| Data Property | Type | Description |
| --- | --- | --- |
| `actionName` | string | Name of the workflow action (e.g. "SendEmail", "SyncMessageID") |
| `actionType` | string | Type of action (e.g. "api_call", "webhook_process") |
| `statusValue` | string | Current status of the action |
| `startedAt` | dateTime | When the action began |
| `completedAt` | dateTime | When the action completed |
| `errorMessage` | string | Error details if the action failed |

### AgentWorkflow Data Properties

| Data Property | Type | Description |
| --- | --- | --- |
| `agentName` | string | Workflow agent name (e.g. "EmailDeliverySync") |
| `agentType` | string | Type of agent (e.g. "bidirectional_sync") |
| `triggerType` | string | What triggers the workflow (e.g. "webhook", "cron") |
| `triggerConfig_json` | JSON | Configuration for the trigger (e.g. webhook URL, cron schedule) |

### ETL / Token Resolution Data Properties

| Data Property | Type | Description |
| --- | --- | --- |
| `sourceSystemCode` | string | Identifier for the Email Delivery API source system |
| `sourceEntityType` | string | Entity type in source system (e.g. "message", "event") |
| `sourceToken` | string | The Email Delivery API message ID (external token) |
| `sourceFieldName` | string | Field name in the webhook payload |
| `targetFieldName` | string | Corresponding internal field name |
| `transformRule` | string | Transformation rule applied during mapping |
| `resolvedAt` | dateTime | When the token was successfully resolved |
| `unresolvedReason` | string | Reason a token could not be resolved |

---

## Database Table Schemas

### `sys_source_systems` *(Core System DB)*

Registers the Email Delivery API as an external source system.

| Column | Type | Constraints | Description |
| --- | --- | --- | --- |
| `id` | UUID | PK | Internal source system ID |
| `source_system_code` | VARCHAR | UNIQUE, NOT NULL | e.g. `"email_delivery_api"` |
| `source_system_name` | VARCHAR | NOT NULL | Human-readable name |
| `base_url` | VARCHAR |  | API base URL |
| `auth_method` | VARCHAR |  | Authentication method (e.g. API key, OAuth) |
| `is_active` | BOOLEAN | DEFAULT TRUE | Whether this source is active |
| `tenant_id` | UUID | FK → tenants | Tenant scope |
| `created_at` | TIMESTAMP | DEFAULT NOW() | Record creation timestamp |
| `updated_at` | TIMESTAMP |  | Last update timestamp |

### `sys_schema_field_map` *(Core System DB)*

Maps Email Delivery API webhook fields to internal CRM fields.

| Column | Type | Constraints | Description |
| --- | --- | --- | --- |
| `id` | UUID | PK | Internal mapping ID |
| `source_system_id` | UUID | FK → sys_source_systems | Link to Email Delivery API source system |
| `source_entity_type` | VARCHAR | NOT NULL | e.g. `"message"`, `"event"` |
| `source_field_name` | VARCHAR | NOT NULL | Field name in webhook payload |
| `target_table` | VARCHAR | NOT NULL | Internal target table (e.g. `campaign_emails`) |
| `target_field_name` | VARCHAR | NOT NULL | Internal column name |
| `transform_rule` | VARCHAR |  | Transformation logic |
| `is_active` | BOOLEAN | DEFAULT TRUE | Whether this mapping is active |
| `tenant_id` | UUID | FK → tenants | Tenant scope |

### `etl_token_map` *(Tenant DB)*

Maps Email Delivery API message IDs (external tokens) to internal CRM record IDs.

| Column | Type | Constraints | Description |
| --- | --- | --- | --- |
| `id` | UUID | PK | Internal token map ID |
| `source_system_id` | UUID | FK → sys_source_systems | Link to Email Delivery API |
| `source_entity_type` | VARCHAR | NOT NULL | e.g. `"message"` |
| `source_token` | VARCHAR | NOT NULL | **The Email Delivery API message ID** |
| `internal_entity_type` | VARCHAR | NOT NULL | e.g. `"campaign_email"` |
| `internal_entity_id` | UUID | NOT NULL | Internal CRM record ID |
| `resolved_at` | TIMESTAMP |  | When the mapping was established |
| `tenant_id` | UUID | FK → tenants | Tenant scope |

### `etl_ingestion_jobs` *(Tenant DB)*

Tracks ETL jobs that process incoming Email Delivery API webhook events.

| Column | Type | Constraints | Description |
| --- | --- | --- | --- |
| `id` | UUID | PK | Job ID |
| `source_system_id` | UUID | FK → sys_source_systems | Link to Email Delivery API |
| `job_type` | VARCHAR | NOT NULL | e.g. `"webhook_batch"`, `"full_sync"` |
| `status` | VARCHAR | NOT NULL | Job status (queued, running, completed, failed) |
| `records_processed` | INTEGER | DEFAULT 0 | Count of records processed |
| `records_failed` | INTEGER | DEFAULT 0 | Count of failed records |
| `started_at` | TIMESTAMP |  | Job start time |
| `completed_at` | TIMESTAMP |  | Job completion time |
| `error_log` | TEXT |  | Error details |
| `tenant_id` | UUID | FK → tenants | Tenant scope |

### `etl_unresolved_tokens` *(Tenant DB)*

Stores Email Delivery API message IDs that could not be resolved to internal records.

| Column | Type | Constraints | Description |
| --- | --- | --- | --- |
| `id` | UUID | PK | Record ID |
| `source_system_id` | UUID | FK → sys_source_systems | Link to Email Delivery API |
| `source_entity_type` | VARCHAR | NOT NULL | e.g. `"message"` |
| `source_token` | VARCHAR | NOT NULL | The unresolved message ID |
| `ingestion_job_id` | UUID | FK → etl_ingestion_jobs | Job that encountered this token |
| `unresolved_reason` | VARCHAR |  | Why resolution failed |
| `retry_count` | INTEGER | DEFAULT 0 | Number of resolution attempts |
| `created_at` | TIMESTAMP | DEFAULT NOW() | When first encountered |
| `tenant_id` | UUID | FK → tenants | Tenant scope |

### `cache_token_lookup` *(Tenant DB)*

Caches frequently accessed token-to-internal-ID lookups for performance.

| Column | Type | Constraints | Description |
| --- | --- | --- | --- |
| `source_system_id` | UUID | FK → sys_source_systems | Link to Email Delivery API |
| `source_token` | VARCHAR | NOT NULL | The message ID |
| `internal_entity_id` | UUID | NOT NULL | Resolved internal ID |
| `cached_at` | TIMESTAMP | DEFAULT NOW() | Cache entry timestamp |
| `expires_at` | TIMESTAMP |  | Cache expiry |
| `tenant_id` | UUID | FK → tenants | Tenant scope |

---

## Logical Definitions

### ResolvedToken

> A **ResolvedToken** is a `SourceTokenMapping` where the `resolvedAt` timestamp is **not null** — meaning the Email Delivery API message ID has been successfully mapped to an internal CRM record.
> 

```
EquivalentClasses(
  ResolvedToken,
  SourceTokenMapping AND (resolvedAt SOME xsd:dateTime)
)
```

### UnresolvedToken

> An **UnresolvedToken** is a `SourceTokenMapping` where the `resolvedAt` timestamp **is null** and an `unresolvedReason` **exists** — meaning the Email Delivery API message ID could not yet be mapped.
> 

```
EquivalentClasses(
  UnresolvedToken,
  SourceTokenMapping AND (NOT (resolvedAt SOME xsd:dateTime)) AND (unresolvedReason SOME xsd:string)
)
```

---

## Relevant Competency Questions

These competency questions validate that the ontology supports the queries needed for this user story:

| # | Competency Question | Relevance to This User Story |
| --- | --- | --- |
| **CQ-9** | *Given a source system code and an external token, can we resolve the internal entity?* | Core query: given an Email Delivery API message ID, find the internal `campaign_email` record |
| **CQ-10** | *Which tokens from a given source system remain unresolved?* | Identifies message IDs from the Email Delivery API that haven't been matched to internal records |
| **CQ-11** | *What is the resolution rate for tokens per source system?* | Measures how effectively Email Delivery API message IDs are being resolved |
| **CQ-12** | *For a given ingestion job, how many tokens were resolved vs. unresolved?* | Per-job visibility into webhook event processing success |

---

## ETL Ingestion Sequence *(3-Phase Process)*

The following sequence governs how Email Delivery API webhook events are ingested and message IDs are resolved:

### Phase 1 — Receive & Validate

1. Email Delivery API sends webhook event containing `message_id`
2. System validates webhook signature and payload schema
3. Ingestion job record created in `etl_ingestion_jobs` with status `queued`
4. Raw event payload stored for processing

### Phase 2 — Token Resolution

1. Extract `message_id` from webhook payload
2. Look up `message_id` in `cache_token_lookup` for fast resolution
3. If cache miss → query `etl_token_map` for existing mapping
4. If mapping found → **ResolvedToken** — link event to internal `campaign_email` record
5. If no mapping found → insert into `etl_unresolved_tokens` with reason; schedule retry
6. Update `cache_token_lookup` with successful resolutions

### Phase 3 — Event Processing & Correlation

1. Resolved events written to `engagement_events` (opens, clicks, replies, bounces)
2. `deliverability_metrics` updated with bounce/delivery data
3. `campaign_emails` record updated with latest delivery status
4. `workflow_execution_logs` updated with sync action results
5. `audit_logs_user_facing` entry created for traceability
6. Ingestion job status updated to `completed` (or `failed` with error log)

```mermaid
sequenceDiagram
    participant EDA as Email Delivery API
    participant WH as Webhook Handler
    participant ETL as ETL Engine
    participant TM as Token Map
    participant Cache as Cache Lookup
    participant DB as CRM Database

    EDA->>WH: Webhook event (message_id, event_type)
    WH->>ETL: Validate & create ingestion job
    ETL->>Cache: Lookup message_id
    alt Cache Hit
        Cache-->>ETL: internal_entity_id
    else Cache Miss
        ETL->>TM: Query etl_token_map
        alt Resolved
            TM-->>ETL: internal_entity_id
            ETL->>Cache: Update cache
        else Unresolved
            ETL->>TM: Insert to etl_unresolved_tokens
        end
    end
    ETL->>DB: Write engagement_event
    ETL->>DB: Update campaign_emails
    ETL->>DB: Update deliverability_metrics
    ETL->>DB: Log to audit_logs_user_facing
```

---

## Status Models

### CampaignStatus

Governs the lifecycle of a campaign whose emails generate message IDs.

```mermaid
stateDiagram-v2
    [*] --> Draft
    Draft --> Scheduled
    Scheduled --> Active
    Active --> Paused
    Paused --> Active
    Active --> Completed
    Completed --> [*]
```

| Status | Description |
| --- | --- |
| **Draft** | Campaign created but not scheduled |
| **Scheduled** | Campaign queued for future send |
| **Active** | Emails being sent; message IDs actively generated |
| **Paused** | Sending temporarily halted |
| **Completed** | All emails sent; message IDs finalized |

### AgentActionStatus

Governs the lifecycle of workflow actions (e.g. bidirectional sync, webhook processing).

```mermaid
stateDiagram-v2
    [*] --> queued
    queued --> running
    running --> completed
    running --> failed
    failed --> retrying
    retrying --> running
    completed --> [*]
```

| Status | Description |
| --- | --- |
| **queued** | Action waiting to execute |
| **running** | Action in progress (e.g. syncing message IDs) |
| **completed** | Action finished successfully |
| **failed** | Action encountered an error |
| **retrying** | Failed action being retried |

---

## OWL Keys (Uniqueness Constraints)

These keys ensure data integrity for message ID tracking:

| Key Declaration | Constraint | Relevance |
| --- | --- | --- |
| `HasKey(Campaign campaignName, belongsToTenant)` | A campaign is uniquely identified by its name within a tenant | Ensures unique campaign scoping for message ID aggregation |
| `HasKey(SourceTokenMapping sourceSystemCode, sourceEntityType, sourceToken)` | A token mapping is uniquely identified by source system + entity type + token | **Ensures each Email Delivery API message ID maps to exactly one internal record per entity type** |

---

## Disjointness Axioms

```
DisjointClasses(EmailChannel, LinkedInChannel, WhatsAppChannel, SMSChannel)
```

This ensures that `EmailChannel` is mutually exclusive with other channel types — an email message ID from the Email Delivery API can only be associated with the email channel, preventing cross-channel contamination of tracking data.

---

## Implementation Checklist

Based on the ontology data above, the following must be implemented to execute this user story:

- [ ]  Register Email Delivery API in `sys_source_systems` with appropriate `source_system_code`
- [ ]  Configure field mappings in `sys_schema_field_map` for webhook payload → internal schema
- [ ]  Implement token resolution pipeline using `etl_token_map` and `cache_token_lookup`
- [ ]  Set up `etl_ingestion_jobs` to track webhook processing batches
- [ ]  Handle unresolved tokens via `etl_unresolved_tokens` with retry logic
- [ ]  Store message IDs in `campaign_emails` upon email send
- [ ]  Process engagement events (open, click, reply, bounce) via message ID correlation
- [ ]  Update `deliverability_metrics` from bounce/delivery webhook events
- [ ]  Implement bidirectional sync `AgentWorkflow` between CRM and Email Delivery API
- [ ]  Create audit trail entries in `audit_logs_user_facing` for all message ID operations
- [ ]  Expose message ID per email in the user-facing CRM dashboard
- [ ]  Build query interface for delivery status lookup by message ID
- [ ]  Implement troubleshooting view matching webhook events to emails via message ID