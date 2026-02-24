# As a user, I want Email Validation API bounce history tracked per contact so that persistently undeliverable addresses are permanently suppressed

Description: Track Email Validation API validation failures and Email Delivery API hard bounces in unified CRM database bounce_history table; the Workflow Engine automatically moves contacts with 2+ hard bounces to permanent suppression_lists; surfaces bounce patterns in CRM dashboard audit logs
User Function: Review bounce history by contact, Configure hard bounce suppression thresholds, Monitor bounce trend alerts, Approve suppression removals for corrections
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: compliance_regulations, provider_behavior_rules
System DBs Tenant: bounce_history, suppression_lists, validation_results, workflow_execution_logs
User DBs: audit_logs_user_facing, contacts
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Deliverability

## OWL Ontology Execution Reference

> This page contains all relevant OWL ontology classes, properties, logical definitions, and database schema references required to execute this user story. Sourced from [OWL Ontology & Database Schema — B2B CRM Function-Level Breakdown](https://www.notion.so/OWL-Ontology-Database-Schema-B2B-CRM-Function-Level-Breakdown-792663446b2949588cad6ad45a1f27ff?pvs=21).
> 

---

## Relevant OWL Classes & Taxonomy Position

| **Class** | **Taxonomy Path** | **Role in User Story** |
| --- | --- | --- |
| EmailBounce | `owl:Thing > Engagement > EngagementEvent > EmailBounce` | Core event entity — each hard/soft bounce from Email Validation API or Email Delivery API is instantiated here |
| SuppressionList | `owl:Thing > MarketingAction > SuppressionList` | Container for suppressed contacts; contacts with 2+ hard bounces are moved here permanently |
| SuppressionEntry | `owl:Thing > DataManagement > SuppressionEntry` | Individual entry linking a contact to a suppression list with reason, scope, and timestamp |
| Contact | `owl:Thing > Person > Contact` | Primary entity being tracked — bounce history is recorded per contact |
| Account | `owl:Thing > Organization > Account` | Parent org of contacts; account-level bounce patterns may surface via `hasContact` inverse |
| DataQualityScore | `owl:Thing > DataManagement > DataQualityScore` | Quality scoring impacted by bounce history — persistently bouncing contacts degrade score |
| DataQualityRule | `owl:Thing > DataManagement > DataQualityRule` | Rule definitions for automatic suppression (e.g., "2+ hard bounces → suppress") |
| AgentWorkflow | `owl:Thing > AIAgentEntity > AgentWorkflow` | Workflow Engine entity that executes automatic suppression logic |
| ConsentRecord | `owl:Thing > Compliance > ConsentRecord` | Must be checked before suppression removal — consent compliance is a gate |
| AuditEntry | `owl:Thing > Compliance > AuditEntry` | Every suppression action, threshold change, and removal approval is logged here |
| NotificationRule | `owl:Thing > MarketingAction > NotificationRule` | Defines bounce trend alert rules — triggers notifications when patterns are detected |
| NotificationEvent | `owl:Thing > Engagement > NotificationEvent` | Instantiated when a bounce trend alert fires |

---

## Relevant Object Properties

| **Property** | **Domain → Range** | **Inverse** | **Usage** |
| --- | --- | --- | --- |
| `suppressedBy` | Contact → SuppressionList | `suppressionContains` | Links contact to suppression list after 2+ hard bounces |
| `hasConsent` | Contact → ConsentRecord | `consentForContact` | Checked during suppression removal approvals |
| `belongsToAccount` | Contact → Account | `hasContact` | Enables account-level bounce pattern aggregation |
| `belongsToTenant` | Account / Contact / Deal / Campaign → Tenant | — (Functional) | Tenant isolation for all bounce and suppression data |
| `auditedBy` | owl:Thing → AuditEntry | `auditEntryFor` | Logs every suppression/removal action for CRM dashboard audit logs |
| `executedByAgent` | owl:Thing → AgentWorkflow | `agentExecutes` | Links automatic suppression actions to the Workflow Engine agent |
| `hasDataQualityRule` | owl:Thing → DataQualityRule | `ruleAppliesTo` | Connects contacts/bounce events to the hard bounce suppression rule |
| `triggersNotification` | EngagementEvent → NotificationRule | — | Bounce events trigger notification rules for trend alerts |

---

## Relevant Data Properties

### Contact

| **Property** | **Type** | **Relevance** |
| --- | --- | --- |
| `firstName` | xsd:string | Display in bounce history UI |
| `lastName` | xsd:string | Display in bounce history UI |
| `email` | xsd:string | **Primary identifier** — identity key `HasKey(Contact email)`, target of validation |
| `phoneNumber` | xsd:string | Alternate contact channel if email is suppressed |
| `jobTitle` | xsd:string | Contextual display |
| `emailVerified` | xsd:boolean | **Critical** — set to `false` on hard bounce, triggers re-validation flow |
| `emailVerifiedAt` | xsd:dateTime | Timestamp of last successful email verification |
| `lastContactedAt` | xsd:dateTime | Used to correlate bounce timing with last send |
| `createdAt` | xsd:dateTime | Contact age context for bounce analysis |
| `updatedAt` | xsd:dateTime | Tracks last modification (including suppression events) |

### SuppressionList & SuppressionEntry

| **Property** | **Type** | **Relevance** |
| --- | --- | --- |
| `suppressionListName` | xsd:string | Names the suppression list (e.g., "Hard Bounce Permanent Suppression") |
| `suppressionReason` | Enum: `unsubscribed` / `bounced` / `complaint` / `competitor` / `internal` | **Must be `bounced`** for this user story's auto-suppression flow |
| `suppressedEntity` | xsd:string | Reference to the suppressed contact |
| `suppressedAt` | xsd:dateTime | When the suppression was applied |
| `suppressionScope` | Enum: `global` / `brand` / `campaign` | Scope of suppression — hard bounce suppression is typically `global` |
| `expiresAt` | xsd:dateTime | For permanent suppression this is `null`; relevant for suppression removal approvals |

### Compliance & Audit

| **Property** | **Type** | **Relevance** |
| --- | --- | --- |
| `consentGiven` | xsd:boolean | Gate check for suppression removal — must be `true` |
| `consentType` | xsd:string | Type of consent on record |
| `consentDate` | xsd:dateTime | When consent was granted |
| `consentExpiry` | xsd:dateTime | Must be `> NOW` for consent to be valid during removal approval |
| `jurisdictionCode` | xsd:string | Determines which compliance regulations apply (e.g., GDPR_EU, CAN-SPAM) |
| `auditAction` | xsd:string | Action logged (e.g., "contact_suppressed", "suppression_removal_approved") |
| `auditTimestamp` | xsd:dateTime | When the audit event occurred |
| `auditUserID` | xsd:string | Who performed/approved the action |
| `auditOldValue` | xsd:string | Previous state (e.g., "active" before suppression) |
| `auditNewValue` | xsd:string | New state (e.g., "suppressed" after hard bounce threshold) |

### DataQualityRule

| **Property** | **Type** | **Relevance** |
| --- | --- | --- |
| `ruleName` | xsd:string | e.g., "Hard Bounce Auto-Suppression Rule" |
| `ruleType` | Enum: `dedup` / `enrichment` / `pruning` / `verification` | **`verification`** — validates deliverability |
| `cadence` | xsd:string | How often the rule runs (event-driven for bounce processing) |
| `targetEntityType` | xsd:string | `Contact` |
| `conditionExpr` | xsd:string | e.g., `hard_bounce_count >= 2` |
| `actionOnFail` | Enum: `flag` / `quarantine` / `auto_fix` / `notify` | **`auto_fix`** — automatically moves to suppression list |
| `lastRunAt` | xsd:dateTime | Timestamp of last rule execution |
| `lastRunResult` | xsd:string | Result of last run (passed/failed/error) |
| `recordsAffected` | xsd:integer | Number of contacts suppressed in last run |

### NotificationRule

| **Property** | **Type** | **Relevance** |
| --- | --- | --- |
| `ruleName` | xsd:string | e.g., "Bounce Trend Alert" |
| `triggerEventType` | xsd:string | `EmailBounce` |
| `conditionExpr` | xsd:string | e.g., `bounce_rate > threshold within time_window` |
| `notifyChannel` | xsd:string | Channel for alert delivery (email/in-app/webhook) |
| `notifyRecipient` | xsd:string | Who receives the bounce trend alert |
| `messageTemplate` | xsd:string | Alert message template |
| `isEnabled` | xsd:boolean | Whether the alert is active |
| `lastTriggeredAt` | xsd:dateTime | When the alert last fired |

### AgentWorkflow

| **Property** | **Type** | **Relevance** |
| --- | --- | --- |
| `agentName` | xsd:string | e.g., "Bounce Suppression Workflow Agent" |
| `agentType` | xsd:string | Type of agent executing the workflow |
| `triggerType` | xsd:string | Event-driven — triggered by bounce event ingestion |
| `triggerConfig_json` | xsd:string (JSON) | Configuration for when the workflow fires |
| `inputSchema_json` | xsd:string (JSON) | Expected input shape (bounce event payload) |
| `outputSchema_json` | xsd:string (JSON) | Expected output shape (suppression action result) |
| `operatesOnEntities` | xsd:string | `Contact, SuppressionList, SuppressionEntry, AuditEntry` |
| `isActive` | xsd:boolean | Whether the workflow is currently enabled |

---

## Logical Definitions (OWL DL)

<aside>
🧠

**These defined classes are critical for query construction, UI filtering, and rule evaluation in the CRM.**

</aside>

### SuppressedContact

```
SuppressedContact ≡ Contact 
  AND (suppressedBy some SuppressionList) 
  AND (not (suppressedAt some xsd:dateTime[< NOW]))
```

**Interpretation:** A Contact that is currently linked to at least one SuppressionList and whose suppression has not expired. This is the target state after the Workflow Engine processes 2+ hard bounces.

### DataQualityCompliant

```
DataQualityCompliant ≡ owl:Thing 
  AND (hasDataQualityRule some (DataQualityRule 
    AND (lastRunResult value "passed") 
    AND (lastRunAt some xsd:dateTime[> NOW - cadenceInterval])))
```

**Interpretation:** An entity whose associated data quality rules have all passed within their cadence window. Contacts that fail the hard bounce rule are **not** DataQualityCompliant.

### ConsentCompliant

```
ConsentCompliant ≡ Contact 
  AND (hasConsent some (ConsentRecord 
    AND (consentGiven value true) 
    AND (consentExpiry some xsd:dateTime[> NOW])))
```

**Interpretation:** A Contact with valid, non-expired consent. Required check before any suppression removal approval.

---

## Relevant Status Models

### ConsentStatus

`NotRequested` → `Pending` → `OptedIn` → `OptedOut` → `Expired`

- Suppression removal requires `OptedIn` status with non-expired consent

### LeadLifecycleStage

`Anonymous` → `Subscriber` → `Lead` → `MQL` → `SQL` → `Opportunity` → `Customer` → `Evangelist` → `Recycled`

- Contacts at any stage can be suppressed via hard bounce
- `Recycled` stage may contain previously suppressed contacts that were re-validated

---

## Database Tables Required

| **Table** | **Tier** | **Role in This User Story** |
| --- | --- | --- |
| `bounce_history` | Tenant Variable | **Primary table** — stores all bounce events per contact from Email Validation API and Email Delivery API |
| `suppression_lists` | Tenant Variable | **Target table** — contacts with 2+ hard bounces are moved here permanently |
| `validation_results` | Tenant Variable | Stores Email Validation API validation outcomes (valid/invalid/risky/unknown) |
| `workflow_execution_logs` | Tenant Variable | Logs every Workflow Engine execution of the auto-suppression flow |
| `compliance_regulations` | System Core | Reference table for jurisdiction-specific suppression and consent rules |
| `provider_behavior_rules` | System Core | Email provider-specific bounce classification rules (e.g., Gmail vs Outlook behavior) |
| `contacts` | Tenant Core | Master contact table — `emailVerified` flag updated on bounce, identity key is `email` |
| `audit_logs_user_facing` | Tenant Variable | CRM dashboard audit trail — surfaces all suppression actions, threshold changes, and removal approvals |

---

## Identity Keys & Constraints

<aside>
🔑

`HasKey(Contact email)` — The `email` property is the identity key for Contact. All bounce history lookups, suppression matching, and deduplication resolve against this key.

</aside>

---

## Relevant Competency Questions

| **CQ #** | **Question** | **Relevance to This Story** |
| --- | --- | --- |
| #2 | Which contacts can we legally email in the EU? | Suppressed contacts must be excluded from this query. Uses `ConsentCompliant`  • `jurisdictionCode = GDPR_EU`. Bounce suppression is an additional filter layer. |
| #10 | Which contacts were ingested but couldn't be linked to an account? | Unresolved contacts may have invalid emails that bounce — `UnresolvedToken` class with `sourceEntityType = 'contact'` may correlate with high bounce rates. |

---

## ETL & Token Resolution Considerations

<aside>
⚙️

**Bounce Data Ingestion Pipeline**

</aside>

1. **Ingest** — Email Validation API and Email Delivery API push bounce events via webhook or polling
2. **Token Resolution** — Bounce event is matched to a Contact via `email` identity key (`HasKey`)
3. **Classify** — Bounce type is classified (hard/soft) using `provider_behavior_rules` from System Core
4. **Record** — Bounce event written to `bounce_history` table with contact reference
5. **Evaluate** — DataQualityRule (`conditionExpr: hard_bounce_count >= 2`) is evaluated
6. **Suppress** — If threshold met, Workflow Engine (`AgentWorkflow`) creates `SuppressionEntry` in `suppression_lists` with `suppressionReason = bounced`, `suppressionScope = global`
7. **Update Contact** — `emailVerified` set to `false`, `updatedAt` refreshed
8. **Audit** — `AuditEntry` created with `auditAction = contact_suppressed`, old/new values logged to `audit_logs_user_facing`
9. **Notify** — If `NotificationRule` conditions met (bounce trend threshold), fire `NotificationEvent` alert

---

## Policy Enforcement Rules

| **Rule** | **Condition** | **Action** |
| --- | --- | --- |
| Auto-Suppress on Hard Bounce | `hard_bounce_count >= 2` for a given Contact | Create SuppressionEntry → `suppression_lists`, set `emailVerified = false` |
| Suppression Removal Gate | User requests removal of suppressed contact | Check `ConsentCompliant` ≡ definition → require approval → create AuditEntry |
| Bounce Trend Alert | Bounce rate exceeds threshold within time window | Fire NotificationEvent via NotificationRule |
| Compliance Check | Any suppression/removal action in regulated jurisdiction | Validate against `compliance_regulations` table before execution |

---

## User Function Mapping

| **User Function** | **OWL Classes Involved** | **Tables Touched** |
| --- | --- | --- |
| Review bounce history by contact | Contact, EmailBounce | `contacts`, `bounce_history` |
| Configure hard bounce suppression thresholds | DataQualityRule | `provider_behavior_rules` (read), Workflow Engine config |
| Monitor bounce trend alerts | NotificationRule, NotificationEvent, EmailBounce | `bounce_history`, `workflow_execution_logs` |
| Approve suppression removals for corrections | SuppressionEntry, ConsentRecord, AuditEntry | `suppression_lists`, `contacts`, `audit_logs_user_facing`, `compliance_regulations` |