export * from "./models/auth";
import { sql } from "drizzle-orm";
import {
  pgTable,
  text,
  varchar,
  integer,
  boolean,
  timestamp,
  jsonb,
  decimal,
  index,
  uniqueIndex,
} from "drizzle-orm/pg-core";
import { createInsertSchema } from "drizzle-zod";
import { z } from "zod";

// =============================================================================
// TIER 1: SYSTEM CORE TABLES
// Platform-level reference tables shared across ALL tenants.
// These are the "dictionary" of the CRM — immutable schema, seeded once.
// OWL mapping: Each table = an OWL class with fixed individuals.
// =============================================================================

// 1.1 sys_tenants — crm:Tenant
// The top-level entity. Every row in the entire database belongs to a tenant.
// A tenant = a company using YOUR CRM platform (e.g., "Acme Corp").
export const sysTenants = pgTable("sys_tenants", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantSlug: varchar("tenant_slug", { length: 100 }).notNull().unique(),
  displayName: varchar("display_name", { length: 255 }).notNull(),
  planTier: varchar("plan_tier", { length: 20 }).notNull(),
  status: varchar("status", { length: 20 }).notNull(),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
  settingsJson: jsonb("settings_json"),
}, (table) => [
  index("idx_sys_tenants_status").on(table.status),
  index("idx_sys_tenants_plan_tier").on(table.planTier),
]);

// 1.2 sys_brands — crm:Brand
// Brands your platform manages (e.g., a company might sell under multiple brand names).
// System-level: shared across tenants because brand catalog is global.
export const sysBrands = pgTable("sys_brands", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  brandName: varchar("brand_name", { length: 100 }).notNull().unique(),
  brandCode: varchar("brand_code", { length: 20 }).notNull().unique(),
  isActive: boolean("is_active").default(true),
});

// 1.3 sys_products — crm:Product
// Products under brands. Self-referencing: a product can have sub-products (parent_product_id).
// Example: Brand "Microsoft" → Product "Azure" → Sub-product "Azure AI"
export const sysProducts = pgTable("sys_products", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  brandId: varchar("brand_id", { length: 36 }).notNull().references(() => sysBrands.id),
  productName: varchar("product_name", { length: 200 }).notNull(),
  parentProductId: varchar("parent_product_id", { length: 36 }),
  isActive: boolean("is_active").default(true),
}, (table) => [
  index("idx_sys_products_brand").on(table.brandId),
  index("idx_sys_products_parent").on(table.parentProductId),
]);

// 1.4 sys_channels — crm:Channel
// Communication channels (email, linkedin, whatsapp, etc.)
// These are fixed platform-level values, not tenant-specific.
export const sysChannels = pgTable("sys_channels", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  channelCode: varchar("channel_code", { length: 30 }).notNull().unique(),
  displayName: varchar("display_name", { length: 100 }).notNull(),
});

// 1.5 sys_compliance_jurisdictions — crm:ComplianceJurisdiction
// Legal/privacy frameworks (GDPR, CAN-SPAM, DPDPA, CASL).
// rules_json stores jurisdiction-specific rules the platform enforces.
export const sysComplianceJurisdictions = pgTable("sys_compliance_jurisdictions", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  code: varchar("code", { length: 30 }).notNull().unique(),
  displayName: varchar("display_name", { length: 200 }).notNull(),
  rulesJson: jsonb("rules_json"),
});

// 1.6 sys_lifecycle_stages — crm:LifecycleStage
// The journey a contact takes: anonymous → subscriber → lead → MQL → SQL → opportunity → customer → evangelist → recycled
// sort_order defines the progression sequence.
export const sysLifecycleStages = pgTable("sys_lifecycle_stages", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  stageCode: varchar("stage_code", { length: 30 }).notNull().unique(),
  displayName: varchar("display_name", { length: 100 }).notNull(),
  sortOrder: integer("sort_order").notNull(),
});

// 1.7 sys_deal_stages — crm:DealStage
// The pipeline stages a deal moves through: proposal_requested → proposal_shared → revision → IT DD → negotiation → won/lost/went_cold
// default_probability = likelihood of closing at this stage (used for weighted pipeline).
export const sysDealStages = pgTable("sys_deal_stages", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  stageCode: varchar("stage_code", { length: 40 }).notNull().unique(),
  displayName: varchar("display_name", { length: 100 }).notNull(),
  defaultProbability: decimal("default_probability", { precision: 5, scale: 2 }),
  sortOrder: integer("sort_order").notNull(),
});

// 1.8 sys_event_types — crm:EventType
// Types of engagement events (email_open, page_visit, form_submit, demo_request, etc.)
// default_score_points = how many lead score points this event is worth.
export const sysEventTypes = pgTable("sys_event_types", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  eventCode: varchar("event_code", { length: 40 }).notNull().unique(),
  displayName: varchar("display_name", { length: 100 }).notNull(),
  defaultScorePoints: integer("default_score_points").default(0),
});

// =============================================================================
// TIER 1 INSERT SCHEMAS & TYPES
// =============================================================================

export const insertSysTenantSchema = createInsertSchema(sysTenants).omit({
  id: true,
  createdAt: true,
});
export const insertSysBrandSchema = createInsertSchema(sysBrands).omit({ id: true });
export const insertSysProductSchema = createInsertSchema(sysProducts).omit({ id: true });
export const insertSysChannelSchema = createInsertSchema(sysChannels).omit({ id: true });
export const insertSysComplianceJurisdictionSchema = createInsertSchema(sysComplianceJurisdictions).omit({ id: true });
export const insertSysLifecycleStageSchema = createInsertSchema(sysLifecycleStages).omit({ id: true });
export const insertSysDealStageSchema = createInsertSchema(sysDealStages).omit({ id: true });
export const insertSysEventTypeSchema = createInsertSchema(sysEventTypes).omit({ id: true });

