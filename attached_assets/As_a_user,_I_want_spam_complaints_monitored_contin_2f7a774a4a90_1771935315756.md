# As a user, I want spam complaints monitored continuously so that I can protect sender reputation immediately

Description: Monitor spam complaints continuously from the Email Delivery API feedback loops via the Workflow Engine workflows; updates the CRM database to protect sender reputation immediately
User Function: Monitor spam complaint rates, Review complaint feedback, Investigate complaint causes, Adjust sending practices
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: platform_learnings, provider_behavior_rules
System DBs Tenant: deliverability_metrics, spam_complaints, workflow_execution_logs
User DBs: audit_logs_user_facing, notification_preferences, performance_dashboards
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Deliverability

## Relevant OWL Classes

| **Class** | **Parent Class** | **Relevance** |
| --- | --- | --- |
| `DeliverabilityScore` | `DomainManagement` | Core deliverability metric tracking — spam complaint rates feed directly into this score |
| `EngagementEvent` | `Engagement` | Spam complaints are a type of engagement event captured from feedback loops |
| `EmailBounce` | `Engagement` | Bounce events correlate with complaint patterns and affect sender reputation |
| `NotificationRule` | `MarketingAction` | Triggers alerts when spam complaint thresholds are breached |
| `NotificationEvent` | `Engagement` | The actual notification events generated when complaint rules fire |
| `SuppressionList` | `MarketingAction` | Contacts generating complaints are added to suppression lists to protect reputation |
| `SuppressionEntry` | `DataManagement` | Individual suppression records created per complaint |
| `AgentWorkflow` | `AIAgentEntity` | Workflow Engine executing the continuous spam complaint monitoring workflows |
| `AgentAction` | `AIAgentEntity` | Discrete actions taken by the monitoring agent (e.g., suppress contact, update score) |
| `AgentTrigger` | `AIAgentEntity` | Trigger definitions that activate the monitoring workflow on feedback loop events |
| `AuditEntry` | `Compliance` | Audit trail for all complaint-driven actions (suppressions, score changes, alerts) |
| `ConsentRecord` | `Compliance` | Consent validation — complaints may indicate consent withdrawal |
| `EmailDomain` | `DomainManagement` | Domain reputation directly impacted by spam complaint rates |
| `WarmupSchedule` | `DomainManagement` | Warmup schedules must be adjusted when complaint rates spike |
| `DataQualityRule` | `DataManagement` | Data quality rules validate complaint data integrity on ingestion |
| `DataQualityScore` | `DataManagement` | Quality scoring of complaint data feeds |

---

## Relevant Object Properties

| **Property** | **Domain → Range** | **Characteristics** | **Relevance** |
| --- | --- | --- | --- |
| `triggersNotification` | `EngagementEvent` → `NotificationRule` | Functional | Spam complaint events trigger notification rules to alert users |
| `auditedBy` | `CRMEntity` → `AuditEntry` | — | All complaint-driven changes are tracked via audit entries |
| `suppressedBy` | `Contact` → `SuppressionList` | — | Links complaining contacts to the suppression list that blocks them |
| `executedByAgent` | `CRMEntity` → `AgentWorkflow` | — | Associates complaint-handling actions with the executing workflow agent |
| `belongsToTenant` | `CRMEntity` → `Tenant` | Functional | Tenant isolation — complaint data is scoped per tenant |
| `usesEmailDomain` | `CRMEntity` → `EmailDomain` | — | Links complaint events to the affected sending domain |
| `hasAgentAction` | `AgentWorkflow` → `AgentAction` | — | Maps workflow to discrete actions taken on complaint detection |
| `agentTriggeredBy` | `AgentWorkflow` → `AgentTrigger` | — | Defines what feedback loop events trigger the monitoring workflow |
| `agentOperatesOn` | `AgentWorkflow` → `CRMEntity` | — | Defines which CRM entities the workflow monitors/modifies |
| `hasDataQualityRule` | `CRMEntity` → `DataQualityRule` | — | Data quality rules applied to incoming complaint data |

---

## Relevant Data Properties

### NotificationRule

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `ruleName` | `xsd:string` | Name of the notification rule (e.g., "Spam Complaint Threshold Alert") |
| `triggerEventType` | `xsd:string` | Event type that triggers the rule (e.g., "spam_complaint") |
| `conditionExpr` | `xsd:string` | Condition expression evaluated against complaint data (e.g., "complaint_rate > 0.1%") |
| `notifyChannel` | `xsd:string` | Channel for notification delivery (email, SMS, in-app, webhook) |
| `notifyRecipient` | `xsd:string` | Recipient of the complaint alert |
| `messageTemplate` | `xsd:string` | Template for the alert message body |
| `isEnabled` | `xsd:boolean` | Whether the notification rule is currently active |
| `lastTriggeredAt` | `xsd:dateTime` | Timestamp of the last time this rule was triggered |

