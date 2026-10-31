import { createActivityRecord } from './activity.utils';
import { refreshTrust } from './trust';

/** Shared by verify-identity (auto) and admin-action kyc.approve (manual). */
export async function promoteToNin(c: any, userId: string, first: string, last: string) {
  await refreshTrust(c, userId, { kycTier: 'NIN', legalFirstName: first, legalLastName: last, firstName: first, lastName: last, nameLocked: true, ninVerifiedAt: new Date().toISOString() });
  await createActivityRecord(c, userId, 'AGREEMENT', 'NIN verified', 'Your account limit is now ₦1,000,000. Your legal name is locked and payouts must go to a bank account in this name.', userId);
}
