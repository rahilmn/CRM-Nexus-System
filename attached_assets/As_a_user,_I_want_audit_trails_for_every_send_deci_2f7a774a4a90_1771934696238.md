# As a user, I want audit trails for every send decision logged automatically so that I have full transparency on delivery actions

Description: Log audit trails for every Email Delivery API send decision automatically in the CRM database via the Workflow Engine workflows; provides full transparency on delivery actions
User Function: Review send decision audit trails, Monitor delivery transparency, Analyze automated logging, Validate compliance documentation
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: platform_configuration, user_accounts
System DBs Tenant: email_send_log, workflow_execution_logs
User DBs: audit_logs_user_facing, campaigns
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Deliverability

## Execution Blueprint — OWL Ontology & Schema Reference

> This page extracts all relevant classes, properties, relationships, database tables, logical definitions, and competency questions from the [OWL Ontology & Database Schema — B2B CRM Function-Level Breakdown](https://www.notion.so/OWL-Ontology-Database-Schema-B2B-CRM-Function-Level-Breakdown-792663446b2949588cad6ad45a1f27ff?pvs=21) required to implement audit trails for every send decision.
> 

---

## OWL Classes Required

### Primary Classes

| **Class** | **Superclass** | **Phase** | **Relevance** |
| --- | --- | --- | --- |
| `AuditEntry` | Compliance | Phase 1 — Taxonomy | Core entity — each send decision generates an AuditEntry instance recording who, what, when, and outcome |
| `AgentAction` | AgentExecution | Phase 1 — Taxonomy | Captures individual agent-level actions (e.g., IngestionAgent evaluating send eligibility) |
| `AgentWorkflow` | AgentExecution | Phase 1 — Taxonomy | The overarching workflow orchestrating the send decision pipeline |
| `EngagementEvent` | Engagement | Phase 1 — Taxonomy | Downstream event triggered by the send (open, click, bounce) — linked back to audit trail |
| `WorkflowOwnership` | Governance | Phase 1 — Taxonomy | Tracks which user/team owns the workflow that initiated the send decision |

### Supporting Classes

| **Class** | **Superclass** | **Relevance** |
| --- | --- | --- |
| `IngestionAgent` | AgentWorkflow | The specific agent type responsible for ingesting and processing send requests |
| `EmailMessage` | ContentAsset | The email entity whose delivery decision is being audited |
| `DeliverabilityScore` | Scoring | Score evaluated during the send decision — logged in audit trail |
| `ComplianceRecord` | Compliance | Regulatory compliance check result linked to the send decision |

---

## Object Properties (Relationships)

| **Property** | **Domain** | **Range** | **Usage in This Story** |
| --- | --- | --- | --- |
| `auditedBy` | `owl:Thing` | `AuditEntry` | Links *any* entity (EmailMessage, AgentAction, etc.) to its audit trail entry |
| `executedByAgent` | `AgentAction` | `AgentWorkflow` | Links the specific send-decision action to the agent workflow that executed it |
| `hasAgentAction` | `AgentWorkflow` | `AgentAction` | Inverse — the workflow's collection of actions, including the send decision step |
| `triggeredBy` | `EngagementEvent` | `EmailMessage` | Traces engagement events back to the original audited send |
| `hasComplianceRecord` | `owl:Thing` | `ComplianceRecord` | Links the send decision to any compliance checks performed |

---

## Data Properties (Attributes)

### Compliance — AuditEntry Fields

These are the **core columns** that must be captured for every send decision audit log row:

| **Property** | **Domain** | **Range / Type** | **Description** |
| --- | --- | --- | --- |
| `auditAction` | AuditEntry | `xsd:string` | Action name, e.g. `SEND_DECISION_APPROVED`, `SEND_DECISION_REJECTED`, `SEND_DECISION_DEFERRED` |
| `auditTimestamp` | AuditEntry | `xsd:dateTime` | Exact timestamp when the send decision was made |
| `auditUserID` | AuditEntry | `xsd:string` | ID of the user or system principal that triggered/owned the send |
| `auditOldValue` | AuditEntry | `xsd:string` | Previous state before the decision (e.g., `QUEUED`, `PENDING_REVIEW`) |
| `auditNewValue` | AuditEntry | `xsd:string` | New state after the decision (e.g., `SENT`, `BLOCKED`, `DEFERRED`) |

### AgentAction Fields

Captured when the send decision is executed by an automated agent:

| **Property** | **Domain** | **Range / Type** | **Description** |
| --- | --- | --- | --- |
| `actionName` | AgentAction | `xsd:string` | e.g. `evaluate_send_eligibility`, `execute_send`, `log_delivery_outcome` |
| `actionType` | AgentAction | `xsd:string` | Category: `DECISION`, `EXECUTION`, `LOGGING` |
| `targetEntityType` | AgentAction | `xsd:string` | `EmailMessage`, `Campaign`, `Contact` |
| `statusValue` | AgentAction | `xsd:string` | Outcome status: `SUCCESS`, `FAILURE`, `PARTIAL` |
| `startedAt` | AgentAction | `xsd:dateTime` | When the action began |
| `completedAt` | AgentAction | `xsd:dateTime` | When the action finished |
| `errorMessage` | AgentAction | `xsd:string` | Error details if the send decision failed |
| `tokenUsage` | AgentAction | `xsd:integer` | LLM tokens consumed (if AI-assisted decision) |
| `costUSD` | AgentAction | `xsd:decimal` | Cost of the agent action execution |

---

## Database Tables — 5-Tier Schema

### Tier 1: System Core DBs

| **Table** | **Role in This Story** |
| --- | --- |
| `platform_configuration` | Stores global audit logging settings — retention period, log level (verbose/summary), compliance mode flags |
| `user_accounts` | Resolves `auditUserID` to actual user identity; validates permissions to view audit trails |

### Tier 3: Tenant DBs

| **Table** | **Role in This Story** |
| --- | --- |
| `email_send_log` | **Primary source of truth** — records every email send attempt with recipient, timestamp, status, bounce/delivery outcome, and ESP response codes |
| `workflow_execution_logs` | Records the Workflow Engine execution that triggered the send decision — workflow ID, step sequence, input/output payloads, duration |

### Tier 5: User-Facing DBs

| **Table** | **Role in This Story** |
| --- | --- |
| `audit_logs_user_facing` | **User-visible audit trail** — sanitized, human-readable version of send decisions surfaced in the CRM UI for transparency |
| `campaigns` | Parent campaign entity — audit trail entries link back to the campaign that authorized the send |

### Data Flow Across Tiers

```mermaid
flowchart TD
    A["Workflow Engine<br>(workflow_execution_logs)"] -->|triggers| B["Email Delivery API<br>(email_send_log)"]
    B -->|writes| C["AuditEntry<br>(auditedBy relationship)"]
    C -->|populates| D["audit_logs_user_facing<br>(Tier 5 — User DB)"]
    E["platform_configuration"] -->|configures| A
    F["user_accounts"] -->|resolves| C
    B -->|generates| G["EngagementEvent<br>(open/click/bounce)"]
    G -->|linked back via| C
```

---

## Logical Definitions (Phase 6)

### Applicable Defined Classes

- **`DataQualityCompliant`** — An entity is data-quality compliant if it has a `ComplianceRecord` with `statusValue = 'PASS'`. Every audit trail entry must itself be compliant (complete, timestamped, non-null required fields).
- **`HealthyAgent`** — An `AgentWorkflow` is healthy if all its `AgentAction` instances have `statusValue ∈ {SUCCESS, PARTIAL}` and `errorMessage = null`. Relevant for monitoring whether the audit logging agent itself is functioning correctly.

### Enforcement Rules

1. **Completeness** — Every `email_send_log` row MUST generate a corresponding `AuditEntry`. No send decision may exist without an audit record.
2. **Immutability** — Once written, `AuditEntry` records are append-only. `auditOldValue` and `auditNewValue` capture state transitions; records are never updated or deleted.
3. **Retention** — Audit records follow the retention policy defined in `platform_configuration`. Default: 7 years for compliance-critical sends.

---

## Competency Questions This Story Must Answer

From the OWL Ontology Phase 8 — these are the questions the system must be able to answer once this story is implemented:

<aside>
❓

**CQ #9** — What ingestion jobs ran in the last 24 hours, and what was their status?

→ *Maps to:* Query `workflow_execution_logs` JOIN `email_send_log` for send-decision workflows in the last 24h

**CQ #10** — Which records failed validation during ingestion?

→ *Maps to:* Filter `AuditEntry` where `auditAction = 'SEND_DECISION_REJECTED'` and join on `AgentAction.errorMessage`

**CQ #11** — What is the token usage and cost breakdown for AI-assisted processing?

→ *Maps to:* Aggregate `AgentAction.tokenUsage` and `AgentAction.costUSD` grouped by workflow and time period

**CQ #12** — How can we trace a record from raw input through to its final CRM state?

→ *Maps to:* Full lineage query — `email_send_log` → `AuditEntry` (via `auditedBy`) → `audit_logs_user_facing` → `EngagementEvent` (via `triggeredBy`)

</aside>

---

## ETL & Token Resolution Requirements

### Ingestion Pipeline

The audit trail system plugs into the existing ETL pipeline as follows:

1. **Ingestion Job** — The `IngestionAgent` workflow monitors the Email Delivery API for send events
2. **Token Resolution** — `auditUserID` is resolved against `user_accounts` using the token resolution tables to map API tokens → tenant → user
3. **Transformation** — Raw ESP response codes are mapped to standardized `auditAction` values (`SEND_DECISION_APPROVED`, `SEND_DECISION_REJECTED`, etc.)
4. **Loading** — Dual-write pattern:
    - **Tenant tier:** Full-fidelity record → `email_send_log` + `workflow_execution_logs`
    - **User tier:** Sanitized, human-readable record → `audit_logs_user_facing`

### Token Resolution Flow

```mermaid
flowchart LR
    A["API Token"] -->|lookup| B["token_resolution_table"]
    B -->|maps to| C["tenant_id + user_id"]
    C -->|resolves via| D["user_accounts"]
    D -->|populates| E["AuditEntry.auditUserID"]
```

---

## Automated Policy Enforcement

The following policies from the OWL ontology apply to this story and must be enforced programmatically:

### Policy Rules

- [ ]  **Audit Completeness Check** — A scheduled cron job compares `email_send_log` row count against `AuditEntry` count per time window. Mismatches trigger alerts.
- [ ]  **Immutability Enforcement** — Database-level constraints (triggers or write-ahead log) prevent UPDATE/DELETE on audit tables. All changes are INSERT-only.
- [ ]  **Retention Policy Enforcement** — Automated archival job moves audit records older than the configured retention period to cold storage, per `platform_configuration` settings.
- [ ]  **Access Control** — `audit_logs_user_facing` is scoped by tenant and user role. Users can only see audit trails for sends they own or campaigns they have access to.
- [ ]  **Real-time Logging** — Send decisions must be logged within the same transaction as the send execution (no eventual consistency — strong consistency required).

---

## Implementation Checklist

### Phase 1 — Schema & Infrastructure

- [ ]  Create/verify `audit_logs_user_facing` table schema matches `AuditEntry` data properties
- [ ]  Add foreign keys: `email_send_log.id` → `audit_entry.source_record_id`
- [ ]  Configure `platform_configuration` entries for audit log retention and log-level settings
- [ ]  Set up database-level immutability constraints on audit tables

### Phase 2 — Workflow Engine Integration

- [ ]  Implement `IngestionAgent` workflow for send-decision monitoring
- [ ]  Wire `executedByAgent` / `hasAgentAction` relationships into workflow execution
- [ ]  Dual-write logic: tenant-tier + user-tier audit records in a single transaction
- [ ]  Token resolution integration for `auditUserID` population

### Phase 3 — API & UI Surface

- [ ]  Expose `audit_logs_user_facing` via CRM read API (filtered by tenant + user role)
- [ ]  Build audit trail UI component — filterable by campaign, date range, send status
- [ ]  Link audit entries back to campaign and contact records

### Phase 4 — Monitoring & Compliance

- [ ]  Completeness check cron job (email_send_log ↔ AuditEntry parity)
- [ ]  Alerting on audit logging failures (AgentAction.statusValue = FAILURE)
- [ ]  Retention archival job
- [ ]  Compliance reporting dashboard for CQ #9–#12

---

## Key OWL Ontology Cross-References

| **Ontology Section** | **Phase** | **Relevance** |
| --- | --- | --- |
| Class Taxonomy — Compliance | Phase 1 | `AuditEntry` class definition |
| Class Taxonomy — AgentExecution | Phase 1 | `AgentAction`, `AgentWorkflow`, `IngestionAgent` |
| Object Properties | Phase 3 | `auditedBy`, `executedByAgent`, `hasAgentAction` |
| Data Properties — Compliance | Phase 4 | All `audit*` fields |
| Data Properties — AgentAction | Phase 4 | `actionName`, `statusValue`, `tokenUsage`, `costUSD` |
| State Transitions | Phase 5 | Send decision state machine |
| Logical Definitions | Phase 6 | `DataQualityCompliant`, `HealthyAgent` |
| Competency Questions | Phase 8 | CQ #9, #10, #11, #12 |
| 5-Tier Database Schema | Part IV | `email_send_log`, `workflow_execution_logs`, `audit_logs_user_facing` |
| Automated Policy Enforcement | Part IV | Completeness, immutability, retention policies |