# User Story: Referral Sources Tracked Separately for Attribution Credit

> **Cross-referenced against**: `tasks/agent.md` (agent orchestration rules), `tasks/user-stories.md` (master codebase reference)
>
> This document maps every element of the user story to the existing codebase — what exists, what's new, what needs to change — covering tables, schemas, APIs, calculations, ontology, and implementation sequence.

---

## 1. User Story Summary

**Title**: As a user, I want referral sources tracked separately so that partner and customer referrals receive attribution credit

**Module**: Prospect Discovery
**Initiative**: Marketing Automation
**Funnel Stage**: Top
**Criticality**: Core
**Intelligence Level**: Simple/Cron/Rules-Based
**Status**: OWL map generated

**Core Behavior**:
- Capture referral source (partner name, customer name, employee) on contact creation with channel = Referral
- Track referral journey through pipeline via `engagement_events`
- Display referral-sourced revenue and conversion rates in attribution reports and cohort analysis
- Monitor referral program ROI (reward value vs. deal value for converted referrals)

**User Functions**:
- Review referral pipeline contribution
- Analyze referral source performance
- Configure referral tracking fields
- Monitor referral program ROI

---

## 2. Codebase Gap Analysis

### 2.1 What Already Exists (Reuse These)

The following tables, APIs, and logic from the current codebase directly support this user story. All line numbers verified against the live codebase.

#### Existing Tables in `shared/schema.ts`

| Existing Table | Line | Columns Relevant to Referral Tracking | How It's Used |
|---------------|------|--------------------------------------|---------------|
| **contacts** | 189 | `leadSourceChannelId` (FK → sys_channels), `leadSourceDetail` (varchar 200), `lifecycleStageId` (FK → sys_lifecycle_stages), `leadScore` (integer), `assignedRepId`, `personaId`, `buyerRole`, `recycleCount`, `coolingUntil` | **Central entity** — referral source captured here on creation. `leadSourceChannelId` set to the "referral" channel ID, `leadSourceDetail` stores the partner/customer/employee name |
| **accounts** | 157 | `accountStatus` (prospect/active/at_risk/churned), `domain` (unique key for partner identity resolution), `parentAccountId` (self-referencing for partner hierarchy) | PartnerAccounts are regular accounts with `accountStatus` tracking. `domain` field used for identity resolution via `HasKey(Account, accountDomain)` |
| **deals** | 226 | `dealValue` (decimal 15,2), `dealStageId` (FK → sys_deal_stages), `winProbability`, `expectedCloseDate`, `actualCloseDate`, `dealType` (new_business/expansion/renewal), `primaryContactId` | Referral-sourced deals for ROI and revenue attribution. `dealValue` used in referral program ROI calculation |
| **engagement_events** | 312 | `contactId`, `accountId`, `eventTypeId` (FK → sys_event_types), `campaignId`, `campaignStepId`, `channelId` (FK → sys_channels), `metadataJson` (jsonb), `scorePoints`, `occurredAt` | Tracks referral journey touchpoints through the pipeline. `channelId` set to referral channel, `metadataJson` can store referral-specific context |
| **attribution_touches** | 643 | `contactId`, `dealId`, `campaignId`, `channelId` (FK → sys_channels), `touchType` (first_touch/last_touch/multi_touch), `touchTimestamp`, `attributionWeight` (decimal 5,4) | **Records first-touch and multi-touch attribution** for referral sources. `channelId` set to referral channel, `attributionWeight` distributes credit |
| **campaigns** | 378 | `campaignType` (includes "referral" as a valid CHECK value), `channelId`, `segmentId`, `brandId`, `status`, `budget`, `startDate`, `endDate` | Referral campaigns — `campaignType = "referral"` is already a valid value in the schema |
| **campaign_steps** | 399 | `stepOrder`, `stepType`, `triggerEventTypeId`, `delayHours`, `contentAssetId` | Campaign orchestration steps for referral workflow automation |
| **campaign_recipients** | 415 | `contactId`, `currentStepId`, `status`, `enrolledAt` | Tracks referred contacts enrolled in referral campaigns |
| **sys_channels** | 68 | `channelCode`, `displayName` | Already seeded with 8 channels. The "referral" channel **must be verified** as seeded (see Section 2.3) |
| **sys_lifecycle_stages** | 87 | `stageCode`, `displayName`, `sortOrder` | Already seeded with 9 stages: anonymous → subscriber → lead → mql → sql → opportunity → customer → evangelist → recycled. Referral-sourced leads enter at "lead" or "subscriber" |
| **sys_event_types** | 108 | `eventCode`, `displayName`, `defaultScorePoints` | Already seeded with 11 event types including email_open (1pt), email_click (3pt), form_submit (5pt), demo_request (10pt) |
| **sys_deal_stages** | 97 | `stageCode`, `defaultProbability`, `sortOrder` | 8 deal stages with probability: proposal_requested (10%) → won (100%) |
| **sys_brands** | 44 | `brandName`, `brandCode` | Brands linked to referral programs via `hasReferralProgram` |
| **tenant_segments** | 429 | `segmentName`, `segmentType` (tam/sam/icp/behavioral/abm_list/lookalike), `filterRulesJson`, `isDynamic` | Segment targeting for referral campaigns |
| **tenant_personas** | 444 | `personaName`, `description`, `icpCriteriaJson` | Persona targeting for referral campaigns |
| **tenant_pmf_matrix** | 457 | `personaId`, `productId`, `fitScore`, `evidenceJson` | Product-Market Fit mapping — maps referral programs to PMF signals |
| **content_assets** | 511 | `assetName`, `assetType`, `bodyHtml`, `subjectLine` | Referral program collateral and landing pages |
| **consent_records** | 290 | `contactId`, `channelId`, `consentStatus`, `jurisdictionId` | Ensures referral outreach only targets contacts with valid consent (ConsentCompliant logical definition) |
| **qualification_slabs** | 708 | `slabName`, `minScore`, `maxScore`, `lifecycleStageId`, `autoAssign` | Lead qualification rules for referral-sourced leads (MQL threshold ≥ 50) |
| **agent_workflows** | 660 | `workflowName`, `workflowType`, `triggerType`, `triggerConfigJson`, `status` | Referral automation workflows |
| **agent_actions** | 685 | `actionType`, `targetEntityType`, `targetEntityId`, `inputJson`, `outputJson`, `status` | Individual referral workflow actions |
| **customer_health** | 602 | `accountId`, `healthScore`, `trend`, `npsScore`, `csatScore` | Evangelist identification — high health score customers generate referrals |
| **cache_lead_scores** | 913 | `contactId`, `totalScore`, `scoreBreakdownJson`, `lastComputedAt` | Pre-computed lead scores for referral-sourced leads |
| **cache_campaign_metrics** | 927 | `campaignId`, `totalOpens`, `totalClicks`, `totalReplies`, `totalBounces`, `mqlsGenerated` | Pre-computed metrics for referral campaigns |
| **cache_pipeline_forecast** | 949 | `pipelineId`, `totalPipelineValue`, `weightedPipelineValue`, `dealCount` | Pipeline forecast including referral-sourced deals |
| **audit_log** | 849 | `userId`, `action`, `entityType`, `entityId`, `beforeJson`, `afterJson` | Audit trail for referral operations |

