# As a user, I want Prospecting API enrichment confidence scores tracked per field so that low-confidence data doesn't corrupt personalization

Description: Prospecting API returns confidence scores per enriched field; the Workflow Engine stores in CRM database enrichment_confidence table mapped to contact fields; AI Engine personalization via the Vector Store only uses high-confidence fields, displays confidence in CRM dashboard contact views
User Function: Review field-level confidence scores, Set confidence thresholds for personalization, Flag low-confidence records for manual review, Monitor enrichment quality trends
Funnel Stage: Top
Level of Intelligence and Decision Making: Simple/Cron/Rules-Based
System DBs Core: platform_configuration
System DBs Tenant: data_quality_scores, enrichment_confidence, workflow_execution_logs
User DBs: audit_logs_user_facing, contacts
Status: OWL map generated
Criticality: Core
Initiative: Marketing Automation (https://www.notion.so/Marketing-Automation-2f5a774a4a908081bc15e30a5acfd0a8?pvs=21)
Module: Data Quality

## Relevant OWL Classes

| **Class** | **Parent Class** | **Relevance to This Story** |
| --- | --- | --- |
| DataQualityScore | DataManagement | Core entity — stores per-field confidence scores returned by Prospecting API enrichment |
| DataQualityRule | DataManagement | Defines threshold rules that determine whether a field's confidence is high enough for personalization |
| EnrichmentRecord | DataManagement | Represents a single enrichment event from the Prospecting API; confidence scores are mapped per enriched field |
| VectorEmbedding | DataManagement | AI Engine personalization uses Vector Store — only high-confidence fields feed embeddings |
| VectorStore | DataManagement | Storage layer for embeddings; gated by confidence thresholds before ingestion |
| Contact | Person | Target entity whose enriched fields carry confidence scores; displayed in CRM dashboard |
| AuditEntry | Compliance | Tracks confidence score changes, threshold overrides, and manual review actions in audit_logs_user_facing |
| AgentWorkflow → EnrichmentAgent | AIAgentEntity | Executes enrichment pipeline via Prospecting API, writes confidence scores to enrichment_confidence table |
| AgentWorkflow → ScoringAgent | AIAgentEntity | Evaluates enrichment quality trends, flags low-confidence records for manual review |

## Relevant Object Properties

| **Property** | **Domain → Range** | **Characteristics** | **Relevance** |
| --- | --- | --- | --- |
| hasDataQualityRule | DataQualityScore → DataQualityRule | Functional | Links each confidence score to the threshold rule that governs personalization eligibility |
| hasVectorEmbedding | Contact → VectorEmbedding | — | Connects contact fields to their vector representations; gated by confidence |
| storedInVectorStore | VectorEmbedding → VectorStore | Functional | Only high-confidence embeddings are persisted to Vector Store for AI personalization |
| executedByAgent | EnrichmentRecord → AgentWorkflow | Functional | Traces which EnrichmentAgent or ScoringAgent produced the confidence scores |
| auditedBy | DataQualityScore → AuditEntry | — | Links confidence score changes to audit trail in audit_logs_user_facing |
| belongsToTenant | DataQualityScore → Tenant | Functional | Multi-tenant isolation — confidence thresholds and scores are tenant-scoped |

## Relevant Data Properties

### DataQualityRule

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| ruleName | xsd:string | Human-readable name for the confidence threshold rule (e.g., "Email Confidence ≥ 0.8") |
| ruleType | xsd:string | Category of rule — e.g., "confidence_threshold", "completeness_check" |
| cadence | xsd:string | How often the rule is evaluated — e.g., "on_enrichment", "daily" |
| targetEntityType | xsd:string | Entity type the rule applies to — "Contact", "EnrichmentRecord" |
| conditionExpr | xsd:string | Expression defining the threshold condition (e.g., `confidence_score >= 0.8`) |
| actionOnFail | xsd:string | Action when confidence is below threshold — "flag_for_review", "exclude_from_personalization" |
| lastRunAt | xsd:dateTime | Timestamp of last rule evaluation |
| lastRunResult | xsd:string | Result of last run — "pass", "fail", "partial" |
| recordsAffected | xsd:integer | Number of records impacted by last rule execution |

### VectorEmbedding

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| embeddingModel | xsd:string | Model used to generate embedding (e.g., "text-embedding-3-small") |
| embeddingDimension | xsd:integer | Dimensionality of the vector (e.g., 1536) |
| sourceText | xsd:string | Raw text from which the embedding was derived — only high-confidence fields |
| sourceEntityType | xsd:string | Entity type — "Contact" |
| sourceEntityId | xsd:string | ID of the source contact record |
| createdAt | xsd:dateTime | When the embedding was first generated |
| lastRefreshedAt | xsd:dateTime | Last time embedding was re-generated from updated high-confidence fields |
| isStale | xsd:boolean | Whether the embedding needs refresh due to confidence score changes |

### AgentWorkflow (EnrichmentAgent / ScoringAgent)

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| agentName | xsd:string | Name identifier — "EnrichmentAgent", "ScoringAgent" |
| agentType | xsd:string | Agent category — "enrichment", "scoring" |
| agentVersion | xsd:string | Version of the agent workflow definition |
| triggerType | xsd:string | What initiates the agent — "on_contact_create", "on_enrichment_complete", "scheduled" |
| lastExecutedAt | xsd:dateTime | Timestamp of last execution |
| executionStatus | xsd:string | Current status — "idle", "running", "completed", "failed" |

### DataQualityScore (Derived)

<aside>
📝

**Note:** DataQualityScore is not explicitly enumerated in the OWL data properties section. The following properties are derived from the user story requirements, the enrichment_confidence table schema, and the DataQualityRule pattern.

</aside>

| **Property** | **Type** | **Description** |
| --- | --- | --- |
| fieldName | xsd:string | The specific contact field this score applies to (e.g., "email", "phone", "title") |
| confidenceScore | xsd:float | Numeric confidence value (0.0–1.0) returned by Prospecting API |
| sourceProvider | xsd:string | Enrichment provider that produced this score |
| scoredAt | xsd:dateTime | Timestamp when the confidence score was recorded |
| meetsThreshold | xsd:boolean | Whether this field's confidence meets the personalization threshold |
| reviewStatus | xsd:string | Manual review status — "pending_review", "approved", "rejected" |

## OWL Logical Definitions

<aside>
🔬

The following OWL logical definitions govern how confidence scores determine data quality compliance and embedding freshness in this story's domain.

</aside>

### DataQualityCompliant

```
Class: DataQualityCompliant
  EquivalentTo:
    Contact
    and (hasDataQualityScore some (DataQualityScore
      and (confidenceScore some xsd:float[>= 0.8])
      and (meetsThreshold value true)))
    and (hasDataQualityRule some (DataQualityRule
      and (lastRunResult value "pass")))
```

A **Contact** is `DataQualityCompliant` if and only if all enriched fields have confidence scores meeting the configured threshold and the associated DataQualityRule last evaluated as "pass". Only compliant contacts are eligible for AI Engine personalization via Vector Store.

### FreshEmbedding

```
Class: FreshEmbedding
  EquivalentTo:
    VectorEmbedding
    and (isStale value false)
    and (lastRefreshedAt some xsd:dateTime)
    and (sourceEntityType value "Contact")
```

A **VectorEmbedding** is `FreshEmbedding` when it is not stale and has been refreshed after the latest high-confidence enrichment. Fresh embeddings are used by the AI Engine for personalization.

### StaleEmbedding

```
Class: StaleEmbedding
  EquivalentTo:
    VectorEmbedding
    and (isStale value true)
```

A **VectorEmbedding** is `StaleEmbedding` when underlying contact fields have been re-enriched with new confidence scores but the embedding has not been regenerated. Stale embeddings are excluded from personalization until refreshed.

## Status Models & Disjointness Axioms

| **Axiom** | **Definition** | **Impact on This Story** |
| --- | --- | --- |
| FreshEmbedding ⊓ StaleEmbedding ≡ ⊥ | An embedding cannot be both fresh and stale simultaneously | Guarantees personalization pipeline only consumes non-stale vectors |
| DataQualityCompliant ⊓ ¬DataQualityCompliant ≡ ⊥ | A contact either meets all confidence thresholds or it does not | Binary gate for personalization eligibility — no partial compliance |

```
DisjointClasses: FreshEmbedding, StaleEmbedding
DisjointUnion: EmbeddingFreshness, FreshEmbedding, StaleEmbedding
```

## Relevant Competency Questions

| **ID** | **Competency Question** | **Resolution via Ontology** |
| --- | --- | --- |
| CQ-DQ-01 | What is the confidence score for a specific enriched field on a contact? | Query `DataQualityScore` by `fieldName` and `sourceEntityId` → returns `confidenceScore` |
| CQ-DQ-02 | Which contacts have fields below the confidence threshold for personalization? | Filter `DataQualityScore` where `meetsThreshold = false` → join with `Contact` via `hasDataQualityScore` |
| CQ-DQ-03 | What confidence thresholds are configured per field type? | Query `DataQualityRule` where `ruleType = "confidence_threshold"` → returns `conditionExpr` per `targetEntityType` |
| CQ-DQ-04 | Which enriched records have been flagged for manual review due to low confidence? | Query `DataQualityScore` where `reviewStatus = "pending_review"` → join `EnrichmentRecord` via `executedByAgent` |
| CQ-DQ-05 | How has enrichment quality trended over time for a given provider? | Aggregate `DataQualityScore.confidenceScore` over `scoredAt` grouped by `sourceProvider` |
| CQ-DQ-06 | Which vector embeddings are stale due to re-enrichment with changed confidence scores? | Query `VectorEmbedding` where `isStale = true` → these are `StaleEmbedding` instances excluded from personalization |
| CQ-DQ-07 | What audit trail exists for confidence threshold overrides? | Query `AuditEntry` linked via `auditedBy` from `DataQualityScore` → returns change log in `audit_logs_user_facing` |

## Database Table Schema (Five-Tier Model)

### Tier 1 — Platform Configuration

| **Table** | **Purpose in This Story** |
| --- | --- |
| platform_configuration | Stores global and tenant-level confidence threshold defaults, personalization feature flags, and enrichment provider settings |

### Tier 3 — Tenant-Scoped Operational Data

| **Table** | **Purpose in This Story** |
| --- | --- |
| enrichment_confidence | **Primary table** — stores per-field confidence scores mapped to contact fields; written by Workflow Engine after Prospecting API enrichment |
| data_quality_scores | Aggregated quality scores and rule evaluation results; drives the CRM dashboard confidence display |
| workflow_execution_logs | Logs EnrichmentAgent and ScoringAgent executions — tracks which enrichment runs produced which confidence scores |
| contacts | Source contact records whose fields are enriched; confidence scores in enrichment_confidence are keyed to contact field references |
| audit_logs_user_facing | User-visible audit trail for confidence score changes, threshold overrides, and manual review actions |

## Enrichment Confidence Tracking Sequence

<aside>
⚙️

**End-to-end flow**: From Prospecting API enrichment through confidence scoring, threshold evaluation, personalization gating, and dashboard display.

</aside>

### Phase 1 — Enrichment & Confidence Capture

1. **EnrichmentAgent** triggers on contact create/update or on scheduled batch
2. Prospecting API is called for each contact — returns enriched field values with per-field confidence scores
3. Workflow Engine writes each field's confidence score to `enrichment_confidence` table, keyed to `contact_id` + `field_name`
4. `EnrichmentRecord` is created linking the enrichment event to the agent execution
5. Execution is logged in `workflow_execution_logs`

### Phase 2 — Threshold Evaluation & Flagging

1. **ScoringAgent** evaluates `DataQualityRule` conditions against each `enrichment_confidence` record
2. Fields meeting the threshold → `meetsThreshold = true` → eligible for personalization
3. Fields below threshold → `meetsThreshold = false` → flagged with `reviewStatus = "pending_review"`
4. Aggregate results written to `data_quality_scores`
5. Low-confidence records surfaced for manual review in CRM dashboard

### Phase 3 — Personalization Gating via Vector Store

1. AI Engine reads `enrichment_confidence` for the contact
2. Only fields where `meetsThreshold = true` are included in embedding source text
3. `VectorEmbedding` is generated/refreshed from high-confidence fields only
4. Embedding stored in `VectorStore` via `storedInVectorStore` relationship
5. If confidence scores change on re-enrichment → existing embedding marked `isStale = true` → excluded from personalization until refresh

### Phase 4 — Dashboard Display & Audit

1. CRM dashboard contact views query `enrichment_confidence` + `data_quality_scores` per contact
2. Per-field confidence scores displayed alongside enriched field values
3. Low-confidence fields visually flagged; manual review actions available
4. All threshold changes, manual overrides, and review decisions logged to `audit_logs_user_facing` via `auditedBy`

## Confidence Threshold & Personalization Logic

<aside>
🎯

**Core decision logic** governing how confidence scores gate personalization and trigger review workflows.

</aside>

| **Condition** | **Action** | **Table(s) Affected** |
| --- | --- | --- |
| `confidenceScore >= threshold` (per field) | Field eligible for AI personalization; included in VectorEmbedding source text | enrichment_confidence, VectorStore |
| `confidenceScore < threshold` (per field) | Field excluded from personalization; record flagged for manual review | enrichment_confidence, data_quality_scores |
| All fields meet threshold for a contact | Contact classified as `DataQualityCompliant`; full personalization enabled | contacts, data_quality_scores |
| Re-enrichment changes confidence scores | Existing VectorEmbedding marked `isStale`; re-evaluation triggered | enrichment_confidence, VectorStore |
| Manual review approves low-confidence field | Override recorded; field re-included in personalization; audit entry created | enrichment_confidence, audit_logs_user_facing |
| Threshold configuration changed | All affected contacts re-evaluated by ScoringAgent; platform_configuration updated | platform_configuration, data_quality_scores |

## User Function Mapping

| **User Function** | **OWL Classes Involved** | **Database Tables** | **Implementation Path** |
| --- | --- | --- | --- |
| Review field-level confidence scores | DataQualityScore, Contact, EnrichmentRecord | enrichment_confidence, contacts | CRM dashboard queries enrichment_confidence by contact_id; displays per-field confidence alongside enriched values |
| Set confidence thresholds for personalization | DataQualityRule | platform_configuration | Admin UI writes threshold rules to platform_configuration; ScoringAgent re-evaluates all contacts on change |
| Flag low-confidence records for manual review | DataQualityScore, AuditEntry | enrichment_confidence, data_quality_scores, audit_logs_user_facing | ScoringAgent auto-flags below-threshold fields; users can also manually flag; all actions audited |
| Monitor enrichment quality trends | DataQualityScore, AgentWorkflow (ScoringAgent) | data_quality_scores, workflow_execution_logs | Dashboard aggregates confidence scores over time by provider and field type; ScoringAgent generates trend reports |