# CRM Platform — 5-Tier Ontology-Driven Architecture

## Tech Stack

### Replit (Backend)
- **Runtime:** Node.js + TypeScript
- **Framework:** Express.js
- **ORM:** Drizzle ORM
- **Database:** PostgreSQL (5-tier schema, 43 MVP tables)
- **Validation:** Zod + drizzle-zod
- **Auth:** Replit Auth (OpenID Connect) → mapped to auth_users for CRM-level RBAC
- **AI:** OpenAI integration (enrichment, scoring, content generation)

### VS Code (Local — Rahil)
- **MCP Server:** FastAPI (Python) — gateway for UI ↔ LangGraph ↔ Jena ↔ CRM API
- **Ontology Store:** Apache Jena Fuseki (SPARQL endpoint)
- **Triple Mapper:** Python scripts (PostgreSQL → RDF triples)

### Frontend (Separate Team)
- React + TypeScript, Vite, TanStack Query, shadcn/ui, Tailwind CSS, wouter

## 5-Tier Database Architecture

| Tier | Name | Tables | Purpose |
|------|------|--------|---------|
| 1 | System Core | 8 | Platform-level reference data (channels, stages, events, tenants, brands, products) |
| 2 | Tenant Core | 6 | Essential CRM entities (accounts, contacts, deals, activities, consent, engagement) |
| 3 | Variable | 20 (MVP) | Feature tables (campaigns, segments, pipelines, content, contracts, agents, support) |
| 4 | Auth & Access | 6 | RBAC (users, roles, permissions, role_permissions), audit logs, sessions |
| 5 | Cache | 3 | Pre-computed analytics (lead scores, campaign metrics, pipeline forecasts) |

**Total MVP tables: 43** + 2 Replit Auth tables (users, sessions)

## Key Design Decisions
- **UUIDs everywhere** (varchar(36) with gen_random_uuid()) — portable across systems
- **No PostgreSQL enums** — CHECK constraints + reference tables instead
- **Contacts contain lead fields** — no separate leads table, merged model
- **Tier 1 is seeded once** — channels, stages, event types are platform-level constants
- **Tier 5 is disposable** — cache tables can be dropped and rebuilt anytime
- **Multi-tenant isolation** — every Tier 2+ row has tenant_id FK

## Auth Architecture
1. **Replit Auth** handles login/signup via OpenID Connect (Google, GitHub, email)
2. **users table** (from Replit Auth integration) stores OIDC user profiles
3. **auth_users table** (CRM Tier 4) stores CRM-level user data with tenant + role assignment
4. **auth_roles → auth_role_permissions → auth_permissions** provides RBAC chain
5. Sessions stored in PostgreSQL via connect-pg-simple

## Key Files
| File | Purpose |
|------|---------|
| `shared/schema.ts` | All 43 Drizzle table definitions + insert schemas + types |
| `shared/models/auth.ts` | Replit Auth users/sessions tables (DO NOT MODIFY) |
| `server/storage.ts` | DatabaseStorage class — all CRUD operations via IStorage interface |
| `server/routes.ts` | All REST API endpoints with Zod validation |
| `server/seed.ts` | Tier 1 reference data seeding script |
| `server/replit_integrations/auth/` | Replit Auth OIDC module (DO NOT MODIFY) |
| `API_DOCS.md` | Complete API documentation for frontend team |

## API Route Map

### Reference Data (read-only)
- `GET /api/ref/channels` — 8 communication channels
- `GET /api/ref/lifecycle-stages` — 9 lifecycle stages (anonymous → evangelist)
- `GET /api/ref/deal-stages` — 8 deal pipeline stages
- `GET /api/ref/event-types` — 11 engagement event types with scoring
- `GET /api/ref/brands` — brand catalog

### CRUD Endpoints (all require `tenantId`)
- `GET/POST /api/tenants`, `GET /api/tenants/:id`
- `GET/POST /api/accounts`, `GET/PATCH /api/accounts/:id`
- `GET/POST /api/contacts`, `GET/PATCH /api/contacts/:id`
- `GET/POST /api/deals`, `GET/PATCH /api/deals/:id`
- `GET/POST /api/activities`
- `GET/POST /api/engagement-events`
- `GET /api/consent/:contactId`, `POST /api/consent`
- `GET/POST /api/campaigns`, `GET/PATCH /api/campaigns/:id`
- `GET/POST /api/segments`
- `GET/POST /api/pipelines`

### Auth & Admin
- `GET /api/login` — begin OAuth flow
- `GET /api/logout` — end session
- `GET /api/auth/user` — current Replit Auth user
- `GET/POST /api/auth/users` — CRM-level users
- `GET /api/auth/roles` — RBAC roles
- `GET/POST /api/audit-logs` — compliance audit trail

## MCP Server Integration Points
The MCP Server (FastAPI, running locally) communicates with this CRM API via:
1. REST calls to all `/api/*` endpoints above
2. Uses service account auth (to be implemented)
3. Exposes tools for LangGraph agent: `search_accounts`, `create_deal`, `update_contact`, etc.
4. Jena Fuseki triple store synced via triple mapper scripts

## Running
- `npm run dev` — starts Express + Vite dev server
- `npm run db:push` — sync Drizzle schema to PostgreSQL
- `npx tsx server/seed.ts` — seed Tier 1 reference data (idempotent)

## Seeded Reference Data
- 8 channels, 4 compliance jurisdictions, 9 lifecycle stages
- 8 deal stages, 11 event types
- 9 system roles, 14 standard permissions