export type InsertSysTenant = z.infer<typeof insertSysTenantSchema>;
export type SysTenant = typeof sysTenants.$inferSelect;
export type InsertSysBrand = z.infer<typeof insertSysBrandSchema>;
export type SysBrand = typeof sysBrands.$inferSelect;
export type InsertSysProduct = z.infer<typeof insertSysProductSchema>;
export type SysProduct = typeof sysProducts.$inferSelect;
export type InsertSysChannel = z.infer<typeof insertSysChannelSchema>;
export type SysChannel = typeof sysChannels.$inferSelect;
export type InsertSysComplianceJurisdiction = z.infer<typeof insertSysComplianceJurisdictionSchema>;
export type SysComplianceJurisdiction = typeof sysComplianceJurisdictions.$inferSelect;
export type InsertSysLifecycleStage = z.infer<typeof insertSysLifecycleStageSchema>;
export type SysLifecycleStage = typeof sysLifecycleStages.$inferSelect;
export type InsertSysDealStage = z.infer<typeof insertSysDealStageSchema>;
export type SysDealStage = typeof sysDealStages.$inferSelect;
export type InsertSysEventType = z.infer<typeof insertSysEventTypeSchema>;
export type SysEventType = typeof sysEventTypes.$inferSelect;

// =============================================================================
// TIER 2: TENANT-SIDE CORE TABLES
// Tables every tenant must have. These are the core CRM entities.
// Every table has tenant_id FK for multi-tenant row-level isolation.
// =============================================================================

// 2.1 accounts — crm:Organization
// A company you're selling to. Can have parent accounts (e.g., Microsoft → Microsoft India).
// account_status uses CHECK values: prospect, active, at_risk, churned
export const accounts = pgTable("accounts", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  accountName: varchar("account_name", { length: 300 }).notNull(),
  domain: varchar("domain", { length: 255 }),
  parentAccountId: varchar("parent_account_id", { length: 36 }),
  industry: varchar("industry", { length: 200 }),
  employeeCount: integer("employee_count"),
  annualRevenue: decimal("annual_revenue", { precision: 15, scale: 2 }),
  country: varchar("country", { length: 100 }),
  region: varchar("region", { length: 100 }),
  city: varchar("city", { length: 100 }),
  linkedinUrl: text("linkedin_url"),
  accountStatus: varchar("account_status", { length: 30 }).default("prospect"),
  dataQualityScore: decimal("data_quality_score", { precision: 5, scale: 2 }),
  ingestionSource: varchar("ingestion_source", { length: 50 }),
  lastEnrichedAt: timestamp("last_enriched_at", { withTimezone: true }),
  dedupHash: varchar("dedup_hash", { length: 64 }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
  updatedAt: timestamp("updated_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_accounts_tenant").on(table.tenantId),
  index("idx_accounts_domain").on(table.domain),
  index("idx_accounts_parent").on(table.parentAccountId),
  index("idx_accounts_status").on(table.accountStatus),
  index("idx_accounts_dedup").on(table.dedupHash),
]);

// 2.2 contacts — crm:Person
// A person at an account. In the 5-tier schema, contacts ALSO hold lead fields
// (lead_score, lifecycle_stage_id, assigned_rep_id, recycle_count) — there is NO separate leads table.
// buyer_role CHECK values: economic_buyer, champion, end_user, tech_eval, blocker
export const contacts = pgTable("contacts", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  accountId: varchar("account_id", { length: 36 }).references(() => accounts.id),
  firstName: varchar("first_name", { length: 150 }),
  lastName: varchar("last_name", { length: 150 }),
  email: varchar("email", { length: 320 }).notNull(),
  phone: varchar("phone", { length: 30 }),
  jobTitle: varchar("job_title", { length: 200 }),
  linkedinUrl: text("linkedin_url"),
  emailVerified: boolean("email_verified").default(false),
  emailVerifiedAt: timestamp("email_verified_at", { withTimezone: true }),
  personaId: varchar("persona_id", { length: 36 }),
  buyerRole: varchar("buyer_role", { length: 40 }),
  lifecycleStageId: varchar("lifecycle_stage_id", { length: 36 }).references(() => sysLifecycleStages.id),
  leadScore: integer("lead_score").default(0),
  leadSourceChannelId: varchar("lead_source_channel_id", { length: 36 }).references(() => sysChannels.id),
  leadSourceDetail: varchar("lead_source_detail", { length: 200 }),
  assignedRepId: varchar("assigned_rep_id", { length: 36 }),
  lastContactedAt: timestamp("last_contacted_at", { withTimezone: true }),
  recycleCount: integer("recycle_count").default(0),
  coolingUntil: timestamp("cooling_until", { withTimezone: true }),
  dedupHash: varchar("dedup_hash", { length: 64 }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
  updatedAt: timestamp("updated_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_contacts_tenant").on(table.tenantId),
  index("idx_contacts_account").on(table.accountId),
  index("idx_contacts_lifecycle").on(table.lifecycleStageId),
  index("idx_contacts_lead_score").on(table.leadScore),
  index("idx_contacts_assigned_rep").on(table.assignedRepId),
  index("idx_contacts_dedup").on(table.dedupHash),
]);

// 2.3 deals — crm:Deal
// A sales opportunity tied to an account and contact.
// deal_type CHECK values: new_business, expansion, renewal
export const deals = pgTable("deals", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  accountId: varchar("account_id", { length: 36 }).notNull().references(() => accounts.id),
  primaryContactId: varchar("primary_contact_id", { length: 36 }).references(() => contacts.id),
  dealName: varchar("deal_name", { length: 300 }).notNull(),
  pipelineId: varchar("pipeline_id", { length: 36 }),
  dealStageId: varchar("deal_stage_id", { length: 36 }).notNull().references(() => sysDealStages.id),
  dealValue: decimal("deal_value", { precision: 15, scale: 2 }),
  currency: varchar("currency", { length: 3 }).default("USD"),
  winProbability: decimal("win_probability", { precision: 5, scale: 2 }),
  expectedCloseDate: timestamp("expected_close_date", { mode: "date" }),
  actualCloseDate: timestamp("actual_close_date", { mode: "date" }),
  ownerId: varchar("owner_id", { length: 36 }),
  territoryId: varchar("territory_id", { length: 36 }),
  brandId: varchar("brand_id", { length: 36 }).references(() => sysBrands.id),
  dealType: varchar("deal_type", { length: 30 }),
  lossReason: varchar("loss_reason", { length: 200 }),
  competitorAccountId: varchar("competitor_account_id", { length: 36 }).references(() => accounts.id),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
  updatedAt: timestamp("updated_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_deals_tenant").on(table.tenantId),
  index("idx_deals_account").on(table.accountId),
  index("idx_deals_stage").on(table.dealStageId),
  index("idx_deals_owner").on(table.ownerId),
  index("idx_deals_close_date").on(table.expectedCloseDate),
  index("idx_deals_value").on(table.dealValue),
]);

