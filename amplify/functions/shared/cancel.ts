import { createActivityRecord } from './activity.utils';
import { fail, isParticipant } from './auth.utils';
import { formatCurrency } from './currency.utils';
import { RULES, refundBreakdown, gatewayFeeFor, type CancelReason } from './rules';
import { updateAgreementIfStatus } from './conditional-update';
import { listAll } from './list-all';

/**
 * v7 · cancellation & refunds. One module used by:
 *  - growth-action (app actions: cancelOptions · cancelNow · cancelRequest · cancelRespond · cancelWithdraw · cancelNoDelivery · refundStatus)
 *  - join-agreement (seller accepts → buyer may pay)
 *  - evaluate-deadlines (sweepCancellations every 5 min)
 *  - admin-action (cancel.approve / cancel.reject / dispute decisions / refunds)
 * Money only moves in process-refund, which reads Agreement.cancelReason (server-written) to apply FEE_POLICY.
 */
const C = RULES.cancellation;
const iso = (ms = Date.now()) => new Date(ms).toISOString();
const naira = (a: any, amt = a.amount) => formatCurrency(amt, a.currency);
const FUNDED_STATES = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'];
const PRE_PAYMENT = ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'];

export const buyerOf = (a: any) => a.senderId ?? (a.initiatorRole === 'SENDER' ? a.initiatorId : null);
export const sellerOf = (a: any) => a.recipientId ?? (a.initiatorRole === 'RECIPIENT' ? a.initiatorId : null);
const otherParty = (a: any, sub: string) => (buyerOf(a) === sub ? sellerOf(a) : buyerOf(a));

export async function successfulCharge(client: any, agreementId: string) {
  const data: any[] = await listAll((nextToken) => client.models.Transaction.list({ filter: { agreementId: { eq: agreementId }, status: { eq: 'SUCCESSFUL' } }, nextToken }));
  return data.find((t: any) => (t.type ?? 'CHARGE') === 'CHARGE') ?? null;
}

/** Shipped / handed over / service marked done → the buyer can only get money back through a dispute. */
export async function isShipped(client: any, a: any) {
  if (a.status === 'READY_FOR_RELEASE' || a.status === 'PROCESSING_RELEASE') return true;
  if (a.activeShipmentId) {
    const { data: s } = await client.models.Shipment.get({ id: a.activeShipmentId });
    if (s && !['CREATED', 'CANCELLED', 'FAILED'].includes(s.status)) return true;
  }
  const pdc = a.physicalDeliveryContext?.status;
  return !!pdc && !['AWAITING_PACKAGING', 'awaitingPackaging'].includes(pdc);
}

export function deliverByFor(a: any, fundedAtMs = Date.now()) {
  if (a.expectedReleaseDate) return iso(Date.parse(`${a.expectedReleaseDate}T23:59:59+01:00`));
  return iso(fundedAtMs + C.defaultDeliveryDays * 86_400_000);
}

async function notify(client: any, userId: string | null | undefined, a: any, title: string, body: string, type: 'AGREEMENT' | 'PAYMENT' | 'DISPUTE' = 'AGREEMENT') {
  if (!userId) return;
  try { await createActivityRecord(client, userId, type, title, body, a.id, naira(a), a.description); } catch { /* never block money flow on a notification */ }
}

const CANCEL_REVIEW_WINDOW_DAYS = 30;

/** Total of agreed cancellations between the same two people, so splitting an amount can't dodge review. */
export function recentAgreedCancelTotal(rows: any[], a: any) {
  const pair = [buyerOf(a), sellerOf(a)].sort().join('|');
  return rows
    .filter(r => r.id !== a.id && ['MUTUAL', 'SELLER_CANCEL'].includes(r.cancelReason) && [buyerOf(r), sellerOf(r)].sort().join('|') === pair)
    .reduce((sum, r) => sum + r.amount, 0);
}

