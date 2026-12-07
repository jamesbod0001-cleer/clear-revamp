import { fail } from './auth.utils';
import { withinRateLimit } from './rate-limit';
import { resolveAccountName, tokenFromProcessEnv } from './flutterwave.client';

/** Below this Trust Score a recipient gets a low-trust alert before money is sent. */
export const LOW_TRUST_BELOW = 40;
export const BANK_LOOKUPS_PER_HOUR = 30;

/**
 * Pay to a bank account: the name on the account, plus a trust alert if it belongs to someone on Cleer.
 * Only the alert is returned, never the owner's score or details, so the lookup cannot be used to read profiles.
 * Used by the app (growthAction) and by the WhatsApp assistant.
 */
export async function bankRecipientLookup(client: any, sub: string, p: any, deps: {
  limit?: typeof withinRateLimit; token?: () => Promise<string>; businessEnv?: string;
  resolve?: (accountNumber: string, bankCode: string, token: string, businessEnv: string) => Promise<string>;
} = {}) {
  const { limit = withinRateLimit, token = tokenFromProcessEnv, businessEnv = process.env.AMPLIFY_DATA_BUSINESS_ENV!, resolve = resolveAccountName } = deps;
  const accountNumber = String(p?.accountNumber ?? '').replace(/\D/g, '');
  const bankCode = String(p?.bankCode ?? '').trim();
  if (accountNumber.length !== 10 || !bankCode) fail('INVALID_ACCOUNT', 'Enter a 10-digit account number and choose a bank.');
  if (!(await limit('bankRecipientLookup', sub, BANK_LOOKUPS_PER_HOUR, 3600))) fail('TOO_MANY', 'Too many lookups. Try again in an hour.');
  const { data: dest } = await client.models.PayoutDestination.get({ accountNumber, bankCode });
  const owner = dest?.userId ? (await client.models.User.get({ id: dest.userId })).data : null;
  if (owner && owner.id === sub) return { ownAccount: true };
  const accountName = await resolve(accountNumber, bankCode, await token(), businessEnv);
  const alert = !owner ? 'NONE' : (owner.trustScore ?? 0) < LOW_TRUST_BELOW ? 'LOW_TRUST' : (owner.completedCount ?? 0) === 0 ? 'NEW_USER' : 'NONE';
  return { ownAccount: false, accountName, bankCode, onCleer: !!owner, alert };
}