// 2.4 activities — crm:Activity
// Any interaction: call, meeting, task, email. Linked to contact/account/deal.
// activity_type CHECK: call, discovery_call, demo_call, meeting, task, email
// outcome CHECK: connected, voicemail, no_answer, completed, rescheduled
export const activities = pgTable("activities", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  activityType: varchar("activity_type", { length: 30 }).notNull(),
  contactId: varchar("contact_id", { length: 36 }).references(() => contacts.id),
  accountId: varchar("account_id", { length: 36 }).references(() => accounts.id),
  dealId: varchar("deal_id", { length: 36 }).references(() => deals.id),
  ownerId: varchar("owner_id", { length: 36 }),
  subject: varchar("subject", { length: 500 }),
  notes: text("notes"),
  scheduledAt: timestamp("scheduled_at", { withTimezone: true }),
  completedAt: timestamp("completed_at", { withTimezone: true }),
  dueDate: timestamp("due_date", { mode: "date" }),
  isOverdue: boolean("is_overdue").default(false),
  outcome: varchar("outcome", { length: 50 }),
  durationSeconds: integer("duration_seconds"),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_activities_tenant").on(table.tenantId),
  index("idx_activities_contact").on(table.contactId),
  index("idx_activities_account").on(table.accountId),
  index("idx_activities_deal").on(table.dealId),
  index("idx_activities_owner").on(table.ownerId),
  index("idx_activities_scheduled").on(table.scheduledAt),
]);

// 2.5 consent_records — crm:ConsentRecord
// GDPR/privacy: tracks consent status per contact per channel per jurisdiction.
// consent_status CHECK: not_requested, pending, opted_in, opted_out, expired
// unique(contact_id, channel_id) — one consent record per contact+channel combination
export const consentRecords = pgTable("consent_records", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  contactId: varchar("contact_id", { length: 36 }).notNull().references(() => contacts.id),
  channelId: varchar("channel_id", { length: 36 }).notNull().references(() => sysChannels.id),
  jurisdictionId: varchar("jurisdiction_id", { length: 36 }).references(() => sysComplianceJurisdictions.id),
  consentStatus: varchar("consent_status", { length: 20 }).notNull(),
  consentGivenAt: timestamp("consent_given_at", { withTimezone: true }),
  consentExpiresAt: timestamp("consent_expires_at", { withTimezone: true }),
  consentMethod: varchar("consent_method", { length: 50 }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_consent_tenant").on(table.tenantId),
  index("idx_consent_contact").on(table.contactId),
  index("idx_consent_status").on(table.consentStatus),
  uniqueIndex("idx_consent_contact_channel").on(table.contactId, table.channelId),
]);

// 2.6 engagement_events — crm:EngagementEvent
// Every trackable interaction: email opens, clicks, page visits, form submissions, etc.
// Links to event_type (Tier 1), channel (Tier 1), campaign (Tier 3).
// score_points = how many lead score points this event earned.
export const engagementEvents = pgTable("engagement_events", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  contactId: varchar("contact_id", { length: 36 }).references(() => contacts.id),
  accountId: varchar("account_id", { length: 36 }).references(() => accounts.id),
  eventTypeId: varchar("event_type_id", { length: 36 }).notNull().references(() => sysEventTypes.id),
  campaignId: varchar("campaign_id", { length: 36 }),
  campaignStepId: varchar("campaign_step_id", { length: 36 }),
  channelId: varchar("channel_id", { length: 36 }).references(() => sysChannels.id),
  metadataJson: jsonb("metadata_json"),
  scorePoints: integer("score_points").default(0),
  occurredAt: timestamp("occurred_at", { withTimezone: true }).notNull(),
}, (table) => [
  index("idx_engagement_tenant").on(table.tenantId),
  index("idx_engagement_contact").on(table.contactId),
  index("idx_engagement_account").on(table.accountId),
  index("idx_engagement_type").on(table.eventTypeId),
  index("idx_engagement_occurred").on(table.occurredAt),
  index("idx_engagement_campaign").on(table.campaignId),
]);

// =============================================================================
// TIER 2 INSERT SCHEMAS & TYPES
// =============================================================================

export const insertAccountSchema = createInsertSchema(accounts).omit({
  id: true, createdAt: true, updatedAt: true, lastEnrichedAt: true,
});
export const insertContactSchema = createInsertSchema(contacts).omit({
  id: true, createdAt: true, updatedAt: true, emailVerifiedAt: true, lastContactedAt: true,
});
export const insertDealSchema = createInsertSchema(deals).omit({
  id: true, createdAt: true, updatedAt: true,
});
export const insertActivitySchema = createInsertSchema(activities).omit({
  id: true, createdAt: true,
});
export const insertConsentRecordSchema = createInsertSchema(consentRecords).omit({
  id: true, createdAt: true,
});
export const insertEngagementEventSchema = createInsertSchema(engagementEvents).omit({
  id: true,
});

export type InsertAccount = z.infer<typeof insertAccountSchema>;
export type Account = typeof accounts.$inferSelect;
export type InsertContact = z.infer<typeof insertContactSchema>;
export type Contact = typeof contacts.$inferSelect;
export type InsertDeal = z.infer<typeof insertDealSchema>;
export type Deal = typeof deals.$inferSelect;
export type InsertActivity = z.infer<typeof insertActivitySchema>;
export type Activity = typeof activities.$inferSelect;
export type InsertConsentRecord = z.infer<typeof insertConsentRecordSchema>;
export type ConsentRecord = typeof consentRecords.$inferSelect;
export type InsertEngagementEvent = z.infer<typeof insertEngagementEventSchema>;
export type EngagementEvent = typeof engagementEvents.$inferSelect;

// =============================================================================
// TIER 3: TENANT-SIDE VARIABLE TABLES
// Feature-specific tables. 20 highest-priority of 64 for MVP.
// =============================================================================

