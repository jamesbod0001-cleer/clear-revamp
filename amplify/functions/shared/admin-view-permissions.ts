import { can, type Permission, type Role } from './admin-permissions';

// Empty lists are views shared by all active staff. Unknown views are denied.
const VIEW_PERMISSIONS: Record<string, Permission[]> = {
  me: [], overview: [], transactions: [], transaction: [], exceptions: [], myApprovals: [], myAccess: [], fileUrl: [], serviceNotices: [],
  disputes: ['support.reply', 'dispute.decide', 'refund.issue', 'risk.manage'],
  dispute: ['support.reply', 'dispute.decide', 'refund.issue', 'risk.manage'],
  disputeCopilot: ['support.reply', 'dispute.decide', 'refund.issue', 'risk.manage'],
  riskAssessments: ['risk.manage'], riskAssessment: ['risk.manage'],
  avaOperations: ['payout.retry', 'refund.issue'], avaRisk: ['risk.manage'],
  cancellations: ['refund.issue'],
  kycQueue: ['kyc.review'],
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
