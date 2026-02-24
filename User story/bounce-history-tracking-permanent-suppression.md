# User Story: Email Validation API Bounce History Tracked Per Contact — Permanent Suppression

> **Cross-referenced against**: `tasks/agent.md` (agent orchestration rules), `tasks/user-stories.md` (master codebase reference)
>
> This document maps every element of the user story to the existing codebase — what exists, what's new, what needs to change — covering tables, schemas, APIs, calculations, ontology, and implementation sequence.

---

## 1. User Story Summary

**Title**: As a user, I want Email Validation API bounce history tracked per contact so that persistently undeliverable addresses are permanently suppressed

**Module**: Deliverability
**Initiative**: Marketing Automation
**Funnel Stage**: Top
**Criticality**: Core
**Intelligence Level**: Simple/Cron/Rules-Based
**Status**: OWL map generated

**Core Behavior**:
- Track Email Validation API validation failures and Email Delivery API hard bounces in a unified CRM database `bounce_history` table
- The Workflow Engine automatically moves contacts with 2+ hard bounces to permanent `suppression_lists`
- Surface bounce patterns in CRM dashboard audit logs (`audit_logs_user_facing`)
- Provide configurable hard bounce suppression thresholds

**User Functions**:
- Review bounce history by contact
- Configure hard bounce suppression thresholds
- Monitor bounce trend alerts
- Approve suppression removals for corrections

**Dependency on Prior User Stories**:
- **Email Validation API Validation for New Contacts** (`email-validation-api-contact-blocking.md`): Defines `suppression_lists`, `validation_results`, and `workflow_execution_logs` tables. This story assumes those tables exist and extends the suppression workflow with bounce-driven automatic suppression.

---

## 2. Codebase Gap Analysis

### 2.1 What Already Exists (Reuse These)

The following tables, APIs, and logic from the current codebase directly support this user story. All references verified against `shared/schema.ts` and `tasks/user-stories.md`.

#### Existing Tables in `shared/schema.ts`

| Existing Table | Schema Line | Columns Relevant to This Story | How It's Used |
|---------------|-------------|-------------------------------|---------------|
| **contacts** | 189 | `email` (varchar 320, NOT NULL, identity key), `emailVerified` (boolean, default false, line 199), `emailVerifiedAt` (timestamp, line 200), `leadScore` (integer, default 0, line 204), `lifecycleStageId` (FK → sys_lifecycle_stages, line 203), `lastContactedAt` (timestamp, line 208), `tenantId` (FK → sys_tenants, line 191), `createdAt` (line 212), `updatedAt` (line 213) | **Core entity** — bounce events are recorded per contact. `emailVerified` set to `false` on hard bounce. `leadScore` impacted by bounce-related score penalty. Contact at any lifecycle stage can be suppressed |
| **engagement_events** | 312 | `contactId` (FK → contacts, line 315), `eventTypeId` (FK → sys_event_types, line 317), `campaignId` (varchar, line 318), `campaignStepId` (varchar, line 319), `channelId` (FK → sys_channels), `metadataJson` (jsonb), `scorePoints` (integer), `occurredAt` (timestamp) | **Bounce event source** — `email_bounce` event type records generate bounce_history entries. `metadataJson` carries bounce classification (hard/soft), provider response code, and bounce reason |
| **sys_event_types** | 108 | `eventCode` (varchar 40, unique, line 110), `displayName` (varchar 100, line 111), `defaultScorePoints` (integer, line 112) | **Reference data** — `email_bounce` event code (already seeded) with `defaultScorePoints` used for negative lead score impact |
| **sys_channels** | 68 | `channelCode` (varchar 30, unique, line 70), `displayName` (varchar 100, line 71) | **Email channel reference** — bounce events filtered by email channel for this story |
| **campaigns** | 378 | `campaignName`, `campaignType`, `status`, `segmentId`, `tenantId` | Campaign enrollment gating — bounced/suppressed contacts must be blocked from future campaign enrollment |
| **campaign_recipients** | 415 | `campaignId`, `contactId`, `status`, `enrolledAt` | Enrollment table — suppressed contacts must never appear here. Unique constraint on `(campaignId, contactId)` at line 425 |
| **consent_records** | 290 | `contactId` (FK → contacts, line 293), `channelId` (FK → sys_channels, line 294), `consentStatus` (varchar 20, line 296), `consentGivenAt` (timestamp, line 297), `consentExpiresAt` (timestamp, line 298), `jurisdictionId` (FK → sys_compliance_jurisdictions, line 295) | **Suppression removal gate** — ConsentCompliant check required before any suppression removal approval. Contact must have `consentStatus = 'opted_in'` with `consentExpiresAt > NOW` |
| **sys_compliance_jurisdictions** | 77 | `code` (varchar 30, unique, line 79), `displayName` (varchar 200, line 80), `rulesJson` (jsonb, line 81) | **Jurisdiction rules** — determines which compliance regulations apply to suppression/consent handling (e.g., GDPR_EU requires explicit consent before removal) |
| **audit_log** | 849 | `tenantId` (line 851), `userId` (FK → auth_users, line 852), `action` (varchar 50, line 853), `entityType` (varchar 50, line 854), `entityId` (varchar 36, line 855), `changesJson` (jsonb, line 856), `createdAt` (line 859) | **System audit trail** — all suppression actions, threshold changes, and removal approvals are logged here. This is the internal compliance log; `audit_logs_user_facing` (new) is the dashboard-visible version |
| **agent_workflows** | 660 | `agentName` (varchar 200, line 663), `agentType` (varchar 40, line 664), `triggerType` (varchar 20, line 667), `triggerConfigJson` (jsonb, line 668), `operatesOnEntities` (varchar 500, line 671), `isActive` (boolean, line 676) | **Workflow Engine entity** — the "Bounce Suppression Workflow Agent" is registered here. `triggerType = 'event_driven'`, `operatesOnEntities = 'Contact, SuppressionList, BounceHistory, AuditEntry'` |
| **agent_actions** | 685 | `workflowId` (FK → agent_workflows, line 688), `actionType` (varchar 30, line 690), `targetEntityType` (varchar 40, line 691), `targetEntityId` (varchar 36, line 692), `inputJson` (jsonb, line 693), `outputJson` (jsonb, line 694), `status` (varchar 20, line 695) | **Action log** — each step of the auto-suppression workflow (check bounce count → create suppression entry → update contact → log audit) is recorded as an individual action |
| **cache_lead_scores** | 913 | `contactId` (PK, FK → contacts, line 914), `tenantId` (line 915), `totalScore` (integer, line 916), `scoreBreakdownJson` (jsonb, line 917), `lastComputedAt` (timestamp, line 919) | **Lead score impact** — hard bounces reduce lead score via negative `scorePoints` on the `email_bounce` event type. Recomputation factors in bounce penalty |
| **cache_campaign_metrics** | 927 | `campaignId` (PK, FK → campaigns, line 928), `totalBounces` (integer, default 0, line 936), `lastComputedAt` (line 942) | **Campaign bounce metrics** — `totalBounces` field already exists, aggregated from `engagement_events` where `eventCode = 'email_bounce'` |

#### Existing API Endpoints (from `server/routes.ts`)

