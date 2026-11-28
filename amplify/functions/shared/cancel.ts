import { bookingLateCancelReason, bookingNoShowPercent, isLateBookingSettlement } from './booking-no-show';
import { invitationClaimCondition } from './invitation-claim';
import { assertWithinLimit } from './limits';
import { createActivityRecord } from './activity.utils';
import { fail, isParticipant } from './auth.utils';
import { formatCurrency } from './currency.utils';
import { RULES, refundBreakdown, gatewayFeeFor, type CancelReason } from './rules';
import { updateAgreementIfStatus } from './conditional-update';
import { listAll } from './list-all';
import { updateAgreementIf } from './conditional-update';
import { sendPendingAgreementReminder } from './agreement-reminder';
import { holdRelease } from './dispute-holds';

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

/** Legacy buyer-first checkout could already have a successful charge while awaiting acceptance. */
export async function wasFundedBeforeCancellation(client: any, previous: any) {
  if (!previous) return false;
  if (previous.fundedAt || FUNDED_STATES.includes(previous.status) ||
      ['PROCESSING_RELEASE', 'DISPUTED', 'RELEASED'].includes(previous.status)) return true;
  if (previous.status !== 'AWAITING_RECIPIENT' || previous.paymentLinkId) return false;
  return !!await successfulCharge(client, previous.id);
}

/** Shipped / handed over / service marked done → the buyer can only get money back through a dispute. */
export async function isShipped(client: any, a: any) {
  if (a.status === 'READY_FOR_RELEASE' || a.status === 'PROCESSING_RELEASE') return true;
  if (a.serviceKind === 'RIDER_DELIVERY') {
    const r = await client.models.Shipment.get({ id: a.deliveryShipmentId });
    if (r.errors?.length || !r.data) fail('LOOKUP_FAILED');
    return !['CREATED','BOOKED','CANCELLED','FAILED'].includes(r.data.status);
  }
  if (a.activeShipmentId) {
    const { data: s } = await client.models.Shipment.get({ id: a.activeShipmentId });
    if (s && !['CREATED', 'CANCELLED', 'FAILED'].includes(s.status)) return true;
  }
  const pdc = a.physicalDeliveryContext?.status;
  return !!pdc && !['AWAITING_PACKAGING', 'awaitingPackaging'].includes(pdc);
}