// 3.1 campaigns — crm:Campaign
// Marketing campaigns: cold_email, newsletter, drip, abm, webinar, etc.
// campaign_type CHECK: cold_email, newsletter, thematic, drip, abm, paid_media, webinar, referral
// status CHECK: draft, scheduled, active, paused, completed
export const campaigns = pgTable("campaigns", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  brandId: varchar("brand_id", { length: 36 }).references(() => sysBrands.id),
  campaignName: varchar("campaign_name", { length: 300 }).notNull(),
  campaignType: varchar("campaign_type", { length: 40 }).notNull(),
  channelId: varchar("channel_id", { length: 36 }).references(() => sysChannels.id),
  status: varchar("status", { length: 20 }).default("draft"),
  startDate: timestamp("start_date", { mode: "date" }),
  endDate: timestamp("end_date", { mode: "date" }),
  budget: decimal("budget", { precision: 12, scale: 2 }),
  segmentId: varchar("segment_id", { length: 36 }),
  emailDomainId: varchar("email_domain_id", { length: 36 }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_campaigns_tenant").on(table.tenantId),
  index("idx_campaigns_status").on(table.status),
  index("idx_campaigns_brand").on(table.brandId),
]);

// 3.2 campaign_steps — Steps within a campaign (send_email, wait, condition_branch, ab_split)
export const campaignSteps = pgTable("campaign_steps", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  campaignId: varchar("campaign_id", { length: 36 }).notNull().references(() => campaigns.id),
  stepOrder: integer("step_order").notNull(),
  stepType: varchar("step_type", { length: 30 }),
  triggerEventTypeId: varchar("trigger_event_type_id", { length: 36 }).references(() => sysEventTypes.id),
  delayHours: integer("delay_hours"),
  contentAssetId: varchar("content_asset_id", { length: 36 }),
  abVariantLabel: varchar("ab_variant_label", { length: 10 }),
  abSplitPct: decimal("ab_split_pct", { precision: 5, scale: 2 }),
}, (table) => [
  index("idx_campaign_steps_campaign").on(table.campaignId),
  uniqueIndex("idx_campaign_steps_order").on(table.campaignId, table.stepOrder),
]);

// 3.3 campaign_recipients — Contacts enrolled in a campaign
export const campaignRecipients = pgTable("campaign_recipients", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  campaignId: varchar("campaign_id", { length: 36 }).notNull().references(() => campaigns.id),
  contactId: varchar("contact_id", { length: 36 }).notNull().references(() => contacts.id),
  currentStepId: varchar("current_step_id", { length: 36 }).references(() => campaignSteps.id),
  status: varchar("status", { length: 20 }),
  enrolledAt: timestamp("enrolled_at", { withTimezone: true }),
}, (table) => [
  index("idx_campaign_recipients_campaign").on(table.campaignId),
  index("idx_campaign_recipients_contact").on(table.contactId),
  uniqueIndex("idx_campaign_recipients_unique").on(table.campaignId, table.contactId),
]);

// 3.4 tenant_segments — Audience segments (TAM, SAM, ICP, behavioral, ABM list, lookalike)
export const tenantSegments = pgTable("tenant_segments", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  segmentName: varchar("segment_name", { length: 200 }).notNull(),
  segmentType: varchar("segment_type", { length: 30 }),
  filterRulesJson: jsonb("filter_rules_json"),
  brandId: varchar("brand_id", { length: 36 }).references(() => sysBrands.id),
  isDynamic: boolean("is_dynamic").default(false),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_segments_tenant").on(table.tenantId),
  index("idx_segments_type").on(table.segmentType),
]);

// 3.5 tenant_personas — Buyer personas (economic_buyer, champion, end_user, tech_eval)
export const tenantPersonas = pgTable("tenant_personas", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  personaName: varchar("persona_name", { length: 200 }).notNull(),
  buyerRole: varchar("buyer_role", { length: 40 }),
  intentTriggersJson: jsonb("intent_triggers_json"),
  objectionsJson: jsonb("objections_json"),
  brandId: varchar("brand_id", { length: 36 }).references(() => sysBrands.id),
}, (table) => [
  index("idx_personas_tenant").on(table.tenantId),
]);

// 3.6 tenant_pmf_matrix — Product-Market Fit matrix linking products to segments/personas
export const tenantPmfMatrix = pgTable("tenant_pmf_matrix", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  brandId: varchar("brand_id", { length: 36 }).references(() => sysBrands.id),
  productId: varchar("product_id", { length: 36 }).references(() => sysProducts.id),
  moduleId: varchar("module_id", { length: 36 }).references(() => sysProducts.id),
  valueClaim: text("value_claim"),
  segmentId: varchar("segment_id", { length: 36 }).references(() => tenantSegments.id),
  personaId: varchar("persona_id", { length: 36 }).references(() => tenantPersonas.id),
}, (table) => [
  index("idx_pmf_tenant").on(table.tenantId),
  index("idx_pmf_product").on(table.productId),
]);

// 3.7 tenant_pipelines — Sales pipelines (new_business, expansion, renewal)
export const tenantPipelines = pgTable("tenant_pipelines", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  pipelineName: varchar("pipeline_name", { length: 200 }).notNull(),
  pipelineType: varchar("pipeline_type", { length: 30 }),
  brandId: varchar("brand_id", { length: 36 }).references(() => sysBrands.id),
  isDefault: boolean("is_default").default(false),
}, (table) => [
  index("idx_pipelines_tenant").on(table.tenantId),
]);

// 3.8 tenant_territories — Sales territories with regions, countries, quotas
export const tenantTerritories = pgTable("tenant_territories", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  territoryName: varchar("territory_name", { length: 200 }).notNull(),
  region: varchar("region", { length: 100 }),
  countriesJson: jsonb("countries_json"),
  assignedRepId: varchar("assigned_rep_id", { length: 36 }),
  quota: decimal("quota", { precision: 15, scale: 2 }),
}, (table) => [
  index("idx_territories_tenant").on(table.tenantId),
]);

