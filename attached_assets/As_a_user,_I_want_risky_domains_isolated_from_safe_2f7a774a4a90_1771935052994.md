# As a user, I want risky domains isolated from safe ones so that shared-domain reputation issues don't create cross-account problems

Description: Isolate risky domains from safe ones via the Workflow Engine routing and stage-based domain strategy configured in the Email Delivery API (.ai/.io for Awareness, .tech for Consideration, .com for Conversion); prevents cross-account reputation issues by separating risk profiles
User Function: Configure domain isolation rules, Monitor reputation by domain, Assign campaigns to stage-specific domains
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: blacklist_registry, isp_sending_rules, provider_behavior_rules
System DBs Tenant: domain_reputation, risk_scores, workflow_execution_logs
User DBs: campaigns, performance_dashboards
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Deliverability

## Executive Summary

This user story implements **domain isolation** to prevent shared-domain reputation issues from creating cross-account problems. The Workflow Engine routes campaigns through a **stage-based domain strategy**: `.ai/.io` for Awareness, `.tech` for Consideration, `.com` for Conversion. Risky domains are quarantined automatically via reputation scoring, blacklist monitoring, and ISP-specific sending rules — all scoped per-tenant with RLS enforcement.

---

## OWL Class Hierarchy

### DomainManagement Subtree

```
DomainManagement
├── EmailDomain
│   ├── Identity Key: HasKey(EmailDomain domainName)
│   └── Data Properties:
│       ├── domainName : xsd:string
│       ├── warmupSchedule (implied)
│       └── deliverabilityScore (implied)
├── WarmupSchedule
│   └── Controls progressive sending volume ramp-up per domain
└── DeliverabilityScore
    └── Tracks inbox placement, bounce rates, spam complaints per domain
```

### Related Classes

| Class | Relevance |
| --- | --- |
| `Campaign` | Uses email domains via `usesEmailDomain`; scoped to tenant |
| `CampaignStep` | Triggered by engagement events; routes through domain |
| `Channel` | `DisjointClasses(EmailChannel, LinkedInChannel, WhatsAppChannel, SMSChannel)` |
| `SuppressionList` / `SuppressionEntry` | Suppresses sends on risky domains |
| `NotificationRule` | Alerts on reputation threshold breaches |
| `DataQualityRule` | Dedup, enrichment, pruning, verification for domain health |
| `Tenant` | Multi-tenant isolation; `belongsToTenant` is Functional |

### CampaignStatus Model

`Draft → Scheduled → Active → Paused → Completed`

---

## Object Properties

| **Property** | **Domain** | **Range** | **Inverse** | **Notes** |
| --- | --- | --- | --- | --- |
| `usesEmailDomain` | Campaign | EmailDomain | `domainUsedBy` | **Primary link** — assigns campaigns to stage-specific domains |
| `belongsToTenant` | Campaign, EmailDomain, etc. | Tenant | — | **Functional** — enforces single-tenant ownership; RLS scoped |
| `triggeredByEvent` | CampaignStep | EngagementEvent | — | Event-driven domain routing decisions |
| `usesChannel` | Campaign | Channel | — | Ensures email channel assignment for domain isolation |
| `executedByAgent` | WorkflowExecution | Agent | `agentOperatesOn` | Agent serialization for automated domain management |
| `suppressedBy` | Contact/Lead | SuppressionList | — | Prevents sends to suppressed contacts on risky domains |

---

## Data Properties

### EmailDomain

| Property | Type | Description |
| --- | --- | --- |
| `domainName` | `xsd:string` | Unique domain identifier (e.g., `brand.ai`, `brand.com`) — **Identity Key** |
| `warmupSchedule` | implied | Warmup cadence and volume ramp configuration |
| `deliverabilityScore` | implied | Composite inbox placement / reputation score |

### Campaign (Related)

| Property | Type |
| --- | --- |
| `campaignName` | `xsd:string` |
| `startDate` | `xsd:dateTime` |
| `endDate` | `xsd:dateTime` |
| `budget` | `xsd:decimal` |
| `totalSent` | `xsd:integer` |
| `totalOpens` | `xsd:integer` |
| `totalClicks` | `xsd:integer` |
| `totalReplies` | `xsd:integer` |
| `totalBounces` | `xsd:integer` |

### Compliance & Suppression

| Property | Type | Description |
| --- | --- | --- |
| `hasConsent` | `xsd:boolean` | Legal sending consent |
| `governedByJurisdiction` | `xsd:string` | GDPR, CAN-SPAM, etc. |
| `suppressionReason` | `xsd:string` | Why contact is suppressed |
| `suppressionScope` | `xsd:string` | Scope of suppression (domain, campaign, global) |

### Notification & Data Quality

| Property | Type | Description |
| --- | --- | --- |
| `triggerEventType` | `xsd:string` | Event that fires notification (e.g., reputation drop) |
| `conditionExpr` | `xsd:string` | Condition expression for alert trigger |
| `notifyChannel` | `xsd:string` | Where to send alert (Slack, email, in-app) |
| `ruleType` | `xsd:string` | `dedup`, `enrichment`, `pruning`, `verification` |
| `cadence` | `xsd:string` | How often rule runs |
| `actionOnFail` | `xsd:string` | What happens when rule fails |

