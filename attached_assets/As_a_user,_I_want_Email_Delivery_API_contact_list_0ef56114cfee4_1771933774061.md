# As a user, I want Email Delivery API contact list sync conflicts resolved automatically so that suppression lists stay consistent across systems

Description: Bi-directional sync between the Email Delivery API contact lists and CRM database suppression_lists via the Workflow Engine using conflict resolution rules (CRM database as master for suppressions); ensures unsubscribes, bounces, and manual suppressions propagate to the Email Delivery API to prevent compliance violations
User Function: Review sync conflict logs, Approve conflict resolution rules, Monitor suppression list accuracy, Audit cross-system consistency
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: compliance_regulations, platform_configuration, sys_schema_field_map, sys_source_systems
System DBs Tenant: bounce_history, conflict_detection, etl_ingestion_jobs, etl_token_map, suppression_lists, workflow_execution_logs
User DBs: audit_logs_user_facing, contacts
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Data Integration

## Relevant OWL Classes

| **Class** | **Parent Class** | **Relevance** |
| --- | --- | --- |
| `SuppressionList` | MarketingAction | Core entity — the suppression list synced bi-directionally with Email Delivery API |
| `SuppressionEntry` | DataManagement | Individual suppression record within a suppression list (unsubscribe, bounce, complaint, etc.) |
| `APISync` | DataIngestion | API-based sync mechanism — parent class for bi-directional sync operations with Email Delivery API |
| `SourceTokenMapping` | DataIngestion | Maps external Email Delivery API tokens/IDs to internal CRM UUIDs via `etl_token_map` |
| `IngestionJob` | DataIngestion | Tracks ingestion batches for sync operations — logged in `etl_ingestion_jobs` |
| `ConsentRecord` | Compliance | Consent tracking — suppressions must respect consent state to prevent compliance violations |
| `EmailBounce` | EngagementEvent | Bounce event tracking — bounces propagate to suppression lists via `bounce_history` |
| `SourceSystem` | DataIngestion | Registry of external data sources — Email Delivery API registered in `sys_source_systems` |
| `SchemaFieldMap` | DataIngestion | Metadata-driven field mapping between Email Delivery API fields and CRM schema via `sys_schema_field_map` |
| `UnresolvedToken` | DataIngestion | Tokens from Email Delivery API that couldn't be resolved to internal entities — queued in `etl_unresolved_tokens` |
| `AuditEntry` | Compliance | Audit trail for all sync and conflict resolution actions — stored in `audit_logs_user_facing` |

---

## Relevant Object Properties

| **Property** | **Domain → Range** | **Characteristics** | **Relevance** |
| --- | --- | --- | --- |
| `suppressedBy` | Contact → SuppressionList | Inverse: `suppressionContains` | Core relationship — links contacts to their suppression lists for sync |
| `belongsToTenant` | Account / Contact / Deal / Campaign → Tenant | Functional | Tenant isolation — ensures suppression sync is scoped to correct tenant |
| `hasConsent` | Contact → ConsentRecord | Inverse: `consentForContact` | Consent validation before suppression changes propagate |
| `auditedBy` | owl:Thing → AuditEntry | — | Audit trail for all sync conflict resolutions |
| `mapsToInternal` | SourceTokenMapping → owl:Thing | Functional | Token resolution — maps Email Delivery API IDs to internal CRM entities |
| `belongsToSourceSystem` | SourceTokenMapping → SourceSystem | Functional | Associates token mappings with the Email Delivery API source system |
| `partOfIngestionJob` | SourceTokenMapping → IngestionJob | — | Links token mappings to their ingestion batch for traceability |
| `fieldMapsTo` | SchemaFieldMap → owl:DatatypeProperty | — | Maps Email Delivery API fields to CRM data properties |
| `governedByJurisdiction` | ConsentRecord → ComplianceJurisdiction | Functional | Jurisdiction-specific compliance rules for suppression handling |
| `triggeredByEvent` | CampaignStep → EngagementEvent | — | Bounces and engagement events that trigger suppression list updates |
| `executedByAgent` | owl:Thing → AgentWorkflow | — | Workflow Engine agent that executes sync and conflict resolution |

---

## Relevant Data Properties

### SuppressionList / SuppressionEntry

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `suppressionListName` | xsd:string | Name of the suppression list |
| `suppressionReason` | xsd:string (enum) | Reason: `unsubscribed` | `bounced` | `complaint` | `competitor` | `internal` |
| `suppressedEntity` | xsd:string | The entity (email/contact) being suppressed |
| `suppressedAt` | xsd:dateTime | Timestamp when suppression was applied |
| `suppressionScope` | xsd:string (enum) | Scope: `global` | `brand` | `campaign` |
| `expiresAt` | xsd:dateTime | Optional expiration for time-limited suppressions |