// 3.9 tenant_email_domains — Sending domains with warmup status and deliverability tracking
export const tenantEmailDomains = pgTable("tenant_email_domains", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  domainName: varchar("domain_name", { length: 255 }).notNull(),
  funnelStage: varchar("funnel_stage", { length: 30 }),
  warmupStatus: varchar("warmup_status", { length: 20 }),
  dailySendLimit: integer("daily_send_limit"),
  deliverabilityScore: decimal("deliverability_score", { precision: 5, scale: 2 }),
}, (table) => [
  index("idx_email_domains_tenant").on(table.tenantId),
  uniqueIndex("idx_email_domains_unique").on(table.tenantId, table.domainName),
]);

// 3.10 content_assets — Email templates, landing pages, proposals, playbooks
export const contentAssets = pgTable("content_assets", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  assetType: varchar("asset_type", { length: 30 }),
  title: varchar("title", { length: 300 }),
  contentUrl: text("content_url"),
  storageRef: text("storage_ref"),
  version: integer("version").default(1),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_content_assets_tenant").on(table.tenantId),
  index("idx_content_assets_type").on(table.assetType),
]);

// 3.11 content_variants — A/B test variants of content, personalized by segment/persona
export const contentVariants = pgTable("content_variants", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  contentAssetId: varchar("content_asset_id", { length: 36 }).notNull().references(() => contentAssets.id),
  variantLabel: varchar("variant_label", { length: 100 }),
  variantLevel: varchar("variant_level", { length: 20 }).notNull(),
  segmentId: varchar("segment_id", { length: 36 }).references(() => tenantSegments.id),
  personaId: varchar("persona_id", { length: 36 }).references(() => tenantPersonas.id),
  subjectLine: varchar("subject_line", { length: 500 }),
  bodySnippet: text("body_snippet"),
  ctaText: varchar("cta_text", { length: 200 }),
  toneProfile: varchar("tone_profile", { length: 30 }),
  languageCode: varchar("language_code", { length: 5 }).default("en"),
  performanceScore: decimal("performance_score", { precision: 5, scale: 2 }),
  usageCount: integer("usage_count").default(0),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_content_variants_tenant").on(table.tenantId),
  index("idx_content_variants_asset").on(table.contentAssetId),
]);

// 3.12 contracts — Signed agreements linked to deals
export const contracts = pgTable("contracts", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  dealId: varchar("deal_id", { length: 36 }).references(() => deals.id),
  contractName: varchar("contract_name", { length: 300 }),
  status: varchar("status", { length: 20 }),
  signedAt: timestamp("signed_at", { withTimezone: true }),
  expiresAt: timestamp("expires_at", { mode: "date" }),
  documentUrl: text("document_url"),
  version: integer("version").default(1),
}, (table) => [
  index("idx_contracts_tenant").on(table.tenantId),
  index("idx_contracts_deal").on(table.dealId),
]);

// 3.13 pricing_models — How products are priced (subscription, outcome, adoption)
export const pricingModels = pgTable("pricing_models", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  productId: varchar("product_id", { length: 36 }).notNull().references(() => sysProducts.id),
  pricingType: varchar("pricing_type", { length: 30 }).notNull(),
  modelName: varchar("model_name", { length: 200 }),
  basePrice: decimal("base_price", { precision: 12, scale: 2 }),
  currency: varchar("currency", { length: 3 }).default("USD"),
  billingCadence: varchar("billing_cadence", { length: 20 }),
  outcomeMetric: varchar("outcome_metric", { length: 100 }),
  outcomeThreshold: decimal("outcome_threshold", { precision: 12, scale: 2 }),
  seatMin: integer("seat_min"),
  seatMax: integer("seat_max"),
  pricePerSeat: decimal("price_per_seat", { precision: 10, scale: 2 }),
  isActive: boolean("is_active").default(true),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_pricing_tenant").on(table.tenantId),
  index("idx_pricing_product").on(table.productId),
]);

// 3.14 renewals — Contract renewal tracking
export const renewals = pgTable("renewals", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  accountId: varchar("account_id", { length: 36 }).notNull().references(() => accounts.id),
  dealId: varchar("deal_id", { length: 36 }).references(() => deals.id),
  renewalDate: timestamp("renewal_date", { mode: "date" }).notNull(),
  contractValue: decimal("contract_value", { precision: 15, scale: 2 }),
  status: varchar("status", { length: 20 }),
  reminderSentAt: timestamp("reminder_sent_at", { withTimezone: true }),
}, (table) => [
  index("idx_renewals_tenant").on(table.tenantId),
  index("idx_renewals_account").on(table.accountId),
  index("idx_renewals_date").on(table.renewalDate),
]);

// 3.15 customer_health — Account health scores, churn risk, onboarding progress
export const customerHealth = pgTable("customer_health", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  accountId: varchar("account_id", { length: 36 }).notNull().references(() => accounts.id),
  healthScore: decimal("health_score", { precision: 5, scale: 2 }),
  churnRiskScore: decimal("churn_risk_score", { precision: 5, scale: 2 }),
  onboardingProgress: decimal("onboarding_progress", { precision: 5, scale: 2 }),
  onboardingStartedAt: timestamp("onboarding_started_at", { withTimezone: true }),
  onboardingCompletedAt: timestamp("onboarding_completed_at", { withTimezone: true }),
  lastNpsScore: integer("last_nps_score"),
  lastCsatScore: decimal("last_csat_score", { precision: 3, scale: 1 }),
  computedAt: timestamp("computed_at", { withTimezone: true }),
}, (table) => [
  index("idx_customer_health_tenant").on(table.tenantId),
  index("idx_customer_health_score").on(table.healthScore),
  index("idx_customer_health_churn").on(table.churnRiskScore),
  uniqueIndex("idx_customer_health_account").on(table.accountId),
]);

// 3.16 support_tickets — Customer support tickets
export const supportTickets = pgTable("support_tickets", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  accountId: varchar("account_id", { length: 36 }).references(() => accounts.id),
  contactId: varchar("contact_id", { length: 36 }).references(() => contacts.id),
  subject: varchar("subject", { length: 500 }),
  description: text("description"),
  status: varchar("status", { length: 20 }),
  priority: varchar("priority", { length: 10 }),
  assignedTo: varchar("assigned_to", { length: 36 }),
  sourceChannel: varchar("source_channel", { length: 20 }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
  resolvedAt: timestamp("resolved_at", { withTimezone: true }),
}, (table) => [
  index("idx_support_tickets_tenant").on(table.tenantId),
  index("idx_support_tickets_account").on(table.accountId),
  index("idx_support_tickets_status").on(table.status),
  index("idx_support_tickets_priority").on(table.priority),
]);