export function deliverByFor(a: any, fundedAtMs = Date.now()) {
  if (a.bookingStartsAt) return a.bookingStartsAt;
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

  const bookingTime = Date.parse(a.bookingStartsAt);
  const bookingReadyToCancel = Number.isFinite(bookingTime) && a.currency === 'NGN' && a.disbursementType === 'ONE_TIME' &&
    ['FUNDED', 'IN_PROGRESS'].includes(a.status) && tx && !shipped && !pendingReq &&
    !a.autoReleaseBlocked && !a.payoutHold && !a.activeDisputeId && !a.settlementRevision && buyerOf(a) && sellerOf(a) && buyerOf(a) !== sellerOf(a);
  const sellerCancelsBooking = !!bookingReadyToCancel && sellerOf(a) === sub;
  const buyerCancelsLate = !!bookingReadyToCancel && buyer && a.bookingLateCancelAccepted === true &&
    a.bookingNoShowPercent === bookingNoShowPercent && now < bookingTime && bookingTime - now < 48 * 3_600_000;
  const bookingCancelReason = sellerCancelsBooking ? 'SELLER_CANCEL' : buyerCancelsLate ? bookingLateCancelReason : null;

  return {
    status: a.status, isBuyer: buyer, paid, shipped,
    lateBookingCancelled: isLateBookingSettlement(a),
    autoReleaseBlocked: !!a.autoReleaseBlocked, inspectionWindowSec: a.inspectionWindowSec ?? null,
    // instant cancel: anything before payment; legacy pay-first before the seller accepted
    canCancelNow: !!bookingCancelReason || (PRE_PAYMENT.includes(a.status) && !legacyPaidUnaccepted) || (legacyPaidUnaccepted && buyer),
    canDecline: legacyPaidUnaccepted && !buyer,
    cancelNowReason: bookingCancelReason ?? (legacyPaidUnaccepted ? (buyer ? 'BUYER_BEFORE_ACCEPT' : 'SELLER_DECLINED') : 'UNPAID'),
    // after payment: request (seller any time before release; buyer only before shipping)
    canRequest: !bookingCancelReason && FUNDED_STATES.includes(a.status) && !pendingReq && (!buyer || !shipped),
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
  if (action === 'acceptBuyerInvitation') return acceptBuyerInvitation(client, sub, p);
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
        if (!await updateAgreementIfStatus(client, { id: a.id, recipientAccountNumber: d.accountNumber, recipientBankCode: d.bankCode, lastUpdatedBy: sub }, 'AWAITING_RECIPIENT')) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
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
      if (o.cancelNowReason === bookingLateCancelReason || o.cancelNowReason === 'SELLER_CANCEL') {
        const sellerCancelled = o.cancelNowReason === 'SELLER_CANCEL';
        const now = iso();
        const unchanged = (field: string) => a[field] == null
          ? { or: [{ [field]: { attributeExists: false } }, { [field]: { attributeType: '_null' } }] }
          : { [field]: { eq: a[field] } };
        const moved = await updateAgreementIf(client, {
          id: a.id, status: sellerCancelled ? 'CANCELLED' : 'PROCESSING_RELEASE',
          statusReason: sellerCancelled ? 'CANCEL:SELLER_CANCEL' : `SPLIT:${bookingNoShowPercent}`,
          ...(sellerCancelled ? { cancelReason: 'SELLER_CANCEL' } : { releaseEligibleAt: now }),
          cancelledAt: now, lastUpdatedBy: sub,
        }, { and: [{ status: { eq: a.status } }, ...[
          'payoutHold', 'autoReleaseBlocked', 'settlementRevision', 'activeDisputeId', 'cancelRequestStatus',
        ].map(unchanged)] });
        if (!moved) fail('CHANGED', 'This booking changed. Open it again before you cancel.');
        await notify(client, otherParty(a, sub), a, 'Booking cancelled', sellerCancelled
          ? 'The seller cancelled. Your full payment, including the payment fee, will be refunded.'
          : 'The buyer cancelled close to the booking time. Cleer will process the agreed 30% booking deposit.', 'PAYMENT');
        return { ok: true, reason: o.cancelNowReason };
      }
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
        await client.models.Agreement.update({ id: a.id, cancelRequestStatus: 'REVIEW', lastUpdatedBy: sub });
        await holdRelease(client, a, 'CANCEL_REVIEW', sub); // never replaces an existing risk/admin hold reason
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
      const refunds = await listAll<any>(nextToken => client.models.Refund.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
      return { cancelReason: a.cancelReason, cancelledAt: a.cancelledAt, refunds: refunds.map((r: any) => ({ amount: r.amount, status: r.status, feeKept: r.feeKept ?? 0, feeRefunded: !!r.feeRefunded, createdAt: r.createdAt, paidAmount: r.paidAmount })) };
    }
  }
  return undefined;
}

