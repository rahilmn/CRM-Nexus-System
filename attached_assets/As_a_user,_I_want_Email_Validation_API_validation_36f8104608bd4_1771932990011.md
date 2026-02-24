# As a user, I want Email Validation API validation triggered for all new contacts so that invalid emails are blocked before campaign enrollment

Description: The Workflow Engine triggers Email Validation API validation for every contact upon creation or import; stores validation results (valid, invalid, catchall, unknown, disposable) in the CRM database validation_results table; blocks invalid/disposable emails from Email Delivery API contact lists automatically
User Function: Review validation results by status, Monitor validation coverage rates, Configure validation trigger rules, Approve catchall/unknown handling policies
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: disposable_domains, role_based_patterns
System DBs Tenant: suppression_lists, validation_results, workflow_execution_logs
User DBs: audit_logs_user_facing, campaigns, contacts
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Data Quality

## OWL Class Taxonomy

<aside>
🦉

**Core entity path:** `owl:Thing → Person → Contact`

</aside>

| **OWL Class** | **Parent Class** | **Relevance to This Story** |
| --- | --- | --- |
| Contact | Person | Core entity being validated — email is the identity key (`HasKey(Contact email)`) |
| DataQualityScore | DataManagement | Stores computed quality score post-validation |
| DataQualityRule | DataManagement | Defines the email verification rule (type = `verification`) |
| SuppressionList | DataManagement | Invalid/disposable emails are added to suppression lists to block campaign enrollment |
| SuppressionEntry | DataManagement | Individual suppression record per blocked contact |
| AgentWorkflow (IngestionAgent) | AIAgentEntity | The Workflow Engine that triggers validation on contact creation/import |
| AgentAction | AIAgentEntity | Individual validation action executed by the agent |
| AgentTrigger | AIAgentEntity | Event trigger (contact created/imported) that initiates the workflow |
| ConsentRecord | Compliance | Must be checked alongside validation to ensure legal compliance before campaign enrollment |
| ComplianceJurisdiction | Compliance | Jurisdiction-specific rules (e.g., GDPR) affecting which validated contacts can be emailed |
| EmailBounce | EngagementEvent | Downstream signal — previously invalid emails that bypassed validation |
| LeadLifecycleStage | StatusValue | Contact lifecycle stage affected by validation outcome |
| ConsentStatus | StatusValue | Tracks consent state for campaign enrollment gating |
| CampaignStatus | StatusValue | Campaign enrollment blocked if contact fails validation |

---

## Object Properties (Relationships)

| **Property** | **Domain → Range** | **Usage in This Story** |
| --- | --- | --- |
| `belongsToAccount` | Contact → Account | Links validated contact to parent account for account-level quality scoring |
| `hasConsent` | Contact → ConsentRecord | Post-validation check: contact must also have valid consent before campaign enrollment |
| `suppressedBy` | Contact → SuppressionList | Invalid/disposable contacts are suppressed — this property links them to the relevant suppression list |
| `hasDataQualityRule` | owl:Thing → DataQualityRule | Associates the email verification rule with the Contact entity type |
| `executedByAgent` | owl:Thing → AgentWorkflow | Tracks which agent workflow executed the validation |
| `triggeredByEvent` | CampaignStep → EngagementEvent | Campaign steps triggered only after validation passes |
| `triggersNotification` | EngagementEvent → NotificationRule | Validation failures can trigger notifications to admins |

---

## Data Properties

### Contact — Email Verification Fields

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `email` | xsd:string | **Identity key** — primary field validated by Email Validation API |
| `emailVerified` | xsd:boolean | Set to `true` when validation returns "valid" |
| `emailVerifiedAt` | xsd:dateTime | Timestamp of last successful verification |
| `firstName` | xsd:string | Contact first name (ingested) |
| `lastName` | xsd:string | Contact last name (ingested) |
| `createdAt` | xsd:dateTime | Triggers validation workflow on creation |
| `updatedAt` | xsd:dateTime | Updated post-validation with results |