### Compliance (Consent & Audit)

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `consentGiven` | xsd:boolean | Whether consent has been given |
| `consentType` | xsd:string | Type of consent (e.g., marketing, transactional) |
| `consentDate` | xsd:dateTime | When consent was granted |
| `consentExpiry` | xsd:dateTime | When consent expires |
| `jurisdictionCode` | xsd:string | Jurisdiction governing this consent (e.g., GDPR_EU) |
| `auditAction` | xsd:string | Action performed (create, update, delete, resolve_conflict) |
| `auditTimestamp` | xsd:dateTime | When the audited action occurred |
| `auditUserID` | xsd:string | User or system agent that performed the action |
| `auditOldValue` | xsd:string | Previous value before the change |
| `auditNewValue` | xsd:string | New value after the change |

### Token Resolution & Schema Mapping

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `sourceSystemCode` | xsd:string | Code identifying the Email Delivery API source system |
| `sourceEntityType` | xsd:string | Entity type in the source system (e.g., contact, suppression) |
| `sourceToken` | xsd:string | External ID/token from the Email Delivery API |
| `resolvedAt` | xsd:dateTime | Timestamp when the token was successfully resolved |
| `unresolvedReason` | xsd:string | Why the token couldn't be resolved (e.g., no_match, ambiguous) |
| `sourceFieldName` | xsd:string | Field name in the Email Delivery API schema |
| `targetFieldName` | xsd:string | Corresponding field name in the CRM schema |
| `targetEntityType` | xsd:string | CRM entity type the field maps to |
| `transformRule` | xsd:string | Transformation rule applied during mapping |
| `field_type` | xsd:string (enum) | Mapping type: `direct` | `token_ref` | `transform` |

---

## OWL Logical Definitions

<aside>
🧠

**Defined classes that govern sync and conflict resolution logic**

</aside>

### SuppressedContact

```
SuppressedContact ≡ Contact
  and (suppressedBy some SuppressionList)
  and (not (suppressedAt some xsd:dateTime[< NOW]))
```

A contact that is **currently** on at least one suppression list (suppression has not expired). This is the primary class the sync must keep consistent across CRM and Email Delivery API.

### ConsentCompliant

```
ConsentCompliant ≡ Contact
  and (hasConsent some (ConsentRecord
    and (consentGiven value true)
    and (consentExpiry some xsd:dateTime[> NOW])))
```

A contact with **valid, unexpired consent**. Suppression sync must validate consent compliance — a contact cannot be removed from suppression if consent is not valid for the applicable jurisdiction.

### ResolvedToken

```
ResolvedToken ≡ SourceTokenMapping
  and (mapsToInternal some owl:Thing)
  and (resolvedAt some xsd:dateTime)
```

A token from the Email Delivery API that has been **successfully mapped** to an internal CRM entity. Only resolved tokens can participate in bi-directional sync.

### UnresolvedToken

```
UnresolvedToken ≡ SourceTokenMapping
  and (not (mapsToInternal some owl:Thing))
  and (unresolvedReason some xsd:string)
```

A token from the Email Delivery API that **could not be resolved**. These are queued in `etl_unresolved_tokens` and must be handled before suppression sync can proceed for those entities.

---

## Status Models & Disjointness Axioms

### ConsentStatus Model

| **Status** | **Description** |
| --- | --- |
| `NotRequested` | Consent has not been requested from the contact |
| `Pending` | Consent request sent, awaiting response |
| `OptedIn` | Contact has actively opted in |
| `OptedOut` | Contact has opted out — must be suppressed |
| `Expired` | Consent has expired — must be re-obtained or contact suppressed |

### Disjointness Axiom

```
DisjointClasses(OptedIn, OptedOut)
```

A contact **cannot** be both OptedIn and OptedOut simultaneously. This constraint is critical for conflict resolution — if the Email Delivery API reports a contact as opted-out while CRM shows opted-in, the conflict must be resolved (CRM as master for suppressions).

---

## Relevant Competency Questions

| **ID** | **Question** | **Resolution via Ontology** |
| --- | --- | --- |
| CQ2 | *"Which contacts can we legally email in the EU?"* | `ConsentCompliant`  • `governedByJurisdiction` = GDPR_EU — must be validated before removing any contact from suppression |
| CQ9 | *"Given an Email Delivery API token, which internal entity does it map to?"* | `SourceTokenMapping` → `mapsToInternal` — core token resolution for bi-directional sync |
| CQ10 | *"Which contacts were ingested but couldn't be linked to an account?"* | `UnresolvedToken` class — contacts from Email Delivery API that failed token resolution |

---

## Database Table Schema (Five-Tier Model)

### Tier 1 — System Core (Shared Across All Tenants)

