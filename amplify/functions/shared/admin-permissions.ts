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

export const ROLES: Role[] = ['SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS'];

export function roleOf(groups: string[]): Role | null {
  for (const r of ROLES) if (groups.includes(r)) return r;
  return null;
}

export function can(role: Role | null, perm: Permission, overrides?: Record<string, boolean> | null) {
  if (!role) return false;
  if (overrides && perm in overrides) return !!overrides[perm];
  if (perm === 'access.request') return true;
  return ROLE_PERMISSIONS[role].includes(perm);
}

/** Seniority for handing out roles: a role is given only by someone above it, or level with it by their own role. */
export const ROLE_LEVEL: Record<Role, number> = { SUPER_ADMIN: 3, SUPERVISOR: 2, SUPPORT_AGENT: 1, RISK_ANALYST: 1, FINANCE_OPS: 1 };

/** Holds `perm` from their role itself. An override can take a role's permission away but never counts as holding it. */
export function holdsByRole(role: Role | null | undefined, perm: Permission, permanent?: Record<string, boolean> | null): boolean {
  return !!role && !!ROLE_PERMISSIONS[role]?.includes(perm) && permanent?.[perm] !== false;
}

/** A super admin by role whose right to change roles has not been taken away. Only they may make a super admin. */
export const isRealSuperAdmin = (role: Role | null | undefined, permanent?: Record<string, boolean> | null) =>
  role === 'SUPER_ADMIN' && holdsByRole(role, 'role.change', permanent);

type Actor = { role: Role | null | undefined; permanent?: Record<string, boolean> | null };
const level = (role: unknown) => (typeof role === 'string' && Object.hasOwn(ROLE_LEVEL, role) ? ROLE_LEVEL[role as Role] : null);

/**
 * Why `actor` may not give `newRole` (to someone whose role is now `currentRole`, if any) using `perm`, or null when
 * they may. Two people with rights from an override must not add up to a super admin:
 *  - a super admin is made, and a super admin changed, only by a real super admin;
 *  - nobody gives a role above their own role;
 *  - a right held only by override reaches roles below the holder's own, never level with it;
 *  - the person changed must be below the actor in the same way (an unknown role counts as the highest).
 * The same check applies to whoever approves the change (admin-action approval.decide).
 */
export function roleGrantProblem(actor: Actor, perm: 'role.change' | 'team.manage', newRole: unknown, currentRole?: unknown): string | null {
  const next = level(newRole);
  if (next === null) return 'Choose a role.';
  if (!actor.role || !can(actor.role, perm, actor.permanent)) return 'You can’t give staff roles.';
  if (isRealSuperAdmin(actor.role, actor.permanent)) return null;
  const current = currentRole === undefined ? null : (level(currentRole) ?? ROLE_LEVEL.SUPER_ADMIN);
  if (newRole === 'SUPER_ADMIN' || current === ROLE_LEVEL.SUPER_ADMIN) return 'Only a super admin can make or change a super admin.';
  const own = ROLE_LEVEL[actor.role];
  const reach = holdsByRole(actor.role, perm, actor.permanent) ? own : own - 1;
  if (next > reach) return next > own ? 'You can’t give a role above your own.' : 'A right given to you by an override reaches only roles below yours.';
  if (current !== null && current > reach) return 'You can’t change the role of someone at or above your level.';
  return null;
}

/**
 * Why `actor` may not act on a staff member whose role is `targetRole` (suspend or reinstate them, deactivate them,
 * change their hours or linked customer account, end their temporary access), or null when they may. The same rank
 * rule as role grants:
 *  - a super admin is acted on only by a real super admin;
 *  - below that, only people below the actor's own role (an override never raises it; an unknown role counts as
 *    the highest).
 * Acting on yourself is refused by the caller. The same check applies to whoever approves the action.
 */
export function staffActionProblem(actor: Actor, targetRole: unknown): string | null {
  if (!actor.role || !can(actor.role, 'team.manage', actor.permanent)) return 'You can’t manage staff.';
  const target = level(targetRole) ?? ROLE_LEVEL.SUPER_ADMIN;
  if (target === ROLE_LEVEL.SUPER_ADMIN) return isRealSuperAdmin(actor.role, actor.permanent) ? null : 'Only a super admin can change a super admin.';
  if (target >= ROLE_LEVEL[actor.role]) return 'You can only manage staff below your own role.';
  return null;
}

/** The roles `actor` may invite someone as (roleGrantProblem with team.manage). */
export const inviteRoles = (actor: Actor): Role[] => ROLES.filter(r => !roleGrantProblem(actor, 'team.manage', r));

/**
 * What `actor` may do to one staff member, for the console to offer (admin-action still checks every request):
 * the roles they may move them to, whether they may change that person's permissions and which they may give, and
 * whether they may suspend, deactivate or otherwise manage them. Nothing on their own card.
 */
export function staffGrants(actor: Actor, targetRole: unknown, self: boolean) {
  if (self) return { roles: [] as Role[], permissions: false, give: [] as Permission[], manage: false };
  return {
    roles: ROLES.filter(r => r !== targetRole && !roleGrantProblem(actor, 'role.change', r, targetRole)),
    permissions: !permissionOverrideProblem(actor, targetRole, null, null),
    give: ROLE_PERMISSIONS.SUPER_ADMIN.filter(p => !permissionOverrideProblem(actor, targetRole, p, true)),
    manage: !staffActionProblem(actor, targetRole),
  };
}

/**
 * Why `actor` may not set a permission override on someone whose role is `targetRole`, or null when they may.
 * Below a real super admin: only on people below the actor, and a permission is given only by someone who holds it
 * by role (a right that came from an override can't be passed on).
 */
export function permissionOverrideProblem(actor: Actor, targetRole: unknown, perm: unknown, value: unknown): string | null {
  if (!actor.role || !can(actor.role, 'role.change', actor.permanent)) return 'You can’t change staff permissions.';
  if (isRealSuperAdmin(actor.role, actor.permanent)) return null;
  const target = level(targetRole) ?? ROLE_LEVEL.SUPER_ADMIN;
  if (target >= ROLE_LEVEL[actor.role]) return 'You can’t change the permissions of someone at or above your level.';
  if (value === true && !holdsByRole(actor.role, perm as Permission, actor.permanent)) return 'You can only give a permission your own role holds.';
  return null;
}