#### Existing API Endpoints in `server/routes.ts`

| Endpoint | Line | Middleware | Referral Relevance |
|----------|------|-----------|-------------------|
| `POST /api/contacts` | 287 | `isAuthenticated, resolveCrmUser` | **Primary entry point** — accepts `leadSourceChannelId` (set to referral channel) and `leadSourceDetail` (referrer name) |
| `GET /api/contacts` | 263 | `isAuthenticated, resolveCrmUser` | List contacts filterable by account; can filter by `leadSourceChannelId` to show referral-sourced contacts |
| `PATCH /api/contacts/:id` | 313 | `isAuthenticated, resolveCrmUser` | Update contact lifecycle stage as referral progresses |
| `POST /api/engagement-events` | 450 | `isAuthenticated, resolveCrmUser` | Create referral journey touchpoints with `channelId` = referral |
| `GET /api/engagement-events` | 439 | `isAuthenticated, resolveCrmUser` | List engagement events filterable by `contactId` |
| `GET/POST /api/campaigns` | 498, 508 | `isAuthenticated, resolveCrmUser` | Create referral campaigns with `campaignType = "referral"` |
| `GET/POST /api/deals` | 331, 350 | `isAuthenticated, resolveCrmUser` | Create/list referral-sourced deals for revenue attribution |
| `GET /api/consent/:contactId` | 467 | `isAuthenticated, resolveCrmUser` | Check consent before referral outreach |
| `GET/POST /api/segments` | 791, 801 | `isAuthenticated, resolveCrmUser` | Define segments for referral targeting |
| `GET/POST /api/content-assets` | 845, 855 | `isAuthenticated, resolveCrmUser` | Manage referral program collateral |
| `GET /api/analytics/lead-scores` | 983 | `isAuthenticated, resolveCrmUser` | View lead scores for referral-sourced leads |
| `GET /api/analytics/campaign-metrics/:campaignId` | 993 | `isAuthenticated, resolveCrmUser` | View metrics for referral campaigns |
| `GET /api/analytics/pipeline-forecast` | 1008 | `isAuthenticated, resolveCrmUser` | Pipeline forecast including referral-sourced deals |
| `POST /api/analytics/recompute` | 1018 | `isAuthenticated, resolveCrmUser` | Trigger cache recomputation |
| `POST /api/audit-logs` | 967 | `isAuthenticated, resolveCrmUser` | Log referral operations |

#### Existing Storage Methods in `server/storage.ts`

| Method | Line (Interface) | Line (Implementation) | Referral Usage |
|--------|------------------|-----------------------|----------------|
| `createContact(data)` | 58 | 212 | Create referred contact with leadSourceChannelId + leadSourceDetail |
| `getContact(id)` | 59 | 216 | Get referred contact details |
| `listContacts(tenantId)` | 60 | 220 | List all contacts (filter by referral channel client-side or add server filter) |
| `updateContact(id, data)` | 62 | 226 | Update lifecycle stage as referral progresses |
| `createDeal(data)` | 66 | 237 | Create referral-sourced deal |
| `listDeals(tenantId)` | 68 | 245 | List deals (filter by referral-sourced contacts) |
| `createEngagementEvent(data)` | 79 | 272 | Log referral journey touchpoints |
| `listEngagementEvents(tenantId, contactId?)` | 80 | 276 | List referral engagement events |
| `createAuditLog(data)` | 142 | 451 | Audit referral operations |
| `getLeadScores(tenantId)` | 146 | 463 | Get scores for referral-sourced leads |
| `getCampaignMetrics(campaignId)` | 147 | 467 | Get referral campaign metrics |

#### Existing Computation Logic in `server/cache.ts`

| Function | Line | Referral Relevance |
|----------|------|--------------------|
| `computeLeadScores(tenantId)` | 20 | Already scores all contacts including referral-sourced ones. Recency weighting: <7d (2.0x), 7-30d (1.5x), 30-90d (1.0x), >90d (0.5x) |
| `computeCampaignMetrics(tenantId)` | 95 | Already aggregates email_open/click/reply/bounce per campaign. Works for referral campaigns with `campaignType = "referral"` |
| `computePipelineForecast(tenantId)` | 155 | Already computes weighted pipeline value. Includes referral-sourced deals automatically |

