# As a user, I want sending behavior adapted per mailbox provider so that email delivery is optimized for each ISP's requirements

Description: Adapt Email Delivery API sending behavior per mailbox provider via the Workflow Engine workflows; optimizes email delivery for each ISP's requirements
User Function: Configure sending rules per ISP, Review mailbox provider requirements, Monitor delivery optimization, Analyze provider-specific performance
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: isp_sending_rules, provider_behavior_rules
System DBs Tenant: deliverability_metrics, email_send_log, workflow_execution_logs
User DBs: campaigns, performance_dashboards
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Deliverability

## Overview

This user story enables **per-mailbox-provider sending behavior adaptation** through the Workflow Engine, optimizing email delivery for each ISP's unique requirements. The implementation draws from the OWL Ontology's Deliverability, Domain Management, and Marketing Action class hierarchies, orchestrated via agent-driven workflows with constraint validation and policy enforcement.

---

## Relevant OWL Classes

### Primary Classes

| **Class** | **Parent Class** | **Relevance** |
| --- | --- | --- |
| `EmailDomain` | `DomainManagement` | Represents the sending domain; carries warmup state, reputation, and provider-specific configurations |
| `WarmupSchedule` | `DomainManagement` | Defines volume ramp-up rules per domain × provider pairing; critical for new/cold domains |
| `DeliverabilityScore` | `DomainManagement` | Tracks per-provider reputation scores; drives adaptive throttling decisions |
| `Campaign` | `MarketingAction` | The top-level sending entity whose delivery behavior is adapted per ISP |
| `EmailChannel` | `MarketingAction > Channel` | Channel subclass specific to email; links campaigns to email-specific delivery logic |
| `EngagementEvent` | `Engagement` | Parent class for delivery outcome events (opens, clicks, bounces) |
| `EmailBounce` | `Engagement > EngagementEvent` | Captures hard/soft bounce signals per provider; feeds back into ISP rule adjustments |

### Supporting Classes

| **Class** | **Parent Class** | **Relevance** |
| --- | --- | --- |
| `WorkflowDefinition` | `DataManagement` | Defines the Workflow Engine template that orchestrates per-ISP sending logic |
| `WorkflowExecution` | `DataManagement` | Runtime instance of a workflow; logs execution state per send batch |
| `AgentTask` | `DataManagement` | Agent-executed tasks that apply ISP-specific rules during workflow steps |
| `ComplianceRecord` | `Compliance` | Ensures ISP-specific sending adheres to CAN-SPAM, GDPR, and provider policies |
| `AuditLog` | `Compliance` | Immutable audit trail of all per-provider rule changes and delivery decisions |

---

## Relevant Object Properties

| **Property** | **Domain → Range** | **Usage in This Story** |
| --- | --- | --- |
| `usesEmailDomain` | `Campaign → EmailDomain` | Links a campaign to the sending domain; determines which warmup/reputation rules apply |
| `usesChannel` | `Campaign → Channel` | Binds campaign to `EmailChannel`, activating email-specific delivery pipeline |
| `belongsToTenant` |   `• → Tenant` | Scopes all ISP rules, send logs, and metrics to the correct tenant partition |
| `executedByAgent` | `WorkflowExecution → Agent` | Identifies the agent responsible for applying per-ISP sending adaptations at runtime |
| `auditedBy` |   `• → AuditLog` | Connects ISP rule changes and delivery decisions to immutable audit records |
| `hasDeliverabilityScore` | `EmailDomain → DeliverabilityScore` | Links domain to its per-provider reputation score for adaptive throttling |
| `followsWarmupSchedule` | `EmailDomain → WarmupSchedule` | Associates domain with volume ramp-up rules per ISP |
| `generatesEvent` | `Campaign → EngagementEvent` | Campaign sends produce engagement events (bounces, opens) used for ISP feedback loops |

---

## Relevant Data Properties