async function needsCancelReview(client: any, a: any) {
  if (a.amount > C.reviewAbove) return true;
  const since = iso(Date.now() - CANCEL_REVIEW_WINDOW_DAYS * 86_400_000);
  const rows: any[] = await listAll((nextToken) => client.models.Agreement.agreementsByStatus({ status: 'CANCELLED', createdAt: { ge: since } }, { nextToken }));
  return recentAgreedCancelTotal(rows, a) + a.amount > C.reviewAbove;
}

/** Ends the agreement. process-refund picks it up from the stream if money was paid. */
export async function finalizeCancel(client: any, a: any, reason: CancelReason, actorId: string, extra: Record<string, any> = {}) {
  const status = reason === 'SELLER_DECLINED' ? 'REJECTED' : 'CANCELLED';
  // Conditional on the status we decided from, so a cancel can never race a release or another cancel.
  const written = await updateAgreementIfStatus(client, {
    id: a.id, status, cancelReason: reason, statusReason: `CANCEL:${reason}`, cancelledAt: iso(), lastUpdatedBy: actorId,
    autoReleaseBlocked: false, ...extra,
  }, a.status);
  if (!written) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
}

/** What can this user do right now? Drives every cancel button in the app. */
export async function cancelOptions(client: any, a: any, sub: string) {
  const buyer = buyerOf(a) === sub, now = Date.now();
  const tx = PRE_PAYMENT.includes(a.status) ? null : await successfulCharge(client, a.id);
  const paid = tx ? tx.amount : 0;
  const shipped = FUNDED_STATES.includes(a.status) ? await isShipped(client, a) : false;
  const pendingReq = a.cancelRequestStatus === 'PENDING' || a.cancelRequestStatus === 'REVIEW';
  const noDeliveryFrom = a.deliverBy ? Date.parse(a.deliverBy) + C.deliveryGraceMs : null;

  const preview = (reason: CancelReason) => tx ? refundBreakdown({ paid, gatewayFee: tx.gatewayFee ?? gatewayFeeFor(a.amount), reason, feeWaived: a.feeWaived }) : null;
  const legacyPaidUnaccepted = a.status === 'AWAITING_RECIPIENT' && !!tx;

  return {
    status: a.status, isBuyer: buyer, paid, shipped,
    autoReleaseBlocked: !!a.autoReleaseBlocked, inspectionWindowSec: a.inspectionWindowSec ?? null,
    // instant cancel: anything before payment; legacy pay-first before the seller accepted
    canCancelNow: (PRE_PAYMENT.includes(a.status) && !legacyPaidUnaccepted) || (legacyPaidUnaccepted && buyer),
    canDecline: legacyPaidUnaccepted && !buyer,
    cancelNowReason: legacyPaidUnaccepted ? (buyer ? 'BUYER_BEFORE_ACCEPT' : 'SELLER_DECLINED') : 'UNPAID',
    // after payment: request (seller any time before release; buyer only before shipping)
    canRequest: FUNDED_STATES.includes(a.status) && !pendingReq && (!buyer || !shipped),
    mustDispute: FUNDED_STATES.includes(a.status) && buyer && shipped,
    canNoDelivery: FUNDED_STATES.includes(a.status) && buyer && !shipped && !!noDeliveryFrom && now >= noDeliveryFrom,
    noDeliveryFrom: noDeliveryFrom ? iso(noDeliveryFrom) : null,
    request: a.cancelRequestStatus ? {
      status: a.cancelRequestStatus, byMe: a.cancelRequestedById === sub, reason: a.cancelRequestReason,
      at: a.cancelRequestedAt, respondBy: a.cancelRespondBy, needsReview: a.amount > C.reviewAbove,
    } : null,
    acceptBy: a.acceptBy, payBy: a.payBy, acceptedAt: a.acceptedAt,
    refundPreview: {
      MUTUAL: preview('MUTUAL'), SELLER_CANCEL: preview('SELLER_CANCEL'), SELLER_NO_DELIVERY: preview('SELLER_NO_DELIVERY'),
      BUYER_BEFORE_ACCEPT: preview('BUYER_BEFORE_ACCEPT'), SELLER_DECLINED: preview('SELLER_DECLINED'),
    },
  };
}