### 2.2 What's New (Must Be Built)

The user story introduces **4 new tables** and **3 existing table/column enhancements**:

#### New Tables

| New Table | Tier | Purpose | Justification |
|----------|------|---------|---------------|
| `referral_programs` | Tier 3 (Variable) | Models customer, partner, and internal referral programs | Core entity from OWL class `ReferralProgram`. No existing table captures program metadata (reward type, reward value, converted count) |
| `referral_entries` | Tier 3 (Variable) | Individual referral records linking referrer → referred contact | Tracks each referral instance with referrer identity, referred contact, program, and conversion status |
| `attribution_reports` | Tier 5 (Cache) | Pre-computed attribution analytics by channel, campaign, and time period | User story explicitly lists this as a User DB for dashboard views |
| `cohort_analysis` | Tier 5 (Cache) | Pre-computed cohort-based referral performance reporting | User story explicitly lists this as a User DB for cohort analysis |

#### Existing Table/Column Enhancements

| Modified Element | Change | Reason |
|-----------------|--------|--------|
| `accounts` table (line 157) | Add column: `is_referral_partner` (boolean, default false) | Identifies accounts that participate as referral partners (maps to `ReferralPartnerRole` from OWL). Simpler than a separate PartnerAccount table since the schema design merges subtypes |
| `accounts` table (line 157) | Add column: `referral_program_id` (varchar 36, FK → referral_programs) | Links partner accounts to their referral program |
| `contacts` table (line 189) | Add column: `referred_by_contact_id` (varchar 36, FK → contacts, self-ref) | Links referred contact to the referrer. Enables referral chain tracking |
| `contacts` table (line 189) | Add column: `referral_program_id` (varchar 36, FK → referral_programs) | Links contact to the referral program through which they were referred |
| `sys_channels` seeded data | Verify "referral" channel exists in seed data | The `channelCode = "referral"` must be present for `leadSourceChannelId` to reference |

### 2.3 Seed Data Verification

The referral user story depends on `sys_channels` having a "referral" channel. Checking the current seed data:

The 8 seeded channels from `tasks/user-stories.md` Section 2.1 are: email, phone, linkedin, website, chat, social_media, sms, whatsapp.

**"referral" is NOT currently seeded as a channel.** This is a required seed data addition.

Additionally, the `sys_event_types` should include a referral-specific event type:

| New Seed Data | Table | Values |
|--------------|-------|--------|
| Referral channel | `sys_channels` | `channelCode: "referral"`, `displayName: "Referral"` |
| Referral event type | `sys_event_types` | `eventCode: "referral_signup"`, `displayName: "Referral Signup"`, `defaultScorePoints: 8` |

### 2.4 Tier Impact Summary

| Tier | Current Count | New Tables | Modified Tables | Updated Count |
|------|--------------|------------|----------------|---------------|
| Tier 1: System Core | 8 | 0 | 0 (+1 seeded channel, +1 seeded event type) | 8 |
| Tier 2: Tenant Core | 6 | 0 | 2 (accounts, contacts get new columns) | 6 |
| Tier 3: Variable | 20 | +2 (referral_programs, referral_entries) | 0 | 22 |
| Tier 4: Auth & Access | 6 | 0 | 0 | 6 |
| Tier 5: Cache | 3 | +2 (attribution_reports, cohort_analysis) | 0 | 5 |
| **Total** | **43** | **+4** | **2 modified** | **47** |

---

## 3. New Table Schemas (Mapped to Codebase Conventions)

All new tables follow codebase conventions from `shared/schema.ts`:
- `varchar(36)` with `gen_random_uuid()` for primary keys
- `tenant_id` FK on every tenant-scoped table
- `timestamp("...", { withTimezone: true })` for all timestamps
- `jsonb` for flexible JSON storage
- Indexes on frequently queried columns

### 3.1 `referral_programs` (Tier 3 — Variable)

Models customer, partner, and internal referral programs. Maps to OWL class `ReferralProgram`.

**Field origins**: All fields are defined by the OWL data properties in user story Section 3 (ReferralProgram class). `brand_id` FK maps to the `hasReferralProgram` object property (Brand → ReferralProgram).

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Program ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| brand_id | varchar(36) | FK → sys_brands | Brand this program belongs to (maps OWL: `hasReferralProgram`) |
| program_name | varchar(200) | NOT NULL | Display name of the referral program |
| program_type | varchar(30) | NOT NULL | customer_referral, partner_affiliate, internal |
| reward_type | varchar(30) | nullable | revenue_share, flat_fee, credit, discount |
| reward_value | decimal(12,2) | nullable | Monetary or percentage value of the reward |
| total_referrals | integer | default 0 | Count of all referrals generated |
| converted_referrals | integer | default 0 | Count of referrals that converted |
| program_start_date | timestamp | nullable | Program activation date |
| program_end_date | timestamp | nullable | Program expiry date (used in ActiveReferralProgram logical definition) |
| is_active | boolean | default true | Active flag (used in ActiveReferralProgram logical definition) |
| settings_json | jsonb | nullable | Program-specific configuration (referral codes, landing pages, etc.) |
| created_at | timestamp(tz) | NOT NULL, default now | Created |

**Indexes**: tenant_id, brand_id, program_type, is_active

### 3.2 `referral_entries` (Tier 3 — Variable)

Individual referral records. One row per referral instance linking a referrer to a referred contact.