| **Table** | **Purpose in This User Story** |
| --- | --- |
| `sys_source_systems` | Registry entry for the Email Delivery API as a source system (source_system_code, api_base_url, auth_type, etc.) |
| `sys_schema_field_map` | Field-level mapping definitions between Email Delivery API schema and CRM schema (source_field → target_field, transform rules) |
| `compliance_regulations` | Regulation definitions (GDPR, CAN-SPAM, etc.) that govern suppression handling by jurisdiction |
| `platform_configuration` | Global platform config including sync intervals, conflict resolution defaults, retry policies |

### Tier 2 — Tenant Core

| **Table** | **Purpose in This User Story** |
| --- | --- |
| `etl_token_map` | **Core resolution table** — maps Email Delivery API external IDs (tokens) to internal CRM UUIDs. Every sync operation resolves through this table. |

### Tier 3 — Tenant Variable

| **Table** | **Purpose in This User Story** |
| --- | --- |
| `suppression_lists` | **Primary table** — stores all suppression entries with reason, scope, timestamps, and expiry. CRM is master. |
| `bounce_history` | Records bounce events from Email Delivery API — hard bounces auto-add to suppression lists |
| `workflow_execution_logs` | Logs every sync workflow execution (start, end, status, errors, records processed) |
| `conflict_detection` | Records detected conflicts between Email Delivery API and CRM data with resolution status and applied rule |
| `etl_ingestion_jobs` | Tracks ingestion batches — each sync cycle creates a job record for traceability |
| `etl_unresolved_tokens` | Queue for Email Delivery API tokens that couldn't be resolved — requires manual or rule-based resolution |
| `contacts` | Contact records — target entity for suppression lookups and consent validation |
| `audit_logs_user_facing` | User-visible audit trail for all sync actions, conflict resolutions, and suppression changes |

---

## ETL Ingestion Sequence (Bi-Directional Sync Pattern)

<aside>
🔄

**This sequence applies to both inbound (Email Delivery API → CRM) and outbound (CRM → Email Delivery API) sync directions**

</aside>

### Phase 1 — Entity Ingestion & Field Mapping

1. Receive entities from Email Delivery API (contacts, suppression entries, bounce events)
2. Look up `sys_schema_field_map` for the Email Delivery API source system
3. Apply field mappings and transform rules (`direct` | `token_ref` | `transform`)
4. Create `etl_ingestion_jobs` record for the batch

### Phase 2 — Token Resolution

1. For each ingested entity, look up `etl_token_map` for the source system + source token
2. If resolved → link to internal CRM entity (`mapsToInternal`)
3. Mark as `ResolvedToken` with `resolvedAt` timestamp

### Phase 3 — Unresolved Token Handling

1. If token cannot be resolved → create entry in `etl_unresolved_tokens`
2. Record `unresolvedReason` (no_match, ambiguous, etc.)
3. Queue for manual review or rule-based resolution
4. **Sync cannot proceed** for these entities until tokens are resolved

### Phase 4 — Conflict Detection & Resolution

1. Compare resolved entities against existing CRM data
2. Detect conflicts (e.g., Email Delivery API says "active" but CRM says "suppressed")
3. Log conflict in `conflict_detection` table
4. Apply conflict resolution rules — **CRM database is master for suppressions**
5. Record resolution in `audit_logs_user_facing`

### Phase 5 — Suppression Propagation

1. For unsubscribes, bounces, and manual suppressions: propagate from CRM → Email Delivery API
2. For new bounces from Email Delivery API: add to CRM `suppression_lists` with reason = `bounced`
3. Validate `ConsentCompliant` status before any suppression removal
4. Log all changes in `workflow_execution_logs`

---

## Conflict Resolution Logic

<aside>
⚖️

**Master Rule: CRM database is the authoritative source for suppressions**

</aside>

### Resolution Rules

| **Conflict Scenario** | **Resolution** | **Rationale** |
| --- | --- | --- |
| Email API: active | CRM: suppressed | **Suppress in Email API** — propagate CRM suppression | CRM is master; prevents compliance violations |
| Email API: suppressed | CRM: active | **Add to CRM suppression** — accept Email API suppression | Conservative approach; honour external suppression signals (bounces, complaints) |
| Email API: bounced | CRM: no bounce record | **Add bounce to CRM** `bounce_history`  • suppress | Bounce data from Email API is authoritative for deliverability |
| Email API: opted-out | CRM: opted-in | **Flag conflict** for user review (DisjointClasses axiom) | Consent state conflict requires human decision due to legal implications |
| Unresolved token from Email API | **Queue in `etl_unresolved_tokens`** — do not sync | Cannot sync without valid entity mapping; avoids orphaned records |

### User Functions in Conflict Resolution

- **Review sync conflict logs** → `conflict_detection` table + `audit_logs_user_facing`
- **Approve conflict resolution rules** → `platform_configuration` (tenant-level rule overrides)
- **Monitor suppression list accuracy** → Compare `suppression_lists` against Email Delivery API state
- **Audit cross-system consistency** → `workflow_execution_logs` + `audit_logs_user_facing`