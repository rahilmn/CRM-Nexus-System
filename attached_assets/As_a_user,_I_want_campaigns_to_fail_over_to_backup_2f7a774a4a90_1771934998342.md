# As a user, I want campaigns to fail over to backup infrastructure automatically if primary sending is blocked so that outreach continues safely

Description: Fail over Email Delivery API campaigns to backup infrastructure automatically via the Workflow Engine workflows if primary sending is blocked; ensures outreach continuity across funnel stages
User Function: Monitor failover triggers, Review backup infrastructure status, Configure continuity plans, Validate outreach resilience
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: platform_configuration
System DBs Tenant: deliverability_metrics, tenant_configuration, workflow_execution_logs
User DBs: campaigns, notification_preferences
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Deliverability

## Ontology Class Taxonomy

The following OWL classes from the B2B CRM ontology are directly relevant to executing this failover user story:

| **Class** | **Parent Class** | **Relevance** |
| --- | --- | --- |
| `Campaign` | `MarketingAction` | The primary entity being failed over — represents active email campaigns that must continue sending |
| `ColdEmailCampaign` | `Campaign` | Subtype most likely to encounter deliverability blocks and require failover |
| `EmailDomain` | `DomainManagement` | Sending domain whose health determines whether failover is triggered |
| `DeliverabilityScore` | `DomainManagement` | Quantitative signal used to detect when primary sending is blocked or degraded |
| `WarmupSchedule` | `DomainManagement` | Governs backup domain readiness — backup infrastructure must have warmed-up domains |
| `AgentWorkflow` | `AutomationEntity` | The Workflow Engine agent that orchestrates the failover logic |
| `CampaignOrchestrationAgent` | `AgentWorkflow` | Specific agent subtype responsible for campaign-level orchestration including failover |
| `AgentAction` | `AutomationEntity` | Individual steps executed by the agent during failover (e.g., pause, reroute, resume) |
| `NotificationRule` | `AutomationEntity` | Alerts sent to users when failover is triggered or completes |
| `EmailBounce` | `EngagementEvent` | Key trigger event — a spike in bounces signals primary infrastructure is blocked |
| `EngagementEvent` | `Event` | Parent class for all email engagement signals used to evaluate sending health |

---

## Object Properties (Relationships)

These semantic relationships define how the ontology classes connect for failover logic:

| **Property** | **Domain → Range** | **Failover Role** |
| --- | --- | --- |
| `usesEmailDomain` | `Campaign` → `EmailDomain` | Links a campaign to its sending domain — failover reassigns this to a backup domain |
| `triggeredByEvent` | `AgentWorkflow` → `EngagementEvent` | The bounce or block event that triggers the failover agent workflow |
| `usesChannel` | `Campaign` → `Channel` | Identifies the sending channel (Email Delivery API) being failed over |
| `executedByAgent` | `Campaign` → `AgentWorkflow` | Links the campaign to the orchestration agent managing its lifecycle including failover |
| `hasAgentAction` | `AgentWorkflow` → `AgentAction` | Connects the failover workflow to its discrete steps (pause → reroute → resume) |
| `agentTriggeredBy` | `AgentWorkflow` → `Event` | Inverse property — the event that caused the agent to activate |
| `triggersNotification` | `AgentAction` → `NotificationRule` | Fires user notifications when failover actions execute |

---

## Data Properties (Attributes)

### Campaign

| **Property** | **Type** | **Failover Use** |
| --- | --- | --- |
| `campaignName` | `xsd:string` | Identify the campaign being failed over in logs and notifications |
| `startDate` | `xsd:dateTime` | Determine campaign age and urgency of continuity |
| `endDate` | `xsd:dateTime` | Evaluate remaining campaign window for failover decision |
| `totalSent` | `xsd:integer` | Baseline metric — compare pre- and post-failover send volumes |
| `totalBounces` | `xsd:integer` | Primary trigger signal — threshold breach initiates failover |

### AgentWorkflow (Failover Agent)

| **Property** | **Type** | **Failover Use** |
| --- | --- | --- |
| `agentName` | `xsd:string` | Identifier for the failover orchestration agent |
| `agentType` | `xsd:string` | Should be `CampaignOrchestrationAgent` for this workflow |
| `triggerType` | `xsd:string` | Event-based trigger type (e.g., `bounceThresholdExceeded`) |
| `triggerConfig_json` | `xsd:string` (JSON) | JSON config defining thresholds, cooldown periods, and escalation rules |
| `retryPolicy` | `xsd:string` | Defines retry behavior if failover itself encounters errors |
| `isActive` | `xsd:boolean` | Whether the failover agent is currently armed and monitoring |

### AgentAction (Failover Steps)

