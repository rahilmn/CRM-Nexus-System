# User Story: Email Delivery API Transactional Webhooks Ingested in Real-Time — Engagement Events Update Contact Records Immediately

> **Cross-referenced against**: `tasks/agent.md` (agent orchestration rules), `tasks/user-stories.md` (master codebase reference)
>
> This document maps every element of the user story to the existing codebase — what exists, what's new, what needs to change — covering tables, schemas, APIs, calculations, ontology, and implementation sequence.

---

## 1. User Story Summary

**Title**: As a user, I want Email Delivery API transactional webhooks ingested in real-time so that engagement events update contact records immediately

**Module**: Data Integration
**Initiative**: Marketing Automation
**Funnel Stage**: Top
**Criticality**: Core
**Intelligence Level**: Simple/Cron/Rules-Based
**Status**: OWL map generated

**Core Behavior**:
- Email Delivery API (SendGrid, Mailgun, SES) sends webhook events (opens, clicks, bounces, spam complaints, unsubscribes) to a CRM webhook endpoint
- The Workflow Engine (an `IngestionAgent` registered in `agent_workflows`) validates, maps, and resolves webhook payloads in real-time
- Resolved events are written to the `engagement_events` table with internal CRM FKs (contact_id, campaign_id, etc.)
- Downstream updates fire immediately: sequence state transitions, lead score recalculation, suppression list enforcement, notification alerts
- ETL pipeline handles external ID resolution via `etl_token_map`, field mapping via `sys_schema_field_map`, and batch tracking via `etl_ingestion_jobs`

**User Functions**:
- Monitor webhook delivery status
- Review real-time engagement feeds
- Configure webhook retry logic
- Troubleshoot failed webhook ingestion

**Dependencies on Prior User Stories**:
- **Email Delivery API Contact List Sync Conflicts** (`email-delivery-api-contact-list-sync-conflicts.md`): Defines `sys_source_systems`, `sys_schema_field_map`, `platform_configuration`, `etl_unresolved_tokens` (Tier 1), `etl_token_map` (Tier 2), `etl_ingestion_jobs`, `conflict_detection` (Tier 3). This story reuses all ETL infrastructure tables — source system registry, field mapping, token resolution, ingestion job tracking.
- **Email Validation API Validation for New Contacts** (`email-validation-api-contact-blocking.md`): Defines `workflow_execution_logs` (Tier 3). This story reuses `workflow_execution_logs` for ingestion agent audit trail.
- **Bounce History Tracking & Permanent Suppression** (`bounce-history-tracking-permanent-suppression.md`): Defines `suppression_lists`, `suppression_entries`, `bounce_records`, `notification_rules` (Tier 3). This story reuses suppression tables for enforcement during ingestion and notification rules for bounce/spam alerts.

---

## 2. Codebase Gap Analysis

### 2.1 What Already Exists (Reuse These)

The following tables, APIs, and logic from the current codebase directly support this user story. All references verified against `shared/schema.ts` (965 lines), `server/storage.ts` (478 lines), `server/routes.ts` (1039 lines).

#### Existing Tables in `shared/schema.ts`

| Existing Table | Schema Line | Columns Relevant to This Story | How It's Used |
|---------------|-------------|-------------------------------|---------------|
| **engagement_events** | 312 | `id` (PK, line 313), `tenantId` (FK → sys_tenants, line 314), `contactId` (FK → contacts, line 315), `accountId` (FK → accounts, line 316), `eventTypeId` (FK → sys_event_types, NOT NULL, line 317), `campaignId` (varchar 36, line 318), `campaignStepId` (varchar 36, line 319), `channelId` (FK → sys_channels, line 320), `metadataJson` (jsonb, line 321), `scorePoints` (integer, default 0, line 322), `occurredAt` (timestamp, NOT NULL, line 323) | **Primary write target** — receives all webhook-ingested events. Each webhook event (open, click, bounce, etc.) becomes one row here. The `eventTypeId` FK maps to `sys_event_types` (email_open, email_click, email_bounce, etc.). `metadataJson` stores the raw webhook payload. Indexed on `tenant_id`, `contact_id`, `account_id`, `event_type_id`, `occurred_at`, `campaign_id` (lines 325–330) |
| **sys_event_types** | 108 | `eventCode` (varchar 40, unique, line 110), `displayName` (varchar 100, line 111), `defaultScorePoints` (integer, line 112), `category` (varchar 30, line 113) | **Event type reference** — webhook event types are resolved to `sys_event_types` entries. Already seeded with: `email_open` (1 pt), `email_click` (3 pt), `email_reply` (5 pt), `email_bounce` (-2 pt), `page_visit`, `form_submit`, `demo_request`, `webinar_attend`, `content_download`, `social_engage`, `meeting_booked`. The `defaultScorePoints` field drives lead scoring |
| **contacts** | 189 | `id` (PK, line 190), `tenantId` (FK → sys_tenants, line 191), `email` (varchar 320, NOT NULL, line 195), `accountId` (FK → accounts, line 192), `leadScore` (integer, default 0, line 204), `lifecycleStageId` (FK → sys_lifecycle_stages, line 203), `lastContactedAt` (timestamp, line 208) | **Token resolution target** — webhook `recipient_email` resolves to `contacts.id` via email lookup or `etl_token_map`. After ingestion, contact's `leadScore` may be recalculated (via Tier 5 cache) and `lastContactedAt` may be updated |
| **accounts** | 157 | `id` (PK, line 158), `tenantId` (FK → sys_tenants, line 159) | **Linked context** — engagement events reference `accountId` via the contact's linked account. Enables account-level engagement aggregation |
| **sys_tenants** | 28 | `tenantSlug` (line 30), `settingsJson` (jsonb, line 34) | **Tenant isolation** — all webhook events scoped per tenant. `settingsJson` can store webhook configuration (webhook secret, retry policy, enabled event types) |
| **sys_channels** | 68 | `channelCode` (varchar 30, unique, line 70), `displayName` (varchar 100, line 71) | **Channel reference** — webhook events tagged with the email channel (`channelCode = 'email'`). Already seeded |
| **campaigns** | 378 | `id` (PK, line 379), `tenantId` (FK → sys_tenants, line 380), `campaignName` (varchar 300, line 382), `status` (varchar 20, line 385) | **Campaign attribution** — webhook events linked to campaigns via `campaign_id` token resolution. Enables campaign performance tracking |
| **campaign_steps** | 399 | `id` (PK, line 400), `campaignId` (FK → campaigns, line 401), `stepOrder` (integer, line 403), `stepType` (varchar 30, line 404), `triggerEventTypeId` (FK → sys_event_types, line 405) | **Step attribution** — webhook events linked to specific campaign steps via `campaign_step_id`. The `triggerEventTypeId` defines which event type triggers step transitions |
| **campaign_recipients** | 415 | `id` (PK, line 416), `campaignId` (FK → campaigns, line 417), `contactId` (FK → contacts, line 418), `currentStepId` (varchar 36, line 419), `status` (varchar 20, line 420) | **Sequence state** — engagement events (opens, clicks) trigger campaign recipient state updates. The `currentStepId` and `status` fields track progression through campaign steps |
| **consent_records** | 290 | `contactId` (FK → contacts, line 292), `channelId` (FK → sys_channels, line 294), `consentStatus` (varchar 20, line 295) | **Suppression check** — before writing an engagement event, verify the contact hasn't opted out on the email channel. Unsubscribe events update `consent_records.consentStatus → 'opted_out'` |
| **agent_workflows** | 660 | `agentName` (varchar 200, line 663), `agentType` (varchar 40, line 664), `triggerType` (varchar 20, line 667), `triggerConfigJson` (jsonb, line 668), `inputSchemaJson` (jsonb, line 669), `outputSchemaJson` (jsonb, line 670), `operatesOnEntities` (varchar 500, line 671), `llmModel` (varchar 60, line 672), `maxTokenBudget` (integer, line 673), `timeoutSeconds` (integer, default 300, line 674), `retryPolicy` (varchar 20, default 'exponential', line 675), `isActive` (boolean, line 676) | **Ingestion Agent entity** — the "EmailWebhookIngestionAgent" is registered here with `agentType = 'ingestion'`, `triggerType = 'webhook'`, `operatesOnEntities = 'EngagementEvent, SourceTokenMapping, SequenceState'`, `llmModel = NULL` (rules-based, no LLM), `inputSchemaJson` defines expected webhook payload schema |
| **agent_actions** | 685 | `workflowId` (FK → agent_workflows, line 688), `actionName` (varchar 200, line 689), `actionType` (varchar 30, line 690), `targetEntityType` (varchar 40, line 691), `targetEntityId` (varchar 36, line 692), `inputJson` (jsonb, line 693), `outputJson` (jsonb, line 694), `status` (varchar 20, line 695), `startedAt` (timestamp, line 696), `completedAt` (timestamp, line 697), `errorMessage` (text, line 698) | **Action log** — each ingestion step is logged as an agent action: `validate_webhook` → `resolve_tokens` → `upsert_event` → `update_sequence_state` → `check_suppression` → `fire_notifications`. Status flow: `queued → running → completed \| failed \| retrying` |
| **audit_log** | 849 | `tenantId` (line 851), `userId` (line 852), `action` (varchar 100, line 853), `entityType` (varchar 50, line 854), `entityId` (varchar 36, line 855), `beforeJson` (jsonb, line 856), `afterJson` (jsonb, line 857) | **Compliance trail** — all webhook ingestion operations logged with before/after state. Every engagement event creation, suppression action, and sequence state update is audited |
| **cache_lead_scores** | 913 | `contactId` (PK, line 914), `tenantId` (line 915), `totalScore` (integer, line 916), `scoreBreakdownJson` (jsonb, line 917) | **Lead score impact** — after webhook ingestion, lead scores are recomputed for affected contacts. Opens (+1pt), clicks (+3pt), replies (+5pt), bounces (-2pt) flow into the scoring algorithm |
| **cache_campaign_metrics** | 927 | `campaignId` (PK, line 928), `totalOpens` (line 930), `totalClicks` (line 931), `totalReplies` (line 932), `totalBounces` (line 933), `mqlsGenerated` (line 934) | **Campaign metrics impact** — after webhook ingestion, campaign metrics are recomputed. Each webhook event type increments the corresponding metric column |
| **attribution_touches** | 643 | `dealId` (FK → deals, line 646), `contactId` (FK → contacts, line 647), `campaignId` (FK → campaigns, line 648), `channelId` (FK → sys_channels, line 649) | **Attribution** — click/reply engagement events may create attribution touches for revenue attribution analysis |
| **qualification_slabs** | 708 | `slabName` (varchar 100, line 712), `minScore` (integer, line 713), `maxScore` (integer, line 714), `lifecycleStageId` (FK → sys_lifecycle_stages, line 711), `autoPromote` (boolean, line 718) | **Auto-qualification** — after lead score recalculation post-webhook, contacts may cross qualification slab thresholds triggering automatic lifecycle stage promotion |
| **customer_health** | 602 | `accountId` (FK → accounts, line 605), `healthScore` (decimal, line 607), `riskFactorsJson` (jsonb, line 609) | **Health impact** — bounce and spam complaint events at an account level feed into customer health assessment (declining engagement signals → health score decrease) |
| **tenant_email_domains** | 497 | `domainName` (varchar 255, line 500), `isVerified` (boolean, line 501) | **Deliverability context** — bounce/spam complaint events enriched with domain-level deliverability data. High bounce rates from specific domains trigger domain health alerts |

