import { listAll } from './list-all';

const MILESTONE_DEAL_STATUSES = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'];

/** Every failed payout on the deal. The sweeper allows three failures beyond the number staff last cleared. */
export async function failedPayoutCount(client: any, agreementId: string): Promise<number> {
  const payouts = await listAll<any>(nextToken => client.models.Payout.list({ filter: { agreementId: { eq: agreementId } }, nextToken }));
  return payouts.filter(p => p.status === 'FAILED').length;
}

/** True when the sweeper has a payout to send: the deal itself is being released, or one of its milestones is. */
export async function payoutWaiting(client: any, agreement: { id: string; status?: string | null }): Promise<boolean> {
  if (agreement.status === 'PROCESSING_RELEASE') return true;
  if (!MILESTONE_DEAL_STATUSES.includes(agreement.status ?? '')) return false;
  const releasing = await listAll<any>(nextToken => client.models.Milestone.milestonesByStatus({ status: 'PROCESSING_RELEASE' }, { nextToken }));
  return releasing.some(m => m.agreementId === agreement.id);
}

/** The seller's saved payout accounts, as staff may see them: bank and last four digits only. */
export async function sellerPayoutAccounts(client: any, sellerId: string): Promise<any[]> {
  return listAll<any>(nextToken => client.models.PayoutDestination.list({ filter: { userId: { eq: sellerId } }, nextToken }));
}

/**
 * Finds one of the seller's saved accounts from what staff can see (bank code and last four digits) or from the full
 * number. Null when nothing matches or when two saved accounts share the same bank and ending.
 */
export async function findSellerPayoutAccount(client: any, sellerId: string, pick: { accountNumber?: unknown; bankCode?: unknown; last4?: unknown }): Promise<any | null> {
  const bankCode = String(pick.bankCode ?? '').trim();
  if (!sellerId || !bankCode) return null;
  if (typeof pick.accountNumber === 'string' && pick.accountNumber.trim()) {
    const { data } = await client.models.PayoutDestination.get({ accountNumber: pick.accountNumber.trim(), bankCode });
    return data && data.userId === sellerId ? data : null;
  }
  const last4 = String(pick.last4 ?? '').trim();
  if (!/^\d{4}$/.test(last4)) return null;
  const matches = (await sellerPayoutAccounts(client, sellerId)).filter(d => d.bankCode === bankCode && String(d.accountNumber).endsWith(last4));
  return matches.length === 1 ? matches[0] : null;
}

const CLOSED_DEAL_STATUSES = ['RELEASED', 'CANCELLED', 'REJECTED'];

/**
 * The seller's deals that will still pay out to this saved account: not finished and not already paid. Removing the
 * account would leave them with nowhere to send the money, so removal waits until they are moved or done.
 */
export async function openDealsOnAccount(client: any, sellerId: string, accountNumber: string, bankCode: string): Promise<{ deals: any[]; count: number; amount: number; currency: string }> {
  const deals = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate({ recipientId: sellerId }, { nextToken }));
  const onAccount = deals.filter(a => a.recipientId === sellerId && a.recipientAccountNumber === accountNumber && a.recipientBankCode === bankCode
    && !CLOSED_DEAL_STATUSES.includes(a.status ?? ''));
  const open: any[] = [];
  let amount = 0;
  for (const a of onAccount) {
    const payouts = await listAll<any>(nextToken => client.models.Payout.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
    if (payouts.some(p => !p.milestoneId && !p.payeeId && p.status === 'SUCCESSFUL')) continue;
    open.push(a); amount += Number(a.amount ?? 0);
  }
  return { deals: open, count: open.length, amount: Math.round(amount * 100) / 100, currency: open[0]?.currency ?? 'NGN' };
}

/** A payout held because the deal's account is gone (removed, or not the seller's): the seller can move it themselves. */
export async function payoutAccountMissing(client: any, a: any): Promise<boolean> {
  if (!a?.payoutHold || a.payoutHoldReason !== 'PAYOUT_FAILED' || !a.recipientId) return false;
  const { data: d } = await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber ?? '', bankCode: a.recipientBankCode ?? '' });
  return !d || d.userId !== a.recipientId;
}