/** Placeholder bank on agreements sent to a phone number; never matches a real destination, so payouts hold. */
export const PENDING_PAYOUT = 'PENDING';

export async function cancelAction(client: any, sub: string, action: string, p: any): Promise<unknown> {
  const { data: a } = await client.models.Agreement.get({ id: p.agreementId });
  if (!a || !(isParticipant(a, sub) || a.initiatorId === sub)) fail('NOT_FOUND');
  const o = await cancelOptions(client, a, sub);
  const reason = String(p.reason ?? '').trim().slice(0, 500);

  switch (action) {
    case 'cancelOptions': return o;

    /** Seller taps Accept on a buyer-created agreement (after joinAgreement). Declining never calls this. */
    case 'acceptAsSeller': {
      if (a.recipientId !== sub) fail('FORBIDDEN', 'Only the seller can accept.');
      // Invited by phone: the seller names their own payout bank here, before the buyer can pay.
      if (a.recipientAccountNumber === PENDING_PAYOUT) {
        const { data: d } = await client.models.PayoutDestination.get({ accountNumber: String(p.payoutAccountNumber ?? ''), bankCode: String(p.payoutBankCode ?? '') });
        if (!d || d.userId !== sub) fail('PAYOUT_REQUIRED', 'Choose a payout bank in your own name to accept.');
        await client.models.Agreement.update({ id: a.id, recipientAccountNumber: d.accountNumber, recipientBankCode: d.bankCode, lastUpdatedBy: sub });
      }
      const accepted = await markAcceptedAwaitingPayment(client, a, sub);
      return { accepted, legacyPaid: !accepted && a.status === 'AWAITING_RECIPIENT' };
    }

    case 'cancelNow': {
      if (o.canDecline && p.decline) {
        await finalizeCancel(client, a, 'SELLER_DECLINED', sub);
        await notify(client, buyerOf(a), a, 'Seller declined', `${naira(a)} incl. the payment fee is coming back to you.`, 'PAYMENT');
        return { ok: true, reason: 'SELLER_DECLINED' };
      }
      if (!o.canCancelNow) fail('NOT_ALLOWED', o.mustDispute ? 'The item is on its way. Report a problem instead.' : 'This agreement can’t be cancelled directly. Ask the other side to cancel.');
      const r = o.cancelNowReason as CancelReason;
      await finalizeCancel(client, a, r, sub);
      await notify(client, otherParty(a, sub), a, 'Agreement cancelled', reason ? `Cancelled: “${reason}”.` : 'The other side cancelled before any work started.');
      return { ok: true, reason: r, refund: r === 'BUYER_BEFORE_ACCEPT' ? o.refundPreview.BUYER_BEFORE_ACCEPT : null };
    }

    case 'cancelRequest': {
      if (!o.canRequest) fail('NOT_ALLOWED', o.mustDispute ? 'The item is on its way, so cancelling needs a dispute. Tap “Report a problem”.' : 'You can’t ask to cancel right now.');
      if (reason.length < 5) fail('REASON_REQUIRED', 'Tell the other side why (at least a few words).');
      const respondBy = iso(Date.now() + C.requestReplyMs);
      const { errors } = await client.models.Agreement.update({ id: a.id, cancelRequestedById: sub, cancelRequestedAt: iso(), cancelRequestReason: reason, cancelRespondBy: respondBy, cancelRequestStatus: 'PENDING', lastUpdatedBy: sub });
      if (errors?.length) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
      await notify(client, otherParty(a, sub), a, 'Request to cancel', `They want to cancel: “${reason}”. Reply within 24h or it goes to Cleer to decide.`);
      return { ok: true, respondBy };
    }

    case 'cancelWithdraw': {
      if (a.cancelRequestStatus !== 'PENDING' || a.cancelRequestedById !== sub) fail('NOT_ALLOWED');
      await client.models.Agreement.update({ id: a.id, cancelRequestStatus: 'WITHDRAWN', lastUpdatedBy: sub });
      await notify(client, otherParty(a, sub), a, 'Cancel request withdrawn', 'The agreement continues as normal.');
      return { ok: true };
    }

    case 'cancelRespond': {
      if (a.cancelRequestStatus !== 'PENDING' || a.cancelRequestedById === sub) fail('NOT_ALLOWED', 'There’s no request waiting for you.');
      if (!FUNDED_STATES.includes(a.status)) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
      if (!p.accept) {
        await client.models.Agreement.update({ id: a.id, cancelRequestStatus: 'DECLINED', lastUpdatedBy: sub });
        await notify(client, a.cancelRequestedById, a, 'Cancel request declined', 'The agreement continues. If something is wrong, open a dispute from the agreement.');
        return { ok: true, status: 'DECLINED' };
      }
      if (await needsCancelReview(client, a)) {
        await client.models.Agreement.update({ id: a.id, cancelRequestStatus: 'REVIEW', autoReleaseBlocked: true, autoReleaseBlockReason: 'CANCEL_REVIEW', lastUpdatedBy: sub });
        await client.models.ExceptionCase.create({ kind: 'CANCEL_REVIEW', severity: a.amount >= 500_000 ? 'HIGH' : 'MEDIUM', status: 'OPEN', agreementId: a.id, userId: a.cancelRequestedById,
          summary: `Agreed cancellation · ${naira(a)} · “${a.cancelRequestReason ?? ''}”`, suggestedAction: 'Check chat + delivery for signs of collusion or a laundering round-trip, then approve or reject in Cancellations', createdAt: iso() });
        for (const u of [buyerOf(a), sellerOf(a)]) await notify(client, u, a, 'Cancellation agreed', 'Both of you agreed. Cleer checks cancellations over ₦50,000. Usually within 1 working day.');
        return { ok: true, status: 'REVIEW' };
      }
      await client.models.Agreement.update({ id: a.id, cancelRequestStatus: 'APPROVED', lastUpdatedBy: sub });
      await finalizeCancel(client, { ...a, cancelRequestStatus: 'APPROVED' }, agreedCancelReason(a), sub);
      await notify(client, a.cancelRequestedById, a, 'Cancellation agreed', 'The agreement is cancelled. Any refund goes back to the payment method used.');
      return { ok: true, status: 'APPROVED' };
    }

    case 'cancelNoDelivery': {
      if (!o.canNoDelivery) fail('NOT_ALLOWED', o.noDeliveryFrom ? `You can cancel for non-delivery from ${new Date(o.noDeliveryFrom).toLocaleString('en-GB', { timeZone: 'Africa/Lagos', dateStyle: 'medium', timeStyle: 'short' })}.` : 'Not available for this agreement.');
      await finalizeCancel(client, a, 'SELLER_NO_DELIVERY', sub);
      await notify(client, sellerOf(a), a, 'Cancelled: not delivered', `The buyer cancelled because nothing was sent by the delivery date. The ${RULES.fees.gatewayRate * 100}% payment fee will be taken from your next payout.`);
      return { ok: true, refund: o.refundPreview.SELLER_NO_DELIVERY };
    }

    case 'refundStatus': {
      const { data: refunds } = await client.models.Refund.list({ filter: { agreementId: { eq: a.id } } });
      return { cancelReason: a.cancelReason, cancelledAt: a.cancelledAt, refunds: refunds.map((r: any) => ({ amount: r.amount, status: r.status, feeKept: r.feeKept ?? 0, feeRefunded: !!r.feeRefunded, createdAt: r.createdAt, paidAmount: r.paidAmount })) };
    }
  }
  return undefined;
}