### Campaign Data Properties

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `campaign_id` | UUID | Primary identifier for the campaign |
| `campaign_status` | Enum | Current state: draft, scheduled, sending, paused, completed |
| `send_volume_limit` | Integer | Max sends per interval; may be overridden by ISP-specific rules |
| `scheduled_send_time` | DateTime | Planned send time; ISP rules may stagger actual delivery |

### EmailDomain / WarmupSchedule / DeliverabilityScore Data Properties

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| `domain_name` | String | FQDN of the sending domain (e.g. `mail.acme.com`) |
| `domain_warmup_phase` | Enum | Current warmup stage: cold, warming, warm, established |
| `warmup_daily_volume` | Integer | Allowed daily send volume at current warmup phase |
| `warmup_increment_rate` | Float | Multiplier for daily volume increase during warmup |
| `deliverability_score` | Float (0–100) | Composite reputation score; computed per provider |
| `score_last_updated` | DateTime | Timestamp of last score recalculation |
| `bounce_rate_threshold` | Float | Max acceptable bounce rate before throttling triggers |
| `complaint_rate_threshold` | Float | Max acceptable spam complaint rate per provider |

---

## Database Tables Involved

### Tier 1 — System Core (Global, Shared Across All Tenants)

<aside>
🔵

**`provider_behavior_rules`** — Defines ISP-specific sending behavior constraints

</aside>

| **Column** | **Type** | **Description** |
| --- | --- | --- |
| `rule_id` | UUID / PK | Primary key |
| `provider_name` | String | ISP identifier (e.g. `gmail`, `outlook`, `yahoo`, `aol`) |
| `max_connections` | Integer | Max concurrent SMTP connections allowed by provider |
| `max_messages_per_connection` | Integer | Messages allowed per SMTP session before reconnect |
| `rate_limit_per_hour` | Integer | Hourly sending rate cap for this provider |
| `rate_limit_per_minute` | Integer | Per-minute sending rate cap |
| `retry_strategy` | JSONB | Backoff/retry logic (e.g. exponential, linear) for temporary failures |
| `throttle_on_bounce_rate` | Float | Bounce rate % that triggers automatic throttling |
| `throttle_on_complaint_rate` | Float | Complaint rate % that triggers automatic throttling |
| `preferred_send_window` | JSONB | Optimal sending hours for this provider (UTC) |
| `tls_required` | Boolean | Whether TLS is mandatory for this provider |
| `authentication_methods` | JSONB | Required auth (SPF, DKIM, DMARC) configurations |
| `is_active` | Boolean | Whether this rule set is currently enforced |
| `last_updated` | DateTime | Last modification timestamp |

<aside>
🔵

**`isp_sending_rules`** — Granular ISP-level sending policies and constraints

</aside>

| **Column** | **Type** | **Description** |
| --- | --- | --- |
| `rule_id` | UUID / PK | Primary key |
| `isp_name` | String | ISP identifier (maps to `provider_behavior_rules.provider_name`) |
| `domain_warmup_required` | Boolean | Whether new domains must follow warmup schedule for this ISP |
| `warmup_volume_schedule` | JSONB | Day-by-day volume ramp for domain warmup at this ISP |
| `feedback_loop_enabled` | Boolean | Whether ISP provides complaint feedback loop (FBL) |
| `feedback_loop_endpoint` | String | FBL processing endpoint URL |
| `postmaster_tools_integration` | Boolean | Whether postmaster tools data is ingested |
| `dkim_selector` | String | Recommended DKIM selector for this ISP |
| `content_filtering_notes` | Text | Known content-based filtering quirks for this ISP |
| `ip_reputation_weight` | Float | How heavily this ISP weighs IP reputation vs. domain reputation |
| `max_recipient_per_message` | Integer | Max recipients per individual message for this ISP |
| `is_active` | Boolean | Whether this rule set is currently enforced |

### Tier 3 — Tenant Variable (Per-Tenant, Dynamic Data)

