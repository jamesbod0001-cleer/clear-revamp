/** Server-side source of truth for admin roles. The admin console mirrors this for UI only. */
export type Role = 'SUPER_ADMIN' | 'SUPERVISOR' | 'SUPPORT_AGENT' | 'RISK_ANALYST' | 'FINANCE_OPS';
export type Permission =
  | 'customers.read' | 'account.access' | 'support.reply' | 'account.actions' | 'kyc.review' | 'dispute.decide' | 'refund.issue' | 'payout.retry'
  | 'risk.manage' | 'delivery.manage' | 'team.manage' | 'role.change' | 'data.export' | 'pii.reveal' | 'audit.read' | 'access.request';

export const ROLE_PERMISSIONS: Record<Role, Permission[]> = {
  SUPER_ADMIN: ['customers.read', 'account.access', 'support.reply', 'account.actions', 'kyc.review', 'dispute.decide', 'refund.issue', 'payout.retry', 'risk.manage', 'delivery.manage', 'team.manage', 'role.change', 'data.export', 'pii.reveal', 'audit.read'],
  SUPERVISOR: ['customers.read', 'account.access', 'support.reply', 'account.actions', 'kyc.review', 'dispute.decide', 'refund.issue', 'delivery.manage', 'team.manage', 'pii.reveal', 'audit.read'],
  SUPPORT_AGENT: ['customers.read', 'account.access', 'support.reply', 'delivery.manage'],
  RISK_ANALYST: ['customers.read', 'account.access', 'account.actions', 'kyc.review', 'risk.manage', 'pii.reveal'],
  FINANCE_OPS: ['customers.read', 'refund.issue', 'payout.retry', 'data.export'],
};

/** Actions that always require a second admin's approval (four-eyes), regardless of role. */
// delivery.insurancePayout: money Cleer sends that no buyer paid in, so a second person always approves it.
export const DUAL_APPROVAL = new Set(['staff.role.change', 'staff.permission.override', 'data.export', 'user.unfreeze', 'staff.deactivate', 'delivery.insurancePayout']);
DUAL_APPROVAL.add('security.configure');
// Clearing two-step sign-in or removing a verified identity are account-takeover and fraud paths: always four-eyes.
DUAL_APPROVAL.add('access.clearMfa');
DUAL_APPROVAL.add('identity.revoke');
DUAL_APPROVAL.add('kyb.revoke');
DUAL_APPROVAL.add('staff.linkCustomer');
// Writing off a seller's old debt puts the amount on Cleer: always four-eyes.
DUAL_APPROVAL.add('debt.writeOff');
// Accepting a bank name that failed the automatic check decides who is paid: always four-eyes.
DUAL_APPROVAL.add('payout.acceptName');
DUAL_APPROVAL.add('refund.retryReleased');
DUAL_APPROVAL.add('delivery.retryReturn');
DUAL_APPROVAL.add('identity.unlock');
DUAL_APPROVAL.add('identity.allowRetry');
DUAL_APPROVAL.add('dataExport.fulfil');
// A courier charge moves money to the seller or the buyer, and closing a booking returns courier money to the hold:
// neither may be done by one support agent alone.
DUAL_APPROVAL.add('delivery.charge');
DUAL_APPROVAL.add('delivery.close');
// Ending a new bank account's safety wait early sends money sooner to an account nobody has had time to question: always four-eyes.
DUAL_APPROVAL.add('payout.releaseNewBankHold');
// A money decision on a WhatsApp sales case: nobody approves their own (admin-action waCase.decide).
DUAL_APPROVAL.add('waCase.decide');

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