/** Seller accepts a buyer-created agreement → buyer has 48h to pay. Called from join-agreement. */
export async function markAcceptedAwaitingPayment(client: any, a: any, sellerId: string) {
  if (a.initiatorRole !== 'SENDER' || a.status !== 'AWAITING_RECIPIENT') return false;
  if (await successfulCharge(client, a.id)) return false; // legacy pay-first agreement: old flow continues
  const payBy = iso(Date.now() + C.payAfterAcceptMs);
  await client.models.Agreement.update({ id: a.id, status: 'AWAITING_FUNDING', acceptedAt: iso(), payBy, lastUpdatedBy: sellerId });
  await notify(client, buyerOf(a), a, 'Seller accepted · pay now', `Pay ${naira(a)} within 48 hours to lock it in. Your money stays in escrow until you confirm delivery.`, 'PAYMENT');
  return true;
}

/** Every 5 minutes from evaluate-deadlines (autoRelease mode). Each step is idempotent. */
export async function sweepCancellations(client: any) {
  const now = Date.now(), sys = 'SYSTEM_CANCEL_SWEEPER';
  const byStatus = async (status: string) => {
    const out: any[] = []; let nextToken: string | undefined;
    do { const r = await client.models.Agreement.agreementsByStatus({ status }, { limit: 500, nextToken }); out.push(...r.data); nextToken = r.nextToken ?? undefined; } while (nextToken);
    return out;
  };

  // 1. Seller never accepted a buyer-created agreement
  for (const a of await byStatus('AWAITING_RECIPIENT')) {
    if (a.initiatorRole !== 'SENDER') continue;
    const acceptBy = a.acceptBy ? Date.parse(a.acceptBy) : Date.parse(a.createdAt) + C.acceptMs;
    if (now < acceptBy) continue;
    const paid = !!(await successfulCharge(client, a.id));
    try { await finalizeCancel(client, a, paid ? 'NOT_ACCEPTED' : 'UNPAID', sys); } catch { continue; }
    await notify(client, buyerOf(a), a, 'Seller didn’t accept', paid ? `${naira(a)} incl. the payment fee is coming back to you.` : 'The agreement expired. Nothing was charged.', paid ? 'PAYMENT' : 'AGREEMENT');
  }

  // 2. Accepted but not paid within 48h
  for (const a of await byStatus('AWAITING_FUNDING')) {
    if (!a.payBy || now < Date.parse(a.payBy)) continue;
    try { await finalizeCancel(client, a, 'PAY_EXPIRED', sys); } catch { continue; }
    await notify(client, buyerOf(a), a, 'Agreement expired', 'You didn’t pay within 48 hours. Nothing was charged. Start a new one any time.');
    await notify(client, sellerOf(a), a, 'Buyer didn’t pay', 'The agreement expired without payment. Nothing to do.');
  }

  for (const status of FUNDED_STATES) for (const a of await byStatus(status)) {
    // 3. Cancel request not answered in 24h → dispute (never an automatic refund)
    if (a.cancelRequestStatus === 'PENDING' && a.cancelRespondBy && now >= Date.parse(a.cancelRespondBy)) {
      await client.models.Agreement.update({ id: a.id, cancelRequestStatus: 'EXPIRED', lastUpdatedBy: sys });
      const { data: open } = await client.models.Dispute.disputesByAgreementId({ agreementId: a.id });
      if (!open.some((d: any) => d.status === 'OPEN' || d.status === 'UNDER_REVIEW')) {
        await client.models.Dispute.create({
          agreementId: a.id, raisedById: a.cancelRequestedById, respondentId: otherParty(a, a.cancelRequestedById),
          reason: 'CANCEL_NOT_ANSWERED', description: `Cancel request not answered within 24h. Reason given: “${a.cancelRequestReason ?? ''}”`,
          status: 'OPEN', stage: 'AWAITING_RESPONSE', respondBy: iso(now + RULES.disputes.responseMs), isLateClaim: false,
          priority: a.amount >= 500_000 ? 'HIGH' : 'NORMAL', participants: a.participants, lastUpdatedBy: sys,
        });
        await client.models.Agreement.update({ id: a.id, status: 'DISPUTED', autoReleaseBlocked: true, autoReleaseBlockReason: 'DISPUTE', lastUpdatedBy: sys });
      }
      for (const u of [buyerOf(a), sellerOf(a)]) await notify(client, u, a, 'Cancel request sent to Cleer', 'There was no reply in 24 hours, so Cleer will decide. Add any evidence in the dispute.', 'DISPUTE');
      continue;
    }
    // 4. Delivery date + 48h passed and nothing shipped → tell the buyer once
    if (!a.noDeliveryNotifiedAt && a.deliverBy && now >= Date.parse(a.deliverBy) + C.deliveryGraceMs && !(await isShipped(client, a))) {
      await client.models.Agreement.update({ id: a.id, noDeliveryNotifiedAt: iso(), lastUpdatedBy: sys });
      await notify(client, buyerOf(a), a, 'Seller hasn’t delivered', 'You can now cancel and get a full refund, including the payment fee. Open the agreement to cancel.', 'PAYMENT');
      await notify(client, sellerOf(a), a, 'Delivery overdue', 'The buyer can now cancel for non-delivery. If you’ve sent it, add tracking now.');
    }
  }
}