<aside>
🟢

**`email_send_log`** — Per-tenant log of every email send attempt

</aside>

| **Column** | **Type** | **Description** |
| --- | --- | --- |
| `send_id` | UUID / PK | Primary key |
| `tenant_id` | UUID / FK | Tenant partition key |
| `campaign_id` | UUID / FK | Linked campaign |
| `recipient_email` | String | Target email address |
| `recipient_provider` | String | Resolved ISP for this recipient (e.g. `gmail`, `outlook`) |
| `send_status` | Enum | queued, sent, delivered, bounced, deferred, failed |
| `smtp_response_code` | Integer | SMTP response code from receiving server |
| `smtp_response_message` | Text | Full SMTP response string |
| `retry_count` | Integer | Number of retry attempts |
| `sent_at` | DateTime | Actual send timestamp |
| `domain_used` | String | Sending domain used for this message |
| `ip_address` | String | Sending IP address |

<aside>
🟢

**`deliverability_metrics`** — Aggregated deliverability KPIs per tenant × provider × domain

</aside>

| **Column** | **Type** | **Description** |
| --- | --- | --- |
| `metric_id` | UUID / PK | Primary key |
| `tenant_id` | UUID / FK | Tenant partition key |
| `provider_name` | String | ISP being measured |
| `domain_name` | String | Sending domain being measured |
| `period_start` | DateTime | Metric aggregation window start |
| `period_end` | DateTime | Metric aggregation window end |
| `total_sent` | Integer | Total emails sent in period |
| `total_delivered` | Integer | Successfully delivered count |
| `total_bounced` | Integer | Total bounces (hard + soft) |
| `hard_bounce_count` | Integer | Permanent delivery failures |
| `soft_bounce_count` | Integer | Temporary delivery failures |
| `complaint_count` | Integer | Spam complaints received via FBL |
| `inbox_placement_rate` | Float | % of delivered mail landing in inbox vs. spam |
| `deliverability_score` | Float | Computed composite score for this period |

<aside>
🟢

**`workflow_execution_logs`** — Runtime execution trace of Workflow Engine runs

</aside>

| **Column** | **Type** | **Description** |
| --- | --- | --- |
| `execution_id` | UUID / PK | Primary key |
| `tenant_id` | UUID / FK | Tenant partition key |
| `workflow_id` | UUID / FK | Reference to workflow definition |
| `campaign_id` | UUID / FK | Campaign triggering this execution |
| `step_name` | String | Current workflow step (e.g. `resolve_isp`, `apply_throttle`, `send_batch`) |
| `step_status` | Enum | pending, running, completed, failed, skipped |
| `input_payload` | JSONB | Input data for this step (provider rules, recipient batch) |
| `output_payload` | JSONB | Output data (send results, metrics snapshot) |
| `agent_id` | UUID / FK | Agent executing this step |
| `started_at` | DateTime | Step start time |
| `completed_at` | DateTime | Step completion time |
| `error_message` | Text | Error details if step failed |

### User DBs (Tenant-Facing, User-Configurable)

<aside>
🟡

**`campaigns`** — User-managed campaign records

</aside>

Campaigns are the top-level user entity. For this story, the relevant fields are: `campaign_id`, `tenant_id`, `campaign_name`, `campaign_status`, `send_volume_limit`, `scheduled_send_time`, `domain_id` (FK to EmailDomain), and `channel_type` (constrained to `email` for this flow).

<aside>
🟡

**`performance_dashboards`** — User-facing analytics views

</aside>

Dashboards surface deliverability metrics per provider. Relevant fields: `dashboard_id`, `tenant_id`, `dashboard_name`, `data_source` (links to `deliverability_metrics`), `filters` (JSONB — provider, domain, date range), `refresh_interval`, `is_default`.

---

## Logical Definitions & Axioms

### Workflow Engine — ISP Adaptation Logic

