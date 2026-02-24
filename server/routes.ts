import type { Express, Request, Response, NextFunction } from "express";
import { type Server } from "http";
import { storage } from "./storage";
import {
  setupAuth,
  isAuthenticated,
  registerAuthRoutes,
} from "./replit_integrations/auth";
import { computeLeadScores, computeCampaignMetrics, computePipelineForecast } from "./cache";
import {
  insertSysTenantSchema,
  insertAccountSchema,
  insertContactSchema,
  insertDealSchema,
  insertActivitySchema,
  insertConsentRecordSchema,
  insertEngagementEventSchema,
  insertCampaignSchema,
  insertTenantSegmentSchema,
  insertTenantPipelineSchema,
  insertAuthUserSchema,
  insertAuditLogSchema,
  insertCampaignStepSchema,
  insertCampaignRecipientSchema,
  insertTenantTerritorySchema,
  insertContentAssetSchema,
  insertContractSchema,
} from "@shared/schema";
import { z } from "zod";

declare global {
  namespace Express {
    interface Request {
      crmUser?: {
        id: string;
        tenantId: string;
        email: string;
        roleId: string | null;
        firstName: string | null;
        lastName: string | null;
      };
    }
  }
}

function handleError(res: Response, error: unknown) {
  if (error instanceof z.ZodError) {
    return res
      .status(400)
      .json({ error: "Validation failed", details: error.errors });
  }
  console.error(error);
  return res.status(500).json({ error: "Internal server error" });
}

async function resolveCrmUser(req: Request, res: Response, next: NextFunction) {
  try {
    const user = req.user as any;
    if (!user?.claims?.email) {
      return res.status(401).json({ error: "No authenticated user" });
    }
    const email = user.claims.email as string;

    let crmUser = await storage.getAuthUserByEmail(email);

    if (!crmUser) {
      let defaultTenant = await storage.getTenantBySlug("default");
      if (!defaultTenant) {
        defaultTenant = await storage.createTenant({
          tenantSlug: "default",
          displayName: "Default Organization",
          planTier: "free",
          status: "active",
        });
      }

      crmUser = await storage.createAuthUser({
        tenantId: defaultTenant.id,
        email: email,
        firstName: user.claims.first_name || null,
        lastName: user.claims.last_name || null,
        isActive: true,
        isVerified: true,
        roleId: null,
      });
      console.log(
        `[Auth] Auto-provisioned CRM user: ${email} → tenant: ${defaultTenant.tenantSlug}`,
      );
    } else {
      await storage.updateAuthUser(crmUser.id, { lastLoginAt: new Date() } as any);
    }

    req.crmUser = {
      id: crmUser.id,
      tenantId: crmUser.tenantId,
      email: crmUser.email,
      roleId: crmUser.roleId,
      firstName: crmUser.firstName,
      lastName: crmUser.lastName,
    };
    next();
  } catch (error) {
    console.error("[Auth] CRM user resolution failed:", error);
    return res.status(500).json({ error: "Authentication error" });
  }
}