const CLAIM_RECOVERY = /* GraphQL */ `mutation ClaimFeeRecovery($input: UpdateFeeRecoveryInput!, $condition: ModelFeeRecoveryConditionInput) {
  updateFeeRecovery(input: $input, condition: $condition) { id }
}`;

/** Bind each debt to one payout entity. Its retries reuse the deduction; other milestones cannot. */
export async function applyFeeRecoveries(client: any, sellerId: string | null | undefined, payoutAgreementId: string, grossAmount: number, payoutEntityId: string) {
  if (!sellerId) return { deduct: 0, ids: [] as string[] };
  const data = await listAll<any>((nextToken) => client.models.FeeRecovery.feeRecoveriesBySeller({ sellerId }, { limit: 200, nextToken }));
  // Reapply this entity's existing claims first, even if an eventually consistent index still shows OPEN.
  const mine = data.filter((r: any) => r.status === 'OPEN' || (r.status === 'RECOVERED' && r.recoveredOnPayoutId === payoutEntityId))
    .sort((a: any, b: any) => Number(b.recoveredOnPayoutId === payoutEntityId) - Number(a.recoveredOnPayoutId === payoutEntityId));
  let deduct = 0; const ids: string[] = [];
  const cap = Math.max(0, grossAmount - 100); // always leave something to pay out
  for (const r of mine) {
    if (!Number.isFinite(r.amount) || r.amount <= 0 || deduct + r.amount > cap) continue;
    const result = await client.graphql({ query: CLAIM_RECOVERY, variables: {
      input: { id: r.id, status: 'RECOVERED', recoveredOnAgreementId: payoutAgreementId, recoveredOnPayoutId: payoutEntityId, recoveredAt: iso() },
      condition: { or: [
        { status: { eq: 'OPEN' } },
        { status: { eq: 'RECOVERED' }, recoveredOnPayoutId: { eq: payoutEntityId } },
      ] },
    } });
    if (result.errors?.length) {
      // A competing payout/waiver may have won. Read the current row; transport/auth errors must block payout.
      const current = await client.models.FeeRecovery.get({ id: r.id });
      if (current.errors?.length || !current.data || current.data.status === 'OPEN') throw new Error('Fee recovery claim could not be confirmed');
      if (current.data.status !== 'RECOVERED' || current.data.recoveredOnPayoutId !== payoutEntityId) continue;
    } else if (!result.data?.updateFeeRecovery) {
      throw new Error('Fee recovery claim returned no record');
    }
    deduct += r.amount; ids.push(r.id);
  }
  return { deduct: Math.round(deduct * 100) / 100, ids };
}

/** Who asked decides who carries the fee: buyer's choice → MUTUAL (fee kept); seller's request → SELLER_CANCEL (buyer made whole, fee recovered from seller). */
export const agreedCancelReason = (a: any): CancelReason => (a.cancelRequestedById && a.cancelRequestedById === sellerOf(a) ? 'SELLER_CANCEL' : 'MUTUAL');
