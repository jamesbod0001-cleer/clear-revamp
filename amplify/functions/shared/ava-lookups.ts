import { fail } from './auth.utils';
import { avaProductSearch } from './ava-product-search';
import { describeLimit, withDayUse } from './limits';
import { redactSensitiveText } from './support-guardrails';
import { dealsFor } from './wa-bot/deals';

/**
 * What Ava may look up for the signed-in customer, whether she is typing (support-ai-agent) or on a call
 * (shared/ava-call.ts): their own deals and account, and the shop search. Read-only. One place, so both give the same
 * facts and neither can reach another customer's records.
 */
export const AVA_LOOKUPS = ['list_my_agreements', 'get_agreement', 'get_my_account', 'search_products'] as const;
const CLOSED = ['RELEASED', 'CANCELLED', 'REJECTED'];

export type AvaLookup = { text: string; action?: string; released?: boolean; failed?: unknown };

/** Null when [name] is not a lookup. */
export async function avaLookup(client: any, userId: string, name: string, input: any): Promise<AvaLookup | null> {
  if (name === 'search_products') return avaProductSearch(client, userId, input);
  if (name === 'get_my_account') {
    const { data: me } = await client.models.User.get({ id: userId });
    if (!me) return { text: 'Account not found.' };
    const limit = describeLimit(await withDayUse(client, me));
    return { text: JSON.stringify({ tier: limit.tier, remainingLimit: limit.remaining, level: me.level ?? null, accountStatus: me.accountStatus ?? 'ACTIVE' }) };
  }
  const summary = (a: any) => ({ code: a.shortCode, role: a.senderId === userId ? 'buyer' : 'seller', amount: a.amount, status: a.status, description: a.description });
  if (name === 'list_my_agreements') {
    let rows: any[];
    try { rows = await dealsFor(client, userId, 1000); }
    catch (error) {
      return { failed: error, text: 'The agreements could not be loaded right now. Do not say the user has none. Say you could not check and offer to bring in a team member.' };
    }
    const open = rows.filter(a => !CLOSED.includes(a.status ?? ''));
    return { text: redactSensitiveText(JSON.stringify({ agreements: open.slice(0, 15).map(summary), partial: open.length > 15 })) };
  }
  if (name === 'get_agreement') {
    const code = String(input?.code ?? '').trim();
    if (!/^[A-Za-z0-9-]{1,32}$/.test(code)) return { text: 'No agreement of yours has that code.' };
    const found = await client.models.Agreement.listAgreementByShortCode({ shortCode: code }, { limit: 2 });
    if (found.errors?.length) fail('AI_UNAVAILABLE');
    const a = found.data.find((x: any) => (x.senderId === userId || x.recipientId === userId) && (x.participants ?? []).includes(userId));
    if (!a) return { text: 'No agreement of yours has that code.' };
    return { released: a.status === 'RELEASED', text: redactSensitiveText(JSON.stringify({ ...summary(a), deliveryMethod: a.deliveryMethod, delivery: a.physicalDeliveryContext?.status, releaseEligibleAt: a.releaseEligibleAt, autoReleasePaused: !!a.autoReleaseBlocked, payoutHold: !!a.payoutHold, cancelRequest: a.cancelRequestStatus, payBy: a.payBy, acceptBy: a.acceptBy })) };
  }
  return null;
}
