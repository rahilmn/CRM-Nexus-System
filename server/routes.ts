import type { Express, Request, Response, NextFunction } from "express";
import {type Server } from "http";
import { storage } from "./storage";
import {
  setupAuth,
  isAuthenticated,
  registerAuthRoutes,
} from "./replit_integrations/auth";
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
} from "@shared/schema";
import { z } from "zod";

// Typescript declaration merging//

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

function queryString(value: string | string[] | undefined): string {
  if (Array.isArray(value)) return value[0];
  return value || "";
}

// resolveCrmUser middleware//

async function resolveCrmUser(req: Request, res: Response, next: NextFunction) {
  try {
    const user = req.user as any;
    if (!user?.claims?.email) {
      return res.status(401).json({ error: "No authenticated user" });
    }
    const email = user.claims.email as string;

    //Check if this person already has a CRM identity
    let crmUser = await storage.getAuthUserByEmail(email);

    if (!crmUser) {
      //AUTO_PROVISION: First time this user logs in

      // 1. Find or create a default tenant
      let defaultTenant = await storage.getTenantBySlug("default");
      if (!defaultTenant) {
        defaultTenant = await storage.createTenant({
          tenantSlug: "default",
          displayName: "Default Organization",
          planTier: "free",
          status: "active",
        });
      }

      // 2. Create the CRM user linked to the default tenant
      crmUser = await storage.createAuthUser({
        tenantId: defaultTenant.id,
        email: email,
        firstName: user.claims.first_name || null,
        lastName: user.claims.last_name || null,
        isActive: true,
        isVerified: true,
        roleId: null, // No role assigned yet - admin can assign later
      });
      console.log(
        `[Auth] Auto-provisioned CRM user: ${email} → tenant: ${defaultTenant.tenantSlug}`,
      );
    } else {
      // Returning user — update last login timestamp
    await storage.updateAuthUser(crmUser.id, { lastLoginAt: new Date() } as any);

    // Attach CRM identity to the request for all downstream route handlers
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
      const tenant = await storage.getTenant(req.params.id);
      if (!tenant) return res.status(404).json({ error: "Tenant not found" });
      res.json(tenant);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 2 — Accounts
  // =========================================================================

  app.get("/api/accounts", async (req, res) => {
    try {
      const tenantId = req.query.tenantId as string;
      if (!tenantId)
        return res.status(400).json({ error: "tenantId required" });
      const search = req.query.search as string;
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

  app.post("/api/accounts", async (req, res) => {
    try {
      const validated = insertAccountSchema.parse(req.body);
      const account = await storage.createAccount(validated);
      res.status(201).json(account);
    } catch (e) {
      handleError(res, e);
    }
  });
  app.get(
    "/api/accounts",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const tenantId = req.crmUser!.tenantId;
        const search = req.query.search as string;
        if (search) {
          const data = await storage.searchAccounts(tenantId, search);
          return res.json(data);
        }
        const data = await storage.listAccounts(tenantId);
        res.json(data);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.post(
    "/api/accounts",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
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
    },
  );

  app.get(
    "/api/accounts/:id",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const account = await storage.getAccount(req.params.id);
        if (!account)
          return res.status(404).json({ error: "Account not found" });
        if (account.tenantId !== req.crmUser!.tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        res.json(account);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.patch(
    "/api/accounts/:id",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const existing = await storage.getAccount(req.params.id);
        if (!existing)
          return res.status(404).json({ error: "Account not found" });
        if (existing.tenantId !== req.crmUser!.tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        const account = await storage.updateAccount(req.params.id, req.body);
        res.json(account);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  // =========================================================================
  // TIER 2 — Contacts
  // =========================================================================

  app.get(
    "/api/contacts",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const tenantId = req.crmUser!.tenantId ;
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
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.post(
    "/api/contacts",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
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
    },
  );

  app.get(
    "/api/contacts/:id",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const contact = await storage.getContact(req.params.id);
        if (!contact)
          return res.status(404).json({ error: "Contact not found" });
        if (contact.tenantId !== req.crmUser!.tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        res.json(contact);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.patch(
    "/api/contacts/:id",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const existing = await storage.getContact(req.params.id);
        if (!existing)
          return res.status(404).json({ error: "Contact not found" });
        if (existing.tenantId !== req.crmUser!.tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        const contact = await storage.updateContact(req.params.id, req.body);
        res.json(contact);
      } catch (e) {
        handleError(res, e);
      }
    },
  );
  app.get("/api/contacts/:id", async (req, res) => {
    try {
      const contact = await storage.getContact(req.params.id);
      if (!contact) return res.status(404).json({ error: "Contact not found" });
      res.json(contact);
    } catch (e) {
      handleError(res, e);
    }
  });

  app.patch("/api/contacts/:id", async (req, res) => {
    try {
      const contact = await storage.updateContact(req.params.id, req.body);
      if (!contact) return res.status(404).json({ error: "Contact not found" });
      res.json(contact);
    } catch (e) {
      handleError(res, e);
    }
  });

  // =========================================================================
  // TIER 2 — Deals
  // =========================================================================

  app.get("/api/deals", isAuthenticated, resolveCrmUser, async (req, res) => {
    try {
      const tenantId = req.crmUser!.tenantId;
      const accountId = req.query.accountId as string;
      if (accountId) {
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

  app.get(
    "/api/deals/:id",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const deal = await storage.getDeal(req.params.id);
        if (!deal) return res.status(404).json({ error: "Deal not found" });
        if (deal.tenantId !== req.crmUser!.tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        res.json(deal);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.patch(
    "/api/deals/:id",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const existing = await storage.getDeal(req.params.id);
        if (!existing) return res.status(404).json({ error: "Deal not found" });
        if (existing.tenantId !== req.crmUser!.tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        const deal = await storage.updateDeal(req.params.id, req.body);
        res.json(deal);
      } catch (e) {
        handleError(res, e);
      }
    },
  );
  // =========================================================================
  // TIER 2 — Activities
  // =========================================================================

  app.get(
    "/api/activities",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const tenantId = req.crmUser!.tenantId;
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
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.post(
    "/api/activities",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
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
    },
  );

  // =========================================================================
  // TIER 2 — Engagement Events
  // =========================================================================

  app.get(
    "/api/engagement-events",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const tenantId = req.crmUser!.tenantId;
        const contactId = req.query.contactId as string;
        const data = await storage.listEngagementEvents(tenantId, contactId);
        res.json(data);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.post(
    "/api/engagement-events",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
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
    },
  );
  // =========================================================================
  // TIER 2 — Consent Records
  // =========================================================================

  app.get(
    "/api/consent/:contactId",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const data = await storage.getConsentByContact(req.params.contactId);
        res.json(data);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.post(
    "/api/consent",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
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
    },
  );

  // =========================================================================
  // TIER 3 — Campaigns
  // =========================================================================

  app.get(
    "/api/campaigns",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const tenantId = req.crmUser!.tenantId;
        const data = await storage.listCampaigns(tenantId);
        res.json(data);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.post(
    "/api/campaigns",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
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
    },
  );

  app.get(
    "/api/campaigns/:id",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const campaign = await storage.getCampaign(req.params.id);
        if (!campaign)
          return res.status(404).json({ error: "Campaign not found" });
        if (campaign.tenantId !== req.crmUser!.tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        res.json(campaign);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.patch(
    "/api/campaigns/:id",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const existing = await storage.getCampaign(req.params.id);
        if (!existing)
          return res.status(404).json({ error: "Campaign not found" });
        if (existing.tenantId !== req.crmUser!.tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        const campaign = await storage.updateCampaign(req.params.id, req.body);
        res.json(campaign);
      } catch (e) {
        handleError(res, e);
      }
    },
  );
  // =========================================================================
  // TIER 3 — Segments
  // =========================================================================

  app.get(
    "/api/segments",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const tenantId = req.crmUser!.tenantId;
        const data = await storage.listSegments(tenantId);
        res.json(data);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.post(
    "/api/segments",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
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
    },
  );

  // =========================================================================
  // TIER 3 — Pipelines
  // =========================================================================

  app.get(
    "/api/pipelines",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const tenantId = req.crmUser!.tenantId;
        const data = await storage.listPipelines(tenantId);
        res.json(data);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.post(
    "/api/pipelines",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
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
    },
  );
  // =========================================================================
  // TIER 4 — Auth Users
  // =========================================================================

  app.get(
    "/api/auth/users",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const tenantId = req.crmUser!.tenantId;
        const data = await storage.listAuthUsers(tenantId);
        res.json(data);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  app.post(
    "/api/auth/users",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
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
    },
  );

  app.get(
    "/api/auth/users/:id",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const user = await storage.getAuthUser(req.params.id);
        if (!user) return res.status(404).json({ error: "User not found" });
        if (user.tenantId !== req.crmUser!.tenantId) {
          return res.status(403).json({ error: "Access denied" });
        }
        res.json(user);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  // =========================================================================
  // TIER 4 — Roles
  // =========================================================================

  app.get(
    "/api/auth/roles",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const tenantId = req.crmUser!.tenantId;
        const data = await storage.listRoles(tenantId);
        res.json(data);
      } catch (e) {
        handleError(res, e);
      }
    },
  );

  // =========================================================================
  // TIER 4 — Audit Logs
  // =========================================================================

  app.get(
    "/api/audit-logs",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
      try {
        const tenantId = req.crmUser!.tenantId;
        const limit = parseInt(req.query.limit as string) || 50;
        const data = await storage.listAuditLogs(tenantId, limit);
        res.json(data);
      } catch (e) {
        handleError(res, e);
      }
    },
  );
  app.post(
    "/api/audit-logs",
    isAuthenticated,
    resolveCrmUser,
    async (req, res) => {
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
    },
  );

  return httpServer;
}}
