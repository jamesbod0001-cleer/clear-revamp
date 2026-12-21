import { createHash } from 'node:crypto';
import { DUAL_APPROVAL } from './admin-permissions';
import { fail } from './auth.utils';

/**
 * Identity integrity cases for the admin console (prototype "Identity integrity"): accounts that share one phone,
 * accounts opened before ID was required, and decisions applied to several cases at once.
 */

/** Most cases one bulk decision may cover. Each one is still checked and audit-logged on its own. */
export const BULK_LIMIT = 25;

/**
 * The single actions a bulk decision may apply, and the payload field that names each case. Approving an ID is left
 * out on purpose: it needs the legal name compared by a person, one check at a time.
 */
export const BULK_IDENTITY_ACTIONS: Record<string, 'id' | 'userId'> = {
  'kyc.reject': 'id',
  'identity.unlock': 'userId',
  'identity.askReverify': 'userId',
  'user.freeze': 'userId',
};

/** The cases a bulk request names, checked before anything runs: a known action, 1 to BULK_LIMIT distinct ids. */
export function bulkRequest(p: any): { action: string; field: 'id' | 'userId'; ids: string[] } {
  const action = String(p?.action ?? '');
  const field = Object.hasOwn(BULK_IDENTITY_ACTIONS, action) ? BULK_IDENTITY_ACTIONS[action] : undefined;
  if (!field) fail('INVALID', 'This decision can’t be applied to several cases at once.');
  if (!Array.isArray(p.ids) || !p.ids.length) fail('INVALID', 'Choose at least one case.');
  if (p.ids.some((id: unknown) => typeof id !== 'string' || !/^[a-zA-Z0-9:_-]{1,128}$/.test(id))) fail('INVALID', 'Choose cases from the list.');
  const ids = [...new Set<string>(p.ids)];
  if (ids.length > BULK_LIMIT) fail('TOO_MANY', `Choose at most ${BULK_LIMIT} cases at a time.`);
  return { action, field: field!, ids };
}

/** A bulk decision needs a second admin whenever the same decision on one case would. */
export const bulkNeedsSecondAdmin = (p: any) => DUAL_APPROVAL.has(String(p?.action ?? ''));

const DAY = 86_400_000;
const isCustomer = (u: any, staffIds: Set<string>) => u && !staffIds.has(u.id) && u.accountType !== 'EXTERNAL_RIDER' && u.accountStatus !== 'CLOSED';
const verifiedTier = (u: any) => ['NIN', 'BUSINESS'].includes(u.kycTier);

/** A short label for a phone that never shows the stored installation hash. */
export const deviceRef = (hash: string) => createHash('sha256').update(`integrity-device:${hash}`).digest('hex').slice(0, 8).toUpperCase();

/** Customer accounts whose last sign-in came from the same phone install, two or more per phone, largest first. */
export function deviceClusters<T>(users: any[], staffIds: Set<string>, show: (u: any) => T, limit = 100) {
  const byDevice = new Map<string, any[]>();
  for (const u of users) {
    if (!isCustomer(u, staffIds) || !u.deviceInstallationHash) continue;
    byDevice.set(u.deviceInstallationHash, [...(byDevice.get(u.deviceInstallationHash) ?? []), u]);
  }
  return [...byDevice.entries()].filter(([, list]) => list.length > 1)
    .map(([hash, list]) => ({
      ref: deviceRef(hash),
      accounts: list.sort((a, b) => String(a.createdAt ?? '').localeCompare(String(b.createdAt ?? ''))).map(u => ({ ...show(u) as any, createdAt: u.createdAt ?? null })),
      unverified: list.filter(u => !verifiedTier(u)).length,
      frozen: list.filter(u => ['FROZEN', 'SUSPENDED'].includes(u.accountStatus)).length,
    }))
    .sort((a, b) => b.accounts.length - a.accounts.length || a.ref.localeCompare(b.ref))
    .slice(0, limit);
}

/**
 * Accounts still at phone level, oldest first: opened before ID was required, or never finished verifying. Dormant means
 * no completed deal (and no new account) in the last 30 days.
 */
export function legacyAccounts<T>(users: any[], staffIds: Set<string>, show: (u: any) => T, now = Date.now(), limit = 200) {
  const list = users.filter(u => isCustomer(u, staffIds) && !verifiedTier(u))
    .sort((a, b) => String(a.createdAt ?? '').localeCompare(String(b.createdAt ?? '')));
  const cutoff = new Date(now - 30 * DAY).toISOString();
  const dormant = (u: any) => String(u.createdAt ?? '') < cutoff && (!u.lastDealAt || u.lastDealAt < cutoff);
  return {
    total: list.length,
    dormant: list.filter(dormant).length,
    restricted: list.filter(u => ['FROZEN', 'SUSPENDED'].includes(u.accountStatus)).length,
    accounts: list.slice(0, limit).map(u => ({ ...show(u) as any, createdAt: u.createdAt ?? null, lastDealAt: u.lastDealAt ?? null, dormant: dormant(u) })),
  };
}