---

## Database Table Schemas

### Tenant-Scoped Tables

#### `domain_reputation`

| Column | Type | Description |
| --- | --- | --- |
| `id` | UUID / PK | — |
| `tenant_id` | UUID / FK | RLS-scoped tenant reference |
| `domain_name` | VARCHAR | The email domain (e.g., `brand.ai`) |
| `reputation_score` | FLOAT | Composite reputation score (0–100) |
| `bounce_rate` | FLOAT | Current bounce rate |
| `spam_complaint_rate` | FLOAT | Spam complaint ratio |
| `inbox_placement_rate` | FLOAT | Estimated inbox delivery % |
| `last_evaluated_at` | TIMESTAMP | Last scoring run |
| `risk_level` | ENUM | `low`, `medium`, `high`, `critical` |
| `stage_assignment` | ENUM | `awareness`, `consideration`, `conversion` |

#### `risk_scores`

| Column | Type | Description |
| --- | --- | --- |
| `id` | UUID / PK | — |
| `tenant_id` | UUID / FK | RLS-scoped |
| `entity_type` | VARCHAR | `domain`, `campaign`, `contact` |
| `entity_id` | UUID | Reference to scored entity |
| `risk_score` | FLOAT | Computed risk value |
| `risk_factors` | JSONB | Breakdown of contributing factors |
| `evaluated_at` | TIMESTAMP | When score was computed |
| `action_taken` | VARCHAR | `none`, `throttled`, `quarantined`, `blocked` |

#### `workflow_execution_logs`

| Column | Type | Description |
| --- | --- | --- |
| `id` | UUID / PK | — |
| `tenant_id` | UUID / FK | RLS-scoped |
| `workflow_id` | UUID | Reference to workflow definition |
| `agent_id` | UUID | Agent that executed (`executedByAgent`) |
| `trigger_event` | VARCHAR | What initiated the execution |
| `input_payload` | JSONB | Input data |
| `output_payload` | JSONB | Result data |
| `status` | ENUM | `pending`, `running`, `success`, `failed` |
| `started_at` | TIMESTAMP | — |
| `completed_at` | TIMESTAMP | — |
| `error_message` | TEXT | If failed |

### Core (System-Wide) Tables

#### `provider_behavior_rules`

| Column | Type | Description |
| --- | --- | --- |
| `id` | UUID / PK | — |
| `provider_name` | VARCHAR | e.g., `gmail`, `outlook`, `yahoo` |
| `rule_type` | VARCHAR | Rate limit, throttle, warm-up requirement |
| `threshold_value` | FLOAT | Numeric threshold |
| `enforcement_action` | VARCHAR | `throttle`, `pause`, `redirect` |
| `notes` | TEXT | Human-readable rule description |

#### `isp_sending_rules`

| Column | Type | Description |
| --- | --- | --- |
| `id` | UUID / PK | — |
| `isp_name` | VARCHAR | ISP identifier |
| `max_sends_per_hour` | INTEGER | Hourly sending cap |
| `max_sends_per_day` | INTEGER | Daily sending cap |
| `warmup_required` | BOOLEAN | Whether new domains need warmup |
| `warmup_duration_days` | INTEGER | Required warmup period |
| `bounce_threshold` | FLOAT | Max acceptable bounce rate |
| `spam_threshold` | FLOAT | Max acceptable spam complaint rate |

#### `blacklist_registry`

| Column | Type | Description |
| --- | --- | --- |
| `id` | UUID / PK | — |
| `domain_name` | VARCHAR | Blacklisted domain |
| `blacklist_source` | VARCHAR | e.g., `Spamhaus`, `Barracuda`, `SURBL` |
| `listed_at` | TIMESTAMP | When domain was listed |
| `delisted_at` | TIMESTAMP | When removed (nullable) |
| `severity` | ENUM | `warning`, `critical` |
| `tenant_id` | UUID / FK | Nullable — if tenant-specific listing |

---

## Inference Rules & Logical Definitions

### Domain Risk Classification

```
IF domain_reputation.reputation_score < 50
   OR domain_reputation.spam_complaint_rate > 0.03
   OR blacklist_registry.domain_name = domain_reputation.domain_name
      AND blacklist_registry.delisted_at IS NULL
THEN risk_scores.risk_level = 'high'
     AND action_taken = 'quarantined'
```

### Stage-Based Domain Assignment

```
Rule: DomainStageAssignment
  IF Campaign.funnelStage = 'Awareness'
    THEN usesEmailDomain ONLY WHERE domain.tld IN ('.ai', '.io')
  IF Campaign.funnelStage = 'Consideration'
    THEN usesEmailDomain ONLY WHERE domain.tld = '.tech'
  IF Campaign.funnelStage = 'Conversion'
    THEN usesEmailDomain ONLY WHERE domain.tld = '.com'
```

### Domain Isolation Enforcement