### SuppressionList & SuppressionEntry

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `suppressionListName` | `xsd:string` | Name of the suppression list (e.g., "Spam Complainants") |
| `suppressionReason` | `xsd:string` | Reason for suppression (e.g., "spam_complaint", "manual_block") |
| `suppressedEntity` | `xsd:string` | Identifier of the suppressed contact or email address |
| `suppressedAt` | `xsd:dateTime` | Timestamp when the suppression was applied |
| `suppressionScope` | `xsd:string` | Scope of suppression (tenant-wide, domain-specific, campaign-specific) |
| `expiresAt` | `xsd:dateTime` | Optional expiry date for time-limited suppressions |

### Compliance (AuditEntry & ConsentRecord)

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `consentGiven` | `xsd:boolean` | Whether consent was given by the contact |
| `consentType` | `xsd:string` | Type of consent (explicit, implicit, double opt-in) |
| `consentDate` | `xsd:dateTime` | Date consent was recorded |
| `consentExpiry` | `xsd:dateTime` | Date consent expires |
| `jurisdictionCode` | `xsd:string` | Regulatory jurisdiction (e.g., GDPR, CAN-SPAM, CCPA) |
| `auditAction` | `xsd:string` | Action type recorded in audit (e.g., "suppress_contact", "update_score") |
| `auditTimestamp` | `xsd:dateTime` | Timestamp of the audited action |
| `auditUserID` | `xsd:string` | User or agent that performed the audited action |
| `auditOldValue` | `xsd:string` | Previous value before the change |
| `auditNewValue` | `xsd:string` | New value after the change |

### AgentWorkflow & AgentAction

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `agentName` | `xsd:string` | Name of the monitoring workflow agent |
| `agentType` | `xsd:string` | Type of agent (e.g., "monitoring", "remediation") |
| `triggerType` | `xsd:string` | How the agent is triggered (webhook, schedule, event) |
| `triggerConfig_json` | `xsd:string` | JSON configuration for the trigger (e.g., webhook endpoint, cron expression) |
| `operatesOnEntities` | `xsd:string` | CRM entities this workflow operates on |
| `isActive` | `xsd:boolean` | Whether the workflow is currently active |

### DeliverabilityScore (DomainManagement)

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `scoreValue` | `xsd:float` | Numeric deliverability score (0–100) |
| `scoreDimension` | `xsd:string` | Dimension being scored (e.g., "spam_complaint_rate", "inbox_placement") |
| `calculatedAt` | `xsd:dateTime` | Timestamp of the score calculation |
| `calculationMethod` | `xsd:string` | Method used for score calculation |

---

## OWL Logical Definitions

<aside>
🧠

Formal OWL definitions governing spam complaint monitoring behavior and entity classification.

</aside>

### SuppressedContact

```
SuppressedContact ≡ Contact ⊓ ∃suppressedBy.SuppressionList
```

A **SuppressedContact** is any `Contact` that is linked to at least one `SuppressionList` via the `suppressedBy` property. Contacts generating spam complaints are automatically classified as suppressed once added to the complaints suppression list.

### ConsentCompliant

```
ConsentCompliant ≡ CRMEntity ⊓ ∃hasConsent.(ConsentRecord ⊓ ∃consentGiven.{true})
```

A **ConsentCompliant** entity is any `CRMEntity` that has an associated `ConsentRecord` where `consentGiven` is `true`. Spam complaint processing must verify consent compliance before taking suppression actions.

### HealthyAgent

```
HealthyAgent ≡ AgentWorkflow ⊓ ∃isActive.{true} ⊓ ∀hasAgentAction.(AgentAction ⊓ ∃actionStatus.{"completed"})
```

A **HealthyAgent** is an `AgentWorkflow` that is active and where all associated actions have completed successfully. The spam monitoring workflow must maintain healthy status.

### FailingAgent

```
FailingAgent ≡ AgentWorkflow ⊓ ∃hasAgentAction.(AgentAction ⊓ ∃actionStatus.{"failed"})
```

A **FailingAgent** is an `AgentWorkflow` with at least one failed action. If the spam monitoring agent enters failing state, escalation notifications must fire.

### DataQualityCompliant

```
DataQualityCompliant ≡ CRMEntity ⊓ ∃hasDataQualityRule.(DataQualityRule ⊓ ∃ruleStatus.{"passed"})
```