**Field origins**: Derived from the attribution chain in user story Section 8 and the object property `generatedByAttribution` (Lead → AttributionTouch). This table bridges the referrer identity to the referred contact and tracks conversion status.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Referral entry ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| referral_program_id | varchar(36) | NOT NULL, FK → referral_programs | Which program this referral belongs to |
| referrer_contact_id | varchar(36) | FK → contacts | Contact who made the referral (customer/partner employee) |
| referrer_account_id | varchar(36) | FK → accounts | Account (partner org) that made the referral |
| referred_contact_id | varchar(36) | NOT NULL, FK → contacts | The referred person (new lead) |
| referred_deal_id | varchar(36) | FK → deals | Deal created from this referral (set when deal is created) |
| referral_code | varchar(100) | nullable | Unique referral/affiliate code used |
| referral_source_type | varchar(30) | NOT NULL | customer, partner, employee, affiliate |
| status | varchar(20) | default "pending" | pending, contacted, qualified, converted, expired |
| reward_status | varchar(20) | default "unpaid" | unpaid, eligible, paid, voided |
| reward_amount | decimal(12,2) | nullable | Calculated reward amount for this referral |
| converted_at | timestamp(tz) | nullable | When the referral converted (deal won) |
| expired_at | timestamp(tz) | nullable | When the referral expired (if not converted in time) |
| notes | text | nullable | Additional context about the referral |
| created_at | timestamp(tz) | NOT NULL, default now | When the referral was submitted |

**Indexes**: tenant_id, referral_program_id, referrer_contact_id, referrer_account_id, referred_contact_id, status, referral_code

### 3.3 `attribution_reports` (Tier 5 — Cache)

Pre-computed attribution analytics. Disposable — can be rebuilt from `attribution_touches`, `engagement_events`, `contacts`, and `deals`.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Report row ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| channel_id | varchar(36) | FK → sys_channels | Attribution channel (referral, email, linkedin, etc.) |
| campaign_id | varchar(36) | FK → campaigns | Specific campaign (nullable for channel-level aggregation) |
| period_start | timestamp(tz) | NOT NULL | Report period start |
| period_end | timestamp(tz) | NOT NULL | Report period end |
| total_touches | integer | default 0 | Count of attribution touches |
| first_touch_count | integer | default 0 | Count of first-touch attributions |
| multi_touch_count | integer | default 0 | Count of multi-touch attributions |
| leads_generated | integer | default 0 | Leads created via this channel |
| mqls_generated | integer | default 0 | MQLs from this channel |
| sqls_generated | integer | default 0 | SQLs from this channel |
| deals_created | integer | default 0 | Deals originated from this channel |
| deals_won | integer | default 0 | Won deals from this channel |
| revenue_attributed | decimal(15,2) | nullable | Total revenue attributed to this channel |
| weighted_revenue | decimal(15,2) | nullable | Weight-adjusted revenue attribution |
| conversion_rate | decimal(5,2) | nullable | lead-to-deal conversion rate (%) |
| avg_deal_size | decimal(15,2) | nullable | Average deal size from this channel |
| computed_at | timestamp(tz) | NOT NULL, default now | When this report was computed |

**Indexes**: tenant_id, channel_id, campaign_id, period_start

### 3.4 `cohort_analysis` (Tier 5 — Cache)

Pre-computed cohort-based performance. Disposable — can be rebuilt from transactional data.

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| id | varchar(36) | PK, default uuid | Cohort row ID |
| tenant_id | varchar(36) | NOT NULL, FK → sys_tenants | Tenant isolation |
| cohort_type | varchar(30) | NOT NULL | channel, campaign, referral_program, time_period |
| cohort_key | varchar(200) | NOT NULL | Cohort identifier (e.g., channel code, program name, "2025-Q1") |
| cohort_start | timestamp(tz) | NOT NULL | Cohort period start |
| cohort_size | integer | default 0 | Total contacts in cohort |
| activated_count | integer | default 0 | Contacts who engaged |
| mql_count | integer | default 0 | Contacts who reached MQL |
| sql_count | integer | default 0 | Contacts who reached SQL |
| customer_count | integer | default 0 | Contacts who became customers |
| churned_count | integer | default 0 | Contacts who churned |
| total_revenue | decimal(15,2) | nullable | Total revenue from cohort |
| avg_time_to_mql_days | decimal(8,2) | nullable | Average days from creation to MQL |
| avg_time_to_close_days | decimal(8,2) | nullable | Average days from creation to deal won |
| retention_rate | decimal(5,2) | nullable | % still active/engaged |
| computed_at | timestamp(tz) | NOT NULL, default now | When this cohort was computed |

**Indexes**: tenant_id, cohort_type, cohort_key, cohort_start

---

## 4. Existing Table Modifications

### 4.1 `accounts` Table (line 157 in `shared/schema.ts`)

Add two new columns:

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| is_referral_partner | boolean | default false | Identifies accounts that play the `ReferralPartnerRole` (from OWL Section 5) |
| referral_program_id | varchar(36) | FK → referral_programs, nullable | Links partner accounts to their referral program |

### 4.2 `contacts` Table (line 189 in `shared/schema.ts`)

Add two new columns:

| Column | Drizzle Type | Constraints | Description |
|--------|-------------|-------------|-------------|
| referred_by_contact_id | varchar(36) | FK → contacts (self-ref), nullable | Who referred this contact. Enables referral chain tracking |
| referral_program_id | varchar(36) | FK → referral_programs, nullable | Which referral program this contact came through |

**Note**: The existing `leadSourceChannelId` (FK → sys_channels) and `leadSourceDetail` (varchar 200) columns already handle the channel-level referral tracking. The new columns provide program-level and referrer-level tracking.

---

## 5. New API Endpoints Required

**Auth convention** (matches existing codebase pattern from `server/routes.ts`):
- All protected endpoints use the middleware chain: `isAuthenticated, resolveCrmUser`
- `req.crmUser.tenantId` is used for tenant-safe filtering
- Tenant mismatch returns 403