#### Tables From Prior User Stories (Not Yet in Codebase, But Prerequisites)

These tables are defined in earlier user stories and are **prerequisites** for this story's ETL pipeline and suppression enforcement.

| Table | Defined In | Tier | Role in This Story |
|-------|-----------|------|-------------------|
| **sys_source_systems** | `email-delivery-api-contact-list-sync-conflicts.md` | Tier 1 | Registry for Email Delivery API (SendGrid/Mailgun/SES) as a source system with webhook auth method |
| **sys_schema_field_map** | `email-delivery-api-contact-list-sync-conflicts.md` | Tier 1 | Maps webhook payload fields to `engagement_events` columns (event_type → event_type_id, recipient_email → contact_id, etc.) |
| **platform_configuration** | `email-delivery-api-contact-list-sync-conflicts.md` | Tier 1 | Global webhook ingestion settings (retry policies, batch sizes, dead letter queue config) |
| **etl_token_map** | `email-delivery-api-contact-list-sync-conflicts.md` | Tier 2 | **Core resolution table** — maps external tokens (recipient_email → contact_id, message_id → email_send_log_id, external campaign_id → internal campaign_id) |
| **etl_unresolved_tokens** | `email-delivery-api-contact-list-sync-conflicts.md` | Tier 1 | Queue for webhook tokens that couldn't be resolved (unknown emails, unknown message IDs) |
| **etl_ingestion_jobs** | `email-delivery-api-contact-list-sync-conflicts.md` | Tier 3 | Tracks each webhook batch processing run — status, record counts (created, updated, skipped, unresolved), errors |
| **workflow_execution_logs** | `email-validation-api-contact-blocking.md` | Tier 3 | Audit trail for ingestion agent workflow executions |
| **suppression_lists** | `bounce-history-tracking-permanent-suppression.md` | Tier 3 | Named suppression lists (global_unsubscribe, bounce_suppression, spam_complaint_suppression) |
| **suppression_entries** | `bounce-history-tracking-permanent-suppression.md` | Tier 3 | Individual suppressed contacts — checked during ingestion to skip events for suppressed contacts |
| **bounce_records** | `bounce-history-tracking-permanent-suppression.md` | Tier 3 | Detailed bounce history — enriched by bounce webhook events with type (hard/soft) and reason |
| **notification_rules** | `bounce-history-tracking-permanent-suppression.md` | Tier 3 | Alert rules triggered by bounce/spam events (hard_bounce_alert, spam_complaint_alert) |

#### Existing API Endpoints (from `server/routes.ts`)

| Endpoint | Method | Route Line | Relevance |
|----------|--------|-----------|-----------|
| List engagement events | GET `/api/engagement-events` | 439 | Returns engagement events for tenant with optional `?contactId=` filter. Enhanced to support webhook event type filtering and time-range queries |
| Create engagement event | POST `/api/engagement-events` | 450 | Creates a single engagement event. Used by the ingestion agent to write resolved webhook events. Enhanced to support batch insert |
| List contacts | GET `/api/contacts` | — | Lookup contacts by email for token resolution |
| Get contact | GET `/api/contacts/:id` | — | Retrieve contact after token resolution for enrichment |
| Update contact | PATCH `/api/contacts/:id` | — | Update contact `lastContactedAt` after engagement event ingestion |
| Create audit log | POST `/api/audit-logs` | — | Log ingestion operations to internal audit trail |
| Recompute analytics | POST `/api/analytics/recompute` | — | Trigger cache recomputation after webhook events update engagement data |
| Get consent | GET `/api/consent/:contactId` | — | Check suppression status before writing engagement events |
| Upsert consent | POST `/api/consent` | — | Update consent status on unsubscribe webhook events |

#### Existing Storage Methods (from `server/storage.ts`)

| Method | Storage Line | Relevance |
|--------|-------------|-----------|
| `createEngagementEvent(data)` | 272 | Write webhook events to engagement_events table |
| `listEngagementEvents(tenantId, contactId?)` | 276 | Query engagement events — used for real-time feeds and event history |
| `getConsentByContact(contactId)` | 286 | Check consent/suppression status before event write |
| `upsertConsent(data)` | 289 | Update consent on unsubscribe events |
| `createContact(data)` | 212 | May create contacts discovered via webhook (new email addresses) |
| `getContact(id)` | 216 | Retrieve contact after token resolution |
| `listContacts(tenantId)` | 220 | Contact lookup for token resolution |
| `searchContacts(tenantId, query)` | 230 | Search contacts by email — primary token resolution for `recipient_email` |
| `updateContact(id, data)` | 226 | Update `lastContactedAt` after engagement event |
| `listCampaignRecipients(campaignId)` | 320 | Find campaign recipients for sequence state updates |
| `updateCampaignRecipient(id, data)` | 324 | Update campaign recipient status/step after engagement event |
| `createAuditLog(data)` | 451 | Log ingestion operations |
| `listCampaignSteps(campaignId)` | 303 | Find next step for sequence state transition |
| `getCampaign(id)` | 389 | Retrieve campaign for context during ingestion |

### 2.2 What's New (Build These)

This story introduces **3 new tables**: 1 in Tier 3 (Variable) and 2 in Tier 5 (Cache). It also introduces an ingestion pipeline orchestration layer, webhook endpoint, and significant new storage and API infrastructure.

**Note**: Many tables the original user story lists as "new" (`sys_source_systems`, `sys_schema_field_map`, `etl_token_map`, `etl_unresolved_tokens`, `etl_ingestion_jobs`) are already defined as prerequisites in the sync conflicts story. The tables below are **genuinely new** to this story.

| New Component | Tier | Purpose |
|--------------|------|---------|
| **`email_send_log`** table | Tier 3 — Variable | Outbound email send records — each email sent by the CRM generates a row here. Webhook events link back via `message_id` token resolution to `email_send_log.id` |
| **`sequence_state`** table | Tier 3 — Variable | Current state of active sequences per contact. Updated when engagement events indicate opens/clicks/replies, triggering next step evaluation |
| **`cache_token_lookup`** table | Tier 5 — Cache | Hot cache for frequently resolved tokens. Reduces database queries during high-volume webhook processing. Disposable and rebuildable |
| 22 new storage methods | `server/storage.ts` | CRUD for all 3 new tables + webhook ingestion orchestration + agent workflow/action management — see Section 6.1 |
| 15 new API endpoints | `server/routes.ts` | Webhook receiver, ingestion job management, send log tracking, sequence state management, agent workflow operations — see Section 7.1 |
| 3 enhanced existing endpoints | `server/routes.ts` | `GET /api/engagement-events` (time-range + event type filters), `POST /api/engagement-events` (batch insert support), `POST /api/analytics/recompute` (trigger on webhook batch completion) |

### 2.3 Seed Data Requirements

#### Tier 1 Seed Data (Platform-Level, Idempotent)

**`sys_source_systems`** (1–3 rows — email delivery providers):

| sourceSystemCode | displayName | apiBaseUrl | authType | connectionConfigJson | isActive |
|-----------------|-------------|-----------|----------|---------------------|----------|
| `sendgrid` | SendGrid | `https://api.sendgrid.com` | `webhook_secret` | `{ "webhookPath": "/api/webhooks/sendgrid", "signatureHeader": "X-Twilio-Email-Event-Webhook-Signature", "timestampHeader": "X-Twilio-Email-Event-Webhook-Timestamp", "retryMaxAttempts": 3, "retryBackoffMs": 2000, "timeoutMs": 30000 }` | true |
| `mailgun` | Mailgun | `https://api.mailgun.net` | `webhook_secret` | `{ "webhookPath": "/api/webhooks/mailgun", "signatureHeader": "X-Mailgun-Signature", "retryMaxAttempts": 3, "retryBackoffMs": 2000, "timeoutMs": 30000 }` | true |
| `ses` | Amazon SES | `https://email.us-east-1.amazonaws.com` | `webhook_secret` | `{ "webhookPath": "/api/webhooks/ses", "notificationType": "SNS", "retryMaxAttempts": 3 }` | true |

**`sys_schema_field_map`** (10 rows — webhook payload field mappings):