/** Possession of a share code permits reviewing an unpaid buyer invitation, not consuming it on open. */
export async function acceptBuyerInvitation(client: any, sub: string, p: any) {
  const code = String(p.shortCode ?? '');
  if (!/^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$/.test(code)) fail('LINK_UNAVAILABLE');
  const found = await client.models.Agreement.listAgreementByShortCode({ shortCode: code }, {
    selectionSet: ['id', 'shortCode', 'amount', 'currency', 'description', 'disbursementType', 'status',
      'initiatorId', 'initiatorRole', 'senderId', 'recipientId', 'participants',
      'recipientAccountNumber', 'recipientBankCode', 'linkRevokedAt', 'linkExpiresAt',
      'linkLocked', 'invitedPhone', 'acceptedAt', 'serviceKind', 'paymentLinkId', 'acceptBy'],
  });
  if (found.errors?.length) {
    console.warn('INVITATION_LOOKUP_FAILED', { errors: found.errors.map((e: any) => ({ type: e.errorType, path: e.path })) });
    fail('LOOKUP_FAILED');
  }
  const a = found.data?.[0];
  if (!a || a.initiatorRole !== 'SENDER' || a.serviceKind) fail('LINK_UNAVAILABLE');
  if (a.initiatorId === sub || buyerOf(a) === sub) fail('CANNOT_JOIN_OWN_AGREEMENT');
  if (a.linkRevokedAt || (a.linkExpiresAt && Date.parse(a.linkExpiresAt) <= Date.now())) fail('LINK_EXPIRED');
  if (a.paymentLinkId && a.recipientId !== sub) fail('LINK_UNAVAILABLE');
  const resume = !!a.acceptedAt && a.recipientId === sub;
  if (!resume) assertPaymentLinkAcceptanceWindow(a);
  if (a.acceptedAt && !resume) fail('LINK_ALREADY_USED');
  if (!resume && a.status !== 'AWAITING_RECIPIENT') fail('LINK_UNAVAILABLE');
  if (resume && a.status !== 'AWAITING_RECIPIENT') {
    if (['AWAITING_FUNDING', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED'].includes(a.status)) return { accepted: true, agreementId: a.id };
    fail('LINK_UNAVAILABLE');
  }
  if (!resume && await successfulCharge(client, a.id)) {
    if (a.recipientId !== sub) fail('LINK_UNAVAILABLE');
    return { legacy: true, agreementId: a.id };
  }
  let accepted = a;
  if (!resume) {
    await assertWithinLimit(client, sub, a.amount);
    const d = await client.models.PayoutDestination.get({ accountNumber: String(p.payoutAccountNumber ?? ''), bankCode: String(p.payoutBankCode ?? '') });
    if (d.errors?.length) fail('LOOKUP_FAILED');
    if (!d.data || d.data.userId !== sub) fail('PAYOUT_REQUIRED', 'Choose a payout bank in your own name to accept.');
    const patch = { id: a.id, recipientId: sub, participants: [...new Set([buyerOf(a), sub])],
      recipientAccountNumber: d.data.accountNumber, recipientBankCode: d.data.bankCode,
      acceptedAt: iso(), status: 'AWAITING_RECIPIENT', lastUpdatedBy: sub };
    const r = await client.graphql({ query: 'mutation AcceptBuyerInvitation($input: UpdateAgreementInput!, $condition: ModelAgreementConditionInput) { updateAgreement(input: $input, condition: $condition) { id } }', variables: { input: patch, condition: invitationClaimCondition(a) } });
    if (r.errors?.length || !r.data?.updateAgreement?.id) fail('CHANGED', 'This agreement changed. Refresh before accepting.');
    accepted = { ...a, ...patch };
  }
  if (accepted.disbursementType === 'MILESTONES') {
    const milestones = await listAll<any>(nextToken => client.models.Milestone.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
    for (const m of milestones) {
      const r = await client.models.Milestone.update({ id: m.id, participants: accepted.participants });
      if (r.errors?.length) fail('INVITATION_SETUP_PENDING', 'Acceptance is saved. Retry to finish setting up the agreement.');
    }
  }
  // Keep funding blocked until milestone access has been reconciled. A retry resumes the same seller.
  if (!await updateAgreementIf(client, { id: a.id, status: 'AWAITING_FUNDING', payBy: iso(Date.now() + C.payAfterAcceptMs), lastUpdatedBy: sub }, invitationClaimCondition(accepted))) fail('CHANGED', 'This agreement changed. Refresh before continuing.');
  await notify(client, buyerOf(a), accepted, 'Seller accepted · pay now', `Pay ${naira(a)} within 48 hours to lock it in.`, 'PAYMENT');
  return { accepted: true, agreementId: a.id };
}

function assertPaymentLinkAcceptanceWindow(a: any) {
  if (a.paymentLinkId && a.acceptBy && Date.parse(a.acceptBy) <= Date.now()) {
    fail('LINK_EXPIRED', 'This request has expired. Ask the buyer to send a new one.');
  }
}

/** Seller accepts a buyer-created agreement → buyer has 48h to pay. Called from join-agreement. */
export async function markAcceptedAwaitingPayment(client: any, a: any, sellerId: string) {
  if (a.initiatorRole !== 'SENDER' || a.status !== 'AWAITING_RECIPIENT') return false;
  assertPaymentLinkAcceptanceWindow(a);
  if (await successfulCharge(client, a.id)) return false; // legacy pay-first agreement: old flow continues
  const payBy = iso(Date.now() + C.payAfterAcceptMs);
  // Conditional: a buyer cancelling at the same moment must not be overwritten by the acceptance.
  if (!await updateAgreementIfStatus(client, { id: a.id, status: 'AWAITING_FUNDING', acceptedAt: iso(), payBy, lastUpdatedBy: sellerId }, 'AWAITING_RECIPIENT')) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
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
    if (!a.payBy || now < Date.parse(a.payBy)) {
      if ((a.paymentLinkId || a.storefrontListingId) && a.recipientId && !a.lastReminderAt && a.acceptedAt &&
          now - Date.parse(a.acceptedAt) >= 2 * 3_600_000) {
        try { await sendPendingAgreementReminder(client, a.recipientId, a.id, '', true); }
        catch (error) { console.warn('PAYMENT_LINK_REMINDER_RETRY', a.id, (error as Error).name); }
      }
      continue;
    }
    try { await finalizeCancel(client, a, 'PAY_EXPIRED', sys); } catch { continue; }
    await notify(client, buyerOf(a), a, 'Agreement expired', a.bookingStartsAt || a.retainerMonth
      ? 'The payment window ended before Cleer confirmed a payment.'
      : 'You didn’t pay within 48 hours. Nothing was charged. Start a new one any time.');
    await notify(client, sellerOf(a), a, 'Buyer didn’t pay', 'The agreement expired without payment. Nothing to do.');
  }

  for (const status of FUNDED_STATES) for (const a of await byStatus(status)) {
    // 3. Cancel request not answered in 24h → dispute (never an automatic refund)
    if (a.cancelRequestStatus === 'PENDING' && a.cancelRespondBy && now >= Date.parse(a.cancelRespondBy)) {
      try { if (!await escalateUnansweredCancel(client, a, now)) continue; } catch { continue; }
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

/**
 * Unanswered cancel request → dispute, opened the same recoverable way as disputeAction.open: the agreement takes the
 * hold and records the case intent and its prior hold in one conditional write, then the case is created with a
 * deterministic id. If the case write fails, the requester's "open dispute" retry completes it.
 */
async function escalateUnansweredCancel(client: any, a: any, now: number) {
  const id = `CANCEL-${a.id}-${Date.parse(a.cancelRequestedAt ?? a.cancelRespondBy) || now}`;
  const pending = { id, agreementId: a.id, raisedById: a.cancelRequestedById, respondentId: otherParty(a, a.cancelRequestedById),
    reason: 'CANCEL_NOT_ANSWERED', description: `Cancel request not answered within 24h. Reason given: “${a.cancelRequestReason ?? ''}”`,
    priorReleaseBlocked: a.autoReleaseBlocked === true, priorReleaseBlockReason: a.autoReleaseBlockReason ?? null, priorAgreementStatus: a.status,
    isLateClaim: false, participants: a.participants };
  const condition: any = { status: { eq: a.status }, cancelRequestStatus: { eq: 'PENDING' } };
  const moved = await updateAgreementIf(client, { id: a.id, status: 'DISPUTED', preDisputeStatus: a.status, cancelRequestStatus: 'EXPIRED',
    activeDisputeId: id, pendingDispute: JSON.stringify(pending), autoReleaseBlocked: true, autoReleaseBlockReason: `DISPUTE:${id}`, lastUpdatedBy: 'SYSTEM_CANCEL_SWEEPER' }, condition);
  if (!moved) return false;
  const created = await client.models.Dispute.create({ ...pending, status: 'OPEN', stage: 'AWAITING_RESPONSE', respondBy: iso(now + RULES.disputes.responseMs),
    priority: a.amount >= 500_000 ? 'HIGH' : 'NORMAL', lastUpdatedBy: 'SYSTEM_CANCEL_SWEEPER' });
  if (created.errors?.length && !(await client.models.Dispute.get({ id })).data) return true; // held; the requester's retry finishes the case
  return true;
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