```
WorkflowExecution ≡ AgentTask
  ⊓ ∃executedByAgent.DeliveryAgent
  ⊓ ∃hasInput.(RecipientBatch ⊓ ∃resolvedToProvider.ISP)
  ⊓ ∃appliesRule.(provider_behavior_rules ⊔ isp_sending_rules)
```

**In plain language:** A workflow execution for this story is an agent task that:

1. Is executed by a Delivery Agent
2. Takes a recipient batch as input, where each recipient has been resolved to an ISP
3. Applies the matching rules from `provider_behavior_rules` and/or `isp_sending_rules`

### Deliverability Score Computation

```
DeliverabilityScore ≡ DataProperty
  ⊓ ∃computedFrom.(inbox_placement_rate ⊓ bounce_rate ⊓ complaint_rate)
  ⊓ ∃scopedTo.(EmailDomain ⊓ ISP)
  ⊓ ∃updatedBy.ScheduledAgent
```

**In plain language:** A deliverability score is:

1. Computed from inbox placement rate, bounce rate, and complaint rate
2. Scoped to a specific domain × ISP combination
3. Updated by a scheduled agent on a recurring basis

### Throttling Constraint

```
ThrottleAction ≡ AgentTask
  ⊓ ∃triggeredBy.(bounce_rate > throttle_on_bounce_rate
                   ⊔ complaint_rate > throttle_on_complaint_rate)
  ⊓ ∃reducesVolumeTo.ThrottledRate
  ⊓ ∃notifies.TenantAdmin
```

---

## ETL Pipeline — ISP Rules to Workflow Engine

### Data Flow Architecture

```mermaid
graph TD
    A["External ISP Data Sources"] -->|"Ingest"| B["ETL Layer"]
    B -->|"Normalize & Validate"| C["provider_behavior_rules<br>(Tier 1 System Core)"]
    B -->|"Normalize & Validate"| D["isp_sending_rules<br>(Tier 1 System Core)"]
    C -->|"Rule Lookup"| E["Workflow Engine"]
    D -->|"Rule Lookup"| E
    E -->|"Resolve ISP per Recipient"| F["ISP Resolution Step"]
    F -->|"Apply Provider Rules"| G["Throttle & Send Step"]
    G -->|"Log Results"| H["email_send_log<br>(Tier 3 Tenant)"]
    H -->|"Aggregate"| I["deliverability_metrics<br>(Tier 3 Tenant)"]
    I -->|"Score Update"| J["DeliverabilityScore"]
    J -->|"Feedback Loop"| E
```

### ETL Steps

1. **Ingestion** — External ISP guidelines, postmaster tool feeds, and FBL data are ingested via scheduled ETL jobs
2. **Normalization** — Raw ISP data is normalized into the `provider_behavior_rules` and `isp_sending_rules` schema
3. **Validation** — Constraint checks ensure all required fields are present, rate limits are numeric and positive, retry strategies are valid JSON
4. **Token Resolution** — ISP names are resolved to canonical identifiers using the ontology's token resolution layer
5. **Upsert** — Rules are upserted into Tier 1 System Core tables (global, shared across tenants)
6. **Cache Invalidation** — Workflow Engine rule caches are invalidated upon upsert to ensure fresh rules on next execution

---

## Policy Enforcement & Constraint Validation

### Pre-Send Constraint Checks

| **Constraint** | **Validation Rule** | **Action on Failure** |
| --- | --- | --- |
| Rate limit compliance | `current_send_rate ≤ provider_behavior_rules.rate_limit_per_hour` | Queue excess messages; defer to next window |
| Warmup volume cap | `daily_volume ≤ isp_sending_rules.warmup_volume_schedule[current_day]` | Halt sends beyond cap; log warning |
| Bounce rate threshold | `current_bounce_rate < provider_behavior_rules.throttle_on_bounce_rate` | Activate throttling; reduce volume by 50%; notify tenant admin |
| Complaint rate threshold | `current_complaint_rate < provider_behavior_rules.throttle_on_complaint_rate` | Pause sending to this provider; require manual review |
| Authentication required | `domain.spf_valid ∧ domain.dkim_valid ∧ domain.dmarc_valid` | Block sends until authentication is configured |
| TLS enforcement | `provider_behavior_rules.tls_required → connection.tls_enabled` | Reject non-TLS connections; log security event |
| Connection limit | `active_connections ≤ provider_behavior_rules.max_connections` | Queue additional connections; apply backpressure |

### Automated Policy Enforcement Flow

1. **Pre-flight** — Before each send batch, the Workflow Engine queries `provider_behavior_rules` and `isp_sending_rules` for the target ISP
2. **Constraint evaluation** — All constraints in the table above are evaluated; any failure triggers the specified action
3. **Adaptive throttling** — If deliverability score drops below threshold, the agent autonomously reduces send volume and extends send windows
4. **Audit logging** — Every constraint evaluation, throttle action, and rule override is written to `AuditLog` (immutable, compliance-grade)
5. **Feedback loop** — Post-send metrics from `email_send_log` are aggregated into `deliverability_metrics`, which feeds back into score recalculation and future throttle decisions

---

## Workflow Engine — Execution Sequence

### Per-Campaign Send Flow

1. **Campaign trigger** → Workflow Engine receives campaign send request
2. **Recipient segmentation** → Recipients are grouped by resolved ISP (MX lookup → provider mapping)
3. **Rule resolution** → For each ISP group, fetch applicable rules from `provider_behavior_rules` + `isp_sending_rules`
4. **Warmup check** → If domain is in warmup phase for this ISP, apply `warmup_volume_schedule` caps
5. **Throttle check** → Evaluate current `deliverability_metrics` against throttle thresholds
6. **Batch construction** → Build send batches respecting `max_connections`, `max_messages_per_connection`, and `rate_limit_per_minute`
7. **Send execution** → Agent dispatches batches via Email Delivery API with ISP-specific parameters
8. **Response processing** → SMTP responses logged to `email_send_log`; bounces create `EmailBounce` engagement events
9. **Metric aggregation** → Scheduled job rolls up `email_send_log` into `deliverability_metrics`
10. **Score update** → `DeliverabilityScore` recalculated per domain × ISP
11. **Dashboard refresh** → `performance_dashboards` updated with latest provider-specific metrics

---

## User Functions Breakdown

### 1. Configure Sending Rules per ISP

- **UI Surface:** Admin settings panel
- **Reads from:** `provider_behavior_rules`, `isp_sending_rules`
- **Writes to:** Tenant-level overrides (where permitted by system policy)
- **Ontology path:** `Tenant → belongsToTenant → provider_behavior_rules (read) → AgentTask (apply)`

### 2. Review Mailbox Provider Requirements

- **UI Surface:** Provider requirements dashboard
- **Reads from:** `isp_sending_rules`, `provider_behavior_rules`
- **Displays:** Authentication requirements, rate limits, warmup schedules, content filtering notes
- **Ontology path:** `isp_sending_rules → authentication_methods, content_filtering_notes`

### 3. Monitor Delivery Optimization

- **UI Surface:** Real-time delivery monitor
- **Reads from:** `email_send_log`, `workflow_execution_logs`, `deliverability_metrics`
- **Displays:** Live send rates per ISP, current throttle state, active constraint violations
- **Ontology path:** `WorkflowExecution → executedByAgent → email_send_log → deliverability_metrics`

### 4. Analyze Provider-Specific Performance

- **UI Surface:** `performance_dashboards`
- **Reads from:** `deliverability_metrics`, `DeliverabilityScore`
- **Displays:** Provider comparison charts, trend analysis, inbox placement rates, bounce/complaint rates over time
- **Ontology path:** `DeliverabilityScore → computedFrom → deliverability_metrics → scopedTo (EmailDomain × ISP)`