### DataQualityRule — Validation Rule Definition

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `ruleName` | xsd:string | e.g., "Email Validation on Contact Create" |
| `ruleType` | xsd:string | **verification** (from enum: dedup, enrichment, pruning, verification) |
| `cadence` | xsd:string | Execution frequency — event-driven for this story |
| `targetEntityType` | xsd:string | `Contact` |
| `conditionExpr` | xsd:string | Expression defining when validation triggers (e.g., `ON_CREATE OR ON_IMPORT`) |
| `actionOnFail` | xsd:string | **quarantine** or **flag** (from enum: flag, quarantine, auto_fix, notify) |
| `lastRunAt` | xsd:dateTime | Timestamp of last rule execution |
| `lastRunResult` | xsd:string | Result of last run (passed/failed) |
| `recordsAffected` | xsd:integer | Count of contacts processed in last run |

### SuppressionList / SuppressionEntry

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `suppressionListName` | xsd:string | e.g., "Invalid Emails", "Disposable Domains" |
| `suppressionReason` | xsd:string | **bounced** or **competitor** (from enum: unsubscribed, bounced, complaint, competitor, internal) |
| `suppressedEntity` | xsd:string | The email address or contact ID being suppressed |
| `suppressedAt` | xsd:dateTime | When suppression was applied |
| `suppressionScope` | xsd:string | **global** (from enum: global, brand, campaign) — invalid emails blocked across all campaigns |
| `expiresAt` | xsd:dateTime | Expiry for temporary suppressions (catchall/unknown may expire for re-validation) |

### Compliance — Consent Fields

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `consentGiven` | xsd:boolean | Whether the contact has given consent |
| `consentType` | xsd:string | Type of consent (e.g., marketing, transactional) |
| `consentDate` | xsd:dateTime | When consent was recorded |
| `consentExpiry` | xsd:dateTime | When consent expires — used in ConsentCompliant definition |
| `jurisdictionCode` | xsd:string | e.g., GDPR_EU, CAN_SPAM, CASL |

---

## OWL Logical Definitions

<aside>
🧠

These are the formal OWL class expressions that govern automated policy enforcement for this user story.

</aside>

### ConsentCompliant

$$
\text{ConsentCompliant} \equiv \text{Contact} \sqcap \exists\text{hasConsent}.(\text{ConsentRecord} \sqcap \text{consentGiven} = \text{true} \sqcap \text{consentExpiry} > \text{NOW})
$$

> A contact that has at least one active, non-expired consent record. **Must be satisfied in addition to email validation before campaign enrollment.**
> 

### SuppressedContact

$$
\text{SuppressedContact} \equiv \text{Contact} \sqcap \exists\text{suppressedBy}.\text{SuppressionList}
$$

> A contact that appears on any suppression list. **Invalid/disposable emails trigger automatic creation of this classification.**
> 

### DataQualityCompliant

$$
\text{DataQualityCompliant} \equiv \text{owl:Thing} \sqcap \exists\text{hasDataQualityRule}.(\text{DataQualityRule} \sqcap \text{lastRunResult} = \text{"passed"} \sqcap \text{lastRunAt} > \text{NOW} - \text{cadenceInterval})
$$

> An entity whose associated data quality rules have all passed within the expected cadence window. **This story's validation rule must update lastRunResult to "passed" for contacts with valid emails.**
> 

---

## Database Schema (5-Tier)

### Tier 3 — Tenant System Tables

**`validation_results`** — stores Email Validation API response per contact

| **Column** | **Type** | **Notes** |
| --- | --- | --- |
| id | UUID / PK | Primary key |
| contact_id | FK → contacts | Reference to validated contact |
| email | VARCHAR | Email address validated |
| result | ENUM | valid, invalid, catchall, unknown, disposable |
| validated_at | TIMESTAMP | When validation was performed |
| validation_source | VARCHAR | Email Validation API identifier |

**`suppression_lists`** — manages global and scoped suppression entries

| **Column** | **Type** | **Notes** |
| --- | --- | --- |
| id | UUID / PK | Primary key |
| contact_id | FK → contacts | Suppressed contact reference |
| suppression_reason | ENUM | unsubscribed, bounced, complaint, competitor, internal |
| suppression_scope | ENUM | global, brand, campaign |
| suppressed_at | TIMESTAMP | When suppression was applied |
| expires_at | TIMESTAMP | Nullable — for temporary suppression of catchall/unknown |

**`workflow_execution_logs`** — audit trail for agent workflow runs

