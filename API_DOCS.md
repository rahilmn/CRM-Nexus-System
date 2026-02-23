# CRM Platform — API Documentation

**Base URL:** `https://<replit-app-url>`
**Content-Type:** `application/json`
**Authentication:** Replit Auth (OpenID Connect)

---

## Authentication

### Flow
1. User navigates to `/api/login` → Replit OAuth flow
2. On success, redirected to `/` with session cookie set
3. All subsequent requests include the session cookie automatically
4. Logout via `/api/logout`

### Auth Endpoints

| Method | Path | Description |
|--------|------|-------------|
| GET | `/api/login` | Begin OAuth login flow |
| GET | `/api/logout` | Logout and clear session |
| GET | `/api/auth/user` | Get current authenticated user |

### User Object (from `/api/auth/user`)
```json
{
  "id": "uuid-string",
  "email": "user@example.com",
  "firstName": "Jane",
  "lastName": "Smith",
  "profileImageUrl": "https://...",
  "createdAt": "2026-02-23T00:00:00.000Z",
  "updatedAt": "2026-02-23T00:00:00.000Z"
}
```

### Error Response (401 Unauthorized)
```json
{ "message": "Unauthorized" }
```

---

## Error Format

All errors follow this shape:

**Validation Error (400):**
```json
{
  "error": "Validation failed",
  "details": [
    { "code": "invalid_type", "expected": "string", "received": "undefined", "path": ["fieldName"], "message": "Required" }
  ]
}
```

**Not Found (404):**
```json
{ "error": "Account not found" }
```

**Server Error (500):**
```json
{ "error": "Internal server error" }
```

---

## Multi-Tenant Context

Every data endpoint requires a `tenantId` query parameter (for GET) or field (for POST/PATCH). The tenant scopes all data — you will never see data from another tenant.

---

## Reference Data (Tier 1)

These are read-only, seeded at platform level. Used to populate dropdowns and selectors.

### GET `/api/ref/channels`
Returns all communication channels.
```json
[
  { "id": "uuid", "channelCode": "email", "displayName": "Email" },
  { "id": "uuid", "channelCode": "linkedin", "displayName": "LinkedIn" },
  { "id": "uuid", "channelCode": "whatsapp", "displayName": "WhatsApp" },
  { "id": "uuid", "channelCode": "sms", "displayName": "SMS" },
  { "id": "uuid", "channelCode": "web", "displayName": "Web" },
  { "id": "uuid", "channelCode": "paid_ad", "displayName": "Paid Advertising" },
  { "id": "uuid", "channelCode": "phone", "displayName": "Phone" },
  { "id": "uuid", "channelCode": "direct_mail", "displayName": "Direct Mail" }
]
```

### GET `/api/ref/lifecycle-stages`
Returns lifecycle stages (sorted by sort_order).
```json
[
  { "id": "uuid", "stageCode": "anonymous", "displayName": "Anonymous", "sortOrder": 1 },
  { "id": "uuid", "stageCode": "subscriber", "displayName": "Subscriber", "sortOrder": 2 },
  { "id": "uuid", "stageCode": "lead", "displayName": "Lead", "sortOrder": 3 },
  { "id": "uuid", "stageCode": "mql", "displayName": "Marketing Qualified Lead", "sortOrder": 4 },
  { "id": "uuid", "stageCode": "sql", "displayName": "Sales Qualified Lead", "sortOrder": 5 },
  { "id": "uuid", "stageCode": "opportunity", "displayName": "Opportunity", "sortOrder": 6 },
  { "id": "uuid", "stageCode": "customer", "displayName": "Customer", "sortOrder": 7 },
  { "id": "uuid", "stageCode": "evangelist", "displayName": "Evangelist", "sortOrder": 8 },
  { "id": "uuid", "stageCode": "recycled", "displayName": "Recycled", "sortOrder": 9 }
]
```