// 3.17 attribution_touches — Multi-touch attribution for deals
export const attributionTouches = pgTable("attribution_touches", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  contactId: varchar("contact_id", { length: 36 }).references(() => contacts.id),
  dealId: varchar("deal_id", { length: 36 }).references(() => deals.id),
  campaignId: varchar("campaign_id", { length: 36 }).references(() => campaigns.id),
  channelId: varchar("channel_id", { length: 36 }).references(() => sysChannels.id),
  touchType: varchar("touch_type", { length: 20 }),
  touchTimestamp: timestamp("touch_timestamp", { withTimezone: true }),
  attributionWeight: decimal("attribution_weight", { precision: 5, scale: 4 }),
}, (table) => [
  index("idx_attribution_tenant").on(table.tenantId),
  index("idx_attribution_deal").on(table.dealId),
  index("idx_attribution_campaign").on(table.campaignId),
]);

// 3.18 agent_workflows — AI agent definitions (ingestion, enrichment, scoring, etc.)
export const agentWorkflows = pgTable("agent_workflows", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  agentName: varchar("agent_name", { length: 200 }).notNull(),
  agentType: varchar("agent_type", { length: 40 }).notNull(),
  agentVersion: varchar("agent_version", { length: 20 }),
  description: text("description"),
  triggerType: varchar("trigger_type", { length: 20 }),
  triggerConfigJson: jsonb("trigger_config_json"),
  inputSchemaJson: jsonb("input_schema_json"),
  outputSchemaJson: jsonb("output_schema_json"),
  operatesOnEntities: varchar("operates_on_entities", { length: 500 }),
  llmModel: varchar("llm_model", { length: 60 }),
  maxTokenBudget: integer("max_token_budget"),
  timeoutSeconds: integer("timeout_seconds").default(300),
  retryPolicy: varchar("retry_policy", { length: 20 }).default("exponential"),
  isActive: boolean("is_active").default(true),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
  updatedAt: timestamp("updated_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_agent_workflows_tenant").on(table.tenantId),
  index("idx_agent_workflows_type").on(table.agentType),
]);

// 3.19 agent_actions — Individual actions taken by AI agents (logged for observability)
export const agentActions = pgTable("agent_actions", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  workflowId: varchar("workflow_id", { length: 36 }).notNull().references(() => agentWorkflows.id),
  actionName: varchar("action_name", { length: 200 }),
  actionType: varchar("action_type", { length: 30 }),
  targetEntityType: varchar("target_entity_type", { length: 40 }),
  targetEntityId: varchar("target_entity_id", { length: 36 }),
  inputJson: jsonb("input_json"),
  outputJson: jsonb("output_json"),
  status: varchar("status", { length: 20 }),
  startedAt: timestamp("started_at", { withTimezone: true }),
  completedAt: timestamp("completed_at", { withTimezone: true }),
  errorMessage: text("error_message"),
  tokenUsage: integer("token_usage").default(0),
  costUsd: decimal("cost_usd", { precision: 8, scale: 4 }).default("0"),
}, (table) => [
  index("idx_agent_actions_tenant").on(table.tenantId),
  index("idx_agent_actions_workflow").on(table.workflowId),
  index("idx_agent_actions_status").on(table.status),
]);

// 3.20 qualification_slabs — Lead qualification rules (score ranges, required events for stage promotion)
export const qualificationSlabs = pgTable("qualification_slabs", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  lifecycleStageId: varchar("lifecycle_stage_id", { length: 36 }).references(() => sysLifecycleStages.id),
  slabName: varchar("slab_name", { length: 100 }).notNull(),
  minScore: integer("min_score"),
  maxScore: integer("max_score"),
  requiredEventsJson: jsonb("required_events_json"),
  minEngagements: integer("min_engagements").default(0),
  maxAgeDays: integer("max_age_days"),
  autoPromote: boolean("auto_promote").default(false),
  autoDemote: boolean("auto_demote").default(false),
}, (table) => [
  index("idx_qualification_slabs_tenant").on(table.tenantId),
  index("idx_qualification_slabs_lifecycle").on(table.lifecycleStageId),
]);

// =============================================================================
// TIER 3 INSERT SCHEMAS & TYPES
// =============================================================================

export const insertCampaignSchema = createInsertSchema(campaigns).omit({ id: true, createdAt: true });
export const insertCampaignStepSchema = createInsertSchema(campaignSteps).omit({ id: true });
export const insertCampaignRecipientSchema = createInsertSchema(campaignRecipients).omit({ id: true });
export const insertTenantSegmentSchema = createInsertSchema(tenantSegments).omit({ id: true, createdAt: true });
export const insertTenantPersonaSchema = createInsertSchema(tenantPersonas).omit({ id: true });
export const insertTenantPmfMatrixSchema = createInsertSchema(tenantPmfMatrix).omit({ id: true });
export const insertTenantPipelineSchema = createInsertSchema(tenantPipelines).omit({ id: true });
export const insertTenantTerritorySchema = createInsertSchema(tenantTerritories).omit({ id: true });
export const insertTenantEmailDomainSchema = createInsertSchema(tenantEmailDomains).omit({ id: true });
export const insertContentAssetSchema = createInsertSchema(contentAssets).omit({ id: true, createdAt: true });
export const insertContentVariantSchema = createInsertSchema(contentVariants).omit({ id: true, createdAt: true });
export const insertContractSchema = createInsertSchema(contracts).omit({ id: true });
export const insertPricingModelSchema = createInsertSchema(pricingModels).omit({ id: true, createdAt: true });
export const insertRenewalSchema = createInsertSchema(renewals).omit({ id: true });
export const insertCustomerHealthSchema = createInsertSchema(customerHealth).omit({ id: true });
export const insertSupportTicketSchema = createInsertSchema(supportTickets).omit({ id: true, createdAt: true });
export const insertAttributionTouchSchema = createInsertSchema(attributionTouches).omit({ id: true });
export const insertAgentWorkflowSchema = createInsertSchema(agentWorkflows).omit({ id: true, createdAt: true, updatedAt: true });
export const insertAgentActionSchema = createInsertSchema(agentActions).omit({ id: true });
export const insertQualificationSlabSchema = createInsertSchema(qualificationSlabs).omit({ id: true });

