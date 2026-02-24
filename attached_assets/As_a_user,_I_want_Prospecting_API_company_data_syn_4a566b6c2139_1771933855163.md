# As a user, I want Prospecting API company data synced with contact records so that account-level intelligence informs personalization

Description: Prospecting API company enrichment (industry, revenue, employee count, tech stack) via the Workflow Engine API calls during contact enrichment; writes to CRM database companies table and links to contacts via company relation; displays unified company profile in CRM dashboard account dashboards
User Function: Review company enrichment coverage, Validate company data accuracy, Configure company enrichment triggers, Analyze company profile completeness
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: industries, pmf_matrix
System DBs Tenant: enrichment_confidence, enrichment_queue, workflow_execution_logs
User DBs: accounts, cohort_analysis, contacts
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Prospect Discovery

## OWL Ontology — Execution Reference

> All ontology classes, properties, database schemas, and logic definitions required to execute this user story, sourced from [OWL Ontology & Database Schema — B2B CRM Function-Level Breakdown](https://www.notion.so/OWL-Ontology-Database-Schema-B2B-CRM-Function-Level-Breakdown-792663446b2949588cad6ad45a1f27ff?pvs=21)
> 

---

## 1. Relevant OWL Classes & Taxonomy

### Primary Entity Classes

| **Class** | **Parent Chain** | **Role in This Story** |
| --- | --- | --- |
| `Account` | Thing → Organization → Account | Core entity receiving enriched company data (industry, revenue, employee count, tech stack) |
| `ProspectAccount` | Account → ProspectAccount | New accounts discovered via Prospecting API before qualification |
| `CustomerAccount` | Account → CustomerAccount | Converted accounts that retain enrichment data |
| `PartnerAccount` | Account → PartnerAccount | Partner orgs that may also be enriched |
| `Contact` | Thing → Person → Contact | Linked to Account via `belongsToAccount`; personalization target |
| `Subscriber` | Contact → Subscriber | Early-stage contact subclass |
| `Lead` | Contact → Lead | Qualified contact subclass |
| `Customer` | Contact → Customer | Converted contact subclass |

### Data Management Classes

| **Class** | **Parent Chain** | **Role in This Story** |
| --- | --- | --- |
| `EnrichmentRecord` | Thing → DataManagement → EnrichmentRecord | Tracks each enrichment event — what was enriched, when, confidence level |
| `DataQualityScore` | Thing → DataManagement → DataQualityScore | Scores data completeness/accuracy post-enrichment |
| `VectorEmbedding` | Thing → DataManagement → VectorEmbedding | Stores semantic embeddings for enriched account/contact data |

### Agent & ETL Classes

| **Class** | **Parent Chain** | **Role in This Story** |
| --- | --- | --- |
| `EnrichmentAgent` | Thing → AIAgentEntity → AgentWorkflow → EnrichmentAgent | The agent that orchestrates Prospecting API calls and writes enrichment data |
| `SourceSystem` | Thing → ETLIngestion → SourceSystem | Represents the Prospecting API as an external data source |
| `SourceTokenMapping` | Thing → ETLIngestion → SourceTokenMapping | Maps external IDs (e.g. HubSpot `companyId`) to internal `account_id` |
| `SchemaFieldMap` | Thing → ETLIngestion → SchemaFieldMap | Maps source API fields to internal CRM columns |
| `IngestionJob` | Thing → ETLIngestion → IngestionJob | Tracks each enrichment batch/run |
| `UnresolvedToken` | Thing → ETLIngestion → UnresolvedToken | Handles source IDs that can't be resolved to internal records |

---

## 2. Object Properties (Relationships)

### Core Account ↔ Contact Relationship

| **Property** | **Domain → Range** | **Characteristics** | **Purpose** |
| --- | --- | --- | --- |
| `belongsToAccount` | Contact → Account | Functional, inverse of `hasContact` | **Primary link** — syncs company data to contact records for personalization |
| `hasContact` | Account → Contact | InverseFunctional, inverse of `belongsToAccount` | Reverse lookup — find all contacts under an enriched account |
| `hasParentAccount` | Account → Account | Transitive | Corporate hierarchy — enrichment cascades up/down parent chains |

### Enrichment & Intelligence Properties

| **Property** | **Domain → Range** | **Purpose** |
| --- | --- | --- |
| `matchesICP` | Account → ICP | Validates enriched account data against Ideal Customer Profile for scoring |
| `hasLeadSource` | Contact → LeadSource | Tracks origin of contact for attribution |
| `hasVectorEmbedding` | Account/Contact → VectorEmbedding | Links entities to their semantic embeddings post-enrichment |
| `executedByAgent` | EnrichmentRecord → EnrichmentAgent | Which agent performed the enrichment |
| `hasAgentAction` | AgentWorkflow → AgentAction | Steps within the enrichment workflow |
| `belongsToTenant` |   • → Tenant | Functional — ensures multi-tenant data isolation |

### ETL Ingestion Properties

| **Property** | **Domain → Range** | **Purpose** |
| --- | --- | --- |
| `mapsToInternal` | SourceTokenMapping → CRMEntity | Resolves external source ID to internal `account_id` or `contact_id` |
| `belongsToSourceSystem` | SourceTokenMapping → SourceSystem | Which external system (HubSpot, API, etc.) the token came from |
| `fieldMapsTo` | SchemaFieldMap → DataProperty | Maps source field name to internal column name |
| `partOfIngestionJob` | SourceTokenMapping → IngestionJob | Groups token resolutions by batch/run |

---

## 3. Data Properties

### Account Data Properties (Target Write Schema)

These are the fields the Prospecting API enrichment writes to the `accounts` table:

| **Property** | **Type** | **Constraints** | **Enrichment Source** |
| --- | --- | --- | --- |
| `accountName` | xsd:string | Required | Prospecting API — company name |
| `accountDomain` | xsd:string | **HasKey** (unique identifier) | Prospecting API — domain |
| `industry` | xsd:string | — | Prospecting API — industry classification |
| `employeeCount` | xsd:integer | — | Prospecting API — company size |
| `annualRevenue` | xsd:decimal | — | Prospecting API — revenue estimate |
| `foundedYear` | xsd:gYear | — | Prospecting API — founding year |
| `country` | xsd:string | — | Prospecting API — HQ country |
| `region` | xsd:string | — | Prospecting API — HQ region/state |
| `city` | xsd:string | — | Prospecting API — HQ city |
| `linkedinURL` | xsd:anyURI | — | Prospecting API — company LinkedIn |
| `dataQualityScore` | xsd:float | 0.0–1.0 | Computed post-enrichment |
| `lastEnrichedAt` | xsd:dateTime | — | Set on each enrichment run |
| `createdAt` | xsd:dateTime | Auto-set | System |
| `updatedAt` | xsd:dateTime | Auto-set | System |
| `isActive` | xsd:boolean | Default: true | System |

### Contact Data Properties (Linked Read Schema)

These are the fields on the `contacts` table that consume account-level intelligence via `belongsToAccount`:

| **Property** | **Type** | **Constraints** |
| --- | --- | --- |
| `firstName` | xsd:string | Required |
| `lastName` | xsd:string | Required |
| `email` | xsd:string | **HasKey** (unique identifier) |
| `phoneNumber` | xsd:string | — |
| `jobTitle` | xsd:string | — |
| `linkedinProfileURL` | xsd:anyURI | — |
| `emailVerified` | xsd:boolean | — |
| `emailVerifiedAt` | xsd:dateTime | — |
| `lastContactedAt` | xsd:dateTime | — |
| `createdAt` | xsd:dateTime | Auto-set |
| `updatedAt` | xsd:dateTime | Auto-set |

### EnrichmentAgent (AgentWorkflow) Data Properties

Configuration schema for the enrichment agent that orchestrates API calls:

| **Property** | **Type** | **Value / Notes** |
| --- | --- | --- |
| `agentName` | xsd:string | e.g. "CompanyEnrichmentAgent" |
| `agentType` | xsd:string | `enrichment` |
| `triggerType` | xsd:string | Cron or event-based (contact creation/update) |
| `triggerConfig_json` | xsd:string (JSON) | Cron expression or event filter config |
| `inputSchema_json` | xsd:string (JSON) | Expected input: contact/account identifiers |
| `outputSchema_json` | xsd:string (JSON) | Expected output: enriched company fields |
| `operatesOnEntities` | xsd:string | `Account, Contact` |
| `llmModel` | xsd:string | Model used for any AI-assisted enrichment |
| `maxTokenBudget` | xsd:integer | Token limit per enrichment call |
| `timeoutSeconds` | xsd:integer | Max execution time per enrichment run |
| `retryPolicy` | xsd:string | Retry behavior on API failure |
| `isActive` | xsd:boolean | Whether agent is currently enabled |

---

## 4. Database Tables & ETL Pipeline

### Required Database Tables by Tier

| **Tier** | **Table** | **Type** | **Role in This Story** |
| --- | --- | --- | --- |
| Tier 1 (System) | `sys_source_systems` | System Core | Registers the Prospecting API as a source system |
| Tier 1 (System) | `sys_schema_field_map` | System Core | Maps Prospecting API response fields → `accounts` table columns |
| Tier 2 (ETL) | `etl_token_map` | **CORE Resolution** | Resolves external company IDs (e.g. HubSpot `companyId`) to internal `account_id` |
| Tier 3 (ETL) | `etl_ingestion_jobs` | ETL Tracking | Logs each enrichment batch — status, row counts, errors |
| Tier 3 (ETL) | `etl_unresolved_tokens` | ETL Tracking | Queues source IDs that couldn't be matched to existing accounts |
| Tier 5 (Perf) | `cache_token_lookup` | Performance Cache | Caches frequent token lookups for faster resolution |

### User & Tenant Tables Involved

| **DB Category** | **Table** | **Role** |
| --- | --- | --- |
| User DB | `accounts` | **Primary write target** — receives enriched company data |
| User DB | `contacts` | **Linked read** — accesses account intelligence via `company_id` FK |
| User DB | `cohort_analysis` | Downstream analytics on enriched account cohorts |
| System Core | `industries` | Reference table for industry classification validation |
| System Core | `pmf_matrix` | Product-market fit scoring using enriched account attributes |
| System Tenant | `enrichment_queue` | Queue of accounts/contacts pending enrichment |
| System Tenant | `enrichment_confidence` | Confidence scores for enriched data fields |
| System Tenant | `workflow_execution_logs` | Audit trail of enrichment agent runs |

### ETL Ingestion Sequence (3-Phase)

<aside>
🔄

**Phase 1 — Companies First**

Prospecting API company data is ingested and written to `accounts`. External IDs are resolved via `etl_token_map` using `accountDomain` as the HasKey. Unresolved tokens go to `etl_unresolved_tokens`.

</aside>

<aside>
🔗

**Phase 2 — Contacts Linked**

Contact records are ingested next. The `associatedcompanyid` field from the source is resolved via `etl_token_map` to an internal `account_id`, establishing the `belongsToAccount` relationship (written as `company_id` FK on `contacts`).

</aside>

<aside>
📊

**Phase 3 — Deals & Activities**

Downstream deal/activity data is linked to already-resolved account and contact records. Not directly in scope for this story but depends on Phase 1 & 2 completing cleanly.

</aside>

**Token Resolution Flow:**

1. Source record arrives with external ID (e.g. HubSpot `companyId: 12345`)
2. Lookup in `etl_token_map` → `WHERE source_system_id = ? AND source_entity_type = 'company' AND source_token = '12345'`
3. **If found** → returns `internal_entity_id` (the `account_id`) → proceed with upsert to `accounts`
4. **If not found** → insert into `etl_unresolved_tokens` for manual/automated resolution
5. Cache frequently resolved tokens in `cache_token_lookup`

---

## 5. HubSpot Field Mapping Example

### Company Fields → `accounts` Table

| **HubSpot Field** | **Internal Column** | **Notes** |
| --- | --- | --- |
| `name` | `account_name` | Direct map |
| `domain` | `account_domain` | **HasKey** — used for deduplication |
| `industry` | `industry` | Validated against `industries` reference table |
| `numberofemployees` | `employee_count` | Direct map |
| `annualrevenue` | `annual_revenue` | Direct map |
| `founded_year` | `founded_year` | Direct map |
| `country` | `country` | Direct map |
| `state` | `region` | Renamed to `region` |
| `city` | `city` | Direct map |
| `linkedin_company_page` | `linkedin_url` | Direct map |
| `companyId` | — | **token_ref** → resolved via `etl_token_map` to `account_id` |

### Contact Fields → `contacts` Table

| **HubSpot Field** | **Internal Column** | **Notes** |
| --- | --- | --- |
| `firstname` | `first_name` | Direct map |
| `lastname` | `last_name` | Direct map |
| `email` | `email` | **HasKey** — used for deduplication |
| `phone` | `phone_number` | Direct map |
| `jobtitle` | `job_title` | Direct map |
| `linkedin_profile` | `linkedin_profile_url` | Direct map |
| `associatedcompanyid` | — | **Critical `token_ref`** → resolved to `company_id` FK via `etl_token_map` |

---

## 6. Logical Definitions & Constraints

### Key Constraints (HasKey)

- **`HasKey(Account, accountDomain)`** — Each account is uniquely identified by its domain. The Prospecting API uses this for deduplication during upsert operations.
- **`HasKey(Contact, email)`** — Each contact is uniquely identified by email. Used to link contacts to accounts without creating duplicates.

### Token Resolution Definitions

- **ResolvedToken** ≡ `SourceTokenMapping` ⊓ ∃`mapsToInternal`.`CRMEntity`
    
    A token mapping that has been successfully matched to an internal entity (account or contact)
    
- **UnresolvedToken** ≡ `SourceTokenMapping` ⊓ ¬∃`mapsToInternal`.`CRMEntity`
    
    A token mapping that could not be resolved — queued in `etl_unresolved_tokens` for manual/automated resolution
    

### Account Status Model

| **Status** | **Definition** | **Relevance** |
| --- | --- | --- |
| `Prospect` | Newly enriched, not yet qualified | Default status for accounts created via Prospecting API enrichment |
| `Active` | Engaged, qualified account | Post-qualification via ICP matching |
| `AtRisk` | Declining engagement signals | Triggered by downstream scoring |
| `Churned` | Lost/inactive account | — |
| `Reactivated` | Previously churned, now re-engaged | May trigger re-enrichment |

---

## 7. Relevant Competency Questions

These competency questions from the ontology validate that this user story's implementation is correct:

<aside>
❓

**CQ #5 — ICP Matching**

"Which accounts match the ICP and have contacts with verified emails?"

→ Validates that enriched account data (industry, revenue, employee count) can be scored against ICP criteria, and that linked contacts have `emailVerified = true`

</aside>

<aside>
❓

**CQ #9 — Token Resolution**

"Given a HubSpot `companyId`, can the system resolve it to an internal `account_id`?"

→ Validates `etl_token_map` resolution for company records

</aside>

<aside>
❓

**CQ #10 — Unresolved Tokens**

"What happens when a source token cannot be resolved?"

→ Validates `etl_unresolved_tokens` queue and fallback handling

</aside>

<aside>
❓

**CQ #11 — Field Mapping Integrity**

"Are all source fields correctly mapped to internal columns via `sys_schema_field_map`?"

→ Validates the HubSpot → `accounts` field mapping table above

</aside>

<aside>
❓

**CQ #12 — Ingestion Job Tracking**

"Can the system report on enrichment batch status, row counts, and errors?"

→ Validates `etl_ingestion_jobs` logging and `workflow_execution_logs`

</aside>

---

## 8. Execution Checklist

- [ ]  Register Prospecting API in `sys_source_systems`
- [ ]  Configure field mappings in `sys_schema_field_map` (company fields → `accounts` columns)
- [ ]  Set up `etl_token_map` entries for `accountDomain` HasKey resolution
- [ ]  Implement `EnrichmentAgent` with `agentType: enrichment` and cron/event trigger
- [ ]  Build enrichment pipeline: API call → validate against `industries` ref table → upsert `accounts`
- [ ]  Set `lastEnrichedAt` and compute `dataQualityScore` post-enrichment
- [ ]  Ensure `belongsToAccount` relationship is established (`contacts.company_id` FK)
- [ ]  Handle unresolved tokens → write to `etl_unresolved_tokens`
- [ ]  Log all runs to `workflow_execution_logs` and `etl_ingestion_jobs`
- [ ]  Populate `enrichment_queue` for pending enrichments and `enrichment_confidence` for scoring
- [ ]  Validate with competency questions CQ #5, #9–#12
- [ ]  Verify account-level data is accessible from contact records for personalization