```
Rule: CrossAccountIsolation
  FOR EACH Tenant t:
    domain_reputation WHERE tenant_id = t.id
    MUST NOT share EmailDomain instances with any other Tenant
    (enforced via belongsToTenant Functional property + RLS)

Rule: RiskyDomainQuarantine
  IF risk_scores.risk_score > THRESHOLD
    THEN Workflow Engine:
      1. Pause all campaigns using that domain
      2. Redirect queued sends to fallback domain
      3. Log to workflow_execution_logs
      4. Fire NotificationRule (triggerEventType = 'domain_quarantined')
```

### Suppression Integration

```
Rule: DomainSuppressionCascade
  IF EmailDomain is quarantined
    THEN create SuppressionEntry for all contacts
         with suppressionReason = 'domain_quarantine'
         and suppressionScope = 'domain'
    UNTIL domain is rehabilitated (reputation_score > 70 AND delisted)
```

---

## Agent Serialization Pattern

```
WorkflowExecution
  ├── executedByAgent → DomainHealthAgent
  │     └── agentOperatesOn → [domain_reputation, risk_scores, blacklist_registry]
  │
  ├── Trigger: Scheduled (cron) OR Event (reputation_score change)
  │
  ├── Actions:
  │     1. Query domain_reputation for all tenant domains
  │     2. Cross-reference blacklist_registry
  │     3. Compute risk_scores
  │     4. Apply DomainStageAssignment rules
  │     5. Quarantine risky domains (update risk_scores.action_taken)
  │     6. Pause affected campaigns (CampaignStatus → Paused)
  │     7. Fire NotificationRule alerts
  │     8. Log all actions to workflow_execution_logs
  │
  └── Serialization: All steps execute sequentially per-tenant (belongsToTenant scoping)
```

---

## Compliance Integration

<aside>
⚖️

**Legal & Compliance Requirements**

- **`hasConsent`** must be validated before any send, regardless of domain health
- **`governedByJurisdiction`** determines which compliance rules apply (GDPR, CAN-SPAM, CASL)
- Domain isolation must respect jurisdiction-specific data residency requirements
- Suppression lists are **domain-scoped** — quarantining a domain auto-suppresses contacts for that domain only
</aside>

---

## Relevant Competency Questions

| ID | Question | Relevance |
| --- | --- | --- |
| Q2 | How do we ensure legal email compliance across jurisdictions? | Domain isolation must integrate with `hasConsent` and `governedByJurisdiction` |
| Q6 | What are the conversion rates per channel? | Domain-level performance tracking feeds into `DeliverabilityScore` and stage assignment |

---

## Implementation Execution Steps

### Phase 1 — Schema & Data Layer

- [ ]  Create/verify `domain_reputation`, `risk_scores`, `workflow_execution_logs` tables with tenant RLS
- [ ]  Create/verify `provider_behavior_rules`, `isp_sending_rules`, `blacklist_registry` core tables
- [ ]  Implement `HasKey(EmailDomain domainName)` identity constraint
- [ ]  Enforce `belongsToTenant` as Functional property (single-tenant ownership)

### Phase 2 — Domain Strategy Engine

- [ ]  Implement stage-based domain assignment rules (`.ai/.io` → Awareness, `.tech` → Consideration, `.com` → Conversion)
- [ ]  Build domain-to-campaign mapping via `usesEmailDomain` object property
- [ ]  Ensure `DisjointClasses` enforcement for channel routing (EmailChannel exclusive)

### Phase 3 — Risk Scoring & Quarantine

- [ ]  Build reputation scoring pipeline feeding `domain_reputation`
- [ ]  Integrate blacklist monitoring (`blacklist_registry` — Spamhaus, Barracuda, SURBL)
- [ ]  Implement `RiskyDomainQuarantine` rule in Workflow Engine
- [ ]  Auto-pause campaigns on quarantined domains (`CampaignStatus → Paused`)
- [ ]  Redirect queued sends to fallback domain

### Phase 4 — Agent & Automation

- [ ]  Deploy `DomainHealthAgent` with `executedByAgent` / `agentOperatesOn` serialization
- [ ]  Configure cron trigger for periodic reputation evaluation
- [ ]  Configure event trigger for real-time reputation score changes
- [ ]  Implement `NotificationRule` for domain quarantine alerts (`triggerEventType = 'domain_quarantined'`)

### Phase 5 — Suppression & Compliance

- [ ]  Implement `DomainSuppressionCascade` — auto-suppress contacts on quarantined domains
- [ ]  Validate `hasConsent` gate before all sends
- [ ]  Apply `governedByJurisdiction` rules per domain
- [ ]  Implement `DataQualityRule` for domain health (`ruleType: verification`, `cadence: daily`)

### Phase 6 — Monitoring & Dashboards

- [ ]  Build domain reputation monitoring in `performance_dashboards`
- [ ]  Track per-domain metrics: bounce rate, spam complaints, inbox placement
- [ ]  Expose risk score trends and quarantine history
- [ ]  Alert workflows for ISP sending rule violations (`provider_behavior_rules`, `isp_sending_rules`)