export type InsertCampaign = z.infer<typeof insertCampaignSchema>;
export type Campaign = typeof campaigns.$inferSelect;
export type InsertCampaignStep = z.infer<typeof insertCampaignStepSchema>;
export type CampaignStep = typeof campaignSteps.$inferSelect;
export type InsertCampaignRecipient = z.infer<typeof insertCampaignRecipientSchema>;
export type CampaignRecipient = typeof campaignRecipients.$inferSelect;
export type InsertTenantSegment = z.infer<typeof insertTenantSegmentSchema>;
export type TenantSegment = typeof tenantSegments.$inferSelect;
export type InsertTenantPersona = z.infer<typeof insertTenantPersonaSchema>;
export type TenantPersona = typeof tenantPersonas.$inferSelect;
export type InsertTenantPmfMatrix = z.infer<typeof insertTenantPmfMatrixSchema>;
export type TenantPmfMatrix = typeof tenantPmfMatrix.$inferSelect;
export type InsertTenantPipeline = z.infer<typeof insertTenantPipelineSchema>;
export type TenantPipeline = typeof tenantPipelines.$inferSelect;
export type InsertTenantTerritory = z.infer<typeof insertTenantTerritorySchema>;
export type TenantTerritory = typeof tenantTerritories.$inferSelect;
export type InsertTenantEmailDomain = z.infer<typeof insertTenantEmailDomainSchema>;
export type TenantEmailDomain = typeof tenantEmailDomains.$inferSelect;
export type InsertContentAsset = z.infer<typeof insertContentAssetSchema>;
export type ContentAsset = typeof contentAssets.$inferSelect;
export type InsertContentVariant = z.infer<typeof insertContentVariantSchema>;
export type ContentVariant = typeof contentVariants.$inferSelect;
export type InsertContract = z.infer<typeof insertContractSchema>;
export type Contract = typeof contracts.$inferSelect;
export type InsertPricingModel = z.infer<typeof insertPricingModelSchema>;
export type PricingModel = typeof pricingModels.$inferSelect;
export type InsertRenewal = z.infer<typeof insertRenewalSchema>;
export type Renewal = typeof renewals.$inferSelect;
export type InsertCustomerHealth = z.infer<typeof insertCustomerHealthSchema>;
export type CustomerHealth = typeof customerHealth.$inferSelect;
export type InsertSupportTicket = z.infer<typeof insertSupportTicketSchema>;
export type SupportTicket = typeof supportTickets.$inferSelect;
export type InsertAttributionTouch = z.infer<typeof insertAttributionTouchSchema>;
export type AttributionTouch = typeof attributionTouches.$inferSelect;
export type InsertAgentWorkflow = z.infer<typeof insertAgentWorkflowSchema>;
export type AgentWorkflow = typeof agentWorkflows.$inferSelect;
export type InsertAgentAction = z.infer<typeof insertAgentActionSchema>;
export type AgentAction = typeof agentActions.$inferSelect;
export type InsertQualificationSlab = z.infer<typeof insertQualificationSlabSchema>;
export type QualificationSlab = typeof qualificationSlabs.$inferSelect;

// =============================================================================
// TIER 4: ACCESS & AUTHORIZATION TABLES
// RBAC, audit, compliance, and session management.
// =============================================================================

// 4.1 auth_users — CRM users (mapped from Replit Auth on login)
export const authUsers = pgTable("auth_users", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  email: varchar("email", { length: 320 }).notNull().unique(),
  passwordHash: varchar("password_hash", { length: 255 }),
  firstName: varchar("first_name", { length: 150 }),
  lastName: varchar("last_name", { length: 150 }),
  isActive: boolean("is_active").default(true),
  isVerified: boolean("is_verified").default(false),
  roleId: varchar("role_id", { length: 36 }),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
  lastLoginAt: timestamp("last_login_at", { withTimezone: true }),
  passwordChangedAt: timestamp("password_changed_at", { withTimezone: true }),
}, (table) => [
  index("idx_auth_users_tenant").on(table.tenantId),
  index("idx_auth_users_role").on(table.roleId),
]);

// 4.2 auth_roles — RBAC roles (system + tenant-custom)
export const authRoles = pgTable("auth_roles", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).references(() => sysTenants.id),
  roleName: varchar("role_name", { length: 100 }).notNull(),
  roleType: varchar("role_type", { length: 30 }),
  description: text("description"),
  isSystemRole: boolean("is_system_role").default(false),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_auth_roles_tenant").on(table.tenantId),
]);

// 4.3 auth_permissions — Granular permissions (accounts:read, deals:write, admin:users, etc.)
export const authPermissions = pgTable("auth_permissions", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  permissionName: varchar("permission_name", { length: 100 }).notNull().unique(),
  permissionCategory: varchar("permission_category", { length: 50 }),
  resourceType: varchar("resource_type", { length: 50 }),
  action: varchar("action", { length: 50 }),
  description: text("description"),
});

// 4.4 auth_role_permissions — Maps roles to permissions (many-to-many)
export const authRolePermissions = pgTable("auth_role_permissions", {
  roleId: varchar("role_id", { length: 36 }).notNull().references(() => authRoles.id),
  permissionId: varchar("permission_id", { length: 36 }).notNull().references(() => authPermissions.id),
  grantedAt: timestamp("granted_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_role_permissions_role").on(table.roleId),
  index("idx_role_permissions_permission").on(table.permissionId),
]);

