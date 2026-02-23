import { db } from "./db";
import {
  sysChannels,
  sysComplianceJurisdictions,
  sysLifecycleStages,
  sysDealStages,
  sysEventTypes,
  authRoles,
  authPermissions,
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
  process.exit(0);
}

seed().catch((err) => {
  console.error("Seed failed:", err);
  process.exit(1);
});
