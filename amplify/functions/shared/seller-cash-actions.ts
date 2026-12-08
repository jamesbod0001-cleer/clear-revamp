import { fail } from './auth.utils';
import { listAll } from './list-all';
import { payoutNameVerdict, destinationName } from './payout-name';
import { moneyComing, payoutFailure, sellerMayRetry } from './seller-cash';
import { earlyPayoutCap, earlyPayoutPlan } from './pay-code-guard';
import { RULES } from './rules';

export const SELLER_CASH_ACTIONS = ['moneyComing', 'payoutFailure', 'retryPayout', 'earlyPayoutStatus'] as const;

const HELD = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE'];

const sellerDeals = (client: any, sub: string) =>
  listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate({ recipientId: sub }, { sortDirection: 'DESC', limit: 200, nextToken }));

async function ownDeal(client: any, sub: string, id: unknown) {
  const { data: a } = await client.models.Agreement.get({ id: String(id ?? '') });
  if (!a || a.recipientId !== sub) fail('NOT_FOUND', 'This deal is not one you are paid for.');
  return a;
}

/** The most recent dispute Cleer decided for the buyer on one of this seller's deals, within the clean-record window. */
async function lastLostDispute(client: any, sub: string, now: number): Promise<string | null> {
  const since = new Date(now - RULES.earlyPayout.cleanDisputeDays * 86400_000).toISOString();
  const rows = await listAll<any>(nextToken => client.models.Dispute.list({ filter: { decision: { eq: 'REFUND_BUYER' }, decidedAt: { gt: since } }, limit: 500, nextToken }));
  let last: string | null = null;
  for (const d of rows.filter(r => (r.participants ?? []).includes(sub) && r.decision === 'REFUND_BUYER' && String(r.decidedAt ?? '') > since)) {
    const { data: a } = await client.models.Agreement.get({ id: d.agreementId });
    if (a?.recipientId === sub && (!last || d.decidedAt > last)) last = d.decidedAt;
  }
  return last;
}

export async function sellerCashAction(client: any, me: any, sub: string, action: (typeof SELLER_CASH_ACTIONS)[number], p: any, now: string): Promise<unknown> {
  const t = Date.parse(now);
  switch (action) {
    // Cash-4: money held for this seller, by the day it is expected.
    case 'moneyComing':
      return moneyComing(await sellerDeals(client, sub), t);
    // Edge-Payout-Failed: why the bank refused, when Cleer tries again, and whether the seller may ask now.
    case 'payoutFailure': {
      const a = await ownDeal(client, sub, p.agreementId);
      const payouts = await listAll<any>(nextToken => client.models.Payout.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
      const f = payoutFailure(payouts.filter(x => x.agreementId === a.id), a, t);
      const { data: dest } = a.recipientAccountNumber && a.recipientBankCode
        ? await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber, bankCode: a.recipientBankCode })
        : { data: null };
      const verdict = dest ? payoutNameVerdict(me, destinationName(dest), dest.nameAcceptedName) : null;
      return {
        ...f, code: a.shortCode ?? null, bankName: dest?.bankName ?? null,
        last4: a.recipientAccountNumber ? String(a.recipientAccountNumber).slice(-4) : null,
        payoutName: verdict?.expected ?? null, mayRetry: sellerMayRetry(f, a, t).ok,
      };
    }
    // "Try this account again" once the automatic tries are used up: the sweeper gets a fresh set of tries.
    case 'retryPayout': {
      const a = await ownDeal(client, sub, p.agreementId);
      const payouts = await listAll<any>(nextToken => client.models.Payout.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
      const own = payouts.filter(x => x.agreementId === a.id);
      const f = payoutFailure(own, a, t);
      const may = sellerMayRetry(f, a, t);
      if (!may.ok) {
        if (may.why === 'TOO_SOON') fail('TOO_SOON', 'You asked a little while ago. Try again later, or use another bank account.');
        if (may.why === 'OTHER_HOLD') fail('PAYOUT_HELD', 'This payout is waiting for a check. Cleer will tell you when it is on its way.');
        fail('STILL_TRYING', 'Cleer is still trying this payout. We’ll tell you when it lands.');
      }
      const failedCount = own.filter(x => !x.milestoneId && !x.payeeId && x.status === 'FAILED').length;
      await client.models.Agreement.update({ id: a.id, payoutHold: false, payoutHoldReason: null, payoutAttemptsBase: failedCount, sellerPayoutRetryAt: now, lastUpdatedBy: sub });
      return { retrying: true };
    }
    // Cash-3: whether this seller qualifies for early payout at courier pickup, with the deal it would apply to.
    case 'earlyPayoutStatus': {
      const deals = await sellerDeals(client, sub);
      const held = deals.filter(d => HELD.includes(d.status));
      const deal = p.agreementId ? held.find(d => d.id === p.agreementId) : held.filter(d => d.deliveryChoice === 'COURIER').sort((x, y) => y.amount - x.amount)[0];
      const plan = earlyPayoutPlan({
        trust: me.trustScore ?? null, level: me.level ?? null, lastLostDisputeAt: await lastLostDispute(client, sub, t), now: t,
        bookedInCleer: deal?.deliveryChoice === 'COURIER', amount: Number(deal?.amount ?? 0), outstanding: 0,
      });
      return { trust: me.trustScore ?? null, level: me.level ?? null, cap: earlyPayoutCap(me.level), deal: deal ? { id: deal.id, title: deal.description ?? '', amount: deal.amount } : null, ...plan };
    }
  }
}
