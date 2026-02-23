# CRM Platform — 5-Tier Ontology-Driven Architecture

## Tech Stack

### Replit (Backend)
- **Runtime:** Node.js + TypeScript
- **Framework:** Express.js
- **ORM:** Drizzle ORM
- **Database:** PostgreSQL (5-tier schema)
- **Validation:** Zod + drizzle-zod
- **Auth:** Replit Auth → mapped to auth_users
- **AI:** OpenAI integration (enrichment, scoring, content)

### VS Code (Local — Rahil)
- **MCP Server:** FastAPI (Python) — gateway for UI ↔ LangGraph ↔ Jena ↔ CRM API
- **Ontology Store:** Apache Jena Fuseki (SPARQL endpoint)
- **Triple Mapper:** Python scripts (PostgreSQL → RDF triples)

### Frontend (Separate Team)
- React + TypeScript, Vite, TanStack Query, shadcn/ui, Tailwind CSS, wouter

## 5-Tier Database Architecture

| Tier | Name | Tables | Purpose |
|------|------|--------|---------|
| 1 | System Core | 8 | Platform-level reference data (channels, stages, events) |
| 2 | Tenant Core | 6 | Essential CRM entities (accounts, contacts, deals, activities) |
| 3 | Variable | 20 (MVP) | Feature tables (campaigns, segments, pipelines, agents) |
| 4 | Auth & Access | 6 | RBAC, audit logs, sessions |
| 5 | Cache | 3 | Pre-computed analytics (lead scores, campaign metrics, forecasts) |

**Total MVP tables: 43**

## Key Design Decisions
- **UUIDs everywhere** (not serial integers) — portable across systems
- **No PostgreSQL enums** — CHECK constraints + reference tables instead
- **Contacts contain lead fields** — no separate leads table
- **Tier 1 is seeded once** — channels, stages, event types are platform-level constants
- **Tier 5 is disposable** — cache tables can be dropped and rebuilt anytime

## Schema File
All table definitions: `shared/schema.ts`
Seed script: `server/seed.ts`

## API Routes (to be built)
- Reference data: `GET /api/ref/*`
- CRUD: `GET/POST /api/accounts`, `/contacts`, `/deals`, `/activities`, `/campaigns`
- Analytics: `GET /api/analytics/*`
- Auth: `GET /api/auth/me`

## Running
- `npm run dev` — starts Express + Vite
- `npm run db:push` — sync schema to PostgreSQL
- `npx tsx server/seed.ts` — seed Tier 1 reference data
