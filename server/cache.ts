import { db } from "./db";
import { eq, sql, and } from "drizzle-orm";
import {
  engagementEvents, sysEventTypes,
  contacts, deals, sysDealStages,
  cacheLeadScores, cacheCampaignMetrics, cachePipelineForecast,
  campaigns,
} from "@shared/schema";

// =========================================================================
// LEAD SCORE COMPUTATION
// =========================================================================
// Algorithm:
//   For each contact, sum up their engagement event points.
//   Apply a recency multiplier: events in last 7 days = 2x, last 30 days = 1.5x,
//   last 90 days = 1x, older = 0.5x.
//   Result: one row per contact in cache_lead_scores.
// =========================================================================

export async function computeLeadScores(tenantId: string): Promise<number> {
  const tenantContacts = await db
    .select({ id: contacts.id })
    .from(contacts)
    .where(eq(contacts.tenantId, tenantId));

  let computed = 0;

  for (const contact of tenantContacts) {
    const events = await db
      .select({
        scorePoints: engagementEvents.scorePoints,
        occurredAt: engagementEvents.occurredAt,
      })
      .from(engagementEvents)
      .where(
        and(
          eq(engagementEvents.contactId, contact.id),
          eq(engagementEvents.tenantId, tenantId)
        )
      );

    let totalScore = 0;
    const now = Date.now();
    const DAY = 86400000;

    const breakdown: Record<string, number> = {};

    for (const event of events) {
      const points = event.scorePoints ?? 0;
      const age = now - new Date(event.occurredAt).getTime();

      let multiplier = 0.5;
      let bucket = "90d+";
      if (age < 7 * DAY) { multiplier = 2.0; bucket = "7d"; }
      else if (age < 30 * DAY) { multiplier = 1.5; bucket = "30d"; }
      else if (age < 90 * DAY) { multiplier = 1.0; bucket = "90d"; }

      const weighted = Math.round(points * multiplier);
      totalScore += weighted;
      breakdown[bucket] = (breakdown[bucket] ?? 0) + weighted;
    }

    await db
      .insert(cacheLeadScores)
      .values({
        contactId: contact.id,
        tenantId,
        totalScore,
        scoreBreakdownJson: breakdown,
        lastComputedAt: new Date(),
      })
      .onConflictDoUpdate({
        target: cacheLeadScores.contactId,
        set: {
          totalScore,
          scoreBreakdownJson: breakdown,
          lastComputedAt: new Date(),
        },
      });

    computed++;
  }

  return computed;
}

// =========================================================================
// CAMPAIGN METRICS COMPUTATION
// =========================================================================
// Algorithm:
//   For each campaign, count engagement events grouped by event type code.
//   Map event codes to the metric columns (email_open → totalOpens, etc.)
// =========================================================================

export async function computeCampaignMetrics(tenantId: string): Promise<number> {
  const tenantCampaigns = await db
    .select({ id: campaigns.id })
    .from(campaigns)
    .where(eq(campaigns.tenantId, tenantId));

  let computed = 0;

  for (const campaign of tenantCampaigns) {
    const eventCounts = await db
      .select({
        eventCode: sysEventTypes.eventCode,
        count: sql<number>`count(*)::int`,
      })
      .from(engagementEvents)
      .innerJoin(sysEventTypes, eq(engagementEvents.eventTypeId, sysEventTypes.id))
      .where(eq(engagementEvents.campaignId, campaign.id))
      .groupBy(sysEventTypes.eventCode);

    const metrics: Record<string, number> = {};
    for (const row of eventCounts) {
      metrics[row.eventCode] = row.count;
    }

    await db
      .insert(cacheCampaignMetrics)
      .values({
        campaignId: campaign.id,
        tenantId,
        totalSent: metrics["email_sent"] ?? 0,
        totalDelivered: metrics["email_delivered"] ?? 0,
        totalOpens: metrics["email_open"] ?? 0,
        totalClicks: metrics["link_click"] ?? 0,
        totalReplies: metrics["email_reply"] ?? 0,
        totalBounces: metrics["email_bounce"] ?? 0,
        totalUnsubscribes: metrics["unsubscribe"] ?? 0,
        mqlsGenerated: metrics["form_submit"] ?? 0,
        lastComputedAt: new Date(),
      })
      .onConflictDoUpdate({
        target: cacheCampaignMetrics.campaignId,
        set: {
          totalSent: metrics["email_sent"] ?? 0,
          totalDelivered: metrics["email_delivered"] ?? 0,
          totalOpens: metrics["email_open"] ?? 0,
          totalClicks: metrics["link_click"] ?? 0,
          totalReplies: metrics["email_reply"] ?? 0,
          totalBounces: metrics["email_bounce"] ?? 0,
          totalUnsubscribes: metrics["unsubscribe"] ?? 0,
          mqlsGenerated: metrics["form_submit"] ?? 0,
          lastComputedAt: new Date(),
        },
      });

    computed++;
  }

  return computed;
}

// =========================================================================
// PIPELINE FORECAST COMPUTATION
// =========================================================================
// Algorithm:
//   For each tenant's deals, group by pipeline + deal stage.
//   Weighted value = deal value × stage probability.
//   Produces one forecast row per pipeline.
// =========================================================================

export async function computePipelineForecast(tenantId: string): Promise<number> {
  const forecastRows = await db
    .select({
      pipelineId: deals.pipelineId,
      totalValue: sql<string>`coalesce(sum(${deals.dealValue}), 0)`,
      weightedValue: sql<string>`coalesce(sum(${deals.dealValue} * ${sysDealStages.defaultProbability} / 100), 0)`,
      dealCount: sql<number>`count(*)::int`,
      avgSize: sql<string>`coalesce(avg(${deals.dealValue}), 0)`,
    })
    .from(deals)
    .innerJoin(sysDealStages, eq(deals.dealStageId, sysDealStages.id))
    .where(eq(deals.tenantId, tenantId))
    .groupBy(deals.pipelineId);

  let computed = 0;

  for (const row of forecastRows) {
    await db
      .insert(cachePipelineForecast)
      .values({
        tenantId,
        pipelineId: row.pipelineId,
        forecastPeriod: new Date(),
        totalPipelineValue: row.totalValue,
        weightedPipelineValue: row.weightedValue,
        dealCount: row.dealCount,
        avgDealSize: row.avgSize,
        computedAt: new Date(),
      });

    computed++;
  }

  return computed;
}