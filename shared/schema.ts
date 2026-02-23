import {sql} from "drizzle-orm";
import {
   pgTable,
    pgEnum,
    text,
    varchar,
    serial,
    integer,
    boolean,
    timestamp,
    jsonb,
    decimal,
    index,
    uniqueIndex,
} from "drizzle-orm/pg-core";
  import { createInsertSchema } from "drizzle-zod";
import {z} from "zod";

// ============================================
// ENUMS - Fixed value sets from OWL ontology
// Each enum maps to an OWL class with fixed individuals
// ============================================
// crm:EntityType - What kind of CRM entity is this? 
export const entityTypeEnum = pgEnum("entity_type", ["lead", "contact", "account", "opportunity"]);

// crm:LifecycleStage - Where is this entity in the sales journey?
export const lifecycleStageEnum = pgEnum("lifecycle_stage", ["subscriber", "lead", "mql", "sql", "opportunity", "customer", "churned", "other", ]);

// crm:LeadStatus - Current status of a lead
export const loadStatusEnum = pgEnum("lead_status", ["new", "contacted", "quallified", "unqualified", "nurturing", "converted", "lost", "dormat",]);

// crm:DealStage - Where is the deal in the pipeline?
export const dealStageEnum = pgEnum("deal_stage", [
  "prospecting", "qualification", "needs_analysis", "proposal",
  "negotiation", "closed_won", "closed_lost",
]);
// crm:ChannelType - How do we communicate?
export const channelTypeEnum = pgEnum("channel_type", [
  "email", "linkedin", "whatsapp", "sms", "web", "paid_ad", "phone",
  "in_person", "other",
]);
// crm:CampaignStatus - What state is the campaign in?
export const campaignStatusEnum = pgEnum("campaign_status", [
  "draft", "scheduled", "active", "paused", "completed", "archived",
]);
// crm:ActivityType - What kind of interaction happened?
export const activityTypeEnum = pgEnum("activity_type", [
  "email_sent", "email_received", "call", "meeting", "note",
  "task", "linkedin_message", "whatsapp_message", "sms",
  "form_submission", "page_visit", "demo", "proposal_sent",
]);
// User roles for RBAC (Role-Based Access Control)
export const userRoleEnum = pgEnum("user_role", [
  "admin", "sales_rep", "marketing_user", "csm", "viewer",
]);
// crm:ConsentStatus - GDPR/privacy consent state
export const consentStatusEnum = pgEnum("consent_status", [
  "granted", "denied", "withdrawn", "pending", "expired",
]);
// crm:PriorityLevel - How urgent is this?
export const priorityEnum = pgEnum("priority_level", [
  "critical", "high", "medium", "low",
]);

// ============================================
// CORE TABLES - Foundation of multi-tenant CRM
// ============================================

// crm:Tenant - The top-level entity. Every piece of data belongs to a tenant.
// OWL Key: tenantDomain (unique identifier)
// Think of a tenant as a company using YOUR CRM platform.
export const tenants = pgTable("tenants", {
  id: serial("id").primaryKey(),
  name: text("name").notNull(),
  domain: varchar("domain", { length: 255 }).notNull().unique(),
  settings: jsonb("settings").default({}),
  isActive: boolean("is_active").default(true).notNull(),
  createdAt: timestamp("created_at").defaultNow().notNull(),
  updatedAt: timestamp("updated_at").defaultNow().notNull(),
});

// crm:User - Someone who logs into and uses the CRM
// OWL Key: userEmail (unique per tenant)
// Users belong to a tenant and have roles (admin, sales_rep, etc.)
export const users = pgTable("users", {
  id: varchar("id").primaryKey().default(sql`gen_random_uuid()`),
  tenantId: integer("tenant_id").references(() => tenants.id).notNull(),
  username: text("username").notNull(),
  email: text("email").notNull(),
  firstName: text("first_name"),
  lastName: text("last_name"),
  role: userRoleEnum("role").default("viewer").notNull(),
  profileImageUrl: text("profile_image_url"),
  isActive: boolean("is_active").default(true).notNull(),
  lastLoginAt: timestamp("last_login_at"),
  createdAt: timestamp("created_at").defaultNow().notNull(),
  updatedAt: timestamp("updated_at").defaultNow().notNull(),
}, (table) => [
  uniqueIndex("users_tenant_email_idx").on(table.tenantId, table.email),
]);

// Insert schemas - used to validate data BEFORE it hits the database
export const insertTenantSchema = createInsertSchema(tenants).omit({
  id: true,
  createdAt: true,
  updatedAt: true,
});

export const insertUserSchema = createInsertSchema(users).omit({
  id: true,
  createdAt: true,
  updatedAt: true,
  lastLoginAt: true,
});

// Types - used throughout the app for type safety
export type InsertTenant = z.infer<typeof insertTenantSchema>;
export type Tenant = typeof tenants.$inferSelect;
export type InsertUser = z.infer<typeof insertUserSchema>;
export type User = typeof users.$inferSelect;