| **Property** | **Type** | **Failover Use** |
| --- | --- | --- |
| `actionName` | `xsd:string` | Step name (e.g., `PausePrimarySending`, `RouteToBackup`, `ResumeCampaign`) |
| `actionType` | `xsd:string` | Categorizes the action (e.g., `infrastructure_switch`, `notification`) |
| `statusValue` | `xsd:string` | Execution status of each step (`pending`, `running`, `success`, `failed`) |
| `errorMessage` | `xsd:string` | Captures failure details if a failover step itself fails |

### NotificationRule

| **Property** | **Type** | **Failover Use** |
| --- | --- | --- |
| `ruleName` | `xsd:string` | e.g., `FailoverTriggeredAlert`, `FailoverCompleteAlert` |
| `triggerEventType` | `xsd:string` | Event type that fires the notification (e.g., `failover_initiated`) |
| `conditionExpr` | `xsd:string` | Optional condition expression for conditional notifications |
| `notifyChannel` | `xsd:string` | Delivery channel for the alert (`email`, `in_app`, `slack`) |

### DeliverabilityScore

| **Property** | **Type** | **Failover Use** |
| --- | --- | --- |
| `scoreValue` | `xsd:float` | Current domain health score — drop below threshold triggers failover |
| `calculatedAt` | `xsd:dateTime` | Timestamp of last score calculation for freshness evaluation |
| `domainRef` | `xsd:string` | Foreign key to the `EmailDomain` being scored |

---

## Logical Definitions & Reasoning Rules

### Campaign Status States

The ontology defines the following `CampaignStatus` states relevant to failover transitions:

<aside>
🔄

**Draft** → **Scheduled** → **Active** → **Paused** *(failover triggers this)* → **Active** *(on backup)* → **Completed**

</aside>

During failover, the campaign transitions: **Active** → **Paused** (on primary) → **Active** (on backup infrastructure). The `CampaignStatus` must be updated atomically with the domain switch.

### Agent Health Definitions

| **Definition** | **OWL Logic** | **Failover Implication** |
| --- | --- | --- |
| **HealthyAgent** | `AgentWorkflow` AND `isActive = true` AND `has no AgentAction where statusValue = "failed"` | The failover agent itself must be a `HealthyAgent` to execute — if the agent is `FailingAgent`, escalation to manual intervention is required |
| **FailingAgent** | `AgentWorkflow` AND `has some AgentAction where statusValue = "failed"` | If the failover agent enters this state, a secondary notification rule must fire to alert operations |

---

## 5-Tier Database Schema — Relevant Tables

### Tier 1: System Core DB — `platform_configuration`

| **Column** | **Type** | **Purpose** |
| --- | --- | --- |
| `config_key` | `VARCHAR` | e.g., `failover_enabled`, `backup_provider_id`, `failover_cooldown_seconds` |
| `config_value` | `JSONB` | Platform-wide failover settings shared across all tenants |
| `is_active` | `BOOLEAN` | Master kill-switch for failover at the platform level |

### Tier 3: Tenant DB — `tenant_configuration`

| **Column** | **Type** | **Purpose** |
| --- | --- | --- |
| `tenant_id` | `UUID` | Tenant identifier |
| `config_key` | `VARCHAR` | Tenant-specific overrides (e.g., `failover_threshold`, `backup_domain_pool`) |
| `config_value` | `JSONB` | Tenant-scoped failover configuration values |

### Tier 3: Tenant DB — `deliverability_metrics`

| **Column** | **Type** | **Purpose** |
| --- | --- | --- |
| `domain_id` | `UUID` (FK → `email_domains`) | The sending domain being monitored |
| `bounce_rate` | `FLOAT` | Current bounce rate — primary failover trigger metric |
| `deliverability_score` | `FLOAT` | Composite health score mapped to OWL `DeliverabilityScore` |
| `spam_complaint_rate` | `FLOAT` | Secondary signal for infrastructure degradation |
| `measured_at` | `TIMESTAMP` | Metric freshness — stale metrics should not trigger failover |

### Tier 3: Tenant DB — `workflow_execution_logs`

| **Column** | **Type** | **Purpose** |
| --- | --- | --- |
| `workflow_id` | `UUID` | FK to the failover agent workflow |
| `action_name` | `VARCHAR` | Mapped to OWL `AgentAction.actionName` |
| `status` | `ENUM` | Execution status of each failover step |
| `error_message` | `TEXT` | Failure details for debugging |
| `executed_at` | `TIMESTAMP` | Audit trail timestamp |

### Tier 4: User DB — `campaigns`

| **Column** | **Type** | **Purpose** |
| --- | --- | --- |
| `campaign_id` | `UUID` | Primary key |
| `campaign_name` | `VARCHAR` | Mapped to OWL `campaignName` |
| `status` | `ENUM` | Campaign status — updated during failover transition |
| `sending_domain_id` | `UUID` (FK) | Current sending domain — swapped to backup during failover |
| `backup_domain_id` | `UUID` (FK) | Pre-configured backup domain for failover |
| `total_sent` | `INTEGER` | Running send count for continuity tracking |
| `total_bounces` | `INTEGER` | Bounce counter — input to failover threshold logic |