| sourceSystemId (FK) | sourceEntityType | sourceFieldName | targetEntityType | targetFieldName | fieldType | transformRule |
|--------------------|-----------------|-----------------|-----------------|-----------------|-----------|--------------|
| → sendgrid | `webhook_event` | `event` | `engagement_events` | `eventTypeId` | `transform` | `{ "mapping": { "open": "email_open", "click": "email_click", "bounce": "email_bounce", "dropped": "email_bounce", "spamreport": "spam_complaint", "unsubscribe": "email_unsubscribe" }, "lookupTable": "sys_event_types", "lookupField": "event_code" }` |
| → sendgrid | `webhook_event` | `timestamp` | `engagement_events` | `occurredAt` | `transform` | `{ "function": "unix_to_timestamptz" }` |
| → sendgrid | `webhook_event` | `email` | `engagement_events` | `contactId` | `token_ref` | null |
| → sendgrid | `webhook_event` | `sg_message_id` | `engagement_events` | `emailSendLogId` | `token_ref` | null |
| → sendgrid | `webhook_event` | `marketing_campaign_id` | `engagement_events` | `campaignId` | `token_ref` | null |
| → sendgrid | `webhook_event` | `ip` | `engagement_events` | `ipAddress` | `direct` | null |
| → sendgrid | `webhook_event` | `useragent` | `engagement_events` | `userAgent` | `direct` | null |
| → sendgrid | `webhook_event` | `url` | `engagement_events` | `linkUrl` | `direct` | null |
| → sendgrid | `webhook_event` | `type` | `engagement_events` | `bounceType` | `transform` | `{ "mapping": { "bounce": "hard", "blocked": "soft", "dropped": "soft" } }` |
| → sendgrid | `webhook_event` | `reason` | `engagement_events` | `bounceReason` | `direct` | null |

**`platform_configuration`** (3 additional rows — webhook ingestion settings):

| configKey | configValue (jsonb) | category | description |
|-----------|-------------------|----------|-------------|
| `webhook_batch_size` | `100` | `webhook` | Maximum events processed per ingestion batch |
| `webhook_dedup_window_hours` | `24` | `webhook` | Time window for idempotency / duplicate detection |
| `webhook_dead_letter_enabled` | `true` | `webhook` | Whether to queue permanently failed events to dead letter |

**`agent_workflows`** (1 row — IngestionAgent registration):

| agentName | agentType | triggerType | triggerConfigJson | inputSchemaJson | outputSchemaJson | operatesOnEntities | llmModel | maxTokenBudget | timeoutSeconds | retryPolicy | isActive |
|-----------|-----------|-------------|-------------------|----------------|-----------------|-------------------|----------|---------------|----------------|-------------|---------|
| `email_webhook_ingestion_agent` | `ingestion` | `webhook` | `{ "endpoints": ["/api/webhooks/sendgrid", "/api/webhooks/mailgun", "/api/webhooks/ses"], "authMethod": "webhook_secret", "retryMaxAttempts": 3, "deadLetterQueue": true }` | `{ "type": "object", "properties": { "event": {}, "email": {}, "timestamp": {}, "sg_message_id": {} } }` | `{ "type": "object", "properties": { "engagementEventId": {}, "status": {} } }` | `EngagementEvent, SourceTokenMapping, SequenceState` | null | null | 30 | `exponential` | true |

### 2.4 Tier Impact Summary

| Tier | Current Tables | Tables Added by This Story | New Total (Isolation) |
|------|---------------|---------------------------|----------------------|
| Tier 1 — System Core | 8 | 0 | 8 |
| Tier 2 — Tenant Core | 6 | 0 | 6 |
| Tier 3 — Variable | 20 | +2 (`email_send_log`, `sequence_state`) | 22 |
| Tier 4 — Auth & Access | 6 | 0 | 6 |
| Tier 5 — Cache | 3 | +1 (`cache_token_lookup`) | 4 |
| **Total** | **43** | **+3** | **46** |

**Note on cumulative count**: This story depends on ETL tables from the sync conflicts story (+7), email validation story (+5), and bounce-history story (+4). Cumulative total: 43 + 5 + 4 + 7 + 3 = **62 tables** (if all prerequisites are implemented first).

**Note on `engagement_history_view`**: The original user story references an `engagement_history_view`. This is NOT a new table — it's a virtual view (or API aggregation) over `engagement_events` joined with `contacts` and `accounts`. It can be implemented as a SQL VIEW or as a frontend query that joins data from existing API endpoints. No schema change required.

**Note on `campaign_analytics`**: Referenced in the original user story, but this is served by the existing `cache_campaign_metrics` table (line 927) which already tracks opens, clicks, replies, bounces, and MQLs per campaign. No new table needed.

---

## 3. New Table Schemas (Mapped to Codebase Conventions)

All schemas follow the established patterns from `shared/schema.ts`:
- UUIDs via `varchar("id", { length: 36 }).primaryKey().default(sql\`gen_random_uuid()\`)`
- Tenant isolation via `tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id)`
- Indexes on `tenant_id` and all FK columns
- `createInsertSchema(...).omit({ id: true, ... })` for insert schemas
- Select types via `typeof table.$inferSelect`
- CHECK constraint values documented in comments (no PostgreSQL enums)

### 3.1 `email_send_log` (Tier 3 — Variable)