| Endpoint | Method | Route Line | Relevance |
|----------|--------|-----------|-----------|
| Create engagement event | POST `/api/engagement-events` | ~450 | **Bounce event ingestion point** — `email_bounce` events enter through this endpoint. Enhanced to trigger bounce_history recording and threshold check |
| Get engagement events | GET `/api/engagement-events` | ~439 | Query existing bounce events by `?contactId=uuid` |
| Create campaign recipient | POST `/api/campaigns/:campaignId/recipients` | ~567 | **Suppression check point** — enhanced to verify contact is not bounce-suppressed before enrollment |
| Get consent records | GET `/api/consent/:contactId` | ~467 | Used during suppression removal approval to verify ConsentCompliant status |
| Create audit log | POST `/api/audit-logs` | routes.ts | Logs suppression actions to internal audit trail |
| Recompute analytics | POST `/api/analytics/recompute` | ~1018 | **Enhanced** — recomputation now factors in bounce-related lead score penalties |
| Get lead scores | GET `/api/analytics/lead-scores` | ~983 | Returns scores that reflect bounce penalties |

#### Existing Storage Methods (from `server/storage.ts`)

| Method | Relevance |
|--------|-----------|
| `createEngagementEvent(data)` | Used to record `email_bounce` engagement events |
| `getEngagementEventsByContact(contactId)` | Query bounce events for a contact |
| `updateContact(id, data)` | Set `emailVerified = false` and `updatedAt` on hard bounce |
| `createAuditLog(data)` | Log suppression/removal actions to internal audit trail |
| `getCampaignRecipients(campaignId)` | Check for suppressed contacts in enrollment |

#### Existing Computation Logic (from `server/cache.ts`)

| Function | Relevance |
|----------|-----------|
| `computeLeadScores(tenantId)` | **Impacted** — `email_bounce` events carry negative `scorePoints`. Lead score already includes bounce events via the standard engagement event scoring pipeline. No change needed for basic scoring; bounce penalty magnitude is controlled by `sys_event_types.defaultScorePoints` for `email_bounce` |
| `computeCampaignMetrics(tenantId)` | **Impacted** — already maps `email_bounce` → `totalBounces`. No change needed; the aggregation pipeline already counts bounce events |

### 2.2 What's New (Build These)

| New Component | Location | Purpose |
|--------------|----------|---------|
| **`bounce_history`** table | Tier 3 — Variable | Primary table — stores all bounce events per contact with bounce type (hard/soft), provider response, bounce count tracking |
| **`sys_compliance_regulations`** table | Tier 1 — System Core | Reference table for jurisdiction-specific suppression and consent rules (e.g., GDPR requires explicit consent for removal, CAN-SPAM allows simpler opt-out) |
| **`sys_provider_behavior_rules`** table | Tier 1 — System Core | Email provider-specific bounce classification rules (e.g., Gmail 550 5.1.1 = hard bounce, Outlook 550 = hard bounce, Yahoo soft bounce threshold) |
| **`audit_logs_user_facing`** table | Tier 3 — Variable | CRM dashboard audit trail — surfaces suppression actions, threshold changes, and removal approvals to users in a clean, filterable format (distinct from internal `audit_log` which includes system-level events) |
| 17 new storage methods | `server/storage.ts` | CRUD for bounce_history (6), audit_logs_user_facing (4), system reference data (4), suppression threshold management (3) — see Section 6.1 |
| 12 new API endpoints | `server/routes.ts` | REST endpoints for bounce_history (5), audit_logs_user_facing (3), compliance regulations (1), provider behavior rules (1), suppression removal workflow (2) |
| 3 enhanced existing endpoints | `server/routes.ts` | `POST /api/engagement-events` (bounce detection trigger), `POST /api/campaigns/:campaignId/recipients` (bounce suppression check), `POST /api/analytics/recompute` (bounce penalty in lead scoring) |
| Bounce suppression workflow logic | `server/routes.ts` | Detection of hard bounce events → bounce count evaluation → automatic suppression via threshold rule |

**Tables from Prior User Stories (Not Yet in Codebase)**:
These tables are defined in `email-validation-api-contact-blocking.md` and are prerequisites for this story:

| Table | Defined In | Role in This Story |
|-------|-----------|-------------------|
| `suppression_lists` | email-validation-api-contact-blocking.md | **Target table** — contacts with 2+ hard bounces are added here with `reason = 'bounced'`, `scope = 'global'` |
| `validation_results` | email-validation-api-contact-blocking.md | Cross-referenced — Email Validation API results stored here provide context for whether a bounce was expected (invalid email that slipped through validation) |
| `workflow_execution_logs` | email-validation-api-contact-blocking.md | Logs every execution of the Bounce Suppression Workflow Agent |

### 2.3 Seed Data Requirements

#### Tier 1 Seed Data (Platform-Level, Idempotent)

**`sys_compliance_regulations`** (4 rows):

| code | displayName | jurisdictionId (FK) | suppressionRules (jsonb) |
|------|-------------|--------------------|-----------------------|
| `gdpr_suppression` | GDPR Suppression Rules | → GDPR_EU jurisdiction | `{ "removalRequiresConsent": true, "retentionDays": 730, "rightToErasure": true, "requiresExplicitOptIn": true }` |
| `can_spam_suppression` | CAN-SPAM Suppression Rules | → CAN_SPAM jurisdiction | `{ "removalRequiresConsent": false, "retentionDays": null, "honorUnsubscribeWithin": 10, "requiresExplicitOptIn": false }` |
| `casl_suppression` | CASL Suppression Rules | → CASL jurisdiction | `{ "removalRequiresConsent": true, "retentionDays": 1095, "impliedConsentExpiry": 730, "requiresExplicitOptIn": true }` |
| `dpdpa_suppression` | DPDPA Suppression Rules | → DPDPA_IN jurisdiction | `{ "removalRequiresConsent": true, "retentionDays": 1095, "dataFiduciary": true, "requiresExplicitOptIn": true }` |

**`sys_provider_behavior_rules`** (5 rows):

| providerName | bounceClassification (jsonb) |
|-------------|---------------------------|
| `gmail` | `{ "hardBounce": ["550 5.1.1", "550 5.2.1"], "softBounce": ["452 4.2.2", "421 4.7.0"], "throttle": ["450 4.2.1"], "retryable": true, "maxRetries": 3 }` |
| `outlook` | `{ "hardBounce": ["550 5.5.0", "550 5.1.10"], "softBounce": ["452 4.5.3", "421 4.7.0"], "throttle": ["450 4.7.1"], "retryable": true, "maxRetries": 2 }` |
| `yahoo` | `{ "hardBounce": ["554 5.7.9", "553 5.3.0"], "softBounce": ["451 4.7.1"], "throttle": ["451 vs"], "retryable": true, "maxRetries": 3 }` |
| `generic_smtp` | `{ "hardBounce": ["550", "551", "552", "553", "554"], "softBounce": ["450", "451", "452"], "throttle": ["421"], "retryable": true, "maxRetries": 3 }` |
| `amazon_ses` | `{ "hardBounce": ["General", "NoEmail", "Suppressed"], "softBounce": ["General", "MailboxFull", "MessageTooLarge"], "throttle": ["ContentRejected"], "retryable": true, "maxRetries": 2 }` |

### 2.4 Tier Impact Summary

| Tier | Current Tables | Tables Added by This Story | New Total |
|------|---------------|---------------------------|-----------|
| Tier 1 — System Core | 8 | +2 (`sys_compliance_regulations`, `sys_provider_behavior_rules`) | 10 |
| Tier 2 — Tenant Core | 6 | 0 (contacts already has `emailVerified` fields) | 6 |
| Tier 3 — Variable | 20 | +2 (`bounce_history`, `audit_logs_user_facing`) | 22 |
| Tier 4 — Auth & Access | 6 | 0 | 6 |
| Tier 5 — Cache | 3 | 0 | 3 |
| **Total** | **43** | **+4** | **47** |