A **DataQualityCompliant** entity passes all associated data quality rules. Complaint data must be quality-validated before updating deliverability scores.

---

## Status Models & Disjointness Axioms

### Complaint Processing Status Model

| **Status** | **Description** | **Transitions To** |
| --- | --- | --- |
| `received` | Complaint received from feedback loop | `processing` |
| `processing` | Complaint being validated and processed | `resolved`, `escalated` |
| `resolved` | Complaint processed — contact suppressed, score updated | — |
| `escalated` | Complaint requires manual investigation | `resolved` |

### Agent Workflow Status Model

| **Status** | **Description** | **Transitions To** |
| --- | --- | --- |
| `idle` | Workflow waiting for trigger event | `running` |
| `running` | Workflow actively processing complaints | `completed`, `failed` |
| `completed` | Workflow cycle completed successfully | `idle` |
| `failed` | Workflow encountered an error | `idle`, `running` (retry) |

### Disjointness Axioms

```
DisjointClasses: SuppressionList, NotificationRule
DisjointClasses: AuditEntry, ConsentRecord
DisjointClasses: HealthyAgent, FailingAgent
DisjointClasses: EngagementEvent, EmailBounce
```

- A `SuppressionList` cannot simultaneously be a `NotificationRule` — they serve distinct operational purposes
- `AuditEntry` and `ConsentRecord` are disjoint compliance artifacts
- An agent cannot be both `HealthyAgent` and `FailingAgent` at the same time
- `EngagementEvent` and `EmailBounce` are distinct event types (though both feed into deliverability)

---

## Relevant Competency Questions

| **ID** | **Question** | **Resolution via Ontology** |
| --- | --- | --- |
| CQ-SC-01 | What is the current spam complaint rate for a given sending domain? | Query `DeliverabilityScore` where `scoreDimension` = "spam_complaint_rate" joined with `EmailDomain` via `usesEmailDomain` |
| CQ-SC-02 | Which contacts have been suppressed due to spam complaints? | Query `SuppressedContact` instances where `suppressionReason` = "spam_complaint" via `suppressedBy` → `SuppressionList` |
| CQ-SC-03 | What notification rules are active for spam complaint thresholds? | Query `NotificationRule` where `triggerEventType` = "spam_complaint" and `isEnabled` = true |
| CQ-SC-04 | What actions has the monitoring agent taken in response to complaints? | Traverse `AgentWorkflow` → `hasAgentAction` → `AgentAction` filtered by complaint-related trigger events |
| CQ-SC-05 | Is the spam monitoring workflow currently healthy or failing? | Classify `AgentWorkflow` as `HealthyAgent` or `FailingAgent` based on logical definitions |
| CQ-SC-06 | What is the audit trail for a specific complaint-driven suppression? | Query `AuditEntry` via `auditedBy` from the `SuppressionEntry`, retrieving `auditAction`, `auditTimestamp`, `auditOldValue`, `auditNewValue` |
| CQ-SC-07 | Does a contact have valid consent before processing a complaint suppression? | Check `ConsentCompliant` classification — verify `ConsentRecord` with `consentGiven` = true and `consentExpiry` > now |
| CQ-SC-08 | Which email domains are at risk due to rising complaint rates? | Query `EmailDomain` joined with `DeliverabilityScore` where score is declining and `scoreDimension` = "spam_complaint_rate" |
| CQ-SC-09 | Has incoming complaint data passed data quality validation? | Check `DataQualityCompliant` classification for complaint entities via `hasDataQualityRule` |
| CQ-SC-10 | What warmup schedules need adjustment due to complaint spikes? | Query `WarmupSchedule` linked to `EmailDomain` instances with complaint rate above threshold |

---

## Database Table Schema (Five-Tier Model)

### Tier 1 — System Tables (Core)

| **Table** | **Purpose** |
| --- | --- |
| `provider_behavior_rules` | Stores ESP-specific complaint handling rules — maps provider feedback loop formats to internal processing logic, defines complaint classification rules per provider (Google, Microsoft, Yahoo), and threshold configurations |
| `platform_learnings` | Aggregated cross-tenant learnings about complaint patterns — stores historical complaint rate benchmarks, seasonal patterns, and ML model outputs for proactive reputation protection |

### Tier 2 — System Tables (Tenant-Scoped)

| **Table** | **Purpose** |
| --- | --- |
| `spam_complaints` | Primary complaint records — stores each spam complaint event with source provider, contact reference, campaign/email linkage, complaint type (abuse, fraud, other), timestamp, and processing status |
| `deliverability_metrics` | Aggregated deliverability scores per domain/tenant — stores complaint rates, inbox placement rates, bounce rates, and composite deliverability scores calculated on schedule |
| `workflow_execution_logs` | Execution history for the spam monitoring workflow agent — stores trigger event, actions taken (suppress, notify, score update), execution status, duration, and error details |