| **Column** | **Type** | **Notes** |
| --- | --- | --- |
| id | UUID / PK | Primary key |
| workflow_name | VARCHAR | Agent workflow identifier |
| trigger_type | ENUM | event (contact_created / contact_imported) |
| input_payload | JSONB | Contact data passed to validation |
| output_payload | JSONB | Validation result + actions taken |
| status | ENUM | success, failure, partial |
| executed_at | TIMESTAMP | Execution timestamp |

### Tier 2 — User-Facing Tables

**`contacts`** — core contact table with email verification fields

| **Column** | **Type** | **Relevance** |
| --- | --- | --- |
| email | VARCHAR (UNIQUE) | **Identity key** — `HasKey(Contact email)` |
| email_verified | BOOLEAN | Set by validation workflow |
| email_verified_at | TIMESTAMP | Set by validation workflow |
| account_id | FK → accounts | Resolved via `etl_token_map` during ingestion |
| created_at | TIMESTAMP | Triggers validation workflow |

### Tier 1 — Core System Tables

**`sys_source_systems`** — registered source system definitions for ETL

**`sys_schema_field_map`** — field-level mapping from source to CRM schema (e.g., email → lowercase transform)

**`etl_token_map`** — resolves external IDs (e.g., `associatedcompanyid`) to internal FKs during contact ingestion (Phase 2 of ingestion sequence)

---

## ETL Contact Ingestion Pattern

<aside>
🔄

**Ingestion Phase 2** — Contact ingestion, where email validation is triggered

</aside>

1. Contacts are ingested from source system
2. `associatedcompanyid` is resolved via **etl_token_map** (token_ref type) to internal account FK
3. `email` field undergoes **transform** (lowercase normalization) via `sys_schema_field_map`
4. Contact is upserted into `contacts` table
5. **On create/import event → Workflow Engine triggers Email Validation API**
6. Validation result (valid, invalid, catchall, unknown, disposable) is written to `validation_results`
7. `contacts.email_verified` and `contacts.email_verified_at` are updated
8. If result = **invalid** or **disposable** → auto-add to `suppression_lists` (scope = global) → blocked from Email Delivery API contact lists

---

## Agent Workflow Specification

| **Property** | **Value** |
| --- | --- |
| `agentName` | Email Validation Workflow |
| `agentType` | IngestionAgent (subclass of AgentWorkflow) |
| `triggerType` | **event** (from enum: schedule, event, manual, webhook) |
| `triggerConfig_json` | `{"event": "contact_created OR contact_imported", "entity": "Contact"}` |
| `inputSchema_json` | Contact record (minimally: email, contact_id) |
| `outputSchema_json` | Validation result (result, validated_at, actions_taken) |
| `operatesOnEntities` | Contact |
| `isActive` | true |

---

## Competency Questions This Story Must Satisfy

<aside>
✅

From the OWL ontology's competency question set

</aside>

- **CQ #2:** *"Which contacts can we legally email in the EU?"*
    - Requires: `ConsentCompliant` = true **AND** `jurisdictionCode` = GDPR_EU **AND** email validation result = valid (not on suppression list)
    - This story ensures the **email validation** component of this answer is populated
- **CQ #10:** *"Which contacts were ingested but couldn't be linked to an account?"*
    - Related: contacts where `etl_token_map` resolution fails → flagged as `UnresolvedToken` class
    - These contacts should still undergo email validation even if account linking fails

---

## Automated Policy Enforcement Rules

| **Validation Result** | **Action** | **Suppression?** | **Campaign Eligible?** |
| --- | --- | --- | --- |
| **valid** | Set `email_verified` = true | No | Yes (if ConsentCompliant) |
| **invalid** | Block + suppress (global scope) | Yes — reason: bounced | No |
| **disposable** | Block + suppress (global scope), check against `disposable_domains` sys DB | Yes — reason: internal | No |
| **catchall** | Flag for review, temporary suppress with expiry | Temporary | Pending user approval |
| **unknown** | Flag for review, temporary suppress with expiry | Temporary | Pending user approval |

### System DB References

- **`disposable_domains`** *(Core)* — checked when result = disposable to confirm domain is known disposable
- **`role_based_patterns`** *(Core)* — regex patterns for role-based emails (info@, admin@) that may require special handling