**Position**: After `qualification_slabs` (line 708), in the Tier 3 section (or after prior stories' Tier 3 additions)
**OWL Class**: `crm:EmailSendLog` (subclass of `crm:DataManagement`)

```typescript
// 3.21 email_send_log — Outbound email send records
// Each email sent by the CRM (campaign sends, transactional sends) generates a row here.
// Webhook events link back via message_id token resolution to email_send_log.id.
// send_status CHECK values: queued, sent, delivered, failed
export const emailSendLog = pgTable("email_send_log", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  contactId: varchar("contact_id", { length: 36 }).notNull().references(() => contacts.id),
  accountId: varchar("account_id", { length: 36 }).references(() => accounts.id),
  campaignId: varchar("campaign_id", { length: 36 }).references(() => campaigns.id),
  campaignStepId: varchar("campaign_step_id", { length: 36 }),
  contentAssetId: varchar("content_asset_id", { length: 36 }).references(() => contentAssets.id),
  emailDomainId: varchar("email_domain_id", { length: 36 }),
  fromEmail: varchar("from_email", { length: 320 }).notNull(),
  toEmail: varchar("to_email", { length: 320 }).notNull(),
  subject: varchar("subject", { length: 500 }),
  providerMessageId: varchar("provider_message_id", { length: 255 }),
  sourceSystemId: varchar("source_system_id", { length: 36 }),
  sendStatus: varchar("send_status", { length: 20 }).notNull().default("queued"),
  sentAt: timestamp("sent_at", { withTimezone: true }),
  deliveredAt: timestamp("delivered_at", { withTimezone: true }),
  failedAt: timestamp("failed_at", { withTimezone: true }),
  failureReason: text("failure_reason"),
  metadataJson: jsonb("metadata_json"),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_email_send_log_tenant").on(table.tenantId),
  index("idx_email_send_log_contact").on(table.contactId),
  index("idx_email_send_log_campaign").on(table.campaignId),
  index("idx_email_send_log_provider_msg").on(table.providerMessageId),
  index("idx_email_send_log_status").on(table.sendStatus),
  index("idx_email_send_log_sent").on(table.sentAt),
]);
```

**Column rationale**:
- `providerMessageId` — the email provider's unique message ID (e.g., SendGrid `sg_message_id`). This is the **token resolution key** — webhook events arrive with this ID, and `etl_token_map` resolves it to `email_send_log.id`
- `sourceSystemId` — which provider sent this email (SendGrid, Mailgun, SES)
- `sendStatus` — lifecycle: `queued` → `sent` → `delivered` | `failed`
- `fromEmail` / `toEmail` — sender and recipient addresses for compliance trail
- `contentAssetId` — link to the email template/content used
- `emailDomainId` — sending domain used (links to `tenant_email_domains` for deliverability tracking)
- **No unique constraint on `providerMessageId`** — provider IDs may not be globally unique across tenants; uniqueness is enforced via `etl_token_map`'s composite key

### 3.2 `sequence_state` (Tier 3 — Variable)

**Position**: After `email_send_log`, in the Tier 3 section
**OWL Class**: `crm:SequenceState` (subclass of `crm:CampaignExecution`)

```typescript
// 3.22 sequence_state — Current state of active sequences per contact
// Tracks a contact's position within a campaign step sequence.
// Updated in real-time when webhook engagement events indicate opens/clicks/replies,
// triggering next step evaluation and sequence progression.
// status CHECK values: active, paused, completed, exited, failed
// exit_reason CHECK values: completed, unsubscribed, bounced, spam_complaint, manual, goal_met
export const sequenceState = pgTable("sequence_state", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  contactId: varchar("contact_id", { length: 36 }).notNull().references(() => contacts.id),
  campaignId: varchar("campaign_id", { length: 36 }).notNull().references(() => campaigns.id),
  currentStepId: varchar("current_step_id", { length: 36 }),
  currentStepOrder: integer("current_step_order").default(1),
  status: varchar("status", { length: 20 }).notNull().default("active"),
  exitReason: varchar("exit_reason", { length: 30 }),
  lastEngagementEventId: varchar("last_engagement_event_id", { length: 36 }),
  lastEngagementType: varchar("last_engagement_type", { length: 40 }),
  lastEngagementAt: timestamp("last_engagement_at", { withTimezone: true }),
  nextStepScheduledAt: timestamp("next_step_scheduled_at", { withTimezone: true }),
  totalStepsCompleted: integer("total_steps_completed").default(0),
  totalOpens: integer("total_opens").default(0),
  totalClicks: integer("total_clicks").default(0),
  totalReplies: integer("total_replies").default(0),
  enrolledAt: timestamp("enrolled_at", { withTimezone: true }).defaultNow().notNull(),
  completedAt: timestamp("completed_at", { withTimezone: true }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
  updatedAt: timestamp("updated_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_sequence_state_tenant").on(table.tenantId),
  index("idx_sequence_state_contact").on(table.contactId),
  index("idx_sequence_state_campaign").on(table.campaignId),
  index("idx_sequence_state_status").on(table.status),
  index("idx_sequence_state_next_step").on(table.nextStepScheduledAt),
  uniqueIndex("idx_sequence_state_unique").on(table.contactId, table.campaignId),
]);
```

**Column rationale**:
- `contactId` + `campaignId` — unique constraint ensures one sequence state per contact per campaign
- `currentStepId` / `currentStepOrder` — tracks where the contact is in the campaign step sequence
- `status` — lifecycle: `active` → `paused` | `completed` | `exited` | `failed`
- `exitReason` — why the sequence ended:
  - `completed` — all steps executed
  - `unsubscribed` — contact unsubscribed via webhook event
  - `bounced` — hard bounce on contact's email
  - `spam_complaint` — contact marked email as spam
  - `manual` — user manually removed contact from sequence
  - `goal_met` — contact met campaign goal (e.g., replied, booked meeting)
- `lastEngagementEventId` / `lastEngagementType` / `lastEngagementAt` — tracks the most recent webhook engagement event for this sequence
- `totalOpens` / `totalClicks` / `totalReplies` — aggregated engagement counters for this specific sequence
- `nextStepScheduledAt` — when the next step should fire (enables delay-based step scheduling)

### 3.3 `cache_token_lookup` (Tier 5 — Cache)

**Position**: After `cache_pipeline_forecast` (line 949), in the Tier 5 section
**OWL Class**: Not mapped — this is infrastructure cache (disposable)

```typescript
// 5.4 cache_token_lookup — Hot cache for frequently resolved tokens
// Reduces database load during high-volume webhook processing by caching
// recent token resolutions. Disposable — can be dropped and rebuilt from etl_token_map.
// Cache key format: {tenant_id}:{source_system_code}:{entity_type}:{token}
export const cacheTokenLookup = pgTable("cache_token_lookup", {
  cacheKey: varchar("cache_key", { length: 500 }).primaryKey(),
  internalEntityId: varchar("internal_entity_id", { length: 36 }).notNull(),
  internalEntityType: varchar("internal_entity_type", { length: 40 }).notNull(),
  hitCount: integer("hit_count").default(0),
  lastAccessedAt: timestamp("last_accessed_at", { withTimezone: true }).defaultNow().notNull(),
  expiresAt: timestamp("expires_at", { withTimezone: true }).notNull(),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_cache_token_expires").on(table.expiresAt),
]);
```

**Column rationale**:
- `cacheKey` — composite string: `{tenant_id}:{source_system_code}:{entity_type}:{token}`. Example: `abc123:sendgrid:contact:user@example.com`
- `hitCount` — tracks cache effectiveness for monitoring
- `expiresAt` — TTL-based expiration. Default 24 hours, configurable via `platform_configuration`
- **PK is `cacheKey`** (not UUID) — this is a lookup cache, not an entity table. No `gen_random_uuid()`.
- **No tenantId FK** — tenant isolation is embedded in the cache key composite. This keeps the cache schema minimal for performance.

### 3.4 Engagement Events Table — Column Additions

The existing `engagement_events` table (line 312) needs additional columns for webhook-specific data. These columns extend the existing table without breaking the current schema:

```typescript
// Additional columns for engagement_events (line 312) to support webhook ingestion:
  eventSource: varchar("event_source", { length: 50 }),        // Source system code (sendgrid, mailgun, ses)
  emailSendLogId: varchar("email_send_log_id", { length: 36 }), // FK → email_send_log.id
  ipAddress: varchar("ip_address", { length: 45 }),            // IP of engagement action (opens/clicks)
  userAgent: text("user_agent"),                                // Browser/client user agent
  linkUrl: text("link_url"),                                    // Clicked URL (click events)
  bounceType: varchar("bounce_type", { length: 10 }),          // hard, soft (bounce events)
  bounceReason: text("bounce_reason"),                          // Provider bounce reason
  isProcessed: boolean("is_processed").default(false),          // Whether downstream updates applied
  idempotencyKey: varchar("idempotency_key", { length: 255 }), // Dedup: source_system + message_id + event_type + timestamp
```

**New indexes to add** (after line 330):
```typescript
  index("idx_engagement_source").on(table.eventSource),
  index("idx_engagement_send_log").on(table.emailSendLogId),
  index("idx_engagement_processed").on(table.isProcessed),
  uniqueIndex("idx_engagement_idempotency").on(table.idempotencyKey),
```

**Rationale**: The existing `engagement_events.metadataJson` column (line 321) currently stores arbitrary event data. The new columns extract webhook-specific fields into proper typed columns for efficient querying, filtering, and indexing. The `idempotencyKey` prevents duplicate webhook processing (same event processed twice).

### 3.5 Insert Schemas & Types

```typescript
// Email Send Log
export const insertEmailSendLogSchema = createInsertSchema(emailSendLog).omit({ id: true, createdAt: true, deliveredAt: true, failedAt: true });
export type InsertEmailSendLog = z.infer<typeof insertEmailSendLogSchema>;
export type EmailSendLog = typeof emailSendLog.$inferSelect;

// Sequence State
export const insertSequenceStateSchema = createInsertSchema(sequenceState).omit({ id: true, createdAt: true, updatedAt: true, completedAt: true, enrolledAt: true });
export type InsertSequenceState = z.infer<typeof insertSequenceStateSchema>;
export type SequenceState = typeof sequenceState.$inferSelect;

// Cache Token Lookup (no insert schema — managed by cache layer, not API)
export type CacheTokenLookup = typeof cacheTokenLookup.$inferSelect;
```

---

## 4. OWL Ontology Extension

### 4.1 New OWL Classes

| OWL Class | Taxonomy Path | CRM Table | Namespace |
|-----------|--------------|-----------|-----------|
| `crm:EmailSendLog` | `owl:Thing > DataManagement > EmailSendLog` | `email_send_log` | crm: |
| `crm:SequenceState` | `owl:Thing > CampaignExecution > SequenceState` | `sequence_state` | crm: |
| `crm:IngestionAgent` | `owl:Thing > AIAgentEntity > AgentWorkflow > IngestionAgent` | `agent_workflows` (type=ingestion) | crm: |
| `crm:WebhookTrigger` | `owl:Thing > AIAgentEntity > AgentTrigger > WebhookTrigger` | `agent_workflows.trigger_config_json` | crm: |

#### Engagement Event Subclasses (All map to `engagement_events` with different `event_type_id` values)

| OWL Class | Taxonomy Path | Discriminator |
|-----------|--------------|---------------|
| `crm:EmailOpen` | `owl:Thing > EngagementEvent > EmailOpen` | `sys_event_types.event_code = 'email_open'` |
| `crm:EmailClick` | `owl:Thing > EngagementEvent > EmailClick` | `sys_event_types.event_code = 'email_click'` |
| `crm:EmailReply` | `owl:Thing > EngagementEvent > EmailReply` | `sys_event_types.event_code = 'email_reply'` |
| `crm:EmailBounce` | `owl:Thing > EngagementEvent > EmailBounce` | `sys_event_types.event_code = 'email_bounce'` |
| `crm:EmailUnsubscribe` | `owl:Thing > EngagementEvent > EmailUnsubscribe` | via webhook `event_type = 'email_unsubscribe'` (needs new event type seed or convention) |
| `crm:SpamComplaint` | `owl:Thing > EngagementEvent > SpamComplaint` | via webhook `event_type = 'spam_complaint'` (needs new event type seed or convention) |

**Note**: `email_unsubscribe` and `spam_complaint` are NOT currently in the seeded `sys_event_types`. They need to be added as new seed rows. See Section 2.3.

**New `sys_event_types` seed rows needed** (2 additional):

| eventCode | displayName | defaultScorePoints | category |
|-----------|-------------|-------------------|----------|
| `email_unsubscribe` | Email Unsubscribe | -5 | `email` |
| `spam_complaint` | Spam Complaint | -10 | `email` |

### 4.2 New Object Properties

| Property | Domain → Range | Inverse | SQL FK/Join |
|----------|---------------|---------|------------|
| `triggeredByEvent` | CampaignStep → EngagementEvent | — | `campaign_steps.trigger_event_type_id → sys_event_types.id` matched against `engagement_events.event_type_id` |
| `hasAgentAction` | AgentWorkflow → AgentAction | — | `agent_actions.workflow_id → agent_workflows.id` |
| `agentTriggeredBy` | AgentAction → WebhookTrigger | — | Webhook event payload triggers agent action chain |
| `partOfIngestionJob` | SourceTokenMapping → IngestionJob | — | `etl_token_map` entries created during `etl_ingestion_jobs` processing |
| `mapsToInternal` | SourceTokenMapping → owl:Thing | Functional | `etl_token_map.internal_entity_id → target entity` |
| `belongsToSourceSystem` | SourceTokenMapping → SourceSystem | Functional | `etl_token_map.source_system_id → sys_source_systems.id` |
| `executedByAgent` | EngagementEvent → AgentWorkflow | — | Engagement events created by the ingestion agent, linked via `agent_actions` |
| `triggersNotification` | EngagementEvent → NotificationRule | — | Bounce/spam events trigger notification rules |
| `agentOperatesOn` | AgentWorkflow → owl:Thing | — | `agent_workflows.operates_on_entities` declares target entity types |
| `suppressedBy` | Contact → SuppressionList | — | `suppression_entries.contact_id → contacts.id` |
| `sentVia` | EmailSendLog → SourceSystem | — | `email_send_log.source_system_id → sys_source_systems.id` |
| `triggeredByEmail` | EngagementEvent → EmailSendLog | — | `engagement_events.email_send_log_id → email_send_log.id` |
| `hasSequenceState` | Contact → SequenceState | — | `sequence_state.contact_id → contacts.id` |
| `inSequence` | SequenceState → Campaign | — | `sequence_state.campaign_id → campaigns.id` |
| `updatedByEvent` | SequenceState → EngagementEvent | — | `sequence_state.last_engagement_event_id → engagement_events.id` |

### 4.3 New Data Properties

#### EmailSendLog (email_send_log)

| Property | Type | SQL Column |
|----------|------|-----------|
| `fromEmail` | xsd:string | `email_send_log.from_email` |
| `toEmail` | xsd:string | `email_send_log.to_email` |
| `subject` | xsd:string | `email_send_log.subject` |
| `providerMessageId` | xsd:string | `email_send_log.provider_message_id` |
| `sendStatus` | xsd:string | `email_send_log.send_status` |
| `sentAt` | xsd:dateTime | `email_send_log.sent_at` |

#### SequenceState (sequence_state)

| Property | Type | SQL Column |
|----------|------|-----------|
| `currentStepOrder` | xsd:integer | `sequence_state.current_step_order` |
| `sequenceStatus` | xsd:string | `sequence_state.status` |
| `exitReason` | xsd:string | `sequence_state.exit_reason` |
| `lastEngagementType` | xsd:string | `sequence_state.last_engagement_type` |
| `totalOpens` | xsd:integer | `sequence_state.total_opens` |
| `totalClicks` | xsd:integer | `sequence_state.total_clicks` |
| `totalReplies` | xsd:integer | `sequence_state.total_replies` |

#### Engagement Event Webhook Properties (new columns on engagement_events)

| Property | Type | SQL Column | Webhook Source |
|----------|------|-----------|---------------|
| `eventSource` | xsd:string | `engagement_events.event_source` | System identifier (sendgrid, mailgun, ses) |
| `ipAddress` | xsd:string | `engagement_events.ip_address` | Webhook payload `ip` field |
| `userAgent` | xsd:string | `engagement_events.user_agent` | Webhook payload `useragent` field |
| `linkUrl` | xsd:anyURI | `engagement_events.link_url` | Webhook payload `url` field (clicks only) |
| `bounceType` | xsd:string | `engagement_events.bounce_type` | `hard` or `soft` (bounces only) |
| `bounceReason` | xsd:string | `engagement_events.bounce_reason` | Provider bounce message |
| `isProcessed` | xsd:boolean | `engagement_events.is_processed` | Whether downstream updates applied |

### 4.4 Logical Definitions (OWL DL)

#### Token Resolution

```
ResolvedToken ≡ SourceTokenMapping
  AND (mapsToInternal SOME owl:Thing)
  AND (resolvedAt SOME xsd:dateTime)

UnresolvedToken ≡ SourceTokenMapping
  AND (NOT (mapsToInternal SOME owl:Thing))
  AND (unresolvedReason SOME xsd:string)

DisjointClasses(ResolvedToken, UnresolvedToken)
```

**SQL Equivalent**:
```sql
-- Resolved tokens
SELECT * FROM etl_token_map WHERE internal_entity_id IS NOT NULL AND resolved_at IS NOT NULL;

-- Unresolved tokens
SELECT * FROM etl_unresolved_tokens WHERE resolved_at IS NULL;
```

#### Agent Health

```
HealthyAgent ≡ AgentWorkflow
  AND (isActive VALUE true)
  AND (hasAgentAction SOME (AgentAction
    AND (statusValue VALUE "completed")
    AND (completedAt SOME xsd:dateTime[> NOW - 24hours])))

FailingAgent ≡ AgentWorkflow
  AND (isActive VALUE true)
  AND (hasAgentAction SOME (AgentAction
    AND (statusValue VALUE "failed")
    AND (completedAt SOME xsd:dateTime[> NOW - 24hours])))
```

**SQL Equivalent**:
```sql
-- Healthy ingestion agent (completed actions in last 24h)
SELECT aw.* FROM agent_workflows aw
JOIN agent_actions aa ON aa.workflow_id = aw.id
WHERE aw.is_active = true
AND aw.agent_type = 'ingestion'
AND aa.status = 'completed'
AND aa.completed_at > NOW() - INTERVAL '24 hours';

-- Failing ingestion agent (failed actions in last 24h)
SELECT aw.* FROM agent_workflows aw
JOIN agent_actions aa ON aa.workflow_id = aw.id
WHERE aw.is_active = true
AND aw.agent_type = 'ingestion'
AND aa.status = 'failed'
AND aa.completed_at > NOW() - INTERVAL '24 hours';
```

#### Contact Suppression

```
SuppressedContact ≡ Contact
  AND (suppressedBy SOME SuppressionList)
```

**SQL Equivalent**:
```sql
SELECT c.* FROM contacts c
JOIN suppression_entries se ON se.contact_id = c.id
JOIN suppression_lists sl ON sl.id = se.suppression_list_id
WHERE se.is_active = true;
```

**Relevance**: During webhook ingestion, before writing an engagement event, check if the contact is suppressed. If suppressed, skip the event write and increment `records_skipped` on the ingestion job.

#### Engagement Event Subclass Definitions

```
EmailOpen ≡ EngagementEvent AND (eventType VALUE "email_open")
EmailClick ≡ EngagementEvent AND (eventType VALUE "email_click")
EmailReply ≡ EngagementEvent AND (eventType VALUE "email_reply")
EmailBounce ≡ EngagementEvent AND (eventType VALUE "email_bounce")
  AND (bounceType SOME xsd:string)
HardBounce ≡ EmailBounce AND (bounceType VALUE "hard")
SoftBounce ≡ EmailBounce AND (bounceType VALUE "soft")
EmailUnsubscribe ≡ EngagementEvent AND (eventType VALUE "email_unsubscribe")
SpamComplaint ≡ EngagementEvent AND (eventType VALUE "spam_complaint")
```

---

## 5. Data Flow & Business Rules

### 5.1 End-to-End Webhook Ingestion Pipeline

```
┌─────────────────────────────────────────────────────────────────┐
│ PHASE 1: Webhook Receipt & Validation                           │
│                                                                 │
│ 1. Email Service Provider (SendGrid/Mailgun/SES) sends          │
│    POST webhook to /api/webhooks/:provider                      │
│ 2. Webhook endpoint:                                            │
│    a. Validate webhook signature (provider-specific)            │
│    b. Parse payload (single event or batch of events)           │
│    c. Create etl_ingestion_jobs record (status: pending)        │
│    d. Queue events for processing by IngestionAgent             │
│ 3. Return 200 OK immediately (async processing)                 │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 2: Field Mapping & Token Resolution                       │
│                                                                 │
│ For each event in the batch:                                    │
│ 1. Create agent_actions record (validate_webhook, status: running)│
│ 2. Look up sys_schema_field_map for the source system           │
│ 3. Apply field mappings:                                        │
│    - direct: copy field value as-is (ip → ip_address)           │
│    - transform: apply function (timestamp → UTC timestamptz,    │
│      event type → sys_event_types lookup)                       │
│    - token_ref: resolve via token resolution sequence:           │
│                                                                 │
│ Token Resolution Sequence:                                      │
│ a. Check cache_token_lookup with composite key                  │
│    {tenant_id}:{source_system}:{entity_type}:{token}            │
│ b. Cache HIT → return internal_entity_id, increment hit_count   │
│ c. Cache MISS → query etl_token_map with                        │
│    (tenant_id, source_system_id, source_entity_type, source_token)│
│ d. Token FOUND → return internal_entity_id,                     │
│    write to cache_token_lookup with TTL                         │
│ e. Token NOT FOUND → for recipient_email:                       │
│    i.  Search contacts by email (searchContacts)                │
│    ii. If found → create etl_token_map entry, return contact_id │
│    iii. If not found → write to etl_unresolved_tokens           │
│         (reason: not_found), increment records_unresolved       │
│                                                                 │
│ 4. Generate idempotency key:                                    │
│    {source_system}:{provider_message_id}:{event_type}:{timestamp}│
│ 5. Check for duplicate (idempotencyKey unique index)            │
│    If duplicate → skip, increment records_skipped               │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 3: Suppression Check & Event Write                        │
│                                                                 │
│ 1. Check if contact is suppressed:                              │
│    SELECT * FROM suppression_entries                             │
│    WHERE contact_id = resolved_contact_id AND is_active = true  │
│    If suppressed → skip event, increment records_skipped        │
│                                                                 │
│ 2. INSERT engagement_event with all resolved FKs:               │
│    { tenantId, contactId, accountId, eventTypeId,               │
│      campaignId, campaignStepId, channelId (email channel),     │
│      metadataJson (raw webhook payload), scorePoints,           │
│      occurredAt, eventSource, emailSendLogId,                   │
│      ipAddress, userAgent, linkUrl, bounceType,                 │
│      bounceReason, isProcessed: false, idempotencyKey }         │
│                                                                 │
│ 3. Update email_send_log status if applicable:                  │
│    - Open → deliveredAt (if not already set)                    │
│    - Bounce → failedAt, failureReason                           │
└──────────────────────────┬──────────────────────────────────────┘
                           │
┌──────────────────────────▼──────────────────────────────────────┐
│ PHASE 4: Downstream Updates (Post-Write)                        │
│                                                                 │
│ After successful event write, execute downstream updates:       │
│                                                                 │
│ A. SEQUENCE STATE UPDATES (opens, clicks, replies):             │
│    1. Find sequence_state WHERE contact_id = X                  │
│       AND campaign_id = Y AND status = 'active'                 │
│    2. Update engagement counters:                               │
│       - email_open → totalOpens++                               │
│       - email_click → totalClicks++                             │
│       - email_reply → totalReplies++                            │
│    3. Set lastEngagementEventId, lastEngagementType,            │
│       lastEngagementAt                                          │
│    4. Evaluate if goal_met (reply = goal for cold_email)        │
│    5. If condition_branch step → evaluate condition,            │
│       advance to next step, set nextStepScheduledAt             │
│                                                                 │
│ B. AUTOMATED SUPPRESSION (bounces, spam, unsubscribes):         │
│    - Hard bounce → add to suppression_list (bounce_suppression),│
│      exit sequence (exit_reason: bounced)                       │
│    - Spam complaint → add to suppression_list                   │
│      (spam_complaint_suppression), pause active sequences       │
│    - Unsubscribe → update consent_records                       │
│      (consent_status → opted_out), add to suppression_list      │
│      (global_unsubscribe), exit sequence (exit_reason:          │
│      unsubscribed)                                              │
│                                                                 │
│ C. NOTIFICATION RULES (bounces, spam):                          │
│    - Check notification_rules WHERE                             │
│      trigger_event_type matches AND is_enabled = true           │
│    - Fire notifications (email, slack, in_app)                  │
│    - Example: hard_bounce_alert → notify sales rep              │
│                                                                 │
│ D. LEAD SCORE RECALCULATION:                                    │
│    - Trigger cache_lead_scores recomputation for affected       │
│      contact (via cache.ts computeLeadScores)                   │
│                                                                 │
│ E. CAMPAIGN METRICS UPDATE:                                     │
│    - Trigger cache_campaign_metrics recomputation for           │
│      affected campaign (via cache.ts computeCampaignMetrics)    │
│                                                                 │
│ F. CONTACT UPDATE:                                              │
│    - Update contacts.lastContactedAt = event.occurredAt         │
│                                                                 │
│ G. MARK PROCESSED:                                              │
│    - Set engagement_events.is_processed = true                  │
│                                                                 │
│ H. AUDIT LOG:                                                   │
│    - Log to audit_log (action: webhook_event_ingested)          │
│                                                                 │
│ 5. Update etl_ingestion_jobs counters:                          │
│    total_records, records_created, records_updated,             │
│    records_skipped, records_unresolved                          │
│ 6. Log to workflow_execution_logs                               │
│ 7. Update ingestion job status: completed | partial | failed    │
└─────────────────────────────────────────────────────────────────┘
```

### 5.2 Idempotency & Duplicate Detection

Webhook providers may retry deliveries. The system must handle duplicates gracefully:

**Idempotency Key Format**: `{source_system_code}:{provider_message_id}:{event_type_code}:{unix_timestamp}`

Example: `sendgrid:abc123.msg:email_open:1708790400`

**Detection Flow**:
1. Generate idempotency key from webhook payload
2. Attempt INSERT — the `uniqueIndex("idx_engagement_idempotency")` on `idempotency_key` prevents duplicates
3. If duplicate (unique constraint violation) → skip event, increment `records_skipped`
4. No need for explicit SELECT-before-INSERT — the database constraint handles it atomically

### 5.3 Automated Policy Enforcement

| Policy | Trigger | Action | Tables Affected |
|--------|---------|--------|-----------------|
| Hard bounce suppression | `event_type = 'email_bounce' AND bounce_type = 'hard'` | Add contact to suppression list (reason: `hard_bounce`), exit active sequences | suppression_entries, sequence_state |
| Spam complaint suppression | `event_type = 'spam_complaint'` | Add contact to suppression list (reason: `spam_complaint`), pause active sequences | suppression_entries, sequence_state |
| Unsubscribe processing | `event_type = 'email_unsubscribe'` | Update consent record (status → `opted_out`), add to suppression list (reason: `manual_unsubscribe`), exit sequence | consent_records, suppression_entries, sequence_state |
| Sequence state update | `event_type IN ('email_open', 'email_click', 'email_reply')` | Update sequence_state engagement counters, evaluate next step | sequence_state, campaign_recipients |
| Tenant isolation | Every ingested event | Validate `tenant_id` exists and matches source system registration; reject if mismatch | — |
| Duplicate detection | Every ingested event | Check idempotency key; skip if duplicate | engagement_events |

### 5.4 Status Models

#### Ingestion Job Status
`pending` → `running` → `completed` | `partial` | `failed`

- `completed` — all records processed successfully
- `partial` — some records unresolved (unresolved tokens queued)
- `failed` — critical error (webhook signature invalid, database error)

#### Agent Action Status
`queued` → `running` → `completed` | `failed` | `retrying`

- `retrying` → `running` (retry attempt)
- `retrying` → `failed` (max retries exceeded → dead letter queue)

#### Sequence State Status
`active` → `paused` | `completed` | `exited` | `failed`

- `active` → `completed` (all steps executed)
- `active` → `exited` (exit_reason: unsubscribed, bounced, spam_complaint, manual, goal_met)
- `active` → `paused` (manual pause or rate limit)

#### Email Send Log Status
`queued` → `sent` → `delivered` | `failed`

- `queued` → `sent` (provider accepted)
- `sent` → `delivered` (open/click event received)
- `sent` → `failed` (bounce/drop event received)

---

## 6. Storage Methods (IStorage Interface)

### 6.1 New Methods

All methods follow the established pattern in `server/storage.ts`. The `IStorage` interface gets extended with these methods, and `DatabaseStorage` implements them.

#### Email Send Log Methods (5)

```typescript
createEmailSendLog(data: InsertEmailSendLog): Promise<EmailSendLog>;
getEmailSendLog(id: string): Promise<EmailSendLog | undefined>;
getEmailSendLogByProviderId(tenantId: string, providerMessageId: string): Promise<EmailSendLog | undefined>;
listEmailSendLogs(tenantId: string, filters?: { contactId?: string; campaignId?: string; status?: string; limit?: number }): Promise<EmailSendLog[]>;
updateEmailSendLog(id: string, updates: Partial<EmailSendLog>): Promise<EmailSendLog>;
```

**Implementation notes**:
- `getEmailSendLogByProviderId` — `SELECT * FROM email_send_log WHERE tenant_id = $1 AND provider_message_id = $2 LIMIT 1` — used during token resolution to resolve webhook `message_id` → `email_send_log.id`

#### Sequence State Methods (6)

```typescript
createSequenceState(data: InsertSequenceState): Promise<SequenceState>;
getSequenceState(contactId: string, campaignId: string): Promise<SequenceState | undefined>;
getSequenceStateById(id: string): Promise<SequenceState | undefined>;
listSequenceStates(tenantId: string, filters?: { campaignId?: string; status?: string; limit?: number }): Promise<SequenceState[]>;
updateSequenceState(id: string, updates: Partial<SequenceState>): Promise<SequenceState>;
getActiveSequenceStatesForContact(contactId: string): Promise<SequenceState[]>;
```

**Implementation notes**:
- `getSequenceState` — uses the unique index on `(contact_id, campaign_id)` for efficient lookup
- `getActiveSequenceStatesForContact` — `SELECT * FROM sequence_state WHERE contact_id = $1 AND status = 'active'` — used during bounce/spam/unsubscribe processing to find all active sequences to exit/pause

#### Cache Token Lookup Methods (4)

```typescript
getCachedToken(cacheKey: string): Promise<CacheTokenLookup | undefined>;
setCachedToken(cacheKey: string, internalEntityId: string, internalEntityType: string, ttlHours: number): Promise<CacheTokenLookup>;
incrementCacheHitCount(cacheKey: string): Promise<void>;
cleanExpiredCacheTokens(): Promise<number>;
```

**Implementation notes**:
- `getCachedToken` — `SELECT * FROM cache_token_lookup WHERE cache_key = $1 AND expires_at > NOW()`
- `setCachedToken` — `INSERT INTO cache_token_lookup (cache_key, internal_entity_id, internal_entity_type, expires_at) VALUES ($1, $2, $3, NOW() + ($4 || ' hours')::interval) ON CONFLICT (cache_key) DO UPDATE SET ...`
- `cleanExpiredCacheTokens` — `DELETE FROM cache_token_lookup WHERE expires_at < NOW()` — returns count of deleted rows

#### Agent Workflow & Action Methods (5)

```typescript
createAgentWorkflow(data: InsertAgentWorkflow): Promise<AgentWorkflow>;
getAgentWorkflowByName(tenantId: string, agentName: string): Promise<AgentWorkflow | undefined>;
createAgentAction(data: InsertAgentAction): Promise<AgentAction>;
updateAgentAction(id: string, updates: Partial<AgentAction>): Promise<AgentAction>;
listAgentActions(workflowId: string, filters?: { status?: string; limit?: number }): Promise<AgentAction[]>;
```

**Implementation notes**:
- `getAgentWorkflowByName` — resolves the ingestion agent by name during webhook processing
- Agent workflow/action types already exist in schema but have NO storage methods currently — these fill that gap

#### Webhook Ingestion Orchestration Methods (2)

```typescript
findContactByEmail(tenantId: string, email: string): Promise<Contact | undefined>;
getEngagementEventByIdempotencyKey(idempotencyKey: string): Promise<EngagementEvent | undefined>;
```

**Implementation notes**:
- `findContactByEmail` — `SELECT * FROM contacts WHERE tenant_id = $1 AND email = $2 LIMIT 1` — primary token resolution for `recipient_email`
- `getEngagementEventByIdempotencyKey` — `SELECT * FROM engagement_events WHERE idempotency_key = $1 LIMIT 1` — explicit duplicate check (fallback if unique constraint approach isn't preferred)

**Total new storage methods: 22**

### 6.2 Enhanced Existing Methods

| Existing Method | Enhancement |
|----------------|-------------|
| `createEngagementEvent(data)` (line 272) | Accept new webhook-specific fields (eventSource, emailSendLogId, ipAddress, userAgent, linkUrl, bounceType, bounceReason, isProcessed, idempotencyKey). After insert, mark `isProcessed = false` for downstream processing |
| `listEngagementEvents(tenantId, contactId?)` (line 276) | Add optional filters: `eventSource`, `eventTypeId`, `startDate`, `endDate`, `isProcessed`, `campaignId` |
| `updateCampaignRecipient(id, data)` (line 324) | Used to update campaign recipient status/currentStepId after sequence state transitions |

---

## 7. API Endpoints

### 7.1 New Endpoints (15)

#### Webhook Receiver (3)

```
POST /api/webhooks/sendgrid
     Body: Array of webhook event objects (SendGrid Event Webhook format)
     Headers: X-Twilio-Email-Event-Webhook-Signature, X-Twilio-Email-Event-Webhook-Timestamp
     Returns: 200 OK (async processing)
     Auth: Webhook signature validation (NOT session-based auth)
     Side effects: Creates etl_ingestion_jobs record, queues events for processing

POST /api/webhooks/mailgun
     Body: Webhook event object (Mailgun Webhooks format)
     Headers: X-Mailgun-Signature
     Returns: 200 OK
     Auth: Webhook signature validation

POST /api/webhooks/ses
     Body: SNS notification (Amazon SES format)
     Returns: 200 OK
     Auth: SNS message signature validation
```

#### Email Send Log (4)

```
GET  /api/email-send-logs
     Query params: ?contactId=uuid&campaignId=uuid&status=sent&limit=50
     Returns: EmailSendLog[]
     Auth: isAuthenticated, resolveCrmUser
     Tenant isolation: filter by req.crmUser.tenantId

POST /api/email-send-logs
     Body: { contactId, toEmail, fromEmail, subject, campaignId?, campaignStepId?,
             contentAssetId?, sourceSystemId?, providerMessageId?, sendStatus? }
     Returns: EmailSendLog (created)
     Auth: isAuthenticated, resolveCrmUser

GET  /api/email-send-logs/:id
     Returns: EmailSendLog (single)
     Auth: isAuthenticated, resolveCrmUser

PATCH /api/email-send-logs/:id
      Body: { sendStatus?, deliveredAt?, failedAt?, failureReason? }
      Returns: EmailSendLog (updated)
      Auth: isAuthenticated, resolveCrmUser
```

#### Sequence State (4)

```
GET  /api/sequence-states
     Query params: ?campaignId=uuid&status=active&limit=50
     Returns: SequenceState[]
     Auth: isAuthenticated, resolveCrmUser

GET  /api/sequence-states/:id
     Returns: SequenceState (single)
     Auth: isAuthenticated, resolveCrmUser

POST /api/sequence-states
     Body: { contactId, campaignId, currentStepId?, status? }
     Returns: SequenceState (created)
     Auth: isAuthenticated, resolveCrmUser
     Side effects: Enrolls contact in campaign sequence

PATCH /api/sequence-states/:id
      Body: { status?, exitReason?, currentStepId?, currentStepOrder?, nextStepScheduledAt? }
      Returns: SequenceState (updated)
      Auth: isAuthenticated, resolveCrmUser
```

#### Ingestion Monitoring (2)

```
GET  /api/ingestion/jobs
     Query params: ?sourceSystemId=uuid&status=completed&jobType=webhook_ingestion&limit=20
     Returns: EtlIngestionJob[] (from prerequisite table)
     Auth: isAuthenticated, resolveCrmUser
     Tenant isolation: filter by req.crmUser.tenantId

GET  /api/ingestion/agent-health
     Returns: { agentName, isHealthy, lastCompletedAction, lastFailedAction, 
                recentJobSummary: { completed, partial, failed, avgProcessingMs } }
     Auth: isAuthenticated, resolveCrmUser
     Logic: Evaluates HealthyAgent / FailingAgent OWL definitions
```

#### Agent Workflow Operations (2)

```
GET  /api/agent-workflows
     Query params: ?agentType=ingestion&isActive=true
     Returns: AgentWorkflow[]
     Auth: isAuthenticated, resolveCrmUser

GET  /api/agent-workflows/:id/actions
     Query params: ?status=failed&limit=50
     Returns: AgentAction[]
     Auth: isAuthenticated, resolveCrmUser
```

### 7.2 Enhanced Existing Endpoints (3)

#### GET /api/engagement-events (Enhanced)

**Current behavior** (routes.ts line 439): Returns engagement events for tenant with optional `?contactId=` filter.

**Enhanced behavior**: Add webhook-specific query filters:
```
?eventSource=sendgrid
?eventTypeCode=email_open    (resolve to eventTypeId via sys_event_types lookup)
?startDate=2025-01-01T00:00:00Z
?endDate=2025-02-01T00:00:00Z
?isProcessed=false
?campaignId=uuid
?bounceType=hard
```

#### POST /api/engagement-events (Enhanced)

**Current behavior** (routes.ts line 450): Creates a single engagement event.

**Enhanced behavior**: Accept the new webhook-specific columns in request body:
```json
{
  ...existingFields,
  "eventSource": "sendgrid",
  "emailSendLogId": "uuid",
  "ipAddress": "1.2.3.4",
  "userAgent": "Mozilla/5.0...",
  "linkUrl": "https://example.com/clicked",
  "bounceType": "hard",
  "bounceReason": "Mailbox not found",
  "isProcessed": false,
  "idempotencyKey": "sendgrid:msg123:email_open:1708790400"
}
```

#### POST /api/analytics/recompute (Enhanced)

**Current behavior**: Recomputes all cache tables for a tenant.

**Enhanced behavior**: Accept optional `scope` parameter to limit recomputation:
```json
{ "scope": "lead_scores" }    // Only recompute lead scores (after webhook events)
{ "scope": "campaign_metrics", "campaignId": "uuid" }  // Single campaign
{ "scope": "all" }            // Full recomputation (default)
```

---

## 8. Computation & Calculation Logic

### 8.1 Lead Score Impact from Webhook Events

**When**: After each webhook event is written to `engagement_events`, trigger lead score recomputation for the affected contact.

**Score Points by Webhook Event Type** (from `sys_event_types.defaultScorePoints`):

| Event Type | Score Points | Recency Multiplier (7d/30d/90d/90d+) |
|-----------|-------------|--------------------------------------|
| `email_open` | +1 | 2.0x / 1.5x / 1.0x / 0.5x |
| `email_click` | +3 | 2.0x / 1.5x / 1.0x / 0.5x |
| `email_reply` | +5 | 2.0x / 1.5x / 1.0x / 0.5x |
| `email_bounce` | -2 | 2.0x / 1.5x / 1.0x / 0.5x |
| `email_unsubscribe` | -5 | 2.0x / 1.5x / 1.0x / 0.5x |
| `spam_complaint` | -10 | 2.0x / 1.5x / 1.0x / 0.5x |

**Algorithm**: Uses existing lead scoring formula from `server/cache.ts` (Section 6.1 of `tasks/user-stories.md`):
```
totalScore = Σ (event.scorePoints × recencyMultiplier)
```

### 8.2 Campaign Metrics Impact from Webhook Events

**When**: After webhook events are written, trigger campaign metrics recomputation for the affected campaign.

**Mapping** (from Section 6.2 of `tasks/user-stories.md`):

| Webhook Event Type | Metric Column Updated |
|-------------------|----------------------|
| `email_open` | `cache_campaign_metrics.totalOpens` |
| `email_click` | `cache_campaign_metrics.totalClicks` |
| `email_reply` | `cache_campaign_metrics.totalReplies` |
| `email_bounce` | `cache_campaign_metrics.totalBounces` |

### 8.3 Token Resolution Rate

**When**: Dashboard metric — computed on-demand via `GET /api/ingestion/agent-health`

**Algorithm**:
```sql
SELECT
  COUNT(*) FILTER (WHERE internal_entity_id IS NOT NULL) AS resolved,
  COUNT(*) FILTER (WHERE internal_entity_id IS NULL) AS unresolved,
  ROUND(
    COUNT(*) FILTER (WHERE internal_entity_id IS NOT NULL)::decimal
    / NULLIF(COUNT(*), 0) * 100, 2
  ) AS resolution_rate_pct
FROM etl_token_map
WHERE source_system_id = :source_system_id
AND tenant_id = :tenant_id;
```

### 8.4 Ingestion Job Summary Metrics

**When**: After each ingestion job completes.

**Algorithm**:
```sql
SELECT
  status,
  COUNT(*) as job_count,
  AVG(EXTRACT(EPOCH FROM (completed_at - started_at)) * 1000) as avg_processing_ms,
  SUM(total_records) as total_events_processed,
  SUM(records_created) as total_events_created,
  SUM(records_skipped) as total_events_skipped,
  SUM(records_unresolved) as total_events_unresolved
FROM etl_ingestion_jobs
WHERE tenant_id = :tenant_id
AND source_system_id = :source_system_id
AND created_at > NOW() - INTERVAL '24 hours'
GROUP BY status;
```

---

## 9. Implementation Checklist

Following `tasks/agent.md` principles:
- **Plan First** (Section 1): Full gap analysis completed above
- **Verify Plan** (Section 4): Cross-referenced against codebase line numbers
- **Demand Elegance** (Section 5): Reuses existing engagement_events table + ETL infrastructure, minimal new tables
- **Minimal Impact** (Core Principles): 3 new tables + column additions to existing table, leverages prerequisite story infrastructure

### Phase 1: Schema & Types (shared/schema.ts)

- [ ] Add new columns to `engagementEvents` table (eventSource, emailSendLogId, ipAddress, userAgent, linkUrl, bounceType, bounceReason, isProcessed, idempotencyKey) — after line 323
- [ ] Add new indexes to `engagementEvents` (idx_engagement_source, idx_engagement_send_log, idx_engagement_processed, idx_engagement_idempotency) — after line 330
- [ ] Add `emailSendLog` table definition in Tier 3 section
- [ ] Add `sequenceState` table definition in Tier 3 section
- [ ] Add `cacheTokenLookup` table definition in Tier 5 section (after `cachePipelineForecast`, line 949)
- [ ] Add insert schemas for `emailSendLog`, `sequenceState`
- [ ] Add TypeScript types (Insert + Select) for all 3 new tables
- [ ] Update `insertEngagementEventSchema` to include new columns in insert schema
- [ ] Add 2 new `sys_event_types` seed rows (`email_unsubscribe`, `spam_complaint`)
- [ ] Run `npm run db:push` to sync schema to PostgreSQL

### Phase 2: Storage Methods (server/storage.ts)

- [ ] Add 5 email send log methods to `IStorage` interface + `DatabaseStorage`
- [ ] Add 6 sequence state methods to `IStorage` interface + `DatabaseStorage`
- [ ] Add 4 cache token lookup methods to `IStorage` interface + `DatabaseStorage`
- [ ] Add 5 agent workflow/action methods to `IStorage` interface + `DatabaseStorage`
- [ ] Add 2 webhook orchestration methods to `IStorage` interface + `DatabaseStorage`
- [ ] Enhance `listEngagementEvents` with additional filters

### Phase 3: Seed Data

- [ ] Add 1–3 `sys_source_systems` rows (sendgrid, mailgun, ses)
- [ ] Add 10 `sys_schema_field_map` rows (webhook payload field mappings)
- [ ] Add 3 `platform_configuration` rows (webhook settings)
- [ ] Add 1 `agent_workflows` row (email_webhook_ingestion_agent)
- [ ] Add 2 `sys_event_types` rows (email_unsubscribe, spam_complaint)
- [ ] Verify idempotent upsert pattern

### Phase 4: API Endpoints (server/routes.ts)

- [ ] Add 3 webhook receiver endpoints (POST /api/webhooks/:provider) with signature validation
- [ ] Add 4 email send log endpoints
- [ ] Add 4 sequence state endpoints
- [ ] Add 2 ingestion monitoring endpoints
- [ ] Add 2 agent workflow operation endpoints
- [ ] Enhance `GET /api/engagement-events` with webhook-specific filters
- [ ] Enhance `POST /api/engagement-events` to accept new columns
- [ ] Enhance `POST /api/analytics/recompute` with scope parameter

### Phase 5: Documentation Updates

- [ ] Update `tasks/user-stories.md` Section 1.2 (tier counts: Tier 3 → 22, Tier 5 → 4, total → 46)
- [ ] Update `tasks/user-stories.md` Section 5 (add new table schemas, engagement_events column additions)
- [ ] Update `tasks/user-stories.md` Section 4 (add webhook endpoints, send log endpoints, sequence state endpoints)
- [ ] Update `tasks/user-stories.md` Section 8 (add new OWL classes and properties)
- [ ] Update `replit.md` (table counts, API route map)
- [ ] Update `API_DOCS.md` (new endpoints for frontend team)

### Phase 6: Verification

- [ ] All 3 new tables created in PostgreSQL
- [ ] All 22 new storage methods pass TypeScript compilation
- [ ] All 15 new API endpoints return expected responses
- [ ] Webhook signature validation working for SendGrid
- [ ] Token resolution flow: email → contact_id, message_id → email_send_log.id
- [ ] Idempotency: duplicate webhook events rejected
- [ ] Suppression check: suppressed contacts' events skipped
- [ ] Sequence state: open/click/reply events update sequence counters
- [ ] Automated suppression: hard bounce → suppression_entries, sequence exit
- [ ] Lead score recomputation triggered after webhook events
- [ ] Campaign metrics recomputation triggered after webhook events
- [ ] Ingestion job tracking: record counts accurate
- [ ] Agent health endpoint: correctly evaluates HealthyAgent/FailingAgent
- [ ] No TypeScript errors in `shared/schema.ts`, `server/storage.ts`, `server/routes.ts`

---

## 10. Competency Questions (Validation Queries)

These competency questions validate that the implementation correctly serves the user story's requirements. Each maps to a specific query path.

| CQ # | Question | Query Path | Expected Answer |
|------|----------|-----------|----------------|
| CQ-9 | Which external tokens from source system X are still unresolved? | `etl_unresolved_tokens WHERE source_system_id = $1 AND tenant_id = $2 AND resolved_at IS NULL` | List of unresolved tokens with reasons |
| CQ-10 | What is the resolution rate for tokens from a given source system? | `etl_token_map WHERE source_system_id = $1 → COUNT resolved / COUNT total` | Resolution rate percentage |
| CQ-11 | What engagement events were ingested in the last N hours? | `engagement_events WHERE tenant_id = $1 AND created_at >= NOW() - INTERVAL '$2 hours'` | Recent engagement event list |
| CQ-12 | What is the status of the latest ingestion job for webhook events? | `etl_ingestion_jobs WHERE source_system_id = $1 AND job_type = 'webhook_ingestion' ORDER BY created_at DESC LIMIT 1` | Job summary with record counts |
| CQ-13 | Is the ingestion agent healthy? | `agent_workflows (type=ingestion) JOIN agent_actions WHERE status = 'completed' AND completed_at > NOW() - 24h` | HealthyAgent / FailingAgent classification |
| CQ-14 | Which contacts were suppressed due to webhook events? | `suppression_entries WHERE suppression_reason IN ('hard_bounce', 'spam_complaint', 'manual_unsubscribe') AND created_at > $1` | Suppressed contact list |
| CQ-15 | What is the sequence state for a specific contact in a campaign? | `sequence_state WHERE contact_id = $1 AND campaign_id = $2` | Sequence position, engagement counters, status |
| CQ-16 | How many duplicate webhook events were detected? | `etl_ingestion_jobs → SUM(records_skipped) WHERE job_type = 'webhook_ingestion'` | Total skipped (duplicate) count |
| CQ-17 | What emails have been sent to a contact with delivery status? | `email_send_log WHERE contact_id = $1 ORDER BY sent_at DESC` | Send log with delivery status |
| CQ-18 | How does webhook ingestion affect lead scores? | `cache_lead_scores WHERE contact_id IN (contacts with recent engagement_events from webhooks)` | Score changes correlated with webhook events |

---

## 11. File Impact Summary

| File | Changes |
|------|---------|
| `shared/schema.ts` | +3 new tables (emailSendLog, sequenceState, cacheTokenLookup), +9 new columns on engagementEvents, +4 new indexes on engagementEvents, +3 insert schemas, +6 types |
| `server/storage.ts` | +22 new methods in IStorage interface, +22 implementations in DatabaseStorage, 2 enhanced existing methods |
| `server/routes.ts` | +15 new endpoints, +3 enhanced existing endpoints |
| `server/seed.ts` | +5 seed data blocks (source systems, field maps, platform config, agent workflow, event types) |
| `tasks/user-stories.md` | Update tier counts, add new tables to Section 5, add API endpoints to Section 4, add OWL classes to Section 8 |
| `replit.md` | Update table counts, add new API routes |
| `API_DOCS.md` | Add webhook receiver, email send log, sequence state, ingestion monitoring endpoints |

---

## 12. Cross-Reference: Relationship to Other User Stories

| User Story | Relationship | Shared Tables/Concepts |
|-----------|-------------|----------------------|
| **Email Delivery API Contact List Sync Conflicts** | **Prerequisite** — defines all ETL infrastructure (sys_source_systems, sys_schema_field_map, platform_configuration, etl_token_map, etl_unresolved_tokens, etl_ingestion_jobs). This story adds webhook-specific source systems, field maps, and reuses the full token resolution pipeline. | sys_source_systems, sys_schema_field_map, etl_token_map, etl_unresolved_tokens, etl_ingestion_jobs, platform_configuration |
| **Email Validation API Validation for New Contacts** | **Prerequisite** — defines workflow_execution_logs. Also relevant: email validation status (`contacts.emailVerified`) determines whether webhook events for a contact should trigger downstream updates. | workflow_execution_logs, contacts |
| **Bounce History Tracking & Permanent Suppression** | **Prerequisite** — defines suppression_lists, suppression_entries, bounce_records, notification_rules. This story's automated policy enforcement (hard bounce → suppression, spam → suppression) directly writes to these tables. | suppression_lists, suppression_entries, bounce_records, notification_rules |
| **Email Delivery API Message ID Tracking** | **Related** — message ID tracking creates `email_send_log` records during outbound sends. This story's webhook events link back to those records via `provider_message_id` token resolution. These two stories are complementary: one tracks outbound, this one tracks inbound responses. | email_send_log |
| **Prospecting API Company Data Sync Enrichment** | **Independent** — no direct dependency. Prospecting API enrichment operates on accounts, while webhook ingestion operates on engagement events. However, enriched account data provides context for engagement event dashboards. | accounts |
| **Referral Source Tracking & Attribution** | **Related** — webhook click/reply engagement events may create attribution touches for revenue attribution analysis. | attribution_touches, engagement_events |
| **Vector Store Embedding Refresh** | **Related** — engagement event data (engagement patterns per contact) may be included in vector embeddings for semantic search and AI-powered insights. | engagement_events |

---

## 13. Identity Keys & Constraints

**`engagement_events.idempotency_key`** — Unique constraint prevents duplicate webhook processing. Format: `{source_system}:{provider_message_id}:{event_type}:{timestamp}`

**`sequence_state.(contact_id, campaign_id)`** — Unique constraint ensures one sequence state per contact per campaign.

**`email_send_log.provider_message_id`** — Indexed for token resolution but NOT unique (provider IDs may not be globally unique; uniqueness enforced via `etl_token_map` composite key).

**`cache_token_lookup.cache_key`** — PK, composite format: `{tenant_id}:{source_system_code}:{entity_type}:{token}`. Self-enforced uniqueness.

---

## 14. Security & Compliance Considerations

### 14.1 Webhook Security

- Webhook endpoints validate provider-specific signatures before processing
- SendGrid: ECDSA signature validation using `X-Twilio-Email-Event-Webhook-Signature`
- Mailgun: HMAC-SHA256 signature using `X-Mailgun-Signature`
- SES: SNS message signature validation
- Webhook secrets stored as Replit secrets (not in database)
- Invalid signatures return 401 — event is NOT processed

### 14.2 Data Governance

- All webhook events logged in `audit_log` with full provenance
- Raw webhook payload preserved in `engagement_events.metadataJson`
- Token resolution audit trail via `etl_token_map` and `etl_unresolved_tokens`
- Ingestion job tracking provides complete batch-level audit

### 14.3 Multi-Tenant Isolation

- Every engagement event is scoped to `tenantId`
- Webhook endpoints resolve tenant from source system registration
- Cross-tenant event injection returns 403
- Token resolution via `etl_token_map` includes `tenant_id` in lookup

### 14.4 PII Handling

- `recipient_email` from webhooks is used for token resolution only — the email itself is stored in `contacts.email`, not in `engagement_events`
- IP addresses (`ipAddress`) are stored for analytics but may be subject to GDPR right-to-erasure
- User agent strings stored for browser/client analytics
