# As a user, I want lifecycle stage to control email usage so that funnel stage validation ensures proper qualification

Description: Control email usage via lifecycle stage validation in the Workflow Engine workflows; ensures proper qualification by checking Awareness/Consideration/Conversion funnel stage in the CRM database before Email Delivery API campaigns
User Function: Review lifecycle stage validation, Configure funnel stage checks, Monitor qualification compliance, Validate stage-based eligibility
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: pmf_matrix
System DBs Tenant: funnel_stage_assignments, lifecycle_state, workflow_execution_logs
User DBs: campaigns, contacts, lead_queues
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Qualification

## Relevant OWL Classes

| **Class** | **Parent Class** | **Relevance** |
| --- | --- | --- |
| Lead | Contact | Primary entity whose lifecycle stage determines email eligibility |
| MQL | Lead | Defined lifecycle stage — promotion eligibility gated by score + engagement |
| SQL | MQL | Advanced lifecycle stage — requires discovery call + sales rep routing |
| LeadLifecycleStage | StatusValue | The status model controlling which funnel stage a lead occupies |
| Campaign | owl:Thing | Email campaign entity whose execution depends on stage-based qualification |
| Contact | owl:Thing | Base entity holding email, consent, and verification data |
| Subscriber | Contact | Early lifecycle stage — limited email eligibility before lead qualification |
| QualificationSlab | owl:Thing | Score-range slab that gates auto-promotion/demotion through lifecycle stages |
| CampaignStep | owl:Thing | Individual step in a campaign workflow — execution conditional on stage check |
| EmailChannel | Channel | Delivery channel used by campaigns — stage validation occurs before send |
| EngagementEvent | owl:Thing | Parent class for email interactions that feed lifecycle scoring |
| EmailClick | EngagementEvent | Click event — required for MQL promotion (min 1) |
| EmailOpen | EngagementEvent | Open event — contributes to engagement scoring |
| EmailBounce | EngagementEvent | Bounce event — may trigger demotion or cooling period |

---

## Relevant Object Properties

| **Property** | **Domain → Range** | **Characteristics** | **Relevance** |
| --- | --- | --- | --- |
| hasLifecycleStage | Lead → LeadLifecycleStage | Functional | **Primary axis** — determines which funnel stage a lead occupies; gates all email eligibility checks |
| hasLeadScore | Lead → xsd:integer | Functional | Numeric score compared against QualificationSlab thresholds for stage promotion/demotion |
| routedTo | Lead → SalesRep | Functional | SQL requires routing to a SalesRep — validates progression beyond MQL |
| qualifiedBy | Lead → QualificationSlab | — | Links lead to the slab that qualified the current stage transition |
| hasConsent | Contact → Compliance | — | Email delivery requires valid consent — checked alongside stage validation |
| belongsToTenant | owl:Thing → Tenant | Functional | Multi-tenant isolation — stage checks scoped per tenant |
| hasQualificationSlab | Lead → QualificationSlab | — | Maps lead to applicable score slab for funnel stage gating |
| targetsSegment | Campaign → Segment | — | Campaign audience — segment membership validated against lifecycle stage |
| usesChannel | CampaignStep → Channel | — | Binds step to EmailChannel — stage check must pass before channel send |
| triggeredByEvent | CampaignStep → EngagementEvent | — | Links campaign steps to engagement events that may alter lifecycle stage |

---

## Relevant Data Properties

### Lead

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| leadScoreValue | xsd:integer | Current score compared against QualificationSlab min/max to determine stage eligibility |
| leadSource | xsd:string | Origination channel — may influence initial lifecycle stage assignment |
| firstTouchDate | xsd:dateTime | Date of first interaction — used in age-based qualification rules (maxAgeDays) |
| lastEngagementDate | xsd:dateTime | Most recent engagement — staleness check for ColdLead demotion |
| recycleCount | xsd:integer | Number of times lead has been recycled — affects re-entry into qualification funnel |
| coolingPeriodEnd | xsd:dateTime | End of cooling period after demotion — email suppressed until this date passes |

### Campaign

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| campaignName | xsd:string | Unique campaign identifier (part of HasKey axiom with belongsToTenant) |
| startDate | xsd:dateTime | Campaign start — stage validation runs at campaign execution time |
| endDate | xsd:dateTime | Campaign end — no stage checks after this date |
| totalSent | xsd:integer | Count of emails sent — post-validation metric |
| totalOpens | xsd:integer | Open count — feeds back into engagement scoring for stage transitions |
| totalClicks | xsd:integer | Click count — directly impacts MQL promotion threshold |
| totalBounces | xsd:integer | Bounce count — may trigger demotion or cooling period enforcement |