### GET `/api/ref/deal-stages`
Returns deal pipeline stages (sorted by sort_order).
```json
[
  { "id": "uuid", "stageCode": "proposal_requested", "displayName": "Proposal Requested", "defaultProbability": "10", "sortOrder": 1 },
  { "id": "uuid", "stageCode": "proposal_shared", "displayName": "Proposal Shared", "defaultProbability": "25", "sortOrder": 2 },
  { "id": "uuid", "stageCode": "revision", "displayName": "Revision", "defaultProbability": "35", "sortOrder": 3 },
  { "id": "uuid", "stageCode": "it_dd", "displayName": "IT Due Diligence", "defaultProbability": "50", "sortOrder": 4 },
  { "id": "uuid", "stageCode": "commercial_neg", "displayName": "Commercial Negotiation", "defaultProbability": "75", "sortOrder": 5 },
  { "id": "uuid", "stageCode": "won", "displayName": "Won", "defaultProbability": "100", "sortOrder": 6 },
  { "id": "uuid", "stageCode": "lost", "displayName": "Lost", "defaultProbability": "0", "sortOrder": 7 },
  { "id": "uuid", "stageCode": "went_cold", "displayName": "Went Cold", "defaultProbability": "0", "sortOrder": 8 }
]
```

### GET `/api/ref/event-types`
Returns engagement event types with default scoring points.
```json
[
  { "id": "uuid", "eventCode": "email_open", "displayName": "Email Open", "defaultScorePoints": 1 },
  { "id": "uuid", "eventCode": "email_click", "displayName": "Email Click", "defaultScorePoints": 3 },
  { "id": "uuid", "eventCode": "form_submit", "displayName": "Form Submit", "defaultScorePoints": 15 },
  { "id": "uuid", "eventCode": "demo_request", "displayName": "Demo Request", "defaultScorePoints": 30 }
]
```

### GET `/api/ref/brands`
Returns brands (may be empty until brands are created).

---

## Tenants

### GET `/api/tenants`
List all tenants.

### POST `/api/tenants`
Create a new tenant.
```json
{
  "tenantSlug": "acme",
  "displayName": "Acme Corp",
  "planTier": "professional",
  "status": "active"
}
```
**planTier values:** `"free"`, `"starter"`, `"professional"`, `"enterprise"`
**status values:** `"active"`, `"suspended"`, `"churned"`

### GET `/api/tenants/:id`
Get a specific tenant by UUID.

---

## Accounts (Companies/Organizations)

### GET `/api/accounts?tenantId={uuid}`
List all accounts for a tenant. Ordered by creation date (newest first).

**Optional query params:**
- `search` — search accounts by name (case-insensitive partial match)

### POST `/api/accounts`
```json
{
  "tenantId": "uuid (required)",
  "accountName": "Widget Inc (required)",
  "domain": "widget.com",
  "industry": "Technology",
  "employeeCount": 500,
  "annualRevenue": "5000000.00",
  "country": "US",
  "region": "California",
  "city": "San Francisco",
  "accountStatus": "active",
  "parentAccountId": "uuid (for subsidiaries)",
  "dataQualityScore": 85
}
```

### GET `/api/accounts/:id`
Get a single account by UUID.

### PATCH `/api/accounts/:id`
Update account fields. Send only changed fields.
```json
{
  "employeeCount": 750,
  "accountStatus": "customer"
}
```

---

## Contacts

### GET `/api/contacts?tenantId={uuid}`
List all contacts for a tenant.

**Optional query params:**
- `accountId` — filter contacts by account
- `search` — search by email (case-insensitive)

### POST `/api/contacts`
```json
{
  "tenantId": "uuid (required)",
  "email": "jane@widget.com (required)",
  "accountId": "uuid",
  "firstName": "Jane",
  "lastName": "Smith",
  "jobTitle": "CTO",
  "phone": "+1-555-0100",
  "lifecycleStageId": "uuid (from /api/ref/lifecycle-stages)",
  "leadScore": 75,
  "leadSourceChannelId": "uuid (from /api/ref/channels)",
  "buyerRole": "decision_maker",
  "assignedRepId": "uuid",
  "recycleCount": 0
}
```
**buyerRole values:** `"decision_maker"`, `"influencer"`, `"champion"`, `"blocker"`, `"end_user"`, `"evaluator"`

### GET `/api/contacts/:id`
Get a single contact by UUID.

### PATCH `/api/contacts/:id`
Update contact fields.

---

## Deals

### GET `/api/deals?tenantId={uuid}`
List all deals for a tenant.

**Optional query params:**
- `accountId` — filter deals by account

### POST `/api/deals`
```json
{
  "tenantId": "uuid (required)",
  "accountId": "uuid (required)",
  "dealName": "Enterprise License (required)",
  "dealStageId": "uuid (required, from /api/ref/deal-stages)",
  "primaryContactId": "uuid",
  "dealValue": "50000.00",
  "currency": "USD",
  "winProbability": "25.00",
  "expectedCloseDate": "2026-06-30T00:00:00.000Z",
  "brandId": "uuid",
  "dealType": "new_business",
  "competitorAccountId": "uuid"
}
```
**dealType values:** `"new_business"`, `"expansion"`, `"renewal"`, `"upsell"`, `"cross_sell"`

### GET `/api/deals/:id`
Get a single deal.

### PATCH `/api/deals/:id`
Update deal fields.

---

## Activities

### GET `/api/activities?tenantId={uuid}`
List activities for a tenant.

**Optional query params:**
- `contactId` — filter by contact
- `dealId` — filter by deal

### POST `/api/activities`
```json
{
  "tenantId": "uuid (required)",
  "activityType": "call (required)",
  "contactId": "uuid",
  "accountId": "uuid",
  "dealId": "uuid",
  "subject": "Discovery Call",
  "notes": "Discussed requirements and timeline",
  "outcome": "positive",
  "durationSeconds": 1800
}
```
**activityType values:** `"call"`, `"email"`, `"meeting"`, `"note"`, `"task"`, `"demo"`, `"follow_up"`

---

## Engagement Events

### GET `/api/engagement-events?tenantId={uuid}`
List engagement events.

**Optional query params:**
- `contactId` — filter by contact

### POST `/api/engagement-events`
```json
{
  "tenantId": "uuid (required)",
  "contactId": "uuid (required)",
  "eventTypeId": "uuid (required, from /api/ref/event-types)",
  "accountId": "uuid",
  "channelId": "uuid (from /api/ref/channels)",
  "campaignId": "uuid",
  "metadataJson": { "url": "https://...", "subject": "..." },
  "scorePoints": 10,
  "occurredAt": "2026-02-23T10:30:00.000Z"
}
```

---

## Consent Records

### GET `/api/consent/:contactId`
Get all consent records for a contact.

### POST `/api/consent`
Upsert consent (creates or updates based on contact+channel unique constraint).
```json
{
  "tenantId": "uuid (required)",
  "contactId": "uuid (required)",
  "channelId": "uuid (required, from /api/ref/channels)",
  "jurisdictionId": "uuid (from /api/ref/jurisdictions)",
  "consentStatus": "opted_in"
}
```
**consentStatus values:** `"opted_in"`, `"opted_out"`, `"pending"`, `"not_asked"`

---

## Campaigns

### GET `/api/campaigns?tenantId={uuid}`
List campaigns for a tenant.

### POST `/api/campaigns`
```json
{
  "tenantId": "uuid (required)",
  "campaignName": "Q1 Outreach (required)",
  "campaignType": "email_sequence",
  "status": "draft",
  "channelId": "uuid",
  "segmentId": "uuid",
  "scheduledStartDate": "2026-03-01T00:00:00.000Z",
  "budgetAmount": "5000.00",
  "budgetCurrency": "USD"
}
```

### GET `/api/campaigns/:id`
### PATCH `/api/campaigns/:id`

---

## Segments

### GET `/api/segments?tenantId={uuid}`
### POST `/api/segments`
```json
{
  "tenantId": "uuid (required)",
  "segmentName": "Enterprise Accounts (required)",
  "segmentType": "static",
  "filterCriteria": { "industry": "Technology", "employeeCount": { "$gte": 500 } },
  "memberCount": 42
}
```

---

## Pipelines

### GET `/api/pipelines?tenantId={uuid}`
### POST `/api/pipelines`
```json
{
  "tenantId": "uuid (required)",
  "pipelineName": "Enterprise Sales (required)",
  "isDefault": true
}
```

---

## Auth Users (CRM-level users)

### GET `/api/auth/users?tenantId={uuid}`
List CRM users for a tenant.

### POST `/api/auth/users`
```json
{
  "tenantId": "uuid (required)",
  "email": "user@example.com (required)",
  "firstName": "Jane",
  "lastName": "Smith",
  "roleId": "uuid (from /api/auth/roles)"
}
```

### GET `/api/auth/users/:id`

---

## Roles

### GET `/api/auth/roles`
List all roles. System roles are always returned.

**Optional query params:**
- `tenantId` — also include tenant-specific custom roles

---

## Audit Logs

### GET `/api/audit-logs?tenantId={uuid}`
List audit log entries (newest first).

**Optional query params:**
- `limit` — number of entries (default: 50)

### POST `/api/audit-logs`
```json
{
  "tenantId": "uuid (required)",
  "userId": "uuid",
  "action": "create",
  "entityType": "account",
  "entityId": "uuid",
  "changesJson": { "accountName": { "from": "Old Name", "to": "New Name" } },
  "ipAddress": "192.168.1.1"
}
```

---

## Frontend Setup Guide

### Tech Stack
- React 18 + TypeScript
- Vite (dev server, already configured)
- TanStack Query v5 (data fetching)
- shadcn/ui (component library, already installed)
- Tailwind CSS (styling)
- wouter (routing)

### Shared Types
Import types directly from `@shared/schema`:
```typescript
import type { Account, Contact, Deal, Activity, Campaign } from "@shared/schema";
import type { InsertAccount, InsertContact } from "@shared/schema";
```

### Data Fetching Pattern
```typescript
import { useQuery, useMutation } from "@tanstack/react-query";
import { queryClient, apiRequest } from "@/lib/queryClient";

function AccountList({ tenantId }: { tenantId: string }) {
  const { data: accounts, isLoading } = useQuery<Account[]>({
    queryKey: ["/api/accounts", tenantId],
  });

  const createAccount = useMutation({
    mutationFn: (data: InsertAccount) =>
      apiRequest("POST", "/api/accounts", data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["/api/accounts"] });
    },
  });
}
```

### Auth Hook
```typescript
import { useAuth } from "@/hooks/use-auth";

function App() {
  const { user, isLoading, isAuthenticated, logout } = useAuth();

  if (isLoading) return <LoadingSpinner />;
  if (!isAuthenticated) return <LandingPage />;
  return <Dashboard user={user} />;
}
```

### File Structure
```
client/src/
├── pages/           # Route pages
├── components/      # Reusable components
├── hooks/           # Custom hooks (use-auth.ts provided)
├── lib/             # Utilities (queryClient, auth-utils)
└── App.tsx          # Route definitions
```

### Adding Pages
```typescript
// client/src/App.tsx
import { Switch, Route } from "wouter";

function App() {
  return (
    <Switch>
      <Route path="/" component={Dashboard} />
      <Route path="/accounts" component={AccountsPage} />
      <Route path="/contacts" component={ContactsPage} />
      <Route path="/deals" component={DealsPage} />
      <Route path="/campaigns" component={CampaignsPage} />
      <Route component={NotFound} />
    </Switch>
  );
}
```
