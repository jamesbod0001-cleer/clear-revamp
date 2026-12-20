import { createActivityRecord } from './activity.utils';
import { refreshTrust } from './trust';
import { RULES } from './rules';

/** Shared by verify-identity (auto) and admin-action kyc.approve (manual). */
export async function promoteToNin(c: any, userId: string, first: string, last: string, idType?: 'NIN' | 'BVN') {
  await refreshTrust(c, userId, { kycTier: 'NIN', legalFirstName: first, legalLastName: last, firstName: first, lastName: last, nameLocked: true, ...(idType ? { idType } : {}), ninVerifiedAt: new Date().toISOString() }, true);
  await createActivityRecord(c, userId, 'AGREEMENT', 'NIN verified', `You can now pay or be paid ₦${RULES.limits.NIN.toLocaleString('en-NG')} a day. Your legal name is locked and payouts must go to a bank account in this name.`, userId);
}