### QualificationSlab

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| slabName | xsd:string | Human-readable slab label (e.g. "MQL-Ready", "SQL-Ready") |
| minScore | xsd:integer | Lower bound of score range for this slab |
| maxScore | xsd:integer | Upper bound of score range for this slab |
| requiredEvents_json | xsd:string | JSON array of event types required for slab qualification (e.g. ["EmailClick"]) |
| minEngagements | xsd:integer | Minimum engagement count required for slab entry |
| maxAgeDays | xsd:integer | Maximum lead age (days since firstTouchDate) for slab eligibility |
| autoPromote | xsd:boolean | Whether leads auto-promote to next stage when slab criteria met |
| autoDemote | xsd:boolean | Whether leads auto-demote when they fall below slab thresholds |

### Contact

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| email | xsd:string | Primary email address (HasKey axiom) — delivery target after stage validation |
| emailVerified | xsd:boolean | Verification status — unverified emails blocked regardless of stage |
| lastContactedAt | xsd:dateTime | Last email send timestamp — used for frequency capping alongside stage checks |

### Compliance

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| consentGiven | xsd:boolean | Whether contact has given consent — must be true for email eligibility |
| consentType | xsd:string | Type of consent (explicit, implicit) — EU jurisdictions require explicit |
| consentDate | xsd:dateTime | Date consent was granted |
| consentExpiry | xsd:dateTime | Consent expiration — expired consent blocks email regardless of stage |
| jurisdictionCode | xsd:string | Legal jurisdiction (e.g. "EU-GDPR") — determines consent strictness level |

---

## OWL Logical Definitions

<aside>
🧠

The following OWL logical definitions formally constrain lifecycle stage transitions and qualification logic. These definitions are **enforced by the Workflow Engine** during email eligibility checks.

</aside>

### MQL (Marketing Qualified Lead)

```
MQL ≡ Lead
  and (hasLeadScore some xsd:integer[>= 50])
  and (hasLifecycleStage value MQLStage)
  and (hasEngagementEvent min 1 EmailClick)
```

A Lead is classified as MQL when the lead score reaches ≥ 50, the lifecycle stage is set to MQLStage, **and** at least one EmailClick engagement event has been recorded. All three conditions must be true simultaneously — the Workflow Engine checks these before allowing MQL-tier campaign emails.

### SQL (Sales Qualified Lead)

```
SQL ≡ MQL
  and (hasActivity some DiscoveryCall)
  and (routedTo some SalesRep)
```

SQL is a strict superset of MQL. In addition to all MQL criteria, the lead must have completed at least one DiscoveryCall activity and must be routed to a SalesRep. This ensures that SQL-tier email campaigns only target leads with confirmed sales engagement.

### ConsentCompliant

```
ConsentCompliant ≡ Contact
  and (hasConsent some (Compliance
    and (consentGiven value true)
    and (consentExpiry some xsd:dateTime[> NOW])))
```

A Contact is ConsentCompliant when valid, unexpired consent exists. This is a **prerequisite gate** — stage-based email eligibility is irrelevant if consent compliance fails. The Workflow Engine evaluates this before any lifecycle stage check.

### ColdLead

```
ColdLead ≡ Lead
  and (lastEngagementDate some xsd:dateTime[< (NOW - 90 days)])
  and (hasLifecycleStage value LeadStage or SubscriberStage)
```

A ColdLead is a Lead or Subscriber with no engagement in the past 90 days. ColdLeads are automatically excluded from active campaign email sends and may be routed to re-engagement workflows or recycled.

### QualifiedSlab

```
QualifiedSlab ≡ QualificationSlab
  and (minScore some xsd:integer)
  and (maxScore some xsd:integer)
  and (requiredEvents_json some xsd:string)
  and (minEngagements some xsd:integer[>= 1])
```

A QualificationSlab is fully qualified when it has defined score boundaries, required event types, and a minimum engagement threshold. The Workflow Engine matches leads against these slabs to determine stage promotion/demotion eligibility.

---

## Status Models & Disjointness Axioms

### LeadLifecycleStage Status Model