### 5.1 Referral Programs (CRUD)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/referral-programs` | `isAuthenticated, resolveCrmUser` | Filter by `req.crmUser.tenantId` | List referral programs |
| POST | `/api/referral-programs` | `isAuthenticated, resolveCrmUser` | Auto-inject `tenantId` | Create a referral program |
| GET | `/api/referral-programs/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match, 403 if mismatch | Get program details with stats |
| PATCH | `/api/referral-programs/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match, 403 if mismatch | Update program configuration |

### 5.2 Referral Entries (CRUD + Query)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/referral-entries` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | List referral entries (filterable by `programId`, `referrerContactId`, `status`) |
| POST | `/api/referral-entries` | `isAuthenticated, resolveCrmUser` | Auto-inject tenantId | Create a referral entry (links referrer → referred contact) |
| GET | `/api/referral-entries/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Get referral details |
| PATCH | `/api/referral-entries/:id` | `isAuthenticated, resolveCrmUser` | Verify tenant match | Update referral status/reward |
| GET | `/api/referral-entries/by-contact/:contactId` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | List referrals made by a specific contact |

### 5.3 Attribution Reports (Analytics)

Follows existing analytics route pattern (`/api/analytics/*`).

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/analytics/attribution` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | Get attribution report (filterable by `channelId`, `campaignId`, date range) |
| GET | `/api/analytics/attribution/referral` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | **Referral-specific** attribution report |
| POST | `/api/analytics/attribution/recompute` | `isAuthenticated, resolveCrmUser` | Scope computation to tenantId | Recompute attribution reports |

### 5.4 Cohort Analysis (Analytics)

| Method | Path | Middleware | Tenant Isolation | Description |
|--------|------|-----------|-----------------|-------------|
| GET | `/api/analytics/cohorts` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | Get cohort analysis (filterable by `cohortType`, date range) |
| GET | `/api/analytics/cohorts/referral` | `isAuthenticated, resolveCrmUser` | Filter by tenantId | **Referral-specific** cohort analysis |
| POST | `/api/analytics/cohorts/recompute` | `isAuthenticated, resolveCrmUser` | Scope computation to tenantId | Recompute cohort analysis |

### 5.5 Enhanced Existing Endpoints

| Existing Endpoint | Enhancement | Description |
|-------------------|------------|-------------|
| `GET /api/contacts` (line 263) | Add query param `?leadSourceChannelId=uuid` | Filter contacts by source channel (e.g., referral channel) |
| `GET /api/deals` (line 331) | Add query param `?sourceChannel=referral` | Filter deals where primary contact has `leadSourceChannelId` = referral |

---

## 6. Storage Layer Extensions

New methods to add to `IStorage` interface in `server/storage.ts`:

```
// Referral Programs (all methods enforce tenantId scoping)
createReferralProgram(data): Promise<ReferralProgram>
getReferralProgram(id, tenantId): Promise<ReferralProgram | undefined>
listReferralPrograms(tenantId): Promise<ReferralProgram[]>
updateReferralProgram(id, tenantId, data): Promise<ReferralProgram | undefined>

// Referral Entries (all methods enforce tenantId scoping)
createReferralEntry(data): Promise<ReferralEntry>
getReferralEntry(id, tenantId): Promise<ReferralEntry | undefined>
listReferralEntries(tenantId, filters?: { programId?, referrerContactId?, status? }): Promise<ReferralEntry[]>
listReferralEntriesByContact(contactId, tenantId): Promise<ReferralEntry[]>
updateReferralEntry(id, tenantId, data): Promise<ReferralEntry | undefined>

// Attribution Reports (tenant-scoped cache)
upsertAttributionReport(data): Promise<AttributionReport>
getAttributionReports(tenantId, filters?: { channelId?, campaignId?, periodStart?, periodEnd? }): Promise<AttributionReport[]>
getAttributionReportsByChannel(tenantId, channelId): Promise<AttributionReport[]>

// Cohort Analysis (tenant-scoped cache)
upsertCohortAnalysis(data): Promise<CohortAnalysis>
getCohortAnalysis(tenantId, filters?: { cohortType?, cohortKey? }): Promise<CohortAnalysis[]>
```

---

## 7. Computation & Calculation Logic

### 7.1 Attribution Report Computation (New — `server/cache.ts`)

**Algorithm**: For each tenant, compute attribution metrics per channel and campaign by joining `attribution_touches` → `contacts` → `deals`.

**Steps**:
1. Query all `attribution_touches` for the tenant, grouped by `channelId` and `campaignId`
2. For each group:
   - Count total touches, first_touch, multi_touch
   - Join to `contacts` via `contactId` to get lead counts
   - Join to `contacts.lifecycleStageId` to count MQLs (stage = "mql") and SQLs (stage = "sql")
   - Join to `deals` via `attribution_touches.dealId` to get deal counts and revenue
   - Compute conversion rate: `deals_won / leads_generated × 100`
   - Compute weighted revenue: `Σ(deal.dealValue × touch.attributionWeight)`

**Referral-specific filter**: When `channelId` matches the "referral" channel, the report shows referral-only attribution.

**Storage**: Upserts into `attribution_reports` on (tenant_id, channel_id, campaign_id, period_start).

### 7.2 Cohort Analysis Computation (New — `server/cache.ts`)

**Algorithm**: For each tenant, group contacts by cohort criteria and track lifecycle progression.

**Steps**:
1. Group contacts by `cohort_type`:
   - `channel`: group by `leadSourceChannelId`
   - `campaign`: group by first `campaign_recipients.campaignId`
   - `referral_program`: group by `referralProgramId`
   - `time_period`: group by creation month/quarter
2. For each cohort:
   - Count total contacts (`cohort_size`)
   - Count by lifecycle stage (MQL, SQL, customer, churned)
   - Sum `deals.dealValue` where `deals.primaryContactId` is in the cohort
   - Compute `avg_time_to_mql_days`: average days from `contacts.createdAt` to lifecycle stage = "mql"
   - Compute `avg_time_to_close_days`: average days from `contacts.createdAt` to `deals.actualCloseDate`
   - Compute `retention_rate`: `(cohort_size - churned_count) / cohort_size × 100`

**Storage**: Clears existing cohort rows for tenant, then inserts new rows.

### 7.3 Referral Program ROI Computation

**Algorithm**: For each referral program, compute ROI from `referral_entries` → `deals`.

**Formula**:
```
totalRewardsPaid = Σ(referral_entries.reward_amount) WHERE reward_status = "paid"
totalRevenueGenerated = Σ(deals.dealValue) WHERE deal linked via referral_entries.referred_deal_id
referralROI = (totalRevenueGenerated - totalRewardsPaid) / totalRewardsPaid × 100
conversionRate = converted_referrals / total_referrals × 100
```

### 7.4 Existing Computation Reuse

The following existing computations already work for referral-sourced data without modification:

| Computation | File | How It Handles Referrals |
|-------------|------|-------------------------|
| Lead scoring (`computeLeadScores`) | `server/cache.ts` line 20 | Scores all contacts equally regardless of source. Referral-sourced contacts with engagement events get the same recency-weighted scoring |
| Campaign metrics (`computeCampaignMetrics`) | `server/cache.ts` line 95 | Works for referral campaigns (`campaignType = "referral"`) automatically — counts events by type per campaign |
| Pipeline forecast (`computePipelineForecast`) | `server/cache.ts` line 155 | Includes all deals regardless of source. Referral-sourced deals contribute to weighted forecast automatically |

### 7.5 Competency Questions Answered

| CQ | Question | SQL/Logic Path |
|----|----------|---------------|
| CQ-6 | First-touch to MQL conversion rate by channel? | `attribution_reports WHERE channel_id = [referral_channel_id]` → `mqls_generated / leads_generated × 100` |
| CQ-8 | Campaigns that influenced deals worth over $50k? | `attribution_touches JOIN deals ON deal_id WHERE deals.deal_value > 50000 JOIN campaigns ON campaign_id` |

---

## 8. Referral Attribution Chain (End-to-End Data Flow)

```
Referral Source (partner/customer/employee)
    ↓
referral_entries (create entry with referrer identity + program)
    ↓
contacts (create referred contact with:
    leadSourceChannelId = referral channel ID,
    leadSourceDetail = "Partner: Acme Corp" or "Customer: Jane Doe",
    referredByContactId = referrer's contact ID,
    referralProgramId = program ID)
    ↓
engagement_events (track referral journey touchpoints with channelId = referral)
    ↓
attribution_touches (create first-touch attribution with channelId = referral,
    touchType = "first_touch", attributionWeight = 1.0)
    ↓
cache_lead_scores (compute lead score via computeLeadScores)
    ↓
qualification_slabs (auto-qualify if score ≥ threshold → update lifecycleStageId)
    ↓
deals (create deal when qualified, link via referral_entries.referred_deal_id)
    ↓
attribution_reports (compute referral channel attribution)
    ↓
cohort_analysis (compute referral cohort performance)
    ↓
referral_entries (update status = "converted", reward_status = "eligible")
    ↓
referral_programs (increment converted_referrals count)
    ↓
audit_log (log all operations)
```

---

## 9. Status Models

### 9.1 Lead Lifecycle (Already Exists)

`sys_lifecycle_stages` seeded with 9 stages (line 87 in schema.ts):

`anonymous → subscriber → lead → mql → sql → opportunity → customer → evangelist → recycled`

Referral-sourced leads enter at **lead** or **subscriber** and progress through MQL (score ≥ 50) → SQL (discovery call + sales rep assigned) → Opportunity → Customer. Converted customers may become **evangelists** who generate further referrals (virtuous cycle).

### 9.2 Account Status (Already Exists)

`accounts.accountStatus`: `prospect → active → at_risk → churned` (line 169 in schema.ts)

PartnerAccounts identified by `is_referral_partner = true`. Partner status is orthogonal to account status — a partner can be an active customer AND a referral partner simultaneously.

### 9.3 Campaign Status (Already Exists)

`campaigns.status`: `draft → scheduled → active → paused → completed` (line 385 in schema.ts)

Referral campaigns use `campaignType = "referral"` (already a valid CHECK value in the schema).

### 9.4 Referral Entry Status (New)

```
pending → contacted → qualified → converted
                                → expired
```

| Status | Description |
|--------|-------------|
| pending | Referral submitted, not yet acted on |
| contacted | Referred contact has been reached out to |
| qualified | Referred contact qualified as MQL/SQL |
| converted | Deal won — referral attribution confirmed |
| expired | Referral window expired without conversion |

### 9.5 Reward Status (New)

```
unpaid → eligible → paid
                  → voided
```

| Status | Description |
|--------|-------------|
| unpaid | Referral exists but not yet eligible for reward |
| eligible | Conversion confirmed, reward pending payout |
| paid | Reward has been paid to the referrer |
| voided | Reward voided (e.g., deal lost after initial conversion) |

---

## 10. OWL Ontology Extensions

### 10.1 New OWL Classes

| CRM Table | OWL Class | Namespace | Superclass |
|-----------|-----------|-----------|------------|
| referral_programs | crm:ReferralProgram | crm: | crm:EventEntity |
| referral_entries | crm:ReferralEntry | crm: | crm:Engagement |
| attribution_reports | (no OWL class) | — | Cache-only, not ontology-relevant |
| cohort_analysis | (no OWL class) | — | Cache-only, not ontology-relevant |

### 10.2 New Object Properties

| Property | Domain → Range | SQL FK | Purpose |
|----------|---------------|--------|---------|
| crm:hasReferralProgram | crm:Brand → crm:ReferralProgram | referral_programs.brand_id → sys_brands.id | Links brand to its referral programs |
| crm:referredBy | crm:Person → crm:Person | contacts.referred_by_contact_id → contacts.id | Links referred contact to referrer |
| crm:hasReferralEntry | crm:Person → crm:ReferralEntry | referral_entries.referred_contact_id → contacts.id | Links contact to their referral entry |
| crm:isReferralPartner | crm:Organization → xsd:boolean | accounts.is_referral_partner | Identifies partner accounts |
| crm:generatedByReferral | crm:Deal → crm:ReferralEntry | referral_entries.referred_deal_id → deals.id | Links deal to originating referral |

### 10.3 New Data Properties

| Property | Domain | XSD Type | SQL Column |
|----------|--------|----------|------------|
| crm:programName | crm:ReferralProgram | xsd:string | referral_programs.program_name |
| crm:programType | crm:ReferralProgram | xsd:string | referral_programs.program_type |
| crm:rewardType | crm:ReferralProgram | xsd:string | referral_programs.reward_type |
| crm:rewardValue | crm:ReferralProgram | xsd:decimal | referral_programs.reward_value |
| crm:totalReferrals | crm:ReferralProgram | xsd:integer | referral_programs.total_referrals |
| crm:convertedReferrals | crm:ReferralProgram | xsd:integer | referral_programs.converted_referrals |
| crm:referralCode | crm:ReferralEntry | xsd:string | referral_entries.referral_code |
| crm:referralSourceType | crm:ReferralEntry | xsd:string | referral_entries.referral_source_type |
| crm:referralStatus | crm:ReferralEntry | xsd:string | referral_entries.status |
| crm:rewardStatus | crm:ReferralEntry | xsd:string | referral_entries.reward_status |

### 10.4 Logical Definitions

**ActiveReferralProgram**:
```
EquivalentClasses(
  ActiveReferralProgram,
  ReferralProgram AND (isActive value true) AND (programEndDate SOME xsd:date[> NOW])
)
```

**MQL (Marketing Qualified Lead)**:
```
EquivalentClasses(
  MQL,
  Lead AND (hasLeadScore SOME xsd:integer[>= 50])
       AND (hasLifecycleStage value MQLStage)
       AND (hasEngagementEvent MIN 1 EmailClick)
)
```

Maps to existing codebase: `cache_lead_scores.totalScore >= 50` + `contacts.lifecycleStageId` = MQL stage ID + at least one `engagement_events` row with `eventTypeId` = email_click.

**SQL (Sales Qualified Lead)**:
```
EquivalentClasses(
  SQL,
  MQL AND (hasActivity SOME DiscoveryCall) AND (routedTo SOME SalesRep)
)
```

Maps to: `activities` with `activityType = "discovery_call"` + `contacts.assignedRepId` IS NOT NULL.

**ConsentCompliant**:
```
EquivalentClasses(
  ConsentCompliant,
  Contact AND (hasConsent SOME (ConsentRecord AND (consentGiven value true) AND (consentExpiry SOME xsd:dateTime[> NOW])))
)
```

Maps to: `consent_records.consentStatus = "opted_in"` AND `consent_records.consentExpiresAt > NOW()`.

### 10.5 OWL Keys

| Key | Constraint | Purpose |
|-----|-----------|---------|
| `HasKey(Account, accountDomain)` | Account uniquely identified by domain | PartnerAccount identity resolution — ensures referral partners are correctly deduplicated |
| `HasKey(ReferralEntry, referralCode, belongsToTenant)` | Referral code unique within tenant | Prevents duplicate referral submissions |

### 10.6 Disjointness

Referral channel is already disjoint from other channels via the `sys_channels` table design — each channel has a unique `channelCode`. No explicit OWL disjointness needed beyond the existing `DisjointClasses(EmailChannel, LinkedInChannel, WhatsAppChannel, SMSChannel)` pattern.

---

## 11. Implementation Checklist

Based on the gap analysis. Each phase follows the agent orchestration rules from `tasks/agent.md`:
- **Plan First** (Section 1): Write plan to `tasks/todo.md` with checkable items before starting
- **Simplicity First** (Core Principles): Make every change as simple as possible, impact minimal code
- **Minimal Impact** (Core Principles): Changes should only touch what is necessary
- **Verification Before Done** (Section 4): Never mark a task complete without proving it works
- **Track Progress** (Task Management): Mark items complete as you go

### Phase 1 — Seed Data & Schema Changes
**Plan**: Add "referral" channel + event type to seed data, add new columns to existing tables, add 4 new table definitions.

- [ ] Add `channelCode: "referral"` to `sys_channels` seed data
- [ ] Add `eventCode: "referral_signup"` to `sys_event_types` seed data
- [ ] Add `is_referral_partner` and `referral_program_id` columns to `accounts` table in `shared/schema.ts`
- [ ] Add `referred_by_contact_id` and `referral_program_id` columns to `contacts` table in `shared/schema.ts`
- [ ] Add `referral_programs` table definition to `shared/schema.ts` (with insert schema + types)
- [ ] Add `referral_entries` table definition to `shared/schema.ts` (with insert schema + types)
- [ ] Add `attribution_reports` table definition to `shared/schema.ts` (with insert schema + types)
- [ ] Add `cohort_analysis` table definition to `shared/schema.ts` (with insert schema + types)
- [ ] Run `npm run db:push` to sync schema
- [ ] **Verify**: Query each new/modified table via SQL to confirm creation

### Phase 2 — Storage Layer
**Plan**: Add storage methods following existing patterns (tenant-scoped, IStorage interface + DatabaseStorage implementation).

- [ ] Add referral program CRUD methods to `IStorage` interface
- [ ] Add referral entry CRUD methods to `IStorage` interface
- [ ] Add attribution report cache methods to `IStorage` interface
- [ ] Add cohort analysis cache methods to `IStorage` interface
- [ ] Implement all new `DatabaseStorage` methods
- [ ] **Verify**: Unit test each storage method

### Phase 3 — API Routes
**Plan**: Follow existing route patterns (Zod validation, `isAuthenticated, resolveCrmUser` middleware, tenant-safe filtering).

- [ ] Add referral program CRUD endpoints to `server/routes.ts`
- [ ] Add referral entry CRUD endpoints to `server/routes.ts`
- [ ] Add attribution report analytics endpoints to `server/routes.ts`
- [ ] Add cohort analysis analytics endpoints to `server/routes.ts`
- [ ] Enhance `GET /api/contacts` with `?leadSourceChannelId` filter
- [ ] Enhance `GET /api/deals` with `?sourceChannel` filter
- [ ] **Verify**: Test each endpoint to confirm 200/201/401/403 responses

### Phase 4 — Computation Logic
**Plan**: Implement new cache computations in `server/cache.ts`. Each function independently testable.

- [ ] Implement `computeAttributionReports(tenantId)` in `server/cache.ts`
- [ ] Implement `computeCohortAnalysis(tenantId)` in `server/cache.ts`
- [ ] Add referral program ROI computation (can be inline in route or separate function)
- [ ] Wire new computations into `POST /api/analytics/recompute` endpoint
- [ ] **Verify**: Compute with test data and verify output accuracy

### Phase 5 — Integration & Audit
- [ ] Create audit trail entries for referral program operations
- [ ] Create audit trail entries for referral entry status changes
- [ ] Wire referral conversion to automatically update `referral_entries` status and `referral_programs` counts
- [ ] **Verify**: Confirm end-to-end referral flow from creation to conversion

### Post-Implementation
- [ ] Update `tasks/user-stories.md` with new tables, APIs, and computation logic
- [ ] Update `API_DOCS.md` with new endpoints
- [ ] Update `replit.md` with updated table counts (43 → 47)
- [ ] Document results in `tasks/todo.md` review section
- [ ] Capture lessons learned in `tasks/lessons.md`

---

## 12. File Impact Summary

| File | Change Type | What Changes |
|------|------------|--------------|
| `shared/schema.ts` | **MODIFY** | Add 4 new table definitions + 4 new columns on existing tables + insert schemas + types |
| `server/storage.ts` | **MODIFY** | Add ~12 new storage methods to IStorage + DatabaseStorage |
| `server/routes.ts` | **MODIFY** | Add ~12 new API endpoints + enhance 2 existing endpoints |
| `server/cache.ts` | **MODIFY** | Add attribution report + cohort analysis computation functions |
| `tasks/user-stories.md` | **UPDATE** | Add new tables to master reference, update table counts |
| `API_DOCS.md` | **UPDATE** | Document new endpoints |
| `replit.md` | **UPDATE** | Update table counts and architecture notes |

---

## 13. Cross-Reference Index

### Tables Referenced in This User Story → Codebase Location

All line numbers verified against `shared/schema.ts`, `server/routes.ts`, and `server/storage.ts` as of the current codebase state.

| Table | schema.ts Line | Storage Methods (Interface Lines) | Route Lines | Tier | Status |
|-------|---------------|-----------------------------------|-------------|------|--------|
| contacts | 189 | 58-62 | 263, 287, 300, 313 | 2 | EXISTS (add 2 columns) |
| accounts | 157 | 51-54 | 204, 219, 232, 245 | 2 | EXISTS (add 2 columns) |
| deals | 226 | 66-70 | 331, 350, 363, 376 | 2 | EXISTS |
| engagement_events | 312 | 79-80 | 439, 450 | 2 | EXISTS |
| attribution_touches | 643 | — (no CRUD yet) | — | 3 | EXISTS (no API) |
| campaigns | 378 | — | 498, 508, 521, 534 | 3 | EXISTS |
| campaign_steps | 399 | — | 553, 567, 585, 600 | 3 | EXISTS |
| campaign_recipients | 415 | — | 618, 632, 650 | 3 | EXISTS |
| sys_channels | 68 | 34 | 142 | 1 | EXISTS (add "referral" seed) |
| sys_lifecycle_stages | 87 | 36 | 147 | 1 | EXISTS |
| sys_event_types | 108 | 40 | 157 | 1 | EXISTS (add "referral_signup" seed) |
| sys_deal_stages | 97 | 38 | 152 | 1 | EXISTS |
| sys_brands | 44 | 32 | — | 1 | EXISTS |
| tenant_segments | 429 | — | 791, 801 | 3 | EXISTS |
| tenant_personas | 444 | — | — | 3 | EXISTS |
| tenant_pmf_matrix | 457 | — | — | 3 | EXISTS |
| content_assets | 511 | 112-115 | 845, 855, 868, 881 | 3 | EXISTS |
| consent_records | 290 | — | 467, 481 | 2 | EXISTS |
| qualification_slabs | 708 | — | — | 3 | EXISTS |
| agent_workflows | 660 | — | — | 3 | EXISTS (no API) |
| agent_actions | 685 | — | — | 3 | EXISTS (no API) |
| customer_health | 602 | — | — | 3 | EXISTS (no API) |
| cache_lead_scores | 913 | 146 | 983 | 5 | EXISTS |
| cache_campaign_metrics | 927 | 147 | 993 | 5 | EXISTS |
| cache_pipeline_forecast | 949 | — | 1008 | 5 | EXISTS |
| audit_log | 849 | 142 | 956, 967 | 4 | EXISTS |
| referral_programs | — | — | — | 3 | **NEW** |
| referral_entries | — | — | — | 3 | **NEW** |
| attribution_reports | — | — | — | 5 | **NEW** |
| cohort_analysis | — | — | — | 5 | **NEW** |