**Note on implementation ordering**: The email-validation-api-contact-blocking story adds 5 tables (suppression_lists, validation_results, workflow_execution_logs, sys_disposable_domains, sys_role_based_patterns). Implementation order matters for the running total:
- **If email-validation story is implemented first** (recommended — it's a prerequisite): 43 + 5 = 48 baseline → then this story adds 4 → **52 total**
- **If counting this story in isolation against current codebase**: 43 + 4 = 47 (but suppression_lists dependency from the prior story must be built first)

---

## 3. New Table Schemas (Mapped to Codebase Conventions)

All schemas follow the established patterns from `shared/schema.ts`:
- UUIDs via `varchar("id", { length: 36 }).primaryKey().default(sql\`gen_random_uuid()\`)`
- Tenant isolation via `tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id)`
- Indexes on `tenant_id` and all FK columns
- `createInsertSchema(...).omit({ id: true, ... })` for insert schemas
- Select types via `typeof table.$inferSelect`
- CHECK constraint values documented in comments (no PostgreSQL enums)

### 3.1 `bounce_history` (Tier 3 — Variable)

**Position**: After `qualification_slabs` (line 708), in the Tier 3 section
**OWL Class**: `crm:EmailBounce` (subclass of `crm:EngagementEvent`)

```typescript
// 3.21 bounce_history — Email bounce events tracked per contact
// Unified table for Email Validation API validation failures and Email Delivery API hard/soft bounces.
// bounce_type CHECK values: hard, soft, complaint, block, undetermined
// bounce_source CHECK values: validation_api, delivery_api, manual, webhook
export const bounceHistory = pgTable("bounce_history", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  contactId: varchar("contact_id", { length: 36 }).notNull().references(() => contacts.id),
  engagementEventId: varchar("engagement_event_id", { length: 36 }).references(() => engagementEvents.id),
  campaignId: varchar("campaign_id", { length: 36 }).references(() => campaigns.id),
  bounceType: varchar("bounce_type", { length: 20 }).notNull(),
  bounceSource: varchar("bounce_source", { length: 20 }).notNull(),
  bounceCode: varchar("bounce_code", { length: 20 }),
  bounceReason: text("bounce_reason"),
  providerName: varchar("provider_name", { length: 50 }),
  providerResponseJson: jsonb("provider_response_json"),
  recipientEmail: varchar("recipient_email", { length: 320 }).notNull(),
  bouncedAt: timestamp("bounced_at", { withTimezone: true }).notNull(),
  isHardBounce: boolean("is_hard_bounce").default(false),
  cumulativeHardBounceCount: integer("cumulative_hard_bounce_count").default(1),
  suppressionTriggered: boolean("suppression_triggered").default(false),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_bounce_history_tenant").on(table.tenantId),
  index("idx_bounce_history_contact").on(table.contactId),
  index("idx_bounce_history_type").on(table.bounceType),
  index("idx_bounce_history_bounced_at").on(table.bouncedAt),
  index("idx_bounce_history_campaign").on(table.campaignId),
  index("idx_bounce_history_is_hard").on(table.isHardBounce),
]);
```

**Column rationale**:
- `engagementEventId` — FK back to the triggering engagement event (for traceability)
- `bounceCode` — SMTP response code (e.g., "550", "452") or validation API result code
- `providerName` — which email provider rejected (gmail, outlook, yahoo, etc.) — cross-referenced against `sys_provider_behavior_rules`
- `providerResponseJson` — full provider response payload for debugging
- `recipientEmail` — denormalized from `contacts.email` at bounce time (email may be corrected later)
- `cumulativeHardBounceCount` — running count of hard bounces for this contact at time of recording (computed on insert)
- `suppressionTriggered` — whether this bounce triggered automatic suppression (true when count crosses threshold)

### 3.2 `sys_compliance_regulations` (Tier 1 — System Core)

**Position**: After `sys_event_types` (line 108), in the Tier 1 section
**OWL Class**: `crm:ComplianceRegulation` (related to `crm:ComplianceJurisdiction`)

```typescript
// 1.9 sys_compliance_regulations — Jurisdiction-specific suppression and consent rules
// Links to sys_compliance_jurisdictions. Defines how suppression/consent is handled per jurisdiction.
// regulation_type CHECK values: suppression, consent, retention, erasure
export const sysComplianceRegulations = pgTable("sys_compliance_regulations", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  code: varchar("code", { length: 50 }).notNull().unique(),
  displayName: varchar("display_name", { length: 200 }).notNull(),
  jurisdictionId: varchar("jurisdiction_id", { length: 36 }).references(() => sysComplianceJurisdictions.id),
  regulationType: varchar("regulation_type", { length: 30 }).notNull(),
  rulesJson: jsonb("rules_json"),
});
```

**Column rationale**:
- `jurisdictionId` — FK to `sys_compliance_jurisdictions` (links regulation to its jurisdiction)
- `regulationType` — categorizes the regulation (suppression rules, consent requirements, data retention, right to erasure)
- `rulesJson` — structured configuration: `{ removalRequiresConsent, retentionDays, rightToErasure, requiresExplicitOptIn, honorUnsubscribeWithin }`

### 3.3 `sys_provider_behavior_rules` (Tier 1 — System Core)

**Position**: After `sys_compliance_regulations`, in the Tier 1 section
**OWL Class**: `crm:ProviderBehaviorRule`

```typescript
// 1.10 sys_provider_behavior_rules — Email provider bounce classification rules
// Defines how different email providers classify bounces (hard vs soft), throttle behavior, and retry logic.
export const sysProviderBehaviorRules = pgTable("sys_provider_behavior_rules", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  providerName: varchar("provider_name", { length: 50 }).notNull().unique(),
  displayName: varchar("display_name", { length: 100 }).notNull(),
  bounceClassificationJson: jsonb("bounce_classification_json"),
  isActive: boolean("is_active").default(true),
});
```

**Column rationale**:
- `providerName` — unique identifier (gmail, outlook, yahoo, amazon_ses, generic_smtp)
- `bounceClassificationJson` — maps SMTP codes to bounce types: `{ hardBounce: ["550 5.1.1"], softBounce: ["452 4.2.2"], throttle: ["450 4.2.1"], retryable: boolean, maxRetries: number }`

### 3.4 `audit_logs_user_facing` (Tier 3 — Variable)

**Position**: After `bounce_history`, in the Tier 3 section
**OWL Class**: `crm:AuditEntry` (specialized for dashboard visibility)

```typescript
// 3.22 audit_logs_user_facing — CRM dashboard audit trail
// User-visible audit events for suppression actions, threshold changes, removal approvals.
// Distinct from audit_log (Tier 4) which includes system-level events not shown to users.
// action_category CHECK values: suppression, removal, threshold_change, bounce_alert, policy_update
// action CHECK values: contact_suppressed, suppression_removal_requested, suppression_removal_approved,
//   suppression_removal_denied, threshold_updated, bounce_trend_alert, policy_updated
export const auditLogsUserFacing = pgTable("audit_logs_user_facing", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  userId: varchar("user_id", { length: 36 }),
  action: varchar("action", { length: 50 }).notNull(),
  actionCategory: varchar("action_category", { length: 30 }).notNull(),
  entityType: varchar("entity_type", { length: 50 }),
  entityId: varchar("entity_id", { length: 36 }),
  contactId: varchar("contact_id", { length: 36 }).references(() => contacts.id),
  description: text("description"),
  oldValue: text("old_value"),
  newValue: text("new_value"),
  metadataJson: jsonb("metadata_json"),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_audit_user_facing_tenant").on(table.tenantId),
  index("idx_audit_user_facing_action").on(table.action),
  index("idx_audit_user_facing_category").on(table.actionCategory),
  index("idx_audit_user_facing_contact").on(table.contactId),
  index("idx_audit_user_facing_created").on(table.createdAt),
]);
```

**Column rationale**:
- `actionCategory` — groups actions for dashboard filtering (suppression, removal, threshold_change, bounce_alert, policy_update)
- `contactId` — direct FK for quick "show all audit events for this contact" queries
- `oldValue` / `newValue` — human-readable before/after (e.g., "active" → "suppressed", "threshold: 2" → "threshold: 3")
- `metadataJson` — additional context: `{ bounceCount, suppressionListId, workflowExecutionId, approverUserId }`
- **Distinct from `audit_log` (Tier 4)**: `audit_log` is the internal compliance log that captures ALL system changes (including schema migrations, API errors, etc.). `audit_logs_user_facing` is curated for the CRM dashboard — only actions users need to see and act on.

### 3.5 Insert Schemas & Types

```typescript
// Bounce History
export const insertBounceHistorySchema = createInsertSchema(bounceHistory).omit({
  id: true, createdAt: true, cumulativeHardBounceCount: true, suppressionTriggered: true,
});
export type InsertBounceHistory = z.infer<typeof insertBounceHistorySchema>;
export type BounceHistory = typeof bounceHistory.$inferSelect;

// Compliance Regulations
export const insertSysComplianceRegulationSchema = createInsertSchema(sysComplianceRegulations).omit({ id: true });
export type InsertSysComplianceRegulation = z.infer<typeof insertSysComplianceRegulationSchema>;
export type SysComplianceRegulation = typeof sysComplianceRegulations.$inferSelect;

// Provider Behavior Rules
export const insertSysProviderBehaviorRuleSchema = createInsertSchema(sysProviderBehaviorRules).omit({ id: true });
export type InsertSysProviderBehaviorRule = z.infer<typeof insertSysProviderBehaviorRuleSchema>;
export type SysProviderBehaviorRule = typeof sysProviderBehaviorRules.$inferSelect;

// Audit Logs User Facing
export const insertAuditLogUserFacingSchema = createInsertSchema(auditLogsUserFacing).omit({ id: true, createdAt: true });
export type InsertAuditLogUserFacing = z.infer<typeof insertAuditLogUserFacingSchema>;
export type AuditLogUserFacing = typeof auditLogsUserFacing.$inferSelect;
```

---

## 4. OWL Ontology Extension

### 4.1 New OWL Classes

| OWL Class | Taxonomy Path | CRM Table | Namespace |
|-----------|--------------|-----------|-----------|
| `crm:EmailBounce` | `owl:Thing > Engagement > EngagementEvent > EmailBounce` | `bounce_history` | crm: |
| `crm:ComplianceRegulation` | `owl:Thing > Compliance > ComplianceRegulation` | `sys_compliance_regulations` | crm: |
| `crm:ProviderBehaviorRule` | `owl:Thing > DataManagement > ProviderBehaviorRule` | `sys_provider_behavior_rules` | crm: |
| `crm:UserFacingAuditEntry` | `owl:Thing > Compliance > AuditEntry > UserFacingAuditEntry` | `audit_logs_user_facing` | crm: |
| `crm:NotificationRule` | `owl:Thing > MarketingAction > NotificationRule` | future: `notification_rules` (not in this story) | crm: |
| `crm:DataQualityRule` | `owl:Thing > DataManagement > DataQualityRule` | stored as configuration in `sys_tenants.settings_json` or `agent_workflows.trigger_config_json` | crm: |

### 4.2 New Object Properties

| Property | Domain → Range | Inverse | SQL FK/Join |
|----------|---------------|---------|------------|
| `hasBounceRecord` | Contact → EmailBounce | `bounceForContact` | `bounce_history.contact_id → contacts.id` |
| `triggeredByEvent` | EmailBounce → EngagementEvent | `generatedBounce` | `bounce_history.engagement_event_id → engagement_events.id` |
| `classifiedByProvider` | EmailBounce → ProviderBehaviorRule | — | `bounce_history.provider_name → sys_provider_behavior_rules.provider_name` |
| `governedByRegulation` | SuppressionEntry → ComplianceRegulation | `regulationAppliesTo` | join via `contacts.tenant_id → sys_tenants.id → jurisdiction lookup` |
| `auditedBy` | owl:Thing → UserFacingAuditEntry | `auditEntryFor` | `audit_logs_user_facing.entity_type + entity_id` |
| `suppressedBy` | Contact → SuppressionList | `suppressionContains` | `suppression_lists.contact_id → contacts.id` (from prior story) |

### 4.3 New Data Properties

#### EmailBounce (bounce_history)

| Property | Type | SQL Column |
|----------|------|-----------|
| `bounceType` | xsd:string | `bounce_history.bounce_type` |
| `bounceSource` | xsd:string | `bounce_history.bounce_source` |
| `bounceCode` | xsd:string | `bounce_history.bounce_code` |
| `bounceReason` | xsd:string | `bounce_history.bounce_reason` |
| `bouncedAt` | xsd:dateTime | `bounce_history.bounced_at` |
| `isHardBounce` | xsd:boolean | `bounce_history.is_hard_bounce` |
| `cumulativeHardBounceCount` | xsd:integer | `bounce_history.cumulative_hard_bounce_count` |
| `suppressionTriggered` | xsd:boolean | `bounce_history.suppression_triggered` |

#### ComplianceRegulation (sys_compliance_regulations)

| Property | Type | SQL Column |
|----------|------|-----------|
| `regulationCode` | xsd:string | `sys_compliance_regulations.code` |
| `regulationType` | xsd:string | `sys_compliance_regulations.regulation_type` |
| `suppressionRules` | xsd:string (JSON) | `sys_compliance_regulations.rules_json` |

#### ProviderBehaviorRule (sys_provider_behavior_rules)

| Property | Type | SQL Column |
|----------|------|-----------|
| `providerName` | xsd:string | `sys_provider_behavior_rules.provider_name` |
| `bounceClassification` | xsd:string (JSON) | `sys_provider_behavior_rules.bounce_classification_json` |
| `isActive` | xsd:boolean | `sys_provider_behavior_rules.is_active` |

### 4.4 Logical Definitions (OWL DL)

#### SuppressedContact

```
SuppressedContact ≡ Contact 
  AND (suppressedBy some SuppressionList) 
  AND (not (suppressedAt some xsd:dateTime[< NOW]))
```

**SQL Equivalent**:
```sql
SELECT c.* FROM contacts c
JOIN suppression_lists sl ON sl.contact_id = c.id
WHERE sl.is_active = true
AND (sl.expires_at IS NULL OR sl.expires_at > NOW());
```

**Interpretation**: A Contact currently linked to at least one active SuppressionList whose suppression has not expired. This is the target state after the Workflow Engine processes 2+ hard bounces.

#### PermanentlyBounceSuppressedContact (New — composite)

```
PermanentlyBounceSuppressedContact ≡ SuppressedContact
  AND (hasBounceRecord some (EmailBounce AND (isHardBounce value true)))
  AND (suppressedBy some (SuppressionList AND (suppressionReason value "bounced")))
  AND (suppressedBy some (SuppressionList AND (suppressionScope value "global")))
```

**SQL Equivalent**:
```sql
SELECT c.* FROM contacts c
JOIN suppression_lists sl ON sl.contact_id = c.id
JOIN bounce_history bh ON bh.contact_id = c.id
WHERE sl.is_active = true
AND sl.reason = 'bounced'
AND sl.scope = 'global'
AND sl.expires_at IS NULL  -- permanent = no expiry
AND bh.is_hard_bounce = true
GROUP BY c.id
HAVING COUNT(DISTINCT CASE WHEN bh.is_hard_bounce = true THEN bh.id END) >= 2;
```

**Interpretation**: A SuppressedContact whose suppression reason is specifically "bounced" (not unsubscribed/complaint), scoped globally (not just one campaign), with no expiry date (permanent), and who has 2+ distinct hard bounce records. This distinguishes permanent bounce suppression from other suppression types.

#### DataQualityCompliant

```
DataQualityCompliant ≡ owl:Thing 
  AND (hasDataQualityRule some (DataQualityRule 
    AND (lastRunResult value "passed") 
    AND (lastRunAt some xsd:dateTime[> NOW - cadenceInterval])))
```

**SQL Equivalent**:
```sql
SELECT c.* FROM contacts c
WHERE c.email_verified = true
AND c.email_verified_at > (NOW() - INTERVAL '90 days')
AND NOT EXISTS (
  SELECT 1 FROM bounce_history bh
  WHERE bh.contact_id = c.id
  AND bh.is_hard_bounce = true
  AND bh.bounced_at > c.email_verified_at
);
```

**Interpretation**: An entity whose data quality rules have all passed within their cadence window. Contacts that have hard bounces since their last verification are NOT DataQualityCompliant.

#### ConsentCompliant

```
ConsentCompliant ≡ Contact 
  AND (hasConsent some (ConsentRecord 
    AND (consentGiven value true) 
    AND (consentExpiry some xsd:dateTime[> NOW])))
```

**SQL Equivalent**:
```sql
SELECT c.* FROM contacts c
JOIN consent_records cr ON cr.contact_id = c.id
WHERE cr.consent_status = 'opted_in'
AND (cr.consent_expires_at IS NULL OR cr.consent_expires_at > NOW());
```

**Interpretation**: A Contact with valid, non-expired consent. Required check before any suppression removal approval. Maps directly to `consent_records.consent_status = 'opted_in'` with `consent_expires_at > NOW()`.

---

## 5. Data Flow & Business Rules

### 5.1 End-to-End Bounce Processing Flow

```
┌─────────────────────────────────────────────────────────────────┐
│ PHASE 1: Bounce Event Ingestion                                 │
│                                                                 │
│ Email Delivery API                                              │
│   → Webhook fires with bounce payload                           │
│   → POST /api/engagement-events                                │
│     { eventTypeId: "email_bounce", contactId, campaignId,       │
│       metadataJson: { bounceType, smtpCode, providerResponse }} │
│                                                                 │
│ OR: Email Validation API                                        │
│   → Validation result = "invalid" or "disposable"               │
│   → POST /api/engagement-events                                │
│     { eventTypeId: "email_bounce", contactId,                   │
│       metadataJson: { bounceType: "hard", source: "validation"}}│
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 2: Bounce Classification & Recording                      │
│                                                                 │
│ 1. Extract bounceType from metadataJson                         │
│ 2. Look up sys_provider_behavior_rules by provider_name         │
│ 3. Classify: is this a hard bounce or soft bounce?              │
│ 4. Query: COUNT(hard bounces) for this contact                  │
│ 5. INSERT into bounce_history with:                             │
│    - isHardBounce = classification result                       │
│    - cumulativeHardBounceCount = previous count + 1 (if hard)   │
│    - bounceCode, bounceReason from provider response            │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 3: Threshold Evaluation                                   │
│                                                                 │
│ IF is_hard_bounce = true:                                       │
│   1. contacts.emailVerified = false                             │
│   2. contacts.emailVerifiedAt = null                            │
│   3. contacts.updatedAt = NOW()                                 │
│                                                                 │
│ IF cumulativeHardBounceCount >= SUPPRESSION_THRESHOLD (default 2):│
│   → Trigger PHASE 4 (Automatic Suppression)                    │
│ ELSE:                                                           │
│   → Log to audit_logs_user_facing (action: "hard_bounce_recorded")│
│   → No suppression action                                       │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 4: Automatic Suppression (Workflow Engine)                │
│                                                                 │
│ 1. Create agent_workflow execution record                       │
│    (workflowName: "Bounce Auto-Suppression",                    │
│     triggerType: "event_driven")                                │
│                                                                 │
│ 2. agent_action: "check_hard_bounce_count"                      │
│    Input: { contactId, threshold: 2 }                           │
│    Output: { count: N, exceeds: true }                          │
│                                                                 │
│ 3. agent_action: "create_suppression_entry"                     │
│    INSERT into suppression_lists:                               │
│    { contactId, reason: "bounced", scope: "global",             │
│      expiresAt: null (permanent), isActive: true }              │
│                                                                 │
│ 4. agent_action: "update_contact_status"                        │
│    contacts.emailVerified = false                               │
│    contacts.updatedAt = NOW()                                   │
│                                                                 │
│ 5. agent_action: "log_audit"                                    │
│    INSERT into audit_logs_user_facing:                          │
│    { action: "contact_suppressed",                              │
│      actionCategory: "suppression",                             │
│      oldValue: "active", newValue: "suppressed",                │
│      metadataJson: { bounceCount, suppressionListId } }         │
│                                                                 │
│ 6. INSERT into audit_log (internal compliance trail)            │
│                                                                 │
│ 7. UPDATE bounce_history:                                       │
│    suppressionTriggered = true (on the triggering bounce)       │
│                                                                 │
│ 8. Log workflow_execution_logs (from prior story)               │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 5: Campaign Enrollment Blocking                           │
│                                                                 │
│ When POST /api/campaigns/:campaignId/recipients is called:      │
│   1. Check: is this contact in suppression_lists?               │
│      - isContactSuppressed(contactId, scope, campaignId)        │
│   2. If suppressed with reason = "bounced":                     │
│      → Return 409 Conflict                                      │
│      → { error: "Contact permanently suppressed due to bounces"}│
│   3. If not suppressed: proceed with enrollment                  │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 6: Suppression Removal (Manual, Approval Required)        │
│                                                                 │
│ 1. User requests removal: POST /api/suppression-removals        │
│    { contactId, reason: "email_corrected", notes: "..." }       │
│                                                                 │
│ 2. System checks ConsentCompliant:                              │
│    - consent_records.consent_status = "opted_in"                │
│    - consent_records.consent_expires_at > NOW() OR IS NULL      │
│                                                                 │
│ 3. System checks ComplianceRegulation:                          │
│    - Look up applicable regulation by jurisdiction              │
│    - If removalRequiresConsent = true, consent MUST be valid    │
│                                                                 │
│ 4. Approval: PATCH /api/suppression-removals/:id/approve        │
│    { approverUserId, approvalNotes }                            │
│                                                                 │
│ 5. On approval:                                                 │
│    - suppression_lists.is_active = false                        │
│    - contacts.emailVerified = false (still unverified until     │
│      re-validation via Email Validation API)                    │
│    - audit_logs_user_facing: "suppression_removal_approved"     │
│    - audit_log: internal compliance record                      │
│                                                                 │
│ 6. Contact must be re-validated via Email Validation API        │
│    before campaign enrollment is re-allowed                     │
└─────────────────────────────────────────────────────────────────┘
```

### 5.2 Bounce Classification Rules

| Bounce Type | Classification Criteria | Action |
|------------|------------------------|--------|
| **Hard Bounce** | SMTP 5xx codes (550, 551, 553, 554), validation result "invalid"/"disposable", provider-specific codes from `sys_provider_behavior_rules` | `isHardBounce = true`, increment count, check threshold, update `emailVerified = false` |
| **Soft Bounce** | SMTP 4xx codes (450, 451, 452), temporary delivery failures, mailbox full | `isHardBounce = false`, record in bounce_history, NO suppression action, NO emailVerified change |
| **Complaint** | Spam complaint/feedback loop from ISP | `bounceType = 'complaint'`, treated as hard bounce for suppression purposes |
| **Block** | IP/domain blacklist rejection | `bounceType = 'block'`, record only, investigate sending reputation |
| **Undetermined** | Cannot classify from provider response | `bounceType = 'undetermined'`, record only, flag for manual review |

### 5.3 Suppression Threshold Configuration

The suppression threshold is configurable per tenant via `sys_tenants.settings_json`:

```json
{
  "bounceSuppressionThreshold": 2,
  "bounceTrendAlertThreshold": 5,
  "bounceTrendAlertWindowDays": 7,
  "autoSuppressionEnabled": true,
  "softBounceRetryLimit": 3,
  "suppressionRemovalRequiresApproval": true
}
```

**Default threshold**: 2 hard bounces → permanent suppression
**Configurable per tenant**: Admin can raise/lower threshold via settings endpoint
**Alert threshold**: When bounce rate across tenant exceeds `bounceTrendAlertThreshold` bounces within `bounceTrendAlertWindowDays`, a bounce trend alert is created in `audit_logs_user_facing`

### 5.4 Policy Enforcement by Bounce Outcome

| Bounce Outcome | Contact Update | Suppression Action | Lead Score Impact | Campaign Impact |
|---------------|---------------|-------------------|------------------|----------------|
| First hard bounce | `emailVerified = false`, `emailVerifiedAt = null` | None (below threshold) | Negative points from `email_bounce` event | Flagged but not blocked |
| Second hard bounce (threshold crossed) | `emailVerified = false` | Auto-suppression: add to `suppression_lists` with `reason = 'bounced'`, `scope = 'global'`, `expiresAt = null` | Negative points from `email_bounce` event | **Blocked** from all future campaign enrollment |
| Soft bounce | No change | None | Minimal negative impact (lower `scorePoints` than hard bounce) | Not blocked, retry allowed |
| Complaint | `emailVerified = false` | Auto-suppression (treated as hard bounce) | Negative points | **Blocked** |
| Suppression removal approved | `emailVerified = false` (needs re-validation) | `suppression_lists.is_active = false` | No change until re-validated | Unblocked only after Email Validation API re-validates as "valid" |

### 5.5 Status Models Referenced

#### ConsentStatus (from `tasks/user-stories.md`)
`NotRequested` → `Pending` → `OptedIn` → `OptedOut` → `Expired`
- Suppression removal requires `OptedIn` status with non-expired consent

#### LeadLifecycleStage (from `tasks/user-stories.md`)
`Anonymous` → `Subscriber` → `Lead` → `MQL` → `SQL` → `Opportunity` → `Customer` → `Evangelist` → `Recycled`
- Contacts at **any** stage can be suppressed via hard bounce — even Customers and Evangelists
- `Recycled` stage may contain previously suppressed contacts that were re-validated

---

## 6. Storage Methods (IStorage Interface)

### 6.1 New Methods

All methods follow the established pattern in `server/storage.ts`. The `IStorage` interface gets extended with these methods, and `DatabaseStorage` implements them.

#### Bounce History Methods (6)

```typescript
createBounceRecord(data: InsertBounceHistory): Promise<BounceHistory>;
getBounceRecord(id: string): Promise<BounceHistory | undefined>;
getBouncesByContact(contactId: string): Promise<BounceHistory[]>;
getBouncesByTenant(tenantId: string, filters?: { bounceType?: string; isHardBounce?: boolean; startDate?: Date; endDate?: Date; limit?: number }): Promise<BounceHistory[]>;
getHardBounceCount(contactId: string): Promise<number>;
getBounceSummaryByContact(contactId: string): Promise<{ totalBounces: number; hardBounces: number; softBounces: number; firstBounceAt: Date | null; lastBounceAt: Date | null; isSuppressed: boolean }>;
```

**Implementation notes**:
- `createBounceRecord` — computes `cumulativeHardBounceCount` by querying existing hard bounce count + 1 before insert
- `getHardBounceCount` — `SELECT COUNT(*) FROM bounce_history WHERE contact_id = $1 AND is_hard_bounce = true`
- `getBounceSummaryByContact` — aggregates total/hard/soft counts, first/last bounce timestamps, and cross-checks `suppression_lists` for suppression status

#### Audit Logs User Facing Methods (4)

```typescript
createUserFacingAuditLog(data: InsertAuditLogUserFacing): Promise<AuditLogUserFacing>;
getUserFacingAuditLogs(tenantId: string, filters?: { action?: string; actionCategory?: string; contactId?: string; startDate?: Date; endDate?: Date; limit?: number }): Promise<AuditLogUserFacing[]>;
getUserFacingAuditLogsByContact(contactId: string): Promise<AuditLogUserFacing[]>;
getUserFacingAuditLogsByCategory(tenantId: string, category: string): Promise<AuditLogUserFacing[]>;
```

#### System Reference Data Methods (4)

```typescript
getComplianceRegulations(): Promise<SysComplianceRegulation[]>;
getComplianceRegulationByJurisdiction(jurisdictionId: string): Promise<SysComplianceRegulation[]>;
getProviderBehaviorRules(): Promise<SysProviderBehaviorRule[]>;
getProviderBehaviorRuleByProvider(providerName: string): Promise<SysProviderBehaviorRule | undefined>;
```

#### Suppression Threshold Management Methods (3)

```typescript
getTenantSuppressionConfig(tenantId: string): Promise<{ bounceSuppressionThreshold: number; autoSuppressionEnabled: boolean; softBounceRetryLimit: number; suppressionRemovalRequiresApproval: boolean }>;
updateTenantSuppressionConfig(tenantId: string, config: Partial<{ bounceSuppressionThreshold: number; autoSuppressionEnabled: boolean; softBounceRetryLimit: number; suppressionRemovalRequiresApproval: boolean }>): Promise<void>;
evaluateBounceThreshold(contactId: string, tenantId: string): Promise<{ hardBounceCount: number; threshold: number; exceedsThreshold: boolean; shouldSuppress: boolean }>;
```

**Implementation notes**:
- `getTenantSuppressionConfig` — reads from `sys_tenants.settings_json`, falls back to defaults if not configured
- `updateTenantSuppressionConfig` — merges into existing `settings_json` (JSONB merge, not replace)
- `evaluateBounceThreshold` — combines `getHardBounceCount` with `getTenantSuppressionConfig` to determine if suppression should trigger

**Total new storage methods: 17**

### 6.2 Enhanced Existing Methods

| Existing Method | Enhancement |
|----------------|-------------|
| `createEngagementEvent(data)` | After insert, if `eventTypeId` resolves to `email_bounce`, trigger bounce classification and recording pipeline |
| `updateContact(id, data)` | No change needed — already supports setting `emailVerified` and `emailVerifiedAt` |

---

## 7. API Endpoints

### 7.1 New Endpoints (12)

#### Bounce History Endpoints (5)

```
GET  /api/bounce-history
     Query params: ?contactId=uuid&bounceType=hard&startDate=ISO&endDate=ISO&limit=50
     Returns: BounceHistory[]
     Auth: isAuthenticated, resolveCrmUser
     Tenant isolation: filter by req.crmUser.tenantId

POST /api/bounce-history
     Body: InsertBounceHistory (validated via insertBounceHistorySchema)
     Returns: BounceHistory (with computed cumulativeHardBounceCount)
     Auth: isAuthenticated, resolveCrmUser
     Side effects: triggers bounce classification, threshold check, possible auto-suppression

GET  /api/bounce-history/contact/:contactId
     Returns: BounceHistory[] for specific contact
     Auth: isAuthenticated, resolveCrmUser
     Tenant check: verify contact belongs to user's tenant

GET  /api/bounce-history/summary/:contactId
     Returns: { totalBounces, hardBounces, softBounces, firstBounceAt, lastBounceAt, isSuppressed }
     Auth: isAuthenticated, resolveCrmUser

GET  /api/bounce-history/trends
     Query params: ?windowDays=7&limit=20
     Returns: { contactsWithBounces: number, totalBounces: number, hardBounceRate: decimal, topBouncedContacts: [...] }
     Auth: isAuthenticated, resolveCrmUser
```

#### Audit Trail Endpoints (3)

```
GET  /api/audit-trail
     Query params: ?actionCategory=suppression&contactId=uuid&startDate=ISO&endDate=ISO&limit=50
     Returns: AuditLogUserFacing[]
     Auth: isAuthenticated, resolveCrmUser
     Tenant isolation: filter by req.crmUser.tenantId

GET  /api/audit-trail/contact/:contactId
     Returns: AuditLogUserFacing[] for specific contact
     Auth: isAuthenticated, resolveCrmUser

GET  /api/audit-trail/categories
     Returns: distinct actionCategory values with counts
     Auth: isAuthenticated, resolveCrmUser
```

#### Reference Data Endpoints (2)

```
GET  /api/ref/compliance-regulations
     Returns: SysComplianceRegulation[]
     Auth: none (public reference data, same pattern as /api/ref/channels)

GET  /api/ref/provider-behavior-rules
     Returns: SysProviderBehaviorRule[]
     Auth: none (public reference data)
```

#### Suppression Removal Workflow Endpoints (2)

```
POST /api/suppression-removals
     Body: { contactId: string, reason: string, notes?: string }
     Returns: { removalRequestId, status: "pending_approval", consentCheck: { isCompliant, details } }
     Auth: isAuthenticated, resolveCrmUser
     Side effects:
       - Checks ConsentCompliant status
       - Checks applicable ComplianceRegulation
       - Creates audit_logs_user_facing entry (action: "suppression_removal_requested")
       - If suppressionRemovalRequiresApproval = false, auto-approves

PATCH /api/suppression-removals/:id/approve
      Body: { approverUserId: string, approvalNotes?: string }
      Returns: { status: "approved", suppressionDeactivated: true }
      Auth: isAuthenticated, resolveCrmUser
      Side effects:
        - suppression_lists.is_active = false
        - contacts.emailVerified = false (needs re-validation)
        - audit_logs_user_facing entry (action: "suppression_removal_approved")
        - audit_log entry (internal compliance)
```

### 7.2 Enhanced Existing Endpoints (3)

#### POST /api/engagement-events (Enhanced)

**Current behavior** (routes.ts ~450): Creates engagement event, returns created record.

**Enhanced behavior**: After creating the engagement event, check if `eventTypeId` maps to `email_bounce` event code:

```
IF eventType.eventCode === "email_bounce":
  1. Extract bounce metadata from metadataJson
  2. Look up provider behavior rules for classification
  3. Determine isHardBounce
  4. Call storage.createBounceRecord(...)
  5. If isHardBounce:
     a. Update contact: emailVerified = false, emailVerifiedAt = null
     b. Call storage.evaluateBounceThreshold(contactId, tenantId)
     c. If exceedsThreshold AND autoSuppressionEnabled:
        - Execute auto-suppression workflow (Phase 4)
```

#### POST /api/campaigns/:campaignId/recipients (Enhanced)

**Current behavior** (routes.ts ~567): Enrolls contact in campaign.

**Enhanced behavior**: Before enrollment, check bounce suppression:

```
1. Call storage.isContactSuppressed(contactId, 'global')
   (from prior email-validation story)
2. If suppressed AND reason = 'bounced':
   → Return 409: "Contact permanently suppressed due to hard bounces"
3. Also check: contacts.emailVerified must be true for email campaigns
4. If not verified:
   → Return 409: "Contact email not verified — cannot enroll in email campaign"
```

#### POST /api/analytics/recompute (Enhanced)

**Current behavior** (routes.ts ~1018): Recomputes lead scores, campaign metrics, pipeline forecast.

**No code change needed** — bounce events already flow through `engagement_events` with `email_bounce` event type, which carries negative `scorePoints`. The existing `computeLeadScores` function in `server/cache.ts` already processes all engagement events including bounces. The `computeCampaignMetrics` function already maps `email_bounce` → `totalBounces`.

---

## 8. Computation & Calculation Logic

### 8.1 Cumulative Hard Bounce Count (On Insert)

**When**: Every `bounce_history` insert where `isHardBounce = true`

**Algorithm**:
```sql
-- Step 1: Get current hard bounce count
SELECT COUNT(*) as current_count 
FROM bounce_history 
WHERE contact_id = $1 AND is_hard_bounce = true;

-- Step 2: Insert with cumulative count
INSERT INTO bounce_history (..., cumulative_hard_bounce_count, ...)
VALUES (..., current_count + 1, ...);
```

**Why denormalize the count**: Avoids a full COUNT query on every bounce event check. The `cumulativeHardBounceCount` on the latest bounce record gives an instant threshold comparison without scanning all previous records.

### 8.2 Bounce Trend Detection

**When**: Configurable — checked on every hard bounce OR via scheduled job

**Algorithm**:
```sql
SELECT 
  COUNT(*) as bounce_count,
  COUNT(DISTINCT contact_id) as affected_contacts,
  ROUND(COUNT(*) FILTER (WHERE is_hard_bounce = true) * 100.0 / NULLIF(COUNT(*), 0), 2) as hard_bounce_rate
FROM bounce_history
WHERE tenant_id = $1
AND bounced_at > (NOW() - INTERVAL '$2 days');
-- $2 = bounceTrendAlertWindowDays from tenant settings
```

**Alert trigger**: If `bounce_count >= bounceTrendAlertThreshold`:
- Create `audit_logs_user_facing` entry with `action = 'bounce_trend_alert'`, `actionCategory = 'bounce_alert'`
- Include trend data in `metadataJson`: `{ bounceCount, affectedContacts, hardBounceRate, windowDays }`

### 8.3 Lead Score Bounce Penalty (Existing — No Change)

The existing `computeLeadScores` function in `server/cache.ts` already handles bounce penalties:

1. `email_bounce` is a seeded event type in `sys_event_types` (line 108)
2. Its `defaultScorePoints` value determines the penalty magnitude (negative number)
3. The recency weighting algorithm from Section 6.1 of `tasks/user-stories.md` applies:
   - Bounces < 7 days: 2.0x multiplier (higher penalty for recent bounces)
   - Bounces 7-30 days: 1.5x
   - Bounces 30-90 days: 1.0x
   - Bounces > 90 days: 0.5x

**No code change needed** — the existing pipeline handles this correctly.

---

## 9. Implementation Checklist

Following `tasks/agent.md` principles:
- **Plan First** (Section 1): Full gap analysis completed above
- **Verify Plan** (Section 4): Cross-referenced against codebase line numbers
- **Demand Elegance** (Section 5): Reuses existing engagement event pipeline, no duplicate tracking
- **Minimal Impact** (Core Principles): Only 4 new tables, leverages existing audit_log + agent_workflows

### Phase 1: Schema & Types (shared/schema.ts)

- [ ] Add `bounceHistory` table definition after `qualificationSlabs` (line 708)
- [ ] Add `sysComplianceRegulations` table definition after `sysEventTypes` (line 108)
- [ ] Add `sysProviderBehaviorRules` table definition after `sysComplianceRegulations`
- [ ] Add `auditLogsUserFacing` table definition after `bounceHistory`
- [ ] Add insert schemas for all 4 new tables
- [ ] Add TypeScript types (Insert + Select) for all 4 new tables
- [ ] Run `npm run db:push` to sync schema to PostgreSQL

### Phase 2: Storage Methods (server/storage.ts)

- [ ] Add 6 bounce history methods to `IStorage` interface
- [ ] Add 4 audit logs user facing methods to `IStorage` interface
- [ ] Add 4 system reference data methods to `IStorage` interface
- [ ] Add 3 suppression threshold management methods to `IStorage` interface
- [ ] Implement all 17 methods in `DatabaseStorage` class

### Phase 3: Seed Data (server/seed.ts)

- [ ] Add 4 `sys_compliance_regulations` rows (GDPR, CAN-SPAM, CASL, DPDPA)
- [ ] Add 5 `sys_provider_behavior_rules` rows (gmail, outlook, yahoo, generic_smtp, amazon_ses)
- [ ] Verify idempotent upsert pattern (same as existing Tier 1 seed data)

### Phase 4: API Endpoints (server/routes.ts)

- [ ] Add 5 bounce history endpoints
- [ ] Add 3 audit trail endpoints
- [ ] Add 2 reference data endpoints (compliance regulations, provider behavior rules)
- [ ] Add 2 suppression removal workflow endpoints
- [ ] Enhance `POST /api/engagement-events` with bounce detection trigger
- [ ] Enhance `POST /api/campaigns/:campaignId/recipients` with bounce suppression check

### Phase 5: Documentation Updates

- [ ] Update `tasks/user-stories.md` Section 1.2 (tier counts: Tier 1 → 10, Tier 3 → 22, total → 47)
- [ ] Update `tasks/user-stories.md` Section 5 (add new table schemas)
- [ ] Update `tasks/user-stories.md` Section 4 (add new API endpoints)
- [ ] Update `tasks/user-stories.md` Section 8 (add new OWL classes and properties)
- [ ] Update `replit.md` (table counts, API route map)
- [ ] Update `API_DOCS.md` (new endpoints for frontend team)

### Phase 6: Verification

- [ ] All 4 new tables created in PostgreSQL (verify via `execute_sql_tool`)
- [ ] All 17 new storage methods pass TypeScript compilation
- [ ] All 12 new API endpoints return expected responses
- [ ] Bounce → suppression auto-workflow executes correctly for hard bounce count >= 2
- [ ] Campaign enrollment blocked for bounce-suppressed contacts
- [ ] Suppression removal approval flow works with consent check
- [ ] Seed data loaded for compliance regulations and provider behavior rules
- [ ] No TypeScript errors in `shared/schema.ts`, `server/storage.ts`, `server/routes.ts`

---

## 10. File Impact Summary

| File | Changes |
|------|---------|
| `shared/schema.ts` | +4 new tables (bounceHistory, sysComplianceRegulations, sysProviderBehaviorRules, auditLogsUserFacing), +4 insert schemas, +8 types |
| `server/storage.ts` | +17 new methods in IStorage interface, +17 implementations in DatabaseStorage |
| `server/routes.ts` | +12 new endpoints, +3 enhanced existing endpoints |
| `server/seed.ts` | +2 seed data blocks (compliance regulations, provider behavior rules) |
| `tasks/user-stories.md` | Update tier counts, add new tables to Section 5, add API endpoints to Section 4, add OWL classes to Section 8 |
| `replit.md` | Update table counts, add new API routes |
| `API_DOCS.md` | Add bounce history, audit trail, compliance regulations, provider behavior rules, suppression removal endpoints |

---

## 11. Cross-Reference: Competency Questions

These competency questions validate that the implementation correctly serves the user story's requirements. Each question maps to a specific query path through the schema.

| CQ # | Question | Query Path | Expected Answer |
|------|----------|-----------|----------------|
| CQ-1 | How many hard bounces does contact X have? | `bounce_history WHERE contact_id = X AND is_hard_bounce = true → COUNT(*)` | Integer count |
| CQ-2 | Is contact X permanently suppressed due to bounces? | `suppression_lists WHERE contact_id = X AND reason = 'bounced' AND is_active = true AND expires_at IS NULL` | Boolean |
| CQ-3 | When was contact X last bounced? | `bounce_history WHERE contact_id = X ORDER BY bounced_at DESC LIMIT 1` | Timestamp or null |
| CQ-4 | What is the tenant's bounce suppression threshold? | `sys_tenants.settings_json → bounceSuppressionThreshold` | Integer (default: 2) |
| CQ-5 | Which contacts have bounced more than N times in the last 7 days? | `bounce_history WHERE tenant_id = T AND is_hard_bounce = true AND bounced_at > NOW() - 7 days GROUP BY contact_id HAVING COUNT(*) > N` | Contact list |
| CQ-6 | Can this suppression be removed? | `consent_records WHERE contact_id = X AND consent_status = 'opted_in' AND (consent_expires_at IS NULL OR consent_expires_at > NOW())` joined with `sys_compliance_regulations.rules_json.removalRequiresConsent` | Boolean + reason |
| CQ-7 | What is the bounce trend for this tenant? | `bounce_history WHERE tenant_id = T AND bounced_at > NOW() - N days → aggregate counts by day` | Time series data |
| CQ-8 | Which email provider caused the most bounces? | `bounce_history WHERE tenant_id = T GROUP BY provider_name ORDER BY COUNT(*) DESC` | Provider name + count |
| CQ-9 | What suppression actions were taken in the last 30 days? | `audit_logs_user_facing WHERE tenant_id = T AND action_category = 'suppression' AND created_at > NOW() - 30 days` | Audit entry list |
| CQ-10 | Is this contact eligible for campaign enrollment? | `NOT in suppression_lists (active, bounced) AND contacts.email_verified = true AND consent_records.consent_status = 'opted_in'` | Boolean + blocking reasons |

---

## 12. Relationship to Other User Stories

| User Story | Relationship | Shared Tables |
|-----------|-------------|---------------|
| **Email Validation API Validation for New Contacts** | **Prerequisite** — defines `suppression_lists`, `validation_results`, `workflow_execution_logs` tables. Bounce history extends the suppression workflow with bounce-driven auto-suppression. | suppression_lists, validation_results, workflow_execution_logs, contacts |
| **Email Delivery API Message ID Tracking** | **Parallel** — delivery tracking provides the source data for bounce events. Message IDs enable correlation between sends and bounces. | engagement_events, contacts, campaigns |
| **Referral Source Tracking & Attribution** | **Independent** — no direct dependency, but attribution touches may be invalidated if a contact is suppressed due to bounces (attribution credit should not flow to bounced contacts). | contacts, attribution_touches |
| **Vector Store Embedding Refresh** | **Independent** — contact embeddings should reflect suppression status. Suppressed contacts may be excluded from semantic search results. | contacts |

---

## 13. Identity Keys & Constraints

**`HasKey(Contact email)`** — The `email` property is the identity key for Contact (from `tasks/user-stories.md` Section 8.3). All bounce history lookups, suppression matching, and deduplication resolve against this key.

**`bounce_history` uniqueness**: No unique constraint — a contact can have multiple bounce records (that's the point of tracking history). The `cumulativeHardBounceCount` provides a running total.

**`suppression_lists` uniqueness**: From the prior email-validation story, the combination of `(contact_id, reason, scope)` should be effectively unique for active suppressions (enforced in application logic, not as a DB constraint, because a contact could be re-suppressed after removal).

**`audit_logs_user_facing` uniqueness**: No unique constraint — audit logs are append-only.