| **Stage** | **Transitions To** | **Email Eligibility** |
| --- | --- | --- |
| Anonymous | Subscriber | ❌ No email sends |
| Subscriber | Lead | ⚠️ Opt-in confirmation only |
| Lead | MQL, Recycled | ✅ Nurture campaigns |
| MQL | SQL, Recycled | ✅ Qualification campaigns |
| SQL | Opportunity | ✅ Sales-assist campaigns |
| Opportunity | Customer | ✅ Deal-stage campaigns |
| Customer | Evangelist | ✅ Retention / upsell campaigns |
| Evangelist | — | ✅ Advocacy campaigns |
| Recycled | Lead (after cooling period) | ❌ Suppressed until coolingPeriodEnd |

### Disjointness Axioms

```
DisjointClasses(MQL, SQL)
```

MQL and SQL are mutually exclusive — a lead cannot occupy both stages simultaneously. This prevents duplicate email sends where both MQL-tier and SQL-tier campaigns would target the same contact. The Workflow Engine enforces this as a hard constraint during stage transition writes to `lifecycle_state`.

### Key Axioms

```
HasKey(Contact email)
HasKey(Campaign campaignName, belongsToTenant)
```

- **Contact** is uniquely identified by `email` — ensures deduplication during stage validation lookups.
- **Campaign** is uniquely identified by `campaignName` + `belongsToTenant` — ensures tenant-scoped campaign isolation during multi-tenant stage checks.

---

## Relevant Competency Questions

| **ID** | **Question** | **Resolution via Ontology** |
| --- | --- | --- |
| #1 | Is this lead eligible for MQL promotion? | Evaluate MQL logical definition: `hasLeadScore ≥ 50` AND `hasLifecycleStage value MQLStage` AND `hasEngagementEvent min 1 EmailClick`. Query `lifecycle_state` for current stage, `lead_queues` for score, and `workflow_execution_logs` for engagement events. If all three conditions are satisfied and `DisjointClasses(MQL, SQL)` is not violated, the lead is eligible. |
| #2 | Can we legally send this contact an email in the EU? | Evaluate ConsentCompliant definition: `consentGiven = true` AND `consentExpiry > NOW` AND `jurisdictionCode = "EU-GDPR"` requires `consentType = "explicit"`. Query the `contacts` table for `emailVerified = true`, then check compliance properties. Stage-based eligibility is secondary — consent gate must pass first. |

---

## Database Table Schema (Five-Tier Model)

### Tier 3 — System Tenant Tables

| **Table** | **Purpose in This User Story** |
| --- | --- |
| `lifecycle_state` | Stores current lifecycle stage per lead per tenant. The Workflow Engine reads this table to determine email eligibility — the stage value is compared against campaign targeting rules before any send is authorized. |
| `funnel_stage_assignments` | Maps leads to their current funnel stage (Awareness / Consideration / Conversion). Cross-referenced with `lifecycle_state` to validate that the lead's funnel position aligns with the campaign's target funnel stage. |
| `workflow_execution_logs` | Audit trail for all workflow executions including stage transitions and email send decisions. Captures the result of each stage validation check (pass/fail/reason) for compliance and debugging. |

### User Database Tables

| **Table** | **Purpose in This User Story** |
| --- | --- |
| `contacts` | Master contact record with email, verification status, consent data, and lastContactedAt. The stage validation workflow first confirms the contact exists and is verified before checking lifecycle stage. |
| `campaigns` | Campaign definitions including target funnel stage, channel configuration, and send metrics. The Workflow Engine reads campaign rules to determine which lifecycle stages are eligible for each campaign. |
| `lead_queues` | Active lead queue with current scores, slab assignments, and routing status. Provides the `leadScoreValue` and `qualificationSlab` data used during MQL/SQL promotion checks. |

### System Core Tables

| **Table** | **Purpose in This User Story** |
| --- | --- |
| `pmf_matrix` | Product-Market Fit matrix defining which qualification slabs apply per tenant segment. The stage validation workflow references this to determine if the tenant's PMF tier permits certain stage transitions (e.g., free-tier tenants may not access SQL-stage campaigns). |

---

## Lifecycle Stage Validation Sequence

<aside>
⚙️

The following sequence is executed by the **Workflow Engine** each time a campaign step attempts to send an email. The validation runs as a synchronous gate — the email is only dispatched if all checks pass.

</aside>

1. **Phase 1 — Contact Resolution & Verification**
    - Resolve contact by `email` (HasKey axiom) from `contacts` table
    - Verify `emailVerified = true` — reject if unverified
    - Check `lastContactedAt` against frequency cap rules
