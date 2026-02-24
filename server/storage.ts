import { eq, and, ilike, desc, sql } from "drizzle-orm";
import { db } from "./db";
import {
  sysTenants, sysBrands, sysChannels,
  sysLifecycleStages, sysDealStages, sysEventTypes,
  accounts, contacts, deals, activities, consentRecords, engagementEvents,
  campaigns, campaignSteps, campaignRecipients, tenantSegments,
  tenantPipelines, tenantTerritories,
  contentAssets, contracts,
  authUsers, authRoles, auditLog,
  cacheLeadScores, cacheCampaignMetrics, cachePipelineForecast,
  type SysTenant, type InsertSysTenant,
  type SysBrand,
  type SysChannel, type SysLifecycleStage, type SysDealStage, type SysEventType,
  type Account, type InsertAccount,
  type Contact, type InsertContact,
  type Contract, type InsertContract,
  type Deal, type InsertDeal,
  type Activity, type InsertActivity,
  type ContentAsset, type InsertContentAsset,
  type ConsentRecord, type InsertConsentRecord,
  type EngagementEvent, type InsertEngagementEvent,
  type Campaign, type InsertCampaign,
  type CampaignRecipient, type InsertCampaignRecipient,
  type CampaignStep, type InsertCampaignStep,
  type TenantTerritory, type InsertTenantTerritory,
  type TenantSegment, type InsertTenantSegment,
  type TenantPipeline, type InsertTenantPipeline,
  type AuthUser, type InsertAuthUser,
  type AuthRole,
  type AuditLog, type InsertAuditLog,
} from "@shared/schema";

export interface IStorage {
  // Tier 1 — Reference data (read-only after seed)
  getChannels(): Promise<SysChannel[]>;
  getLifecycleStages(): Promise<SysLifecycleStage[]>;
  getDealStages(): Promise<SysDealStage[]>;
  getEventTypes(): Promise<SysEventType[]>;
  getBrands(): Promise<SysBrand[]>;

  // Tier 1 — Tenants
  createTenant(data: InsertSysTenant): Promise<SysTenant>;
  getTenant(id: string): Promise<SysTenant | undefined>;
  listTenants(): Promise<SysTenant[]>;
  getTenantBySlug(slug: string):
  Promise<SysTenant | undefined>;

  
  // Tier 2 — Accounts
  createAccount(data: InsertAccount): Promise<Account>;
  getAccount(id: string): Promise<Account | undefined>;
  listAccounts(tenantId: string): Promise<Account[]>;
  updateAccount(id: string, data: Partial<InsertAccount>): Promise<Account | undefined>;
  searchAccounts(tenantId: string, query: string): Promise<Account[]>;

  // Tier 2 — Contacts
  createContact(data: InsertContact): Promise<Contact>;
  getContact(id: string): Promise<Contact | undefined>;
  listContacts(tenantId: string): Promise<Contact[]>;
  listContactsByAccount(accountId: string): Promise<Contact[]>;
  updateContact(id: string, data: Partial<InsertContact>): Promise<Contact | undefined>;
  searchContacts(tenantId: string, query: string): Promise<Contact[]>;

  // Tier 2 — Deals
  createDeal(data: InsertDeal): Promise<Deal>;
  getDeal(id: string): Promise<Deal | undefined>;
  listDeals(tenantId: string): Promise<Deal[]>;
  listDealsByAccount(accountId: string): Promise<Deal[]>;
  updateDeal(id: string, data: Partial<InsertDeal>): Promise<Deal | undefined>;

  // Tier 2 — Activities
  createActivity(data: InsertActivity): Promise<Activity>;
  listActivities(tenantId: string): Promise<Activity[]>;
  listActivitiesByContact(contactId: string): Promise<Activity[]>;
  listActivitiesByDeal(dealId: string): Promise<Activity[]>;

  // Tier 2 — Engagement Events
  createEngagementEvent(data: InsertEngagementEvent): Promise<EngagementEvent>;
  listEngagementEvents(tenantId: string, contactId?: string): Promise<EngagementEvent[]>;

  // Tier 2 — Consent
  getConsentByContact(contactId: string): Promise<ConsentRecord[]>;
  upsertConsent(data: InsertConsentRecord): Promise<ConsentRecord>;

  // Tier 3 — Campaigns
  createCampaign(data: InsertCampaign): Promise<Campaign>;
  getCampaign(id: string): Promise<Campaign | undefined>;
  listCampaigns(tenantId: string): Promise<Campaign[]>;
  updateCampaign(id: string, data: Partial<InsertCampaign>): Promise<Campaign | undefined>;

// Inside IStorage interface...

// Tier 3 — Campaign Steps
createCampaignStep(data: InsertCampaignStep): Promise<CampaignStep>;
listCampaignSteps(campaignId: string): Promise<CampaignStep[]>;
updateCampaignStep(id: string, data: Partial<InsertCampaignStep>): Promise<CampaignStep | undefined>;
deleteCampaignStep(id: string): Promise<void>;

// Tier 3 — Campaign Recipients
createCampaignRecipient(data: InsertCampaignRecipient): Promise<CampaignRecipient>;
listCampaignRecipients(campaignId: string): Promise<CampaignRecipient[]>;
updateCampaignRecipient(id: string, data: Partial<InsertCampaignRecipient>): Promise<CampaignRecipient | undefined>;

// Tier 3 — Territories
createTerritory(data: InsertTenantTerritory): Promise<TenantTerritory>;
listTerritories(tenantId: string): Promise<TenantTerritory[]>;
updateTerritory(id: string, data: Partial<InsertTenantTerritory>): Promise<TenantTerritory | undefined>;
getTerritory(id: string): Promise<TenantTerritory | undefined>;

// Tier 3 — Content Assets
createContentAsset(data: InsertContentAsset): Promise<ContentAsset>;
listContentAssets(tenantId: string): Promise<ContentAsset[]>;
getContentAsset(id: string): Promise<ContentAsset | undefined>;
updateContentAsset(id: string, data: Partial<InsertContentAsset>): Promise<ContentAsset | undefined>;

// Tier 3 — Contracts
createContract(data: InsertContract): Promise<Contract>;
listContracts(tenantId: string): Promise<Contract[]>;
getContract(id: string): Promise<Contract | undefined>;
updateContract(id: string, data: Partial<InsertContract>): Promise<Contract | undefined>;
listContractsByDeal(dealId: string): Promise<Contract[]>;
  // Tier 3 — Segments
  createSegment(data: InsertTenantSegment): Promise<TenantSegment>;
  listSegments(tenantId: string): Promise<TenantSegment[]>;

  // Tier 3 — Pipelines
  createPipeline(data: InsertTenantPipeline): Promise<TenantPipeline>;
  listPipelines(tenantId: string): Promise<TenantPipeline[]>;

  // Tier 4 — Auth Users
  createAuthUser(data: InsertAuthUser): Promise<AuthUser>;
  getAuthUser(id: string): Promise<AuthUser | undefined>;
  getAuthUserByEmail(email: string): Promise<AuthUser | undefined>;
  updateAuthUser(id: string, data: Partial<InsertAuthUser>): Promise<AuthUser | undefined>;
  listAuthUsers(tenantId: string): Promise<AuthUser[]>;

  // Tier 4 — Roles
  listRoles(tenantId?: string): Promise<AuthRole[]>;

  // Tier 4 — Audit
  createAuditLog(data: InsertAuditLog): Promise<AuditLog>;
  listAuditLogs(tenantId: string, limit?: number): Promise<AuditLog[]>;

  // Tier 5 — Cache (read-only, computed by cache.ts)
  getLeadScores(tenantId: string): Promise<any[]>;
  getCampaignMetrics(campaignId: string): Promise<any | undefined>;
  getPipelineForecast(tenantId: string): Promise<any[]>;
}

export class DatabaseStorage implements IStorage {

  // ---- Tier 1 Reference ----
  async getChannels() {
    return db.select().from(sysChannels);
  }
  async getLifecycleStages() {
    return db.select().from(sysLifecycleStages).orderBy(sysLifecycleStages.sortOrder);
  }
  async getDealStages() {
    return db.select().from(sysDealStages).orderBy(sysDealStages.sortOrder);
  }
  async getEventTypes() {
    return db.select().from(sysEventTypes);
  }
  async getBrands() {
    return db.select().from(sysBrands);
  }

  // ---- Tier 1 Tenants ----
  async createTenant(data: InsertSysTenant) {
    const [tenant] = await db.insert(sysTenants).values(data).returning();
    return tenant;
  }
  async getTenant(id: string) {
    const [tenant] = await db.select().from(sysTenants).where(eq(sysTenants.id, id));
    return tenant;
  }
async getTenantBySlug(slug: string){
  const [tenant] = await
  db.select().from(sysTenants).where(eq(sysTenants.tenantSlug, slug));
  return tenant;
}
  
  async listTenants() {
    return db.select().from(sysTenants);
  }

  // ---- Tier 2 Accounts ----
  async createAccount(data: InsertAccount) {
    const [account] = await db.insert(accounts).values(data).returning();
    return account;
  }
  async getAccount(id: string) {
    const [account] = await db.select().from(accounts).where(eq(accounts.id, id));
    return account;
  }
  async listAccounts(tenantId: string) {
    return db.select().from(accounts).where(eq(accounts.tenantId, tenantId)).orderBy(desc(accounts.createdAt));
  }
  async updateAccount(id: string, data: Partial<InsertAccount>) {
    const [account] = await db.update(accounts).set({ ...data, updatedAt: new Date() }).where(eq(accounts.id, id)).returning();
    return account;
  }
  async searchAccounts(tenantId: string, query: string) {
    return db.select().from(accounts).where(
      and(eq(accounts.tenantId, tenantId), ilike(accounts.accountName, `%${query}%`))
    );
  }

  // ---- Tier 2 Contacts ----
  async createContact(data: InsertContact) {
    const [contact] = await db.insert(contacts).values(data).returning();
    return contact;
  }
  async getContact(id: string) {
    const [contact] = await db.select().from(contacts).where(eq(contacts.id, id));
    return contact;
  }
  async listContacts(tenantId: string) {
    return db.select().from(contacts).where(eq(contacts.tenantId, tenantId)).orderBy(desc(contacts.createdAt));
  }
  async listContactsByAccount(accountId: string) {
    return db.select().from(contacts).where(eq(contacts.accountId, accountId));
  }
  async updateContact(id: string, data: Partial<InsertContact>) {
    const [contact] = await db.update(contacts).set({ ...data, updatedAt: new Date() }).where(eq(contacts.id, id)).returning();
    return contact;
  }
  async searchContacts(tenantId: string, query: string) {
    return db.select().from(contacts).where(
      and(eq(contacts.tenantId, tenantId), ilike(contacts.email, `%${query}%`))
    );
  }

  // ---- Tier 2 Deals ----
  async createDeal(data: InsertDeal) {
    const [deal] = await db.insert(deals).values(data).returning();
    return deal;
  }
  async getDeal(id: string) {
    const [deal] = await db.select().from(deals).where(eq(deals.id, id));
    return deal;
  }
  async listDeals(tenantId: string) {
    return db.select().from(deals).where(eq(deals.tenantId, tenantId)).orderBy(desc(deals.createdAt));
  }
  async listDealsByAccount(accountId: string) {
    return db.select().from(deals).where(eq(deals.accountId, accountId));
  }
  async updateDeal(id: string, data: Partial<InsertDeal>) {
    const [deal] = await db.update(deals).set({ ...data, updatedAt: new Date() }).where(eq(deals.id, id)).returning();
    return deal;
  }

  // ---- Tier 2 Activities ----
  async createActivity(data: InsertActivity) {
    const [activity] = await db.insert(activities).values(data).returning();
    return activity;
  }
  async listActivities(tenantId: string) {
    return db.select().from(activities).where(eq(activities.tenantId, tenantId)).orderBy(desc(activities.createdAt));
  }
  async listActivitiesByContact(contactId: string) {
    return db.select().from(activities).where(eq(activities.contactId, contactId)).orderBy(desc(activities.createdAt));
  }
  async listActivitiesByDeal(dealId: string) {
    return db.select().from(activities).where(eq(activities.dealId, dealId)).orderBy(desc(activities.createdAt));
  }

  // ---- Tier 2 Engagement Events ----
  async createEngagementEvent(data: InsertEngagementEvent) {
    const [event] = await db.insert(engagementEvents).values(data).returning();
    return event;
  }
  async listEngagementEvents(tenantId: string, contactId?: string) {
    if (contactId) {
      return db.select().from(engagementEvents).where(
        and(eq(engagementEvents.tenantId, tenantId), eq(engagementEvents.contactId, contactId))
      ).orderBy(desc(engagementEvents.occurredAt));
    }
    return db.select().from(engagementEvents).where(eq(engagementEvents.tenantId, tenantId)).orderBy(desc(engagementEvents.occurredAt));
  }

  // ---- Tier 2 Consent ----
  async getConsentByContact(contactId: string) {
    return db.select().from(consentRecords).where(eq(consentRecords.contactId, contactId));
  }
  async upsertConsent(data: InsertConsentRecord) {
    const [record] = await db.insert(consentRecords).values(data)
      .onConflictDoUpdate({
        target: [consentRecords.contactId, consentRecords.channelId],
        set: { consentStatus: data.consentStatus, consentGivenAt: data.consentGivenAt },
      }).returning();
    return record;
  }

  // ---- Tier 3 Campaign Steps ----
  async createCampaignStep(data: InsertCampaignStep) {
    const [step] = await db.insert(campaignSteps).values(data).returning();
    return step;
  }
  async listCampaignSteps(campaignId: string) {
    return db.select().from(campaignSteps)
      .where(eq(campaignSteps.campaignId, campaignId))
      .orderBy(campaignSteps.stepOrder);
  }
  async updateCampaignStep(id: string, data: Partial<InsertCampaignStep>) {
    const [step] = await db.update(campaignSteps).set(data).where(eq(campaignSteps.id, id)).returning();
    return step;
  }
  async deleteCampaignStep(id: string) {
    await db.delete(campaignSteps).where(eq(campaignSteps.id, id));
  }
  // ---- Tier 3 Campaign Recipients ----
  async createCampaignRecipient(data: InsertCampaignRecipient) {
    const [recipient] = await db.insert(campaignRecipients).values(data).returning();
    return recipient;
  }
  async listCampaignRecipients(campaignId: string) {
    return db.select().from(campaignRecipients)
      .where(eq(campaignRecipients.campaignId, campaignId));
  }
  async updateCampaignRecipient(id: string, data: Partial<InsertCampaignRecipient>) {
    const [recipient] = await db.update(campaignRecipients).set(data).where(eq(campaignRecipients.id, id)).returning();
    return recipient;
  }
  // ---- Tier 3 Territories ----
  async createTerritory(data: InsertTenantTerritory) {
    const [territory] = await db.insert(tenantTerritories).values(data).returning();
    return territory;
  }
  async listTerritories(tenantId: string) {
    return db.select().from(tenantTerritories)
      .where(eq(tenantTerritories.tenantId, tenantId));
  }
  async getTerritory(id: string) {
    const [territory] = await db.select().from(tenantTerritories).where(eq(tenantTerritories.id, id));
    return territory;
  }
  async updateTerritory(id: string, data: Partial<InsertTenantTerritory>) {
    const [territory] = await db.update(tenantTerritories).set(data).where(eq(tenantTerritories.id, id)).returning();
    return territory;
  }
  // ---- Tier 3 Content Assets ----
  async createContentAsset(data: InsertContentAsset) {
    const [asset] = await db.insert(contentAssets).values(data).returning();
    return asset;
  }
  async listContentAssets(tenantId: string) {
    return db.select().from(contentAssets)
      .where(eq(contentAssets.tenantId, tenantId))
      .orderBy(desc(contentAssets.createdAt));
  }
  async getContentAsset(id: string) {
    const [asset] = await db.select().from(contentAssets).where(eq(contentAssets.id, id));
    return asset;
  }
  async updateContentAsset(id: string, data: Partial<InsertContentAsset>) {
    const [asset] = await db.update(contentAssets).set(data).where(eq(contentAssets.id, id)).returning();
    return asset;
  }
  // ---- Tier 3 Contracts ----
  async createContract(data: InsertContract) {
    const [contract] = await db.insert(contracts).values(data).returning();
    return contract;
  }
  async listContracts(tenantId: string) {
    return db.select().from(contracts)
      .where(eq(contracts.tenantId, tenantId));
  }
  async getContract(id: string) {
    const [contract] = await db.select().from(contracts).where(eq(contracts.id, id));
    return contract;
  }
  async updateContract(id: string, data: Partial<InsertContract>) {
    const [contract] = await db.update(contracts).set(data).where(eq(contracts.id, id)).returning();
    return contract;
  }
  async listContractsByDeal(dealId: string) {
    return db.select().from(contracts)
      .where(eq(contracts.dealId, dealId));
  }
  
  async createCampaign(data: InsertCampaign) {
    const [campaign] = await db.insert(campaigns).values(data).returning();
    return campaign;
  }
  async getCampaign(id: string) {
    const [campaign] = await db.select().from(campaigns).where(eq(campaigns.id, id));
    return campaign;
  }
  async listCampaigns(tenantId: string) {
    return db.select().from(campaigns).where(eq(campaigns.tenantId, tenantId)).orderBy(desc(campaigns.createdAt));
  }
  async updateCampaign(id: string, data: Partial<InsertCampaign>) {
    const [campaign] = await db.update(campaigns).set(data).where(eq(campaigns.id, id)).returning();
    return campaign;
  }

  // ---- Tier 3 Segments ----
  async createSegment(data: InsertTenantSegment) {
    const [segment] = await db.insert(tenantSegments).values(data).returning();
    return segment;
  }
  async listSegments(tenantId: string) {
    return db.select().from(tenantSegments).where(eq(tenantSegments.tenantId, tenantId));
  }

  // ---- Tier 3 Pipelines ----
  async createPipeline(data: InsertTenantPipeline) {
    const [pipeline] = await db.insert(tenantPipelines).values(data).returning();
    return pipeline;
  }
  async listPipelines(tenantId: string) {
    return db.select().from(tenantPipelines).where(eq(tenantPipelines.tenantId, tenantId));
  }

  // ---- Tier 4 Auth ----
  async createAuthUser(data: InsertAuthUser) {
    const [user] = await db.insert(authUsers).values(data).returning();
    return user;
  }
  async getAuthUser(id: string) {
    const [user] = await db.select().from(authUsers).where(eq(authUsers.id, id));
    return user;
  }
  async getAuthUserByEmail(email: string) {
    const [user] = await db.select().from(authUsers).where(eq(authUsers.email, email));
    return user;
  }
  async updateAuthUser(id: string, data: Partial<InsertAuthUser>) {
    const [user] = await db.update(authUsers).set(data).where(eq(authUsers.id, id)).returning();
    return user;
  }
  async listAuthUsers(tenantId: string) {
    return db.select().from(authUsers).where(eq(authUsers.tenantId, tenantId));
  }

  // ---- Tier 4 Roles ----
  async listRoles(tenantId?: string) {
    if (tenantId) {
      return db.select().from(authRoles).where(
        sql`${authRoles.tenantId} = ${tenantId} OR ${authRoles.isSystemRole} = true`
      );
    }
    return db.select().from(authRoles);
  }

  // ---- Tier 4 Audit ----
  async createAuditLog(data: InsertAuditLog) {
    const [log] = await db.insert(auditLog).values(data).returning();
    return log;
  }
  async listAuditLogs(tenantId: string, limit = 50) {
    return db.select().from(auditLog)
      .where(eq(auditLog.tenantId, tenantId))
      .orderBy(desc(auditLog.createdAt))
      .limit(limit);
    
  }
  // Tier 5 — Cache reads
  async getLeadScores(tenantId: string) {
    return db.select().from(cacheLeadScores).where(eq(cacheLeadScores.tenantId, tenantId)).orderBy(desc(cacheLeadScores.totalScore));
  }

  async getCampaignMetrics(campaignId: string) {
    const rows = await db.select().from(cacheCampaignMetrics).where(eq(cacheCampaignMetrics.campaignId, campaignId));
    return rows[0];
  }

  async getPipelineForecast(tenantId: string) {
    return db.select().from(cachePipelineForecast).where(eq(cachePipelineForecast.tenantId, tenantId)).orderBy(desc(cachePipelineForecast.computedAt));
  }
}


export const storage = new DatabaseStorage();
