/** Server-side source of truth for admin roles. The admin console mirrors this for UI only. */
export type Role = 'SUPER_ADMIN' | 'SUPERVISOR' | 'SUPPORT_AGENT' | 'RISK_ANALYST' | 'FINANCE_OPS';
export type Permission =
  | 'customers.read' | 'support.reply' | 'account.actions' | 'kyc.review' | 'dispute.decide' | 'refund.issue' | 'payout.retry'
  | 'risk.manage' | 'delivery.manage' | 'team.manage' | 'role.change' | 'data.export' | 'pii.reveal' | 'audit.read' | 'access.request';

export const ROLE_PERMISSIONS: Record<Role, Permission[]> = {
  SUPER_ADMIN: ['customers.read', 'support.reply', 'account.actions', 'kyc.review', 'dispute.decide', 'refund.issue', 'payout.retry', 'risk.manage', 'delivery.manage', 'team.manage', 'role.change', 'data.export', 'pii.reveal', 'audit.read'],
  SUPERVISOR: ['customers.read', 'support.reply', 'account.actions', 'kyc.review', 'dispute.decide', 'refund.issue', 'delivery.manage', 'team.manage', 'pii.reveal', 'audit.read'],
  SUPPORT_AGENT: ['customers.read', 'support.reply', 'delivery.manage'],
  RISK_ANALYST: ['customers.read', 'account.actions', 'kyc.review', 'risk.manage', 'pii.reveal'],
  FINANCE_OPS: ['customers.read', 'refund.issue', 'payout.retry', 'data.export'],
};

/** Actions that always require a second admin's approval (four-eyes), regardless of role. */
export const DUAL_APPROVAL = new Set(['staff.role.change', 'staff.permission.override', 'data.export', 'user.unfreeze', 'staff.deactivate']);
DUAL_APPROVAL.add('security.configure');
DUAL_APPROVAL.add('staff.linkCustomer');
DUAL_APPROVAL.add('dataExport.fulfil');

export function roleOf(groups: string[]): Role | null {
  for (const r of ['SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS'] as Role[]) if (groups.includes(r)) return r;
  return null;
}

export function can(role: Role | null, perm: Permission, overrides?: Record<string, boolean> | null) {
  if (!role) return false;
  if (overrides && perm in overrides) return !!overrides[perm];
  if (perm === 'access.request') return true;
  return ROLE_PERMISSIONS[role].includes(perm);
}
