import { db } from "./db";
import { eq } from "drizzle-orm";
import {
  sysChannels,
  sysComplianceJurisdictions,
  sysLifecycleStages,
  sysDealStages,
  sysEventTypes,
  authRoles,
  authPermissions,
  authRolePermissions,
  sysTenants,
  accounts,
  contacts,
  deals,
  activities,
  engagementEvents,
  campaigns,
} from "@shared/schema";

async function seed() {
  console.log("Seeding Tier 1 reference data...");

  await db.insert(sysChannels).values([
    { channelCode: "email", displayName: "Email" },
    { channelCode: "linkedin", displayName: "LinkedIn" },
    { channelCode: "whatsapp", displayName: "WhatsApp" },
    { channelCode: "sms", displayName: "SMS" },
    { channelCode: "web", displayName: "Web" },
    { channelCode: "paid_ad", displayName: "Paid Advertising" },
    { channelCode: "phone", displayName: "Phone" },
    { channelCode: "direct_mail", displayName: "Direct Mail" },
  ]).onConflictDoNothing();
  console.log("  ✓ Channels seeded (8)");

  await db.insert(sysComplianceJurisdictions).values([
    { code: "GDPR_EU", displayName: "GDPR (European Union)" },
    { code: "CANSPAM_US", displayName: "CAN-SPAM (United States)" },
    { code: "DPDPA_IN", displayName: "DPDPA (India)" },
    { code: "CASL_CA", displayName: "CASL (Canada)" },
  ]).onConflictDoNothing();
  console.log("  ✓ Compliance jurisdictions seeded (4)");

  await db.insert(sysLifecycleStages).values([
    { stageCode: "anonymous", displayName: "Anonymous", sortOrder: 1 },
    { stageCode: "subscriber", displayName: "Subscriber", sortOrder: 2 },
    { stageCode: "lead", displayName: "Lead", sortOrder: 3 },
    { stageCode: "mql", displayName: "Marketing Qualified Lead", sortOrder: 4 },
    { stageCode: "sql", displayName: "Sales Qualified Lead", sortOrder: 5 },
    { stageCode: "opportunity", displayName: "Opportunity", sortOrder: 6 },
    { stageCode: "customer", displayName: "Customer", sortOrder: 7 },
    { stageCode: "evangelist", displayName: "Evangelist", sortOrder: 8 },
    { stageCode: "recycled", displayName: "Recycled", sortOrder: 9 },
  ]).onConflictDoNothing();
  console.log("  ✓ Lifecycle stages seeded (9)");

  await db.insert(sysDealStages).values([
    { stageCode: "proposal_requested", displayName: "Proposal Requested", defaultProbability: "10", sortOrder: 1 },
    { stageCode: "proposal_shared", displayName: "Proposal Shared", defaultProbability: "25", sortOrder: 2 },
    { stageCode: "revision", displayName: "Revision", defaultProbability: "35", sortOrder: 3 },
    { stageCode: "it_dd", displayName: "IT Due Diligence", defaultProbability: "50", sortOrder: 4 },
    { stageCode: "commercial_neg", displayName: "Commercial Negotiation", defaultProbability: "75", sortOrder: 5 },
    { stageCode: "won", displayName: "Won", defaultProbability: "100", sortOrder: 6 },
    { stageCode: "lost", displayName: "Lost", defaultProbability: "0", sortOrder: 7 },
    { stageCode: "went_cold", displayName: "Went Cold", defaultProbability: "0", sortOrder: 8 },
  ]).onConflictDoNothing();
  console.log("  ✓ Deal stages seeded (8)");

  await db.insert(sysEventTypes).values([
    { eventCode: "email_open", displayName: "Email Open", defaultScorePoints: 1 },
    { eventCode: "email_click", displayName: "Email Click", defaultScorePoints: 3 },
    { eventCode: "email_reply", displayName: "Email Reply", defaultScorePoints: 10 },
    { eventCode: "email_bounce", displayName: "Email Bounce", defaultScorePoints: -5 },
    { eventCode: "page_visit", displayName: "Page Visit", defaultScorePoints: 2 },
    { eventCode: "form_submit", displayName: "Form Submit", defaultScorePoints: 15 },
    { eventCode: "chat_msg", displayName: "Chat Message", defaultScorePoints: 5 },
    { eventCode: "content_download", displayName: "Content Download", defaultScorePoints: 10 },
    { eventCode: "webinar_attend", displayName: "Webinar Attendance", defaultScorePoints: 20 },
    { eventCode: "demo_request", displayName: "Demo Request", defaultScorePoints: 30 },
    { eventCode: "trial_start", displayName: "Trial Start", defaultScorePoints: 40 },
  ]).onConflictDoNothing();
  console.log("  ✓ Event types seeded (11)");

  await db.insert(authRoles).values([
    { roleName: "System Admin", roleType: "system", isSystemRole: true, description: "Full system access" },
    { roleName: "Tenant Admin", roleType: "tenant_admin", isSystemRole: true, description: "Full tenant access" },
    { roleName: "Sales Manager", roleType: "system", isSystemRole: true, description: "Sales team management" },
    { roleName: "Sales Rep", roleType: "system", isSystemRole: true, description: "Standard sales user" },
    { roleName: "Marketing Manager", roleType: "system", isSystemRole: true, description: "Marketing team management" },
    { roleName: "Marketing User", roleType: "system", isSystemRole: true, description: "Standard marketing user" },
    { roleName: "CS Manager", roleType: "system", isSystemRole: true, description: "Customer success management" },
    { roleName: "CS User", roleType: "system", isSystemRole: true, description: "Customer success user" },
    { roleName: "Read Only", roleType: "system", isSystemRole: true, description: "View-only access" },
  ]).onConflictDoNothing();
  console.log("  ✓ System roles seeded (9)");

  await db.insert(authPermissions).values([
    { permissionName: "accounts:read", permissionCategory: "accounts", resourceType: "accounts", action: "read" },
    { permissionName: "accounts:write", permissionCategory: "accounts", resourceType: "accounts", action: "write" },
    { permissionName: "accounts:delete", permissionCategory: "accounts", resourceType: "accounts", action: "delete" },
    { permissionName: "contacts:read", permissionCategory: "contacts", resourceType: "contacts", action: "read" },
    { permissionName: "contacts:write", permissionCategory: "contacts", resourceType: "contacts", action: "write" },
    { permissionName: "contacts:delete", permissionCategory: "contacts", resourceType: "contacts", action: "delete" },
    { permissionName: "deals:read", permissionCategory: "deals", resourceType: "deals", action: "read" },
    { permissionName: "deals:write", permissionCategory: "deals", resourceType: "deals", action: "write" },
    { permissionName: "deals:delete", permissionCategory: "deals", resourceType: "deals", action: "delete" },
    { permissionName: "campaigns:read", permissionCategory: "campaigns", resourceType: "campaigns", action: "read" },
    { permissionName: "campaigns:write", permissionCategory: "campaigns", resourceType: "campaigns", action: "write" },
    { permissionName: "campaigns:delete", permissionCategory: "campaigns", resourceType: "campaigns", action: "delete" },
    { permissionName: "admin:users", permissionCategory: "admin", resourceType: "users", action: "manage" },
    { permissionName: "admin:settings", permissionCategory: "admin", resourceType: "settings", action: "manage" },
  ]).onConflictDoNothing();
  console.log("  ✓ Permissions seeded (14)");

  console.log("\nTier 1 seeding complete!");

  // =========================================================================
  // TIER 2–4: DEMO TENANT DATA
  // =========================================================================
  console.log("\nSeeding demo tenant data...");

  // --- 1. Create demo tenant ---
  const [demoTenant] = await db.insert(sysTenants).values({
    tenantSlug: "demo-corp",
    displayName: "Demo Corporation",
    planTier: "enterprise",
    status: "active",
  }).onConflictDoNothing().returning();

  if (!demoTenant) {
    console.log("  ⓘ Demo tenant already exists, skipping demo data.");
    console.log("\nSeeding complete!");
    process.exit(0);
  }

  const tid = demoTenant.id;
  console.log(`  ✓ Demo tenant created (${tid})`);

  // --- 2. Look up reference data IDs ---
  const stages = await db.select().from(sysLifecycleStages);
  const dealStages = await db.select().from(sysDealStages);
  const eventTypes = await db.select().from(sysEventTypes);
  const channels = await db.select().from(sysChannels);
  const roles = await db.select().from(authRoles);
  const perms = await db.select().from(authPermissions);

  const stageMap = Object.fromEntries(stages.map(s => [s.stageCode, s.id]));
  const dealStageMap = Object.fromEntries(dealStages.map(s => [s.stageCode, s.id]));
  const eventTypeMap = Object.fromEntries(eventTypes.map(e => [e.eventCode, e.id]));
  const channelMap = Object.fromEntries(channels.map(c => [c.channelCode, c.id]));
  const roleMap = Object.fromEntries(roles.map(r => [r.roleName, r.id]));
  const permMap = Object.fromEntries(perms.map(p => [p.permissionName, p.id]));

  // --- 3. Seed 5 accounts ---
  const acctData = [
    { tenantId: tid, accountName: "Acme Technologies", domain: "acme.tech", industry: "SaaS", employeeCount: 250, annualRevenue: "15000000", country: "US", region: "West", city: "San Francisco", accountStatus: "customer" },
    { tenantId: tid, accountName: "Global Logistics Inc", domain: "globallogistics.com", industry: "Supply Chain", employeeCount: 1200, annualRevenue: "85000000", country: "US", region: "Midwest", city: "Chicago", accountStatus: "prospect" },
    { tenantId: tid, accountName: "Bright Health Systems", domain: "brighthealth.io", industry: "Healthcare IT", employeeCount: 500, annualRevenue: "42000000", country: "UK", region: "London", city: "London", accountStatus: "prospect" },
    { tenantId: tid, accountName: "Pinnacle Finance Group", domain: "pinnaclefin.com", industry: "Financial Services", employeeCount: 3000, annualRevenue: "200000000", country: "US", region: "East", city: "New York", accountStatus: "customer" },
    { tenantId: tid, accountName: "EcoManufacture Ltd", domain: "ecomfg.co", industry: "Manufacturing", employeeCount: 800, annualRevenue: "60000000", country: "DE", region: "Bavaria", city: "Munich", accountStatus: "prospect" },
  ];
  const insertedAccounts = await db.insert(accounts).values(acctData).returning();
  console.log(`  ✓ Accounts seeded (${insertedAccounts.length})`);

  // --- 4. Seed 15 contacts across the accounts ---
  const contactData = [
    { tenantId: tid, accountId: insertedAccounts[0].id, firstName: "Sarah", lastName: "Chen", email: "sarah.chen@acme.tech", jobTitle: "CTO", lifecycleStageId: stageMap["customer"], buyerRole: "decision_maker" },
    { tenantId: tid, accountId: insertedAccounts[0].id, firstName: "James", lastName: "Park", email: "james.park@acme.tech", jobTitle: "VP Engineering", lifecycleStageId: stageMap["customer"], buyerRole: "champion" },
    { tenantId: tid, accountId: insertedAccounts[0].id, firstName: "Lisa", lastName: "Kumar", email: "lisa.kumar@acme.tech", jobTitle: "DevOps Lead", lifecycleStageId: stageMap["evangelist"], buyerRole: "end_user" },
    { tenantId: tid, accountId: insertedAccounts[1].id, firstName: "Marcus", lastName: "Williams", email: "m.williams@globallogistics.com", jobTitle: "COO", lifecycleStageId: stageMap["sql"], buyerRole: "decision_maker" },
    { tenantId: tid, accountId: insertedAccounts[1].id, firstName: "Priya", lastName: "Sharma", email: "p.sharma@globallogistics.com", jobTitle: "IT Director", lifecycleStageId: stageMap["mql"], buyerRole: "evaluator" },
    { tenantId: tid, accountId: insertedAccounts[1].id, firstName: "David", lastName: "Rodriguez", email: "d.rodriguez@globallogistics.com", jobTitle: "Procurement Manager", lifecycleStageId: stageMap["lead"], buyerRole: "blocker" },
    { tenantId: tid, accountId: insertedAccounts[2].id, firstName: "Emma", lastName: "Thompson", email: "e.thompson@brighthealth.io", jobTitle: "CEO", lifecycleStageId: stageMap["opportunity"], buyerRole: "decision_maker" },
    { tenantId: tid, accountId: insertedAccounts[2].id, firstName: "Ahmed", lastName: "Hassan", email: "a.hassan@brighthealth.io", jobTitle: "Head of Product", lifecycleStageId: stageMap["sql"], buyerRole: "champion" },
    { tenantId: tid, accountId: insertedAccounts[2].id, firstName: "Rachel", lastName: "Green", email: "r.green@brighthealth.io", jobTitle: "Compliance Officer", lifecycleStageId: stageMap["mql"], buyerRole: "evaluator" },
    { tenantId: tid, accountId: insertedAccounts[3].id, firstName: "Michael", lastName: "Chang", email: "m.chang@pinnaclefin.com", jobTitle: "CIO", lifecycleStageId: stageMap["customer"], buyerRole: "decision_maker" },
    { tenantId: tid, accountId: insertedAccounts[3].id, firstName: "Olivia", lastName: "Foster", email: "o.foster@pinnaclefin.com", jobTitle: "VP Operations", lifecycleStageId: stageMap["customer"], buyerRole: "champion" },
    { tenantId: tid, accountId: insertedAccounts[3].id, firstName: "Daniel", lastName: "Kim", email: "d.kim@pinnaclefin.com", jobTitle: "Security Architect", lifecycleStageId: stageMap["evangelist"], buyerRole: "end_user" },
    { tenantId: tid, accountId: insertedAccounts[4].id, firstName: "Anna", lastName: "Mueller", email: "a.mueller@ecomfg.co", jobTitle: "Plant Director", lifecycleStageId: stageMap["lead"], buyerRole: "decision_maker" },
    { tenantId: tid, accountId: insertedAccounts[4].id, firstName: "Tobias", lastName: "Braun", email: "t.braun@ecomfg.co", jobTitle: "Digital Transformation Lead", lifecycleStageId: stageMap["subscriber"], buyerRole: "champion" },
    { tenantId: tid, accountId: insertedAccounts[4].id, firstName: "Sophia", lastName: "Weber", email: "s.weber@ecomfg.co", jobTitle: "Quality Manager", lifecycleStageId: stageMap["anonymous"], buyerRole: "end_user" },
  ];
  const insertedContacts = await db.insert(contacts).values(contactData).returning();
  console.log(`  ✓ Contacts seeded (${insertedContacts.length})`);

  // --- 5. Seed 8 deals at various pipeline stages ---
  const dealData = [
    { tenantId: tid, accountId: insertedAccounts[0].id, primaryContactId: insertedContacts[0].id, dealName: "Acme Platform License Renewal", dealStageId: dealStageMap["won"], dealValue: "120000", currency: "USD" },
    { tenantId: tid, accountId: insertedAccounts[1].id, primaryContactId: insertedContacts[3].id, dealName: "Global Logistics CRM Migration", dealStageId: dealStageMap["commercial_neg"], dealValue: "350000", currency: "USD" },
    { tenantId: tid, accountId: insertedAccounts[1].id, primaryContactId: insertedContacts[4].id, dealName: "GL Supply Chain Integration", dealStageId: dealStageMap["it_dd"], dealValue: "180000", currency: "USD" },
    { tenantId: tid, accountId: insertedAccounts[2].id, primaryContactId: insertedContacts[6].id, dealName: "Bright Health Enterprise Suite", dealStageId: dealStageMap["proposal_shared"], dealValue: "500000", currency: "GBP" },
    { tenantId: tid, accountId: insertedAccounts[2].id, primaryContactId: insertedContacts[7].id, dealName: "BH Compliance Module Add-on", dealStageId: dealStageMap["proposal_requested"], dealValue: "75000", currency: "GBP" },
    { tenantId: tid, accountId: insertedAccounts[3].id, primaryContactId: insertedContacts[9].id, dealName: "Pinnacle Data Analytics Platform", dealStageId: dealStageMap["revision"], dealValue: "890000", currency: "USD" },
    { tenantId: tid, accountId: insertedAccounts[4].id, primaryContactId: insertedContacts[12].id, dealName: "EcoMfg IoT Monitoring System", dealStageId: dealStageMap["proposal_requested"], dealValue: "220000", currency: "EUR" },
    { tenantId: tid, accountId: insertedAccounts[0].id, primaryContactId: insertedContacts[1].id, dealName: "Acme API Gateway Project", dealStageId: dealStageMap["lost"], dealValue: "95000", currency: "USD", lossReason: "Budget constraints" },
  ];
  const insertedDeals = await db.insert(deals).values(dealData).returning();
  console.log(`  ✓ Deals seeded (${insertedDeals.length})`);

  // --- 6. Seed activities ---
  const now = new Date();
  const daysAgo = (d: number) => new Date(now.getTime() - d * 86400000);

  const activityData = [
    { tenantId: tid, activityType: "call", contactId: insertedContacts[3].id, accountId: insertedAccounts[1].id, dealId: insertedDeals[1].id, subject: "Discovery call with Marcus", notes: "Discussed migration timeline. Budget approved Q1.", scheduledAt: daysAgo(14), completedAt: daysAgo(14), outcome: "positive" },
    { tenantId: tid, activityType: "meeting", contactId: insertedContacts[6].id, accountId: insertedAccounts[2].id, dealId: insertedDeals[3].id, subject: "Product demo for Bright Health", notes: "Full platform demo. CEO very interested. Compliance module requested.", scheduledAt: daysAgo(7), completedAt: daysAgo(7), outcome: "positive" },
    { tenantId: tid, activityType: "email", contactId: insertedContacts[9].id, accountId: insertedAccounts[3].id, dealId: insertedDeals[5].id, subject: "Revised proposal sent to Pinnacle", notes: "Sent v2 with updated pricing after negotiation.", scheduledAt: daysAgo(3), completedAt: daysAgo(3), outcome: "neutral" },
    { tenantId: tid, activityType: "task", contactId: insertedContacts[12].id, accountId: insertedAccounts[4].id, dealId: insertedDeals[6].id, subject: "Follow up on EcoMfg RFP response", notes: "Need to address technical requirements in section 3.", dueDate: daysAgo(-3), isOverdue: false },
    { tenantId: tid, activityType: "call", contactId: insertedContacts[4].id, accountId: insertedAccounts[1].id, dealId: insertedDeals[2].id, subject: "IT review prep with Priya", notes: "Preparing architecture docs for IT Due Diligence.", scheduledAt: daysAgo(2), completedAt: daysAgo(2), outcome: "positive" },
    { tenantId: tid, activityType: "meeting", contactId: insertedContacts[0].id, accountId: insertedAccounts[0].id, dealId: insertedDeals[0].id, subject: "Quarterly business review — Acme", notes: "Renewal confirmed. Upsell opportunity for API gateway discussed.", scheduledAt: daysAgo(30), completedAt: daysAgo(30), outcome: "positive" },
  ];
  await db.insert(activities).values(activityData);
  console.log(`  ✓ Activities seeded (${activityData.length})`);

  // --- 7. Seed engagement events (for lead scoring) ---
  const eventData = [
    { tenantId: tid, contactId: insertedContacts[3].id, eventTypeId: eventTypeMap["demo_request"], scorePoints: 30, occurredAt: daysAgo(15) },
    { tenantId: tid, contactId: insertedContacts[3].id, eventTypeId: eventTypeMap["email_open"], scorePoints: 1, occurredAt: daysAgo(10) },
    { tenantId: tid, contactId: insertedContacts[3].id, eventTypeId: eventTypeMap["email_click"], scorePoints: 3, occurredAt: daysAgo(10) },
    { tenantId: tid, contactId: insertedContacts[3].id, eventTypeId: eventTypeMap["email_reply"], scorePoints: 10, occurredAt: daysAgo(5) },
    { tenantId: tid, contactId: insertedContacts[6].id, eventTypeId: eventTypeMap["webinar_attend"], scorePoints: 20, occurredAt: daysAgo(20) },
    { tenantId: tid, contactId: insertedContacts[6].id, eventTypeId: eventTypeMap["form_submit"], scorePoints: 15, occurredAt: daysAgo(12) },
    { tenantId: tid, contactId: insertedContacts[6].id, eventTypeId: eventTypeMap["demo_request"], scorePoints: 30, occurredAt: daysAgo(8) },
    { tenantId: tid, contactId: insertedContacts[6].id, eventTypeId: eventTypeMap["content_download"], scorePoints: 10, occurredAt: daysAgo(3) },
    { tenantId: tid, contactId: insertedContacts[4].id, eventTypeId: eventTypeMap["page_visit"], scorePoints: 2, occurredAt: daysAgo(25) },
    { tenantId: tid, contactId: insertedContacts[4].id, eventTypeId: eventTypeMap["email_open"], scorePoints: 1, occurredAt: daysAgo(18) },
    { tenantId: tid, contactId: insertedContacts[4].id, eventTypeId: eventTypeMap["form_submit"], scorePoints: 15, occurredAt: daysAgo(6) },
    { tenantId: tid, contactId: insertedContacts[12].id, eventTypeId: eventTypeMap["page_visit"], scorePoints: 2, occurredAt: daysAgo(30) },
    { tenantId: tid, contactId: insertedContacts[12].id, eventTypeId: eventTypeMap["email_open"], scorePoints: 1, occurredAt: daysAgo(22) },
    { tenantId: tid, contactId: insertedContacts[9].id, eventTypeId: eventTypeMap["trial_start"], scorePoints: 40, occurredAt: daysAgo(60) },
    { tenantId: tid, contactId: insertedContacts[9].id, eventTypeId: eventTypeMap["email_reply"], scorePoints: 10, occurredAt: daysAgo(4) },
    { tenantId: tid, contactId: insertedContacts[0].id, eventTypeId: eventTypeMap["email_open"], scorePoints: 1, occurredAt: daysAgo(2) },
    { tenantId: tid, contactId: insertedContacts[0].id, eventTypeId: eventTypeMap["email_click"], scorePoints: 3, occurredAt: daysAgo(2) },
  ];
  await db.insert(engagementEvents).values(eventData);
  console.log(`  ✓ Engagement events seeded (${eventData.length})`);

  // --- 8. Seed a campaign ---
  const [demoCampaign] = await db.insert(campaigns).values({
    tenantId: tid,
    campaignName: "Q1 Product Launch Outreach",
    campaignType: "outbound",
    channelId: channelMap["email"],
    status: "active",
    startDate: daysAgo(30),
    budget: "25000",
  }).returning();
  console.log(`  ✓ Campaign seeded (${demoCampaign.id})`);

  // --- 9. Role → Permission mappings ---
  const allPermNames = perms.map(p => p.permissionName);
  const readPerms = allPermNames.filter(p => p.endsWith(":read"));
  const writePerms = allPermNames.filter(p => p.endsWith(":write") || p.endsWith(":delete"));
  const adminPerms = allPermNames.filter(p => p.startsWith("admin:"));

  const roleMappings: { roleName: string; permNames: string[] }[] = [
    { roleName: "System Admin", permNames: allPermNames },
    { roleName: "Tenant Admin", permNames: allPermNames },
    { roleName: "Sales Manager", permNames: [...readPerms, "accounts:write", "contacts:write", "deals:write", "deals:delete"] },
    { roleName: "Sales Rep", permNames: [...readPerms, "accounts:write", "contacts:write", "deals:write"] },
    { roleName: "Marketing Manager", permNames: [...readPerms, "campaigns:write", "campaigns:delete", "contacts:write"] },
    { roleName: "Marketing User", permNames: [...readPerms, "campaigns:write"] },
    { roleName: "CS Manager", permNames: [...readPerms, "accounts:write", "contacts:write"] },
    { roleName: "CS User", permNames: [...readPerms, "contacts:write"] },
    { roleName: "Read Only", permNames: readPerms },
  ];

  const rpRows: { roleId: string; permissionId: string }[] = [];
  for (const mapping of roleMappings) {
    const rId = roleMap[mapping.roleName];
    if (!rId) continue;
    for (const pName of mapping.permNames) {
      const pId = permMap[pName];
      if (!pId) continue;
      rpRows.push({ roleId: rId, permissionId: pId });
    }
  }

  if (rpRows.length > 0) {
    await db.insert(authRolePermissions).values(rpRows).onConflictDoNothing();
  }
  console.log(`  ✓ Role-permission mappings seeded (${rpRows.length})`);

  console.log("\nDemo tenant seeding complete!");
  process.exit(0);
}

seed().catch((err) => {
  console.error("Seed failed:", err);
  process.exit(1);
});