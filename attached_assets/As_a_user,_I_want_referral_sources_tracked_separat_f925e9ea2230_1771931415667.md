# As a user, I want referral sources tracked separately so that partner and customer referrals receive attribution credit

Description: Capture referral source (partner name, customer name, employee) on contact creation in the CRM database with channel=Referral; tracks referral journey through pipeline in engagement_events; displays referral-sourced revenue and conversion rates in CRM dashboard attribution_reports and cohort_analysis
User Function: Review referral pipeline contribution, Analyze referral source performance, Configure referral tracking fields, Monitor referral program ROI
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: attribution_models, pmf_matrix
System DBs Tenant: engagement_events, lifecycle_state, workflow_execution_logs
User DBs: attribution_reports, cohort_analysis, contacts, deals
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Prospect Discovery

## Ontology & Schema Reference

This page consolidates all relevant data from [OWL Ontology & Database Schema — B2B CRM Function-Level Breakdown](https://www.notion.so/OWL-Ontology-Database-Schema-B2B-CRM-Function-Level-Breakdown-792663446b2949588cad6ad45a1f27ff?pvs=21) required to execute this user story.

**User Story:** *As a user, I want referral sources tracked separately so that partner and customer referrals receive attribution credit.*

---

## 1. Relevant OWL Classes

<aside>
🧬

Classes from the **Phase 2.2 Class Backbone** that participate in referral tracking, attribution, and pipeline progression.

</aside>

| **Class** | **Hierarchy** | **Relevance** |
| --- | --- | --- |
| `ReferralProgram` | EventEntity → ReferralProgram | Core entity — models customer, partner, and internal referral programs |
| `ReferralCampaign` | MarketingAction → Campaign → ReferralCampaign | Campaign subclass specifically for referral-driven outreach |
| `PartnerAccount` | Organization → Account → PartnerAccount | Account subclass representing referral partners / affiliates |
| `Contact` | Person → Contact (subtypes: Subscriber, Lead, Customer) | Core entity — referral source and referred contact |
| `Lead` | Person → Contact → Lead | Referral-sourced leads requiring attribution and lifecycle tracking |
| `Account` | Organization → Account (ProspectAccount, CustomerAccount, PartnerAccount) | Account-level attribution and partner identity resolution |
| `Channel` | MarketingAction → Channel (EmailChannel, LinkedInChannel, etc.) | Referral as a distinct channel type for source attribution |
| `AttributionTouch` | Engagement → AttributionTouch | Records first-touch and multi-touch attribution for referral sources |
| `EngagementEvent` | Engagement → EngagementEvent (EmailOpen, EmailClick, FormSubmission, etc.) | Tracks referral journey touchpoints through the pipeline |
| `LeadScore` | Engagement → LeadScore | Scoring referral-sourced leads for MQL/SQL qualification |
| `Deal` | SalesAction → Deal | Referral-sourced deals for ROI and revenue attribution |
| `CommunicationTimelineEntry` | MessagingRecord → CommunicationTimelineEntry | Logs referral-related communications and outreach |
| `NotificationEvent` | Engagement → NotificationEvent | Triggers alerts on referral conversion milestones |
| `ContentAsset` | MarketingAction → ContentAsset | Referral program collateral and landing pages |

---

## 2. Object Properties

<aside>
🔗

Properties from **Phase 3** defining relationships between referral-relevant entities.

</aside>

| **Property** | **Domain → Range** | **Characteristics** | **Purpose** |
| --- | --- | --- | --- |
| `hasReferralProgram` | Brand → ReferralProgram | — | Links a brand to its referral programs |
| `hasLeadSource` | Lead → Channel | Functional | **Critical** — assigns referral as the lead's source channel |
| `generatedByAttribution` | Lead → AttributionTouch | — | Links lead to the referral attribution touch |
| `belongsToAccount` | Contact → Account | — | Associates referred contact with account |
| `hasContact` | Account → Contact | Inverse of belongsToAccount | Account-side lookup of referred contacts |
| `belongsToTenant` | Account / Contact / Deal / Campaign → Tenant | Functional | Multi-tenant scoping for referral data |
| `hasDeal` | Account → Deal | — | Links referral-sourced deals to accounts |
| `usesChannel` | Campaign → Channel | — | Associates referral campaigns with the Referral channel |
| `triggeredByEvent` | CampaignStep → EngagementEvent | — | Event-driven triggers in referral workflows |
| `hasLifecycleStage` | Lead → LeadLifecycleStage | Functional | Tracks referral lead through lifecycle stages |
| `hasLeadScore` | Lead → LeadScore | Functional | Scoring model for referral-sourced leads |
| `routedTo` | Lead → SalesRep | Functional | Sales routing for qualified referral leads |
| `hasCommunicationEntry` | Contact → CommunicationTimelineEntry | — | Referral communication audit trail |
| `triggersNotification` | EngagementEvent → NotificationRule | — | Alerts on referral conversion events |
| `targetsSegment` | Campaign → Segment | — | Segment targeting for referral campaigns |
| `targetsPersona` | Campaign → Persona | — | Persona targeting for referral campaigns |

---

## 3. Data Properties

<aside>
📊

Properties from **Phase 4** defining the data attributes for each referral-relevant class.

</aside>

### ReferralProgram

| **Property** | **Type** | **Notes** |
| --- | --- | --- |
| `programName` | xsd:string | Display name of the referral program |
| `programType` | xsd:string | Enum: `customer_referral`, `partner_affiliate`, `internal` |
| `rewardType` | xsd:string | Enum: `revenue_share`, `flat_fee`, `credit`, `discount` |
| `rewardValue` | xsd:decimal | Monetary or percentage value of the reward |
| `totalReferrals` | xsd:integer | Count of all referrals generated |
| `convertedReferrals` | xsd:integer | Count of referrals that converted |
| `programStartDate` | xsd:date | Program activation date |
| `programEndDate` | xsd:date | Program expiry date (used in logical definition) |
| `isActive` | xsd:boolean | Active flag (used in logical definition) |

### Contact

| **Property** | **Type** | **Notes** |
| --- | --- | --- |
| `firstName`, `lastName` | xsd:string | Contact identity |
| `email` | xsd:string | Primary email |
| `phoneNumber` | xsd:string | Phone |
| `jobTitle` | xsd:string | Role at organization |
| `linkedinProfileURL` | xsd:anyURI | LinkedIn profile |
| `emailVerified` | xsd:boolean | Verification status |
| `emailVerifiedAt` | xsd:dateTime | Verification timestamp |
| `lastContactedAt` | xsd:dateTime | Last outreach timestamp |
| `createdAt`, `updatedAt` | xsd:dateTime | Record timestamps |

### Account

| **Property** | **Type** | **Notes** |
| --- | --- | --- |
| `accountName` | xsd:string | Organization name |
| `accountDomain` | xsd:string | **Key field** — used for PartnerAccount identity resolution via `HasKey` |
| `industry` | xsd:string | Industry vertical |
| `employeeCount` | xsd:integer | Company size |
| `annualRevenue` | xsd:decimal | Revenue bracket |
| `country`, `region`, `city` | xsd:string | Geo attributes |
| `dataQualityScore` | xsd:decimal | Enrichment quality |
| `lastEnrichedAt` | xsd:dateTime | Last enrichment timestamp |
| `isActive` | xsd:boolean | Active flag |

### Lead

| **Property** | **Type** | **Notes** |
| --- | --- | --- |
| `leadScoreValue` | xsd:integer | Numeric score (threshold ≥ 50 for MQL) |
| `leadSource` | xsd:string | **Critical** — must capture "Referral" as distinct source |
| `firstTouchDate` | xsd:dateTime | First referral touch timestamp |
| `lastEngagementDate` | xsd:dateTime | Most recent engagement |
| `recycleCount` | xsd:integer | Times lead was recycled |
| `coolingPeriodEnd` | xsd:dateTime | Recycle cooling period expiry |

### Campaign

| **Property** | **Type** | **Notes** |
| --- | --- | --- |
| `campaignName` | xsd:string | Referral campaign name |
| `startDate`, `endDate` | xsd:date | Campaign window |
| `budget` | xsd:decimal | Allocated budget |
| `totalSent`, `totalOpens`, `totalClicks`, `totalReplies`, `totalBounces` | xsd:integer | Engagement metrics |

### Deal

| **Property** | **Type** | **Notes** |
| --- | --- | --- |
| `dealName` | xsd:string | Deal identifier |
| `dealValue` | xsd:decimal | Revenue value for ROI calculation |
| `winProbability` | xsd:decimal | Close probability |
| `expectedCloseDate`, `actualCloseDate` | xsd:date | Close dates |
| `daysSinceLastActivity` | xsd:integer | Staleness indicator |

### CommunicationTimelineEntry

| **Property** | **Type** | **Notes** |
| --- | --- | --- |
| `entryChannel` | xsd:string | Communication channel (email, call, etc.) |
| `entryDirection` | xsd:string | Inbound / Outbound |
| `entrySubject` | xsd:string | Subject line |
| `entrySummary` | xsd:string | Summary text |
| `entryTimestamp` | xsd:dateTime | When the communication occurred |
| `sentimentScore` | xsd:decimal | AI-derived sentiment |
| `isAutoGenerated` | xsd:boolean | Whether entry was system-generated |

### NotificationRule

| **Property** | **Type** | **Notes** |
| --- | --- | --- |
| `ruleName` | xsd:string | Notification rule name |
| `triggerEventType` | xsd:string | Event type that fires the notification |
| `conditionExpr` | xsd:string | Condition expression |
| `notifyChannel` | xsd:string | Delivery channel (email, Slack, in-app) |
| `notifyRecipient` | xsd:string | Who receives the notification |
| `messageTemplate` | xsd:string | Notification message template |
| `isEnabled` | xsd:boolean | Active flag |

---

## 4. Logical Definitions (Phase 6)

<aside>
🧠

OWL defined classes that enforce referral-related business rules at the ontology level.

</aside>

### ActiveReferralProgram

```
ActiveReferralProgram ≡ ReferralProgram
  and (isActive value true)
  and (programEndDate some xsd:date[> NOW])
```

*Ensures only programs with `isActive = true` and a future `programEndDate` are classified as active.*

### MQL (Marketing Qualified Lead)

```
MQL ≡ Lead
  and (hasLeadScore some xsd:integer[>= 50])
  and (hasLifecycleStage value MQLStage)
  and (hasEngagementEvent min 1 EmailClick)
```

*A referral-sourced lead qualifies as MQL when score ≥ 50, lifecycle is at MQL stage, and at least one email click engagement exists.*

### SQL (Sales Qualified Lead)

```
SQL ≡ MQL
  and (hasActivity some DiscoveryCall)
  and (routedTo some SalesRep)
```

*An MQL becomes SQL after a discovery call and sales rep assignment.*

### ConsentCompliant

```
ConsentCompliant ≡ Contact
  and (hasConsent some (ConsentRecord
    and (consentGiven value true)
    and (consentExpiry some xsd:dateTime[> NOW])))
```

*Ensures referral outreach only targets contacts with valid, unexpired consent.*

---

## 5. Status Models & Lifecycle (Phase 5)

<aside>
🔄

State machines governing referral entity lifecycle transitions.

</aside>

### LeadLifecycleStage

`Anonymous → Subscriber → Lead → MQL → SQL → Opportunity → Customer → Evangelist → Recycled`

*Referral-sourced leads enter at Lead or Subscriber and are tracked through MQL/SQL qualification. Converted customers may become Evangelists who generate further referrals.*

### AccountStatus

`Prospect → Active → AtRisk → Churned → Reactivated`

*PartnerAccounts additionally play the role `ReferralPartnerRole`, which is distinct from their account status.*

### CampaignStatus

`Draft → Scheduled → Active → Paused → Completed`

*Referral campaigns follow the standard campaign lifecycle.*

### Account Roles

Account `playsRole` → `ReferralPartnerRole` — identifies accounts that participate as referral partners regardless of their account status.

---

## 6. Competency Questions (Phase 9)

<aside>
❓

Competency questions the ontology must be able to answer, directly relevant to referral attribution.

</aside>

### CQ6: First-Touch to MQL Conversion Rate by Channel

> *"What is the first-touch to MQL conversion rate by channel?"*
> 

**Resolution path:** `AttributionTouch` → `hasLeadSource` → `Channel` (filter for Referral) → track `LeadLifecycleStage` transition from Lead to MQL.

**Implementation requires:** Attribution touch records with channel = Referral, lifecycle stage transition timestamps.

### CQ8: Campaigns That Influenced High-Value Deals

> *"What campaigns influenced deals worth over $50k?"*
> 

**Resolution path:** `HighValueDeal` (dealValue > 50000) → `generatedByAttribution` → `AttributionTouch` → `Campaign` chain.

**Implementation requires:** Deal-to-attribution-to-campaign join, deal value filter.

---

## 7. Database Tables (5-Tier Schema)

<aside>
🗄️

Database tables from the schema that are required for referral tracking implementation.

</aside>

### User-Facing Tables (Tier 3)

| **Table** | **Tier** | **Referral Relevance** |
| --- | --- | --- |
| `contacts` | Tier 3 — User | Captures referral source on creation; stores referred contact data |
| `engagement_events` | Tier 3 — Tenant | Tracks referral journey touchpoints through the pipeline |
| `deals` | Tier 3 — User | Referral-sourced deals for revenue attribution and ROI |
| `attribution_reports` | Tier 3 — User | Dashboard views for referral attribution analysis |
| `cohort_analysis` | Tier 3 — User | Cohort-based referral performance reporting |
| `lifecycle_state` | Tier 3 — Tenant | Lifecycle stage transitions for referral-sourced leads |
| `workflow_execution_logs` | Tier 3 — Tenant | Audit trail for referral automation workflows |

### System Tables (Tier 1–2)

| **Table** | **Tier** | **Referral Relevance** |
| --- | --- | --- |
| `attribution_models` | Tier 1 — Core | Core attribution logic — defines how referral credit is allocated (first-touch, multi-touch, etc.) |
| `pmf_matrix` | Tier 1 — Core | Product-Market Fit mapping — used to map referral programs to PMF signals |
| `etl_token_map` | Tier 2 — Tenant | Token resolution for partner/customer referrer identity |
| `sys_schema_field_map` | Tier 1 — Core | Field mapping for referral-specific fields across integrations |

---

## 8. ETL & Integration Considerations

<aside>
⚙️

Data pipeline requirements for referral source tracking.

</aside>

### Field Mapping

- Referral source capture requires explicit field mapping in `sys_schema_field_map` with `channel = Referral`
- Map referral-specific fields (referrer ID, program ID, referral code) from external sources to internal schema

### Token Resolution

- Partner and customer referrer identity must be resolved via `etl_token_map`
- Tokens map external referral identifiers (e.g., partner codes, affiliate links) to internal Contact/Account IDs

### Identity Resolution

- `PartnerAccount` identity resolution uses `HasKey(Account, accountDomain)` — the account domain serves as the unique key
- This ensures referral partners are correctly deduplicated across data sources

### Attribution Chain

```
Referral Source → etl_token_map (resolve identity)
  → contacts (create/match contact with leadSource = Referral)
  → attribution_models (apply attribution logic)
  → engagement_events (track referral journey)
  → lifecycle_state (MQL/SQL progression)
  → deals (revenue attribution)
  → attribution_reports / cohort_analysis (reporting)
```

---

## 9. User Functions

<aside>
👤

End-user capabilities this story must enable.

</aside>

- **Review referral pipeline contribution** — View how many leads and deals originated from referral sources vs. other channels
- **Analyze referral source performance** — Compare conversion rates and revenue across customer referrals, partner affiliates, and internal referrals
- **Configure referral tracking fields** — Set up field mappings in `sys_schema_field_map` to capture referral-specific data from integrated sources
- **Monitor referral program ROI** — Track `rewardValue` vs. `dealValue` for converted referrals to measure program profitability