// 4.5 audit_log — Every create/update/delete action, for compliance and debugging
export const auditLog = pgTable("audit_log", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  userId: varchar("user_id", { length: 36 }).references(() => authUsers.id),
  action: varchar("action", { length: 50 }).notNull(),
  entityType: varchar("entity_type", { length: 50 }),
  entityId: varchar("entity_id", { length: 36 }),
  changesJson: jsonb("changes_json"),
  ipAddress: varchar("ip_address", { length: 45 }),
  userAgent: text("user_agent"),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_audit_log_tenant").on(table.tenantId),
  index("idx_audit_log_user").on(table.userId),
  index("idx_audit_log_entity").on(table.entityType, table.entityId),
  index("idx_audit_log_created").on(table.createdAt),
  index("idx_audit_log_action").on(table.action),
]);

// 4.6 auth_sessions — Active user sessions
export const authSessions = pgTable("auth_sessions", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  userId: varchar("user_id", { length: 36 }).notNull().references(() => authUsers.id),
  sessionToken: varchar("session_token", { length: 255 }).notNull().unique(),
  ipAddress: varchar("ip_address", { length: 45 }),
  userAgent: text("user_agent"),
  expiresAt: timestamp("expires_at", { withTimezone: true }).notNull(),
  createdAt: timestamp("created_at", { withTimezone: true }).defaultNow().notNull(),
  lastActivityAt: timestamp("last_activity_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_auth_sessions_user").on(table.userId),
  index("idx_auth_sessions_expires").on(table.expiresAt),
]);

// =============================================================================
// TIER 4 INSERT SCHEMAS & TYPES
// =============================================================================

export const insertAuthUserSchema = createInsertSchema(authUsers).omit({
  id: true, createdAt: true, lastLoginAt: true, passwordChangedAt: true,
});
export const insertAuthRoleSchema = createInsertSchema(authRoles).omit({ id: true, createdAt: true });
export const insertAuthPermissionSchema = createInsertSchema(authPermissions).omit({ id: true });
export const insertAuditLogSchema = createInsertSchema(auditLog).omit({ id: true, createdAt: true });
export const insertAuthSessionSchema = createInsertSchema(authSessions).omit({ id: true, createdAt: true, lastActivityAt: true });

export type InsertAuthUser = z.infer<typeof insertAuthUserSchema>;
export type AuthUser = typeof authUsers.$inferSelect;
export type InsertAuthRole = z.infer<typeof insertAuthRoleSchema>;
export type AuthRole = typeof authRoles.$inferSelect;
export type InsertAuthPermission = z.infer<typeof insertAuthPermissionSchema>;
export type AuthPermission = typeof authPermissions.$inferSelect;
export type InsertAuditLog = z.infer<typeof insertAuditLogSchema>;
export type AuditLog = typeof auditLog.$inferSelect;
export type InsertAuthSession = z.infer<typeof insertAuthSessionSchema>;
export type AuthSession = typeof authSessions.$inferSelect;

// =============================================================================
// TIER 5: CACHE TABLES
// Pre-computed analytics for dashboards. NEVER source of truth.
// Can be dropped and rebuilt anytime.
// =============================================================================

// 5.1 cache_lead_scores — Pre-computed lead scores for instant dashboard lookup
export const cacheLeadScores = pgTable("cache_lead_scores", {
  contactId: varchar("contact_id", { length: 36 }).primaryKey().references(() => contacts.id),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  totalScore: integer("total_score"),
  scoreBreakdownJson: jsonb("score_breakdown_json"),
  lifecycleStageId: varchar("lifecycle_stage_id", { length: 36 }).references(() => sysLifecycleStages.id),
  lastComputedAt: timestamp("last_computed_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_cache_lead_scores_tenant").on(table.tenantId),
  index("idx_cache_lead_scores_score").on(table.totalScore),
  index("idx_cache_lead_scores_computed").on(table.lastComputedAt),
]);

// 5.2 cache_campaign_metrics — Aggregated campaign performance
export const cacheCampaignMetrics = pgTable("cache_campaign_metrics", {
  campaignId: varchar("campaign_id", { length: 36 }).primaryKey().references(() => campaigns.id),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  totalSent: integer("total_sent").default(0),
  totalDelivered: integer("total_delivered").default(0),
  totalOpens: integer("total_opens").default(0),
  uniqueOpens: integer("unique_opens").default(0),
  totalClicks: integer("total_clicks").default(0),
  totalReplies: integer("total_replies").default(0),
  totalBounces: integer("total_bounces").default(0),
  totalUnsubscribes: integer("total_unsubscribes").default(0),
  mqlsGenerated: integer("mqls_generated").default(0),
  pipelineValueGenerated: decimal("pipeline_value_generated", { precision: 15, scale: 2 }).default("0"),
  costPerLead: decimal("cost_per_lead", { precision: 10, scale: 2 }),
  roiPct: decimal("roi_pct", { precision: 8, scale: 2 }),
  lastComputedAt: timestamp("last_computed_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_cache_campaign_metrics_tenant").on(table.tenantId),
  index("idx_cache_campaign_metrics_computed").on(table.lastComputedAt),
]);

// 5.3 cache_pipeline_forecast — Weighted pipeline and revenue forecast
export const cachePipelineForecast = pgTable("cache_pipeline_forecast", {
  id: varchar("id", { length: 36 }).primaryKey().default(sql`gen_random_uuid()`),
  tenantId: varchar("tenant_id", { length: 36 }).notNull().references(() => sysTenants.id),
  pipelineId: varchar("pipeline_id", { length: 36 }).references(() => tenantPipelines.id),
  forecastPeriod: timestamp("forecast_period", { mode: "date" }).notNull(),
  totalPipelineValue: decimal("total_pipeline_value", { precision: 15, scale: 2 }).default("0"),
  weightedPipelineValue: decimal("weighted_pipeline_value", { precision: 15, scale: 2 }).default("0"),
  dealCount: integer("deal_count").default(0),
  avgDealSize: decimal("avg_deal_size", { precision: 12, scale: 2 }),
  avgDaysToClose: decimal("avg_days_to_close", { precision: 8, scale: 2 }),
  computedAt: timestamp("computed_at", { withTimezone: true }).defaultNow().notNull(),
}, (table) => [
  index("idx_cache_pipeline_forecast_tenant").on(table.tenantId),
  index("idx_cache_pipeline_forecast_pipeline").on(table.pipelineId),
  index("idx_cache_pipeline_forecast_period").on(table.forecastPeriod),
  index("idx_cache_pipeline_forecast_computed").on(table.computedAt),
]);