2. **Phase 2 — Consent Gate**
    - Evaluate ConsentCompliant definition against contact's compliance record
    - For `jurisdictionCode = "EU-GDPR"`: require `consentType = "explicit"`
    - Verify `consentExpiry > NOW` — reject if expired
    - Log consent check result to `workflow_execution_logs`
3. **Phase 3 — Lifecycle Stage Lookup**
    - Query `lifecycle_state` for current stage of this lead + tenant
    - Query `funnel_stage_assignments` for current funnel position (Awareness / Consideration / Conversion)
    - Compare against campaign's target lifecycle stages and funnel stage requirements
4. **Phase 4 — Qualification Slab Evaluation**
    - Retrieve lead's current `leadScoreValue` from `lead_queues`
    - Match against `QualificationSlab` thresholds (minScore ≤ score ≤ maxScore)
    - Validate `requiredEvents_json` — check that all required event types exist in engagement history
    - Verify `minEngagements` threshold is met
    - Check `maxAgeDays` against `firstTouchDate`
5. **Phase 5 — Stage Transition Decision**
    - If slab criteria met and `autoPromote = true`: execute stage promotion (e.g., Lead → MQL)
    - If score drops below slab floor and `autoDemote = true`: execute stage demotion
    - Enforce `DisjointClasses(MQL, SQL)` — prevent simultaneous dual-stage assignment
    - Update `lifecycle_state` and log transition to `workflow_execution_logs`
6. **Phase 6 — Email Eligibility Verdict**
    - Apply lifecycle stage → email eligibility matrix (see Status Model table above)
    - If stage = Recycled: check `coolingPeriodEnd > NOW` — suppress if still cooling
    - If stage = Anonymous: reject — no email sends permitted
    - If all gates pass: authorize email dispatch via Email Delivery API
    - Log final verdict (pass/fail + reason) to `workflow_execution_logs`

---

## Qualification Rules & User Functions Mapping

<aside>
🔒

The following rules govern how lifecycle stage controls email usage. These are the **business rules** that the user configures and monitors through the four user functions defined for this story.

</aside>

### Qualification Rules

| **Rule** | **Condition** | **Action** |
| --- | --- | --- |
| MQL Promotion Gate | `leadScoreValue ≥ 50` AND `EmailClick count ≥ 1` AND `maxAgeDays` not exceeded | Promote to MQL stage; unlock qualification-tier campaigns |
| SQL Promotion Gate | MQL criteria met AND `DiscoveryCall` completed AND `routedTo` SalesRep assigned | Promote to SQL stage; unlock sales-assist campaigns |
| Cold Lead Demotion | `lastEngagementDate < NOW - 90 days` AND stage ∈ {Lead, Subscriber} | Flag as ColdLead; suppress from active campaigns; route to re-engagement workflow |
| Recycled Suppression | Stage = Recycled AND `coolingPeriodEnd > NOW` | Block all email sends until cooling period expires |
| Consent Override | `consentGiven = false` OR `consentExpiry ≤ NOW` | Block email regardless of lifecycle stage — highest priority gate |
| Disjointness Enforcement | Attempted write of MQL + SQL simultaneously | Reject transaction; log conflict to `workflow_execution_logs` |

### User Functions Mapping

| **User Function** | **Maps To** | **Data Sources Involved** |
| --- | --- | --- |
| Review lifecycle stage validation | View `lifecycle_state` records per lead; inspect stage transition history in `workflow_execution_logs`; verify current stage matches expected qualification slab | `lifecycle_state`, `workflow_execution_logs`, `lead_queues` |
| Configure funnel stage checks | Define which funnel stages (Awareness / Consideration / Conversion) are required per campaign; set `QualificationSlab` thresholds in `pmf_matrix`; configure `autoPromote` / `autoDemote` flags | `funnel_stage_assignments`, `campaigns`, `pmf_matrix` |
| Monitor qualification compliance | Dashboard view of `workflow_execution_logs` filtered to stage validation outcomes; alert on consent failures; track ColdLead demotion rates | `workflow_execution_logs`, `contacts`, `lead_queues` |
| Validate stage-based eligibility | Run stage validation sequence for a specific lead × campaign pair; return pass/fail with detailed reason chain; preview which campaigns a lead is eligible for given current stage | `lifecycle_state`, `funnel_stage_assignments`, `campaigns`, `contacts` |