### Tier 4: User DB — `notification_preferences`

| **Column** | **Type** | **Purpose** |
| --- | --- | --- |
| `user_id` | `UUID` | The user to notify |
| `event_type` | `VARCHAR` | e.g., `failover_initiated`, `failover_completed`, `failover_failed` |
| `channel` | `VARCHAR` | Mapped to OWL `notifyChannel` — user's preferred alert channel |
| `is_enabled` | `BOOLEAN` | User opt-in/out for failover notifications |

---

## ETL & Token Resolution

### Ingestion Pipeline

The failover workflow depends on **real-time data freshness** across these ingestion flows:

1. **`deliverability_metrics`** — Must be ingested on a **sub-minute polling cadence** from the Email Delivery API provider. Stale metrics could delay failover or trigger false positives
2. **`workflow_execution_logs`** — Written in real-time as the failover agent executes steps. No ETL delay — direct DB writes
3. **`campaigns`** — Status and domain assignment updates are **transactional** (not ETL-batched) to ensure atomic failover

### Token Resolution

The following token patterns from the ontology's token resolution layer are relevant:

| **Token** | **Resolves To** | **Context** |
| --- | --- | --- |
| `campaign.sending_domain` | Current `EmailDomain` for the campaign | Resolved at failover time to determine which domain to switch *from* |
| `campaign.backup_domain` | Pre-configured backup `EmailDomain` | Resolved to determine which domain to switch *to* |
| `domain.deliverability_score` | Latest `DeliverabilityScore.scoreValue` | Evaluated against threshold in `triggerConfig_json` |
| `agent.retry_policy` | `AgentWorkflow.retryPolicy` | Applied if a failover step fails and needs retry |

---

## Agent Workflow Specification

### Failover Orchestration Agent

<aside>
🤖

**Agent:** `CampaignFailoverAgent` (subtype of `CampaignOrchestrationAgent`)

**Trigger:** `bounceThresholdExceeded` OR `deliverabilityScoreDropped`

**Intelligence Level:** Simple/Cron/Rules-Based (no ML inference required)

</aside>

### Execution Sequence

1. **Detect** — Monitor `deliverability_metrics` for threshold breaches (bounce rate > configured threshold OR deliverability score < configured minimum)
2. **Validate** — Confirm the breach is not a transient spike (require N consecutive readings over cooldown period from `triggerConfig_json`)
3. **Pause** — Set campaign status to `Paused` on primary infrastructure. Log `AgentAction: PausePrimarySending`
4. **Switch** — Update `campaigns.sending_domain_id` to `backup_domain_id`. Verify backup domain's `WarmupSchedule` status is `completed`. Log `AgentAction: RouteToBackup`
5. **Resume** — Set campaign status to `Active` on backup infrastructure. Log `AgentAction: ResumeCampaign`
6. **Notify** — Fire `NotificationRule` to alert user via configured `notifyChannel`. Log `AgentAction: NotifyUser`
7. **Audit** — Write full execution trace to `workflow_execution_logs`

### Failure Handling

- If any step fails → Agent enters `FailingAgent` state → secondary `NotificationRule` fires to operations team
- `retryPolicy` governs automatic retries before escalation
- If backup domain `WarmupSchedule` is not `completed` → abort failover, notify user with actionable error

---

## Competency Questions Addressed

This user story directly addresses these ontology competency questions:

<aside>
✅

**CQ #3** — *"Which deals/campaigns are at risk?"*

A campaign actively failing over is at-risk. The failover agent's monitoring of `deliverability_metrics` provides the early-warning signal, and the `workflow_execution_logs` provide the audit trail of risk mitigation.

**General Agent Health Monitoring** — *"Is the failover agent healthy?"*

The `HealthyAgent` / `FailingAgent` OWL definitions provide a formal framework to evaluate whether the failover automation itself is operating correctly.

</aside>

---

## Automated Policy Enforcement

From the ontology's operational implementation layer, the following policies apply:

- **Failover Threshold Policy** — Defined in `platform_configuration` (global) and overridable in `tenant_configuration` (per-tenant). The agent must check tenant-level overrides before falling back to platform defaults
- **Warmup Enforcement** — Backup domains must have a `WarmupSchedule` with status `completed` before they can receive failover traffic. This is a hard gate, not advisory
- **Cooldown Policy** — After a failover event, a configurable cooldown period (from `triggerConfig_json`) must elapse before the system can fail back to the original domain
- **Notification Compliance** — User `notification_preferences` must be respected. If a user has disabled failover notifications, the agent must still log the event but skip the user-facing alert