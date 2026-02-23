import type { Express, Request, Response } from "express";
import { createServer, type Server } from "http";
import { storage } from "./storage";
import { setupAuth, registerAuthRoutes } from "./replit_integrations/auth";
import {
  insertSysTenantSchema, insertAccountSchema, insertContactSchema,
  insertDealSchema, insertActivitySchema, insertConsentRecordSchema,
  insertEngagementEventSchema, insertCampaignSchema, insertTenantSegmentSchema,
  insertTenantPipelineSchema, insertAuthUserSchema, insertAuditLogSchema,
} from "@shared/schema";
import { z } from "zod";

function handleError(res: Response, error: unknown) {
  if (error instanceof z.ZodError) {
    return res.status(400).json({ error: "Validation failed", details: error.errors });
  }
  console.error(error);
  return res.status(500).json({ error: "Internal server error" });
}

export async function registerRoutes(
  httpServer: Server,
  app: Express
): Promise<Server> {

  await setupAuth(app);
  registerAuthRoutes(app);

  // =========================================================================
  // TIER 1 — Reference Data (read-only)
  // =========================================================================

  app.get("/api/ref/channels", async (_req, res) => {
    const data = await storage.getChannels();
    res.json(data);
  });

  app.get("/api/ref/lifecycle-stages", async (_req, res) => {
    const data = await storage.getLifecycleStages();
    res.json(data);
  });

  app.get("/api/ref/deal-stages", async (_req, res) => {
    const data = await storage.getDealStages();
    res.json(data);
  });

  app.get("/api/ref/event-types", async (_req, res) => {
    const data = await storage.getEventTypes();
    res.json(data);
  });

  app.get("/api/ref/brands", async (_req, res) => {
    const data = await storage.getBrands();
    res.json(data);
  });

  // =========================================================================
  // TIER 1 — Tenants
  // =========================================================================

  app.get("/api/tenants", async (_req, res) => {
    try {
      const data = await storage.listTenants();
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/tenants", async (req, res) => {
    try {
      const validated = insertSysTenantSchema.parse(req.body);
      const tenant = await storage.createTenant(validated);
      res.status(201).json(tenant);
    } catch (e) { handleError(res, e); }
  });

  app.get("/api/tenants/:id", async (req, res) => {
    try {
      const tenant = await storage.getTenant(req.params.id);
      if (!tenant) return res.status(404).json({ error: "Tenant not found" });
      res.json(tenant);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 2 — Accounts
  // =========================================================================

  app.get("/api/accounts", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId) return res.status(400).json({ error: "tenantId required" });
      const search = req.query.search as string;
      if (search) {
        const data = await storage.searchAccounts(tenantId, search);
        return res.json(data);
      }
      const data = await storage.listAccounts(tenantId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/accounts", async (req, res) => {
    try {
      const validated = insertAccountSchema.parse(req.body);
      const account = await storage.createAccount(validated);
      res.status(201).json(account);
    } catch (e) { handleError(res, e); }
  });

  app.get("/api/accounts/:id", async (req, res) => {
    try {
      const account = await storage.getAccount(req.params.id);
      if (!account) return res.status(404).json({ error: "Account not found" });
      res.json(account);
    } catch (e) { handleError(res, e); }
  });

  app.patch("/api/accounts/:id", async (req, res) => {
    try {
      const account = await storage.updateAccount(req.params.id, req.body);
      if (!account) return res.status(404).json({ error: "Account not found" });
      res.json(account);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 2 — Contacts
  // =========================================================================

  app.get("/api/contacts", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId) return res.status(400).json({ error: "tenantId required" });
      const accountId = req.query.accountId as string;
      if (accountId) {
        const data = await storage.listContactsByAccount(accountId);
        return res.json(data);
      }
      const search = req.query.search as string;
      if (search) {
        const data = await storage.searchContacts(tenantId, search);
        return res.json(data);
      }
      const data = await storage.listContacts(tenantId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/contacts", async (req, res) => {
    try {
      const validated = insertContactSchema.parse(req.body);
      const contact = await storage.createContact(validated);
      res.status(201).json(contact);
    } catch (e) { handleError(res, e); }
  });

  app.get("/api/contacts/:id", async (req, res) => {
    try {
      const contact = await storage.getContact(req.params.id);
      if (!contact) return res.status(404).json({ error: "Contact not found" });
      res.json(contact);
    } catch (e) { handleError(res, e); }
  });

  app.patch("/api/contacts/:id", async (req, res) => {
    try {
      const contact = await storage.updateContact(req.params.id, req.body);
      if (!contact) return res.status(404).json({ error: "Contact not found" });
      res.json(contact);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 2 — Deals
  // =========================================================================

  app.get("/api/deals", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId) return res.status(400).json({ error: "tenantId required" });
      const accountId = req.query.accountId as string;
      if (accountId) {
        const data = await storage.listDealsByAccount(accountId);
        return res.json(data);
      }
      const data = await storage.listDeals(tenantId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/deals", async (req, res) => {
    try {
      const validated = insertDealSchema.parse(req.body);
      const deal = await storage.createDeal(validated);
      res.status(201).json(deal);
    } catch (e) { handleError(res, e); }
  });

  app.get("/api/deals/:id", async (req, res) => {
    try {
      const deal = await storage.getDeal(req.params.id);
      if (!deal) return res.status(404).json({ error: "Deal not found" });
      res.json(deal);
    } catch (e) { handleError(res, e); }
  });

  app.patch("/api/deals/:id", async (req, res) => {
    try {
      const deal = await storage.updateDeal(req.params.id, req.body);
      if (!deal) return res.status(404).json({ error: "Deal not found" });
      res.json(deal);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 2 — Activities
  // =========================================================================

  app.get("/api/activities", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId) return res.status(400).json({ error: "tenantId required" });
      const contactId = req.query.contactId as string;
      if (contactId) {
        const data = await storage.listActivitiesByContact(contactId);
        return res.json(data);
      }
      const dealId = req.query.dealId as string;
      if (dealId) {
        const data = await storage.listActivitiesByDeal(dealId);
        return res.json(data);
      }
      const data = await storage.listActivities(tenantId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/activities", async (req, res) => {
    try {
      const validated = insertActivitySchema.parse(req.body);
      const activity = await storage.createActivity(validated);
      res.status(201).json(activity);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 2 — Engagement Events
  // =========================================================================

  app.get("/api/engagement-events", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId) return res.status(400).json({ error: "tenantId required" });
      const contactId = req.query.contactId as string;
      const data = await storage.listEngagementEvents(tenantId, contactId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/engagement-events", async (req, res) => {
    try {
      const validated = insertEngagementEventSchema.parse(req.body);
      const event = await storage.createEngagementEvent(validated);
      res.status(201).json(event);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 2 — Consent Records
  // =========================================================================

  app.get("/api/consent/:contactId", async (req, res) => {
    try {
      const data = await storage.getConsentByContact(req.params.contactId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/consent", async (req, res) => {
    try {
      const validated = insertConsentRecordSchema.parse(req.body);
      const record = await storage.upsertConsent(validated);
      res.status(201).json(record);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 3 — Campaigns
  // =========================================================================

  app.get("/api/campaigns", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId) return res.status(400).json({ error: "tenantId required" });
      const data = await storage.listCampaigns(tenantId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/campaigns", async (req, res) => {
    try {
      const validated = insertCampaignSchema.parse(req.body);
      const campaign = await storage.createCampaign(validated);
      res.status(201).json(campaign);
    } catch (e) { handleError(res, e); }
  });

  app.get("/api/campaigns/:id", async (req, res) => {
    try {
      const campaign = await storage.getCampaign(req.params.id);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      res.json(campaign);
    } catch (e) { handleError(res, e); }
  });

  app.patch("/api/campaigns/:id", async (req, res) => {
    try {
      const campaign = await storage.updateCampaign(req.params.id, req.body);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      res.json(campaign);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 3 — Segments
  // =========================================================================

  app.get("/api/segments", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId) return res.status(400).json({ error: "tenantId required" });
      const data = await storage.listSegments(tenantId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/segments", async (req, res) => {
    try {
      const validated = insertTenantSegmentSchema.parse(req.body);
      const segment = await storage.createSegment(validated);
      res.status(201).json(segment);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 3 — Pipelines
  // =========================================================================

  app.get("/api/pipelines", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId) return res.status(400).json({ error: "tenantId required" });
      const data = await storage.listPipelines(tenantId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/pipelines", async (req, res) => {
    try {
      const validated = insertTenantPipelineSchema.parse(req.body);
      const pipeline = await storage.createPipeline(validated);
      res.status(201).json(pipeline);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 4 — Auth Users
  // =========================================================================

  app.get("/api/auth/users", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId) return res.status(400).json({ error: "tenantId required" });
      const data = await storage.listAuthUsers(tenantId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/auth/users", async (req, res) => {
    try {
      const validated = insertAuthUserSchema.parse(req.body);
      const user = await storage.createAuthUser(validated);
      res.status(201).json(user);
    } catch (e) { handleError(res, e); }
  });

  app.get("/api/auth/users/:id", async (req, res) => {
    try {
      const user = await storage.getAuthUser(req.params.id);
      if (!user) return res.status(404).json({ error: "User not found" });
      res.json(user);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 4 — Roles
  // =========================================================================

  app.get("/api/auth/roles", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      const data = await storage.listRoles(tenantId);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  // =========================================================================
  // TIER 4 — Audit Logs
  // =========================================================================

  app.get("/api/audit-logs", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId) return res.status(400).json({ error: "tenantId required" });
      const limit = parseInt(req.query.limit as string) || 50;
      const data = await storage.listAuditLogs(tenantId, limit);
      res.json(data);
    } catch (e) { handleError(res, e); }
  });

  app.post("/api/audit-logs", async (req, res) => {
    try {
      const validated = insertAuditLogSchema.parse(req.body);
      const log = await storage.createAuditLog(validated);
      res.status(201).json(log);
    } catch (e) { handleError(res, e); }
  });

  return httpServer;
}