export async function registerRoutes(
  httpServer: Server,
  app: Express,
): Promise<Server> {
  await setupAuth(app);
  registerAuthRoutes(app);

  // =========================================================================
  // AUTH — Current User Profile
  // =========================================================================

  app.get("/api/auth/me", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      if (!req.crmUser) {
        return res.status(401).json({ error: "Not authenticated" });
      }
      res.json({
        user: req.crmUser,
        replitProfile: {
          email: (req.user as any)?.claims?.email,
          firstName: (req.user as any)?.claims?.first_name,
          lastName: (req.user as any)?.claims?.last_name,
          profileImage: (req.user as any)?.claims?.profile_image_url,
        },
      });
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 1 — Reference Data (read-only, public)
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
  // TIER 1 — Tenants (public for now)
  // =========================================================================

  app.get("/api/tenants", async (_req, res) => {
    try {
      const data = await storage.listTenants();
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/tenants", async (req, res) => {
    try {
      const validated = insertSysTenantSchema.parse(req.body);
      const tenant = await storage.createTenant(validated);
      res.status(201).json(tenant);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/tenants/:id", async (req, res) => {
    try {
      const tenant = await storage.getTenant(req.params.id as string);
      if (!tenant) return res.status(404).json({ error: "Tenant not found" });
      res.json(tenant);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 2 — Accounts (protected)
  // =========================================================================

  app.get("/api/accounts", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const search = req.query.search as string | undefined;
      if (search) {
        const data = await storage.searchAccounts(tenantId, search);
        return res.json(data);
      }
      const data = await storage.listAccounts(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/accounts", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertAccountSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const account = await storage.createAccount(validated);
      res.status(201).json(account);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/accounts/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const account = await storage.getAccount(req.params.id as string);
      if (!account) return res.status(404).json({ error: "Account not found" });
      if (account.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      res.json(account);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.patch("/api/accounts/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const existing = await storage.getAccount(req.params.id as string);
      if (!existing) return res.status(404).json({ error: "Account not found" });
      if (existing.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const account = await storage.updateAccount(req.params.id as string, req.body);
      res.json(account);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 2 — Contacts (protected)
  // =========================================================================

  app.get("/api/contacts", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const accountId = req.query.accountId as string | undefined;
      if (accountId) {
        const account = await storage.getAccount(accountId);
        if (!account || account.tenantId !== tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        const data = await storage.listContactsByAccount(accountId);
        return res.json(data);
      }
      const search = req.query.search as string | undefined;
      if (search) {
        const data = await storage.searchContacts(tenantId, search);
        return res.json(data);
      }
      const data = await storage.listContacts(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/contacts", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertContactSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const contact = await storage.createContact(validated);
      res.status(201).json(contact);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/contacts/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const contact = await storage.getContact(req.params.id as string);
      if (!contact) return res.status(404).json({ error: "Contact not found" });
      if (contact.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      res.json(contact);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.patch("/api/contacts/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const existing = await storage.getContact(req.params.id as string);
      if (!existing) return res.status(404).json({ error: "Contact not found" });
      if (existing.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const contact = await storage.updateContact(req.params.id as string, req.body);
      res.json(contact);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 2 — Deals (protected)
  // =========================================================================

  app.get("/api/deals", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const accountId = req.query.accountId as string | undefined;
      if (accountId) {
        const account = await storage.getAccount(accountId);
        if (!account || account.tenantId !== tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        const data = await storage.listDealsByAccount(accountId);
        return res.json(data);
      }
      const data = await storage.listDeals(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/deals", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertDealSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const deal = await storage.createDeal(validated);
      res.status(201).json(deal);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/deals/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const deal = await storage.getDeal(req.params.id as string);
      if (!deal) return res.status(404).json({ error: "Deal not found" });
      if (deal.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      res.json(deal);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.patch("/api/deals/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const existing = await storage.getDeal(req.params.id as string);
      if (!existing) return res.status(404).json({ error: "Deal not found" });
      if (existing.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const deal = await storage.updateDeal(req.params.id as string, req.body);
      res.json(deal);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 2 — Activities (protected)
  // =========================================================================

  app.get("/api/activities", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const contactId = req.query.contactId as string | undefined;
      if (contactId) {
        const contact = await storage.getContact(contactId);
        if (!contact || contact.tenantId !== tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        const data = await storage.listActivitiesByContact(contactId);
        return res.json(data);
      }
      const dealId = req.query.dealId as string | undefined;
      if (dealId) {
        const deal = await storage.getDeal(dealId);
        if (!deal || deal.tenantId !== tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        const data = await storage.listActivitiesByDeal(dealId);
        return res.json(data);
      }
      const data = await storage.listActivities(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/activities", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertActivitySchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const activity = await storage.createActivity(validated);
      res.status(201).json(activity);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 2 — Engagement Events (protected)
  // =========================================================================

  app.get("/api/engagement-events", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const contactId = req.query.contactId as string | undefined;
      const data = await storage.listEngagementEvents(tenantId, contactId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/engagement-events", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertEngagementEventSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const event = await storage.createEngagementEvent(validated);
      res.status(201).json(event);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 2 — Consent Records (protected)
  // =========================================================================

  app.get("/api/consent/:contactId", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const contactId = req.params.contactId as string;
      const contact = await storage.getContact(contactId);
      if (!contact || contact.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const data = await storage.getConsentByContact(contactId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/consent", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertConsentRecordSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const record = await storage.upsertConsent(validated);
      res.status(201).json(record);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 3 — Campaigns (protected)
  // =========================================================================

  app.get("/api/campaigns", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const data = await storage.listCampaigns(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/campaigns", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertCampaignSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const campaign = await storage.createCampaign(validated);
      res.status(201).json(campaign);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/campaigns/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const campaign = await storage.getCampaign(req.params.id as string);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      if (campaign.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      res.json(campaign);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.patch("/api/campaigns/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const existing = await storage.getCampaign(req.params.id as string);
      if (!existing) return res.status(404).json({ error: "Campaign not found" });
      if (existing.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const campaign = await storage.updateCampaign(req.params.id as string, req.body);
      res.json(campaign);
    } catch (e) {
      handleError(res, e);
    }
  });

  
  // =========================================================================
  // TIER 3 — Campaign Steps (nested under campaigns, protected)
  // =========================================================================

  app.get("/api/campaigns/:campaignId/steps", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const campaign = await storage.getCampaign(req.params.campaignId as string);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      if (campaign.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const data = await storage.listCampaignSteps(req.params.campaignId as string);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/campaigns/:campaignId/steps", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const campaign = await storage.getCampaign(req.params.campaignId as string);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      if (campaign.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const validated = insertCampaignStepSchema.parse({
        ...req.body,
        campaignId: req.params.campaignId,
      });
      const step = await storage.createCampaignStep(validated);
      res.status(201).json(step);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.patch("/api/campaigns/:campaignId/steps/:stepId", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const campaign = await storage.getCampaign(req.params.campaignId as string);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      if (campaign.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const step = await storage.updateCampaignStep(req.params.stepId as string, req.body);
      if (!step) return res.status(404).json({ error: "Step not found" });
      res.json(step);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.delete("/api/campaigns/:campaignId/steps/:stepId", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const campaign = await storage.getCampaign(req.params.campaignId as string);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      if (campaign.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      await storage.deleteCampaignStep(req.params.stepId as string);
      res.status(204).end();
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 3 — Campaign Recipients (nested under campaigns, protected)
  // =========================================================================

  app.get("/api/campaigns/:campaignId/recipients", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const campaign = await storage.getCampaign(req.params.campaignId as string);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      if (campaign.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const data = await storage.listCampaignRecipients(req.params.campaignId as string);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/campaigns/:campaignId/recipients", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const campaign = await storage.getCampaign(req.params.campaignId as string);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      if (campaign.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const validated = insertCampaignRecipientSchema.parse({
        ...req.body,
        campaignId: req.params.campaignId,
      });
      const recipient = await storage.createCampaignRecipient(validated);
      res.status(201).json(recipient);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.patch("/api/campaigns/:campaignId/recipients/:recipientId", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const campaign = await storage.getCampaign(req.params.campaignId as string);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      if (campaign.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const recipient = await storage.updateCampaignRecipient(req.params.recipientId as string, req.body);
      if (!recipient) return res.status(404).json({ error: "Recipient not found" });
      res.json(recipient);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 3 — Contracts (protected)
  // =========================================================================

  app.get("/api/contracts", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const dealId = req.query.dealId as string | undefined;
      if (dealId) {
        const deal = await storage.getDeal(dealId);
        if (!deal || deal.tenantId !== tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        const data = await storage.listContractsByDeal(dealId);
        return res.json(data);
      }
      const data = await storage.listContracts(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/contracts", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertContractSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const contract = await storage.createContract(validated);
      res.status(201).json(contract);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/contracts/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const contract = await storage.getContract(req.params.id as string);
      if (!contract) return res.status(404).json({ error: "Contract not found" });
      if (contract.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      res.json(contract);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.patch("/api/contracts/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const existing = await storage.getContract(req.params.id as string);
      if (!existing) return res.status(404).json({ error: "Contract not found" });
      if (existing.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const contract = await storage.updateContract(req.params.id as string, req.body);
      res.json(contract);
    } catch (e) {
      handleError(res, e);
    }
  });

  
  // =========================================================================
  // TIER 3 — Territories (protected)
  // =========================================================================

  app.get("/api/territories", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const data = await storage.listTerritories(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/territories", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertTenantTerritorySchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const territory = await storage.createTerritory(validated);
      res.status(201).json(territory);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/territories/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const territory = await storage.getTerritory(req.params.id as string);
      if (!territory) return res.status(404).json({ error: "Territory not found" });
      if (territory.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      res.json(territory);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.patch("/api/territories/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const existing = await storage.getTerritory(req.params.id as string);
      if (!existing) return res.status(404).json({ error: "Territory not found" });
      if (existing.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const territory = await storage.updateTerritory(req.params.id as string, req.body);
      res.json(territory);
    } catch (e) {
      handleError(res, e);
    }
  });




  
  // =========================================================================
  // TIER 3 — Segments (protected)
  // =========================================================================

  app.get("/api/segments", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const data = await storage.listSegments(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/segments", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertTenantSegmentSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const segment = await storage.createSegment(validated);
      res.status(201).json(segment);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 3 — Pipelines (protected)
  // =========================================================================

  app.get("/api/pipelines", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const data = await storage.listPipelines(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/pipelines", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertTenantPipelineSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const pipeline = await storage.createPipeline(validated);
      res.status(201).json(pipeline);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 3 — Content Assets (protected)
  // =========================================================================

  app.get("/api/content-assets", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const data = await storage.listContentAssets(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/content-assets", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertContentAssetSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const asset = await storage.createContentAsset(validated);
      res.status(201).json(asset);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/content-assets/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const asset = await storage.getContentAsset(req.params.id as string);
      if (!asset) return res.status(404).json({ error: "Content asset not found" });
      if (asset.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      res.json(asset);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.patch("/api/content-assets/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const existing = await storage.getContentAsset(req.params.id as string);
      if (!existing) return res.status(404).json({ error: "Content asset not found" });
      if (existing.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const asset = await storage.updateContentAsset(req.params.id as string, req.body);
      res.json(asset);
    } catch (e) {
      handleError(res, e);
    }
  });



  
  // =========================================================================
  // TIER 4 — Auth Users (protected)
  // =========================================================================

  app.get("/api/auth/users", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const data = await storage.listAuthUsers(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/auth/users", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertAuthUserSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const user = await storage.createAuthUser(validated);
      res.status(201).json(user);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/auth/users/:id", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const user = await storage.getAuthUser(req.params.id as string);
      if (!user) return res.status(404).json({ error: "User not found" });
      if (user.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      res.json(user);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 4 — Roles (protected)
  // =========================================================================

  app.get("/api/auth/roles", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const data = await storage.listRoles(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 4 — Audit Logs (protected)
  // =========================================================================

  app.get("/api/audit-logs", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const limit = parseInt(req.query.limit as string) || 50;
      const data = await storage.listAuditLogs(tenantId, limit);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/audit-logs", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const validated = insertAuditLogSchema.parse({
        ...req.body,
        tenantId: req.crmUser!.tenantId,
      });
      const log = await storage.createAuditLog(validated);
      res.status(201).json(log);
    } catch (e) {
      handleError(res, e);
    }
  });
  // =========================================================================
  // TIER 5 — Analytics / Cache (protected)
  // =========================================================================

  app.get("/api/analytics/lead-scores", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const data = await storage.getLeadScores(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/analytics/campaign-metrics/:campaignId", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const campaign = await storage.getCampaign(req.params.campaignId as string);
      if (!campaign) return res.status(404).json({ error: "Campaign not found" });
      if (campaign.tenantId !== req.crmUser!.tenantId) {
        return res.status(403).json({ error: "Access denied" });
      }
      const data = await storage.getCampaignMetrics(req.params.campaignId as string);
      if (!data) return res.json({});
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.get("/api/analytics/pipeline-forecast", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const data = await storage.getPipelineForecast(tenantId);
      res.json(data);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.post("/api/analytics/recompute", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const [leads, campaigns, forecasts] = await Promise.all([
        computeLeadScores(tenantId),
        computeCampaignMetrics(tenantId),
        computePipelineForecast(tenantId),
      ]);
      res.json({
        message: "Cache recomputed",
        results: {
          leadScoresComputed: leads,
          campaignMetricsComputed: campaigns,
          pipelineForecastsComputed: forecasts,
        },
      });
    } catch (e) {
      handleError(res, e);
    }
  });
  return httpServer;
}