### Tier 3 — User-Facing Tables

| **Table** | **Purpose** |
| --- | --- |
| `performance_dashboards` | User-facing dashboard configurations — stores widget definitions for complaint rate trends, domain health visualizations, and reputation score summaries that users interact with |
| `notification_preferences` | User notification settings — stores per-user preferences for complaint alert channels (email, SMS, in-app), threshold overrides, and notification frequency controls |
| `audit_logs_user_facing` | User-accessible audit trail — filtered view of complaint-related actions (suppressions, score changes, rule modifications) with human-readable descriptions for compliance review |

---

## ETL Ingestion Sequence

<aside>
🔄

Phased ingestion order for spam complaint monitoring data, respecting foreign key dependencies and the Five-Tier Model.

</aside>

### Phase 1 — System Core Tables

1. **`provider_behavior_rules`** — Load ESP-specific complaint handling rules first (no dependencies). Defines how each provider's feedback loop data is parsed and classified
2. **`platform_learnings`** — Load historical complaint pattern data and benchmarks (references `provider_behavior_rules` for provider context)

### Phase 2 — Tenant-Scoped System Tables

1. **`spam_complaints`** — Ingest raw complaint events from Email Delivery API feedback loops. References `provider_behavior_rules` for classification. Each record maps to an `EngagementEvent` in the ontology
2. **`deliverability_metrics`** — Calculate and store aggregated deliverability scores. Depends on `spam_complaints` for complaint rate inputs. Maps to `DeliverabilityScore` class
3. **`workflow_execution_logs`** — Record execution of the monitoring workflow. Depends on `spam_complaints` (trigger events) and `deliverability_metrics` (score update actions). Maps to `AgentWorkflow` / `AgentAction`

### Phase 3 — User-Facing Tables

1. **`notification_preferences`** — Load user notification settings. Depends on tenant/user context. Maps to `NotificationRule` configuration
2. **`performance_dashboards`** — Build dashboard views from `deliverability_metrics` and `spam_complaints` aggregations. Read-only consumption of Tier 2 data
3. **`audit_logs_user_facing`** — Populate user-accessible audit trail from `workflow_execution_logs` and suppression actions. Maps to `AuditEntry` class. Final in sequence as it summarizes all upstream actions

---

## Complaint Resolution Logic

<aside>
⚡

End-to-end resolution flow for spam complaint processing — from feedback loop ingestion to reputation protection.

</aside>

### Resolution Rules

| **Rule** | **Condition** | **Action** |
| --- | --- | --- |
| Immediate Suppression | Any spam complaint received for a contact | Add contact to `SuppressionList` with reason "spam_complaint", create `SuppressionEntry`, log `AuditEntry` |
| Threshold Alert | Complaint rate exceeds configured threshold (e.g., > 0.1%) | Fire `NotificationRule`, send alert via configured `notifyChannel` to `notifyRecipient` |
| Domain Score Update | New complaint data ingested | Recalculate `DeliverabilityScore` for affected `EmailDomain`, update `deliverability_metrics` |
| Warmup Adjustment | Complaint rate spike on a domain in warmup | Flag `WarmupSchedule` for review, reduce sending volume, trigger escalation notification |
| Consent Validation | Complaint received for a contact | Check `ConsentRecord` — if consent expired or missing, escalate to compliance review |
| Agent Health Check | Monitoring workflow action fails | Classify agent as `FailingAgent`, fire escalation `NotificationRule`, log failure in `workflow_execution_logs` |
| Data Quality Gate | Incoming complaint data fails validation | Quarantine record, log `DataQualityRule` failure, do not update `DeliverabilityScore` until resolved |

### User Functions

The following user-facing functions are enabled by this user story:

- **Monitor spam complaint rates** — Real-time visibility into complaint rates per domain via `performance_dashboards`, powered by `deliverability_metrics` and `DeliverabilityScore`
- **Review complaint feedback** — Browse individual complaint records in `spam_complaints`, with provider context from `provider_behavior_rules` and suppression status from `SuppressionEntry`
- **Investigate complaint causes** — Drill into complaint patterns using `platform_learnings` benchmarks, campaign linkage in `spam_complaints`, and `workflow_execution_logs` for processing history
- **Adjust sending practices** — Modify `notification_preferences` thresholds, review `WarmupSchedule` adjustments, and track changes via `audit_logs_user_facing`