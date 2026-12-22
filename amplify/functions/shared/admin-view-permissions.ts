import { can, ROLE_PERMISSIONS, type Permission, type Role } from './admin-permissions';
import { fail } from './auth.utils';

// Empty lists are views shared by all active staff. Unknown views are denied.
const VIEW_PERMISSIONS: Record<string, Permission[]> = {
  // Admin-Overview panels, live activity, global search and WhatsApp sales are open to all staff; each one leaves out
  // what the reader's role may not see (admin-query).
  overviewInsights: [], activityFeed: [], search: [], whatsappSales: [],
  stores: ['customers.read', 'account.actions', 'risk.manage'],
  storeOversight: ['customers.read', 'account.actions', 'risk.manage'],
  // WhatsApp sales exceptions are open to all staff like "Problems to fix"; people are shown masked. Deciding takes the
  // decision's own permission and a second admin (admin-action waCase.decide).
  whatsappExceptions: [], whatsappException: [],
  // Emergency switches: read by admins who manage the team; only a super admin may change one (admin-action opsSwitch.set).
  opsSwitches: ['team.manage'],
  me: [], overview: [], transactions: [], transaction: [], exceptions: [], myApprovals: [], myAccess: [], fileUrl: [], serviceNotices: [],
  disputes: ['support.reply', 'dispute.decide', 'refund.issue', 'risk.manage'],
  dispute: ['support.reply', 'dispute.decide', 'refund.issue', 'risk.manage'],
  disputeCopilot: ['support.reply', 'dispute.decide', 'refund.issue', 'risk.manage'],
  riskAssessments: ['risk.manage'], riskAssessment: ['risk.manage'],
  avaOperations: ['payout.retry', 'refund.issue', 'support.reply', 'dispute.decide', 'risk.manage'], avaRisk: ['risk.manage'],
  cancellations: ['refund.issue'],
  kycQueue: ['kyc.review'], integrityCases: ['kyc.review'],
  payCodes: ['risk.manage'],
  deliveries: ['delivery.manage', 'risk.manage'], shipment: ['delivery.manage', 'risk.manage'],
  support: ['support.reply'], supportThread: ['support.reply'], listingQuestions: ['support.reply'], scamReports: ['support.reply', 'risk.manage'],
  customers: ['customers.read'], customerJourney: ['customers.read'], customerSupport: ['customers.read'],
  user: ['risk.manage', 'account.actions'],
  team: ['team.manage', 'audit.read'], audit: ['audit.read'], insiderRisk: ['audit.read'],
};

export function canViewAdmin(role: Role | null, view: string, overrides?: Record<string, boolean> | null): boolean {
  const permissions = Object.hasOwn(VIEW_PERMISSIONS, view) ? VIEW_PERMISSIONS[view] : undefined;
  return !!role && !!permissions && (permissions.length === 0 || permissions.some(p => can(role, p, overrides)));
}

/**
 * "View as role" (Super admin only): the console shows another role's menu and pages, read-only. The server answers
 * with what BOTH the previewed role and the real person may see: a preview can only narrow access, never widen it.
 */
export function previewScope(realRole: Role, overrides: Record<string, boolean> | null | undefined, previewRole: unknown) {
  if (previewRole === undefined || previewRole === null || previewRole === '') return { role: realRole, overrides, preview: false };
  if (realRole !== 'SUPER_ADMIN' || typeof previewRole !== 'string' || !Object.hasOwn(ROLE_PERMISSIONS, previewRole)) fail('FORBIDDEN', 'Only a Super admin can preview another role.');
  const as = previewRole as Role;
  const all = [...new Set([...Object.values(ROLE_PERMISSIONS).flat(), 'access.request'])] as Permission[];
  return { role: as, overrides: Object.fromEntries(all.map(perm => [perm, can(as, perm) && can(realRole, perm, overrides)])), preview: true };
}
