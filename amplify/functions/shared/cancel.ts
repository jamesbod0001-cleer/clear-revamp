import { staleCourierPatch, STALE_COURIER_NOTICE } from './stale-courier-quote';
import { deliveryUnderWay, isActive, kindOf, courierName } from './delivery-rules';
import { payoutNameVerdict, destinationName } from './payout-name';
import { bookingLateCancelReason, bookingNoShowPercent, isLateBookingSettlement } from './booking-no-show';
import { invitationClaimCondition, invitationAssignmentError } from './invitation-claim';
import { checkSellerLimit, recordOverLimitAcceptance } from './over-limit-hold';
import { createActivityRecord } from './activity.utils';
import { fail, isParticipant } from './auth.utils';
import { formatCurrency } from './currency.utils';
import { loadNonDeliveryDays, pausedDeadline, dealStates, type NonDeliveryDay } from './non-delivery-days';
import { buyerChargesOf } from './delivery-charges';
import { RULES, refundBreakdown, refundGatewayFee, deliverySpentOf, deliveryFeeOf, itemAmountOf, type CancelReason } from './rules';
import { cleerCoversDelivery } from './door-outcome';
import { buyerMayDeclineDelivery } from './delivery-commit';
import { feeShares } from './level-perks';
import { feeBackCredited } from './promo-use';
import { updateAgreementIfStatus } from './conditional-update';
import { listAll } from './list-all';
import { updateAgreementIf } from './conditional-update';
import { sendPendingAgreementReminder } from './agreement-reminder';
import { acceptSoonDue, remindSellerToAccept } from './deal-nudges';
import { holdRelease } from './dispute-holds';
import { assertNotBlocked } from './blocks';
import { refuseWhileLocked } from './takeover-lock';
import { nameMatchScore, NAME_MATCH_AUTO } from './name-match';
import { proposalView } from './price-proposal';
import { applyTrustChange, CANCEL_AFTER_ACCEPT_HEADING, CANCEL_AFTER_ACCEPT_PENALTY } from './trust';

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
  const data: any[] = await listAll((nextToken) => client.models.Transaction.transactionsByAgreement({ agreementId: agreementId }, { filter: { status: { eq: 'SUCCESSFUL' } }, nextToken }));
  return data.find((t: any) => (t.type ?? 'CHARGE') === 'CHARGE') ?? null;
}

/**
 * A stage the buyer released is waiting out the pause before its payout. Agreeing to cancel now would end the deal
 * before the seller is paid for work the buyer already approved, so it waits until that payout has gone.
 */
export async function stageBeingReleased(client: any, a: any) {
  if (a.disbursementType !== 'MILESTONES' || !FUNDED_STATES.includes(a.status)) return false;
  const stages = await listAll<any>(nextToken => client.models.Milestone.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
  return stages.some(m => m.status === 'PROCESSING_RELEASE');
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
/** A courier booked through Cleer is still open on this deal, or a booking is still being confirmed. */
export async function courierBookingLive(client: any, a: any) {
  if (!a.activeShipmentId) return false;
  if (a.deliveryBookingState === 'PENDING' || a.deliveryBookingState === 'REVIEW') return true;
  const { data: s } = await client.models.Shipment.get({ id: a.activeShipmentId });
  return isActive(s) && ['COURIER_BOOKED', 'COURIER_PRACTICE'].includes(kindOf(s));
}

export async function isShipped(client: any, a: any) {
  if (a.status === 'READY_FOR_RELEASE' || a.status === 'PROCESSING_RELEASE') return true;
  if (a.serviceKind === 'DELIVERY_TOPUP') {
    // Once the dearer courier is booked with it, the extra payment is spent: only a dispute can return it.
    const parent = (await client.models.Agreement.get({ id: a.deliveryParentAgreementId })).data;
    return !!parent && parent.deliveryTopUpAgreementId === a.id && parent.deliveryTopUpUsed === true;
  }
  if (a.serviceKind === 'DELIVERY_SELLER') {
    // The seller's own courier payment: once a courier is booked with it, it is spent and only staff can undo it.
    const parent = (await client.models.Agreement.get({ id: a.deliveryParentAgreementId })).data;
    return !!parent && [...(Array.isArray(parent.deliverySellerPaymentIds) ? parent.deliverySellerPaymentIds : []), parent.deliverySellerPaymentId].includes(a.id) && parent.deliverySellerPaymentUsed === true && a.deliveryFeeState === 'BOOKED';
  }
  if (a.serviceKind === 'RIDER_DELIVERY') {
    const r = await client.models.Shipment.get({ id: a.deliveryShipmentId });
    if (r.errors?.length || !r.data) fail('LOOKUP_FAILED');
    return !['CREATED','BOOKED','CANCELLED','FAILED'].includes(r.data.status);
  }
  if (a.activeShipmentId) {
    const { data: s } = await client.models.Shipment.get({ id: a.activeShipmentId });
    if (deliveryUnderWay(s)) return true;
  }
  const pdc = a.physicalDeliveryContext?.status;
  return !!pdc && !['AWAITING_PACKAGING', 'awaitingPackaging'].includes(pdc);
}

export function deliverByFor(a: any, fundedAtMs = Date.now()) {
  if (a.bookingStartsAt) return a.bookingStartsAt;
  // A parcel going abroad gets the longer international delivery time.
  const days = a.goodsDestination === 'shippedAbroad' ? RULES.international.defaultDeliveryDays : C.defaultDeliveryDays;
  const fallback = fundedAtMs + days * 86_400_000;
  const day = typeof a.expectedReleaseDate === 'string' ? a.expectedReleaseDate.slice(0, 10) : '';
  const agreed = /^\d{4}-\d{2}-\d{2}$/.test(day) ? Date.parse(`${day}T23:59:59+01:00`) : NaN;
  // Paid after the agreed day had already ended (a late payment, or an old deal): the seller gets the normal delivery
  // time from payment instead of a deadline that is already overdue.
  if (!Number.isFinite(agreed) || agreed < fundedAtMs) return iso(fallback);
  // A courier the seller chose takes its own time: the deadline is never before the end of the day it should arrive.
  const etaHours = (() => { try { return Number(JSON.parse(a.deliveryQuote ?? 'null')?.eta) || 0; } catch { return 0; } })();
  if (etaHours > 0 && agreed < fundedAtMs + etaHours * 3_600_000) {
    const due = new Date(fundedAtMs + etaHours * 3_600_000 + 3_600_000).toISOString().slice(0, 10);
    return iso(Date.parse(`${due}T23:59:59+01:00`));
  }
  return iso(agreed);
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

export async function needsCancelReview(client: any, a: any) {
  if (a.amount > C.reviewAbove) return true;
  const since = iso(Date.now() - CANCEL_REVIEW_WINDOW_DAYS * 86_400_000);
  const rows: any[] = await listAll((nextToken) => client.models.Agreement.agreementsByStatus({ status: 'CANCELLED', createdAt: { ge: since } }, { nextToken }));
  return recentAgreedCancelTotal(rows, a) + a.amount > C.reviewAbove;
}

const openCancelReviews = (client: any, agreementId: string) => listAll<any>(nextToken =>
  client.models.ExceptionCase.list({ filter: { agreementId: { eq: agreementId }, kind: { eq: 'CANCEL_REVIEW' }, status: { ne: 'RESOLVED' } }, nextToken }));

/**
 * A late "yes" to an unanswered cancel request that Cleer has to check first. The case stays a dispute (the money is
 * already held by it), staff get the same review case as an in-time agreement, and both people are told. Safe to repeat.
 */
export async function sendAgreedCancelToReview(client: any, a: any, d: any) {
  if ((await openCancelReviews(client, a.id)).length) return;
  await client.models.ExceptionCase.create({ kind: 'CANCEL_REVIEW', severity: a.amount >= 500_000 ? 'HIGH' : 'MEDIUM', status: 'OPEN', agreementId: a.id, userId: a.cancelRequestedById,
    summary: `Agreed cancellation (answered late, now dispute ${d.id}) · ${naira(a)} · “${a.cancelRequestReason ?? ''}”`,
    suggestedAction: 'Both sides agreed to cancel. Check chat + delivery for signs of collusion or a laundering round-trip, then decide the dispute in Disputes: “Refund buyer” cancels on the agreed terms', createdAt: iso() });
  for (const u of [buyerOf(a), sellerOf(a)]) await notify(client, u, a, 'Cancellation agreed', 'Both of you agreed. Cleer checks larger cancellations before any money moves. Usually within 1 working day.');
}

/** Staff are deciding a cancellation both sides agreed to: a refund goes out on the agreed terms, not as a lost dispute. */
export async function isAgreedCancelInReview(client: any, a: any, d: any) {
  return d.reason === CANCEL_NOT_ANSWERED && !!a.cancelRequestedById && a.cancelRequestedById === d.raisedById && (await openCancelReviews(client, a.id)).length > 0;
}

/** Closes the review case once the dispute it belongs to is decided or withdrawn. */
export async function closeAgreedCancelReview(client: any, d: any, resolution: string) {
  if (d.reason !== CANCEL_NOT_ANSWERED) return;
  for (const e of await openCancelReviews(client, d.agreementId)) await client.models.ExceptionCase.update({ id: e.id, status: 'RESOLVED', resolution });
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
  // A courier Cleer booked (or a booking still being confirmed) must be closed with the courier before the deal can be
  // cancelled: otherwise the parcel could still arrive after the money went back, and the courier bill would have no payer.
  const courierLive = FUNDED_STATES.includes(a.status) ? await courierBookingLive(client, a) : false;
  // Days couriers were not moving do not count against the seller.
  const noDeliveryFrom = a.deliverBy ? await noDeliveryStart(client, a) : null;
  const stagePayoutDue = await stageBeingReleased(client, a);

  const creditedBack = tx ? await feeBackCredited(client, a) : 0;
  const preview = (reason: CancelReason) => tx ? refundBreakdown({ paid, gatewayFee: refundGatewayFee(tx.gatewayFee, a.amount), reason, feeWaived: a.feeWaived, deliverySpent: deliverySpentOf(a), buyerCharges: buyerChargesOf(a), creditedBack }) : null;
  const legacyPaidUnaccepted = a.status === 'AWAITING_RECIPIENT' && !!tx;

  const bookingTime = Date.parse(a.bookingStartsAt);
  const bookingReadyToCancel = Number.isFinite(bookingTime) && a.currency === 'NGN' && a.disbursementType === 'ONE_TIME' &&
    ['FUNDED', 'IN_PROGRESS'].includes(a.status) && tx && !shipped && !pendingReq &&
    !a.autoReleaseBlocked && !a.payoutHold && !a.activeDisputeId && !a.settlementRevision && buyerOf(a) && sellerOf(a) && buyerOf(a) !== sellerOf(a);
  const sellerCancelsBooking = !!bookingReadyToCancel && sellerOf(a) === sub;
  const buyerCancelsLate = !!bookingReadyToCancel && buyer && a.bookingLateCancelAccepted === true &&
    a.bookingNoShowPercent === bookingNoShowPercent && now < bookingTime && bookingTime - now < 48 * 3_600_000;
  // CEO, 20 Dec 2026: a seller who has been paid but has not sent anything may cancel alone, and the buyer is refunded.
  // Only a one-off deal that is simply waiting to be sent: nothing shipped or booked with a courier, no release under
  // way, no dispute or hold, and no cancellation already with Cleer for review.
  const sellerCancelsUnsent = a.status === 'FUNDED' && a.disbursementType === 'ONE_TIME' && !!tx && sellerOf(a) === sub && !!buyerOf(a) && buyerOf(a) !== sub &&
    !shipped && !courierLive && !a.releaseEligibleAt && !a.autoReleaseBlocked && !a.payoutHold && !a.activeDisputeId && !a.settlementRevision && a.cancelRequestStatus !== 'REVIEW';
  const bookingCancelReason = sellerCancelsBooking || sellerCancelsUnsent ? 'SELLER_CANCEL' : buyerCancelsLate ? bookingLateCancelReason : null;

  return {
    status: a.status, isBuyer: buyer, paid, shipped,
    // Points the canceller loses if they cancel now (accepted by the other side, not yet funded).
    cancelTrustPenalty: a.status === 'AWAITING_FUNDING' && !freeToWalkAway(a, sub) ? CANCEL_AFTER_ACCEPT_PENALTY : 0,
    lateBookingCancelled: isLateBookingSettlement(a),
    autoReleaseBlocked: !!a.autoReleaseBlocked, inspectionWindowSec: a.inspectionWindowSec ?? null,
    // instant cancel: anything before payment; legacy pay-first before the seller accepted
    canCancelNow: !!bookingCancelReason || (PRE_PAYMENT.includes(a.status) && !legacyPaidUnaccepted) || (legacyPaidUnaccepted && buyer),
    canDecline: legacyPaidUnaccepted && !buyer,
    // A seller's price proposal waiting for the buyer's answer (Find a product and any buyer's offer).
    ...(buyer ? proposalView(a) : {}),
    cancelNowReason: bookingCancelReason ?? (legacyPaidUnaccepted ? (buyer ? 'BUYER_BEFORE_ACCEPT' : 'SELLER_DECLINED') : 'UNPAID'),
    // after payment: either side may ask to cancel until the item is sent. Once it is on its way, delivered or the
    // buyer has confirmed receipt, nobody can cancel: a problem goes through a dispute, where staff decide and arrange
    // a return. A cancel then would refund the buyer in full while they keep the item.
    courierLive,
    canRequest: !bookingCancelReason && FUNDED_STATES.includes(a.status) && !pendingReq && !shipped && !a.releaseEligibleAt && !courierLive && !stagePayoutDue,
    stagePayoutDue,
    mustDispute: FUNDED_STATES.includes(a.status) && (shipped || !!a.releaseEligibleAt),
    canNoDelivery: a.disbursementType !== 'MILESTONES' && FUNDED_STATES.includes(a.status) && buyer && !shipped && !courierLive && !!noDeliveryFrom && now >= noDeliveryFrom,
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

const STAGE_PAYOUT_DUE_TEXT = 'A released stage is being paid to the seller. Try again once that payment has gone through.';

/** Reason on the dispute the sweeper opens when a cancel request gets no reply. */
export const CANCEL_NOT_ANSWERED = 'CANCEL_NOT_ANSWERED';

/** Placeholder bank on agreements sent to a phone number; never matches a real destination, so payouts hold. */
export const PENDING_PAYOUT = 'PENDING';

export async function cancelAction(client: any, sub: string, action: string, p: any): Promise<unknown> {
  if (action === 'acceptBuyerInvitation') return acceptBuyerInvitation(client, sub, p);
  if (action === 'namedPayout') return namedPayout(client, sub, p);
  if (action === 'declineInvitation') return declineInvitation(client, sub, p);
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
      // Pay to a bank account: only the account the buyer named, in the accepting user's own name, can receive the money.
      if (a.payoutLocked) {
        const { data: d } = await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber!, bankCode: a.recipientBankCode! });
        if (!d || d.userId !== sub) fail('PAYOUT_MISMATCH', 'Accept with the bank account the buyer named, in your own name.');
        if (nameMatchScore(String(d.accountName ?? ''), String(a.expectedRecipientName ?? '')) < NAME_MATCH_AUTO) fail('NAME_MISMATCH', 'The account name does not match the name the buyer checked.');
      }
      // Checked before anything is saved, so a refused account never sticks to the deal.
      if (!a.payoutLocked) {
        const chosen = a.recipientAccountNumber === PENDING_PAYOUT ? { accountNumber: String(p.payoutAccountNumber ?? ''), bankCode: String(p.payoutBankCode ?? '') }
          : { accountNumber: String(a.recipientAccountNumber ?? ''), bankCode: String(a.recipientBankCode ?? '') };
        await assertPayoutName(client, sub, chosen);
      }
      if (a.recipientAccountNumber === PENDING_PAYOUT) {
        const { data: d } = await client.models.PayoutDestination.get({ accountNumber: String(p.payoutAccountNumber ?? ''), bankCode: String(p.payoutBankCode ?? '') });
        if (!d || d.userId !== sub) fail('PAYOUT_REQUIRED', 'Choose a payout bank in your own name to accept.');
        if (!await updateAgreementIfStatus(client, { id: a.id, recipientAccountNumber: d.accountNumber, recipientBankCode: d.bankCode, lastUpdatedBy: sub }, 'AWAITING_RECIPIENT')) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
      }
      if (needsDeliveryChoice(a)) fail('CHOOSE_DELIVERY', 'Choose how you’ll send it first: a courier price, or deliver it yourself.');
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
        await notify(client, otherParty(a, sub), a, Number.isFinite(Date.parse(a.bookingStartsAt)) ? 'Booking cancelled' : 'Seller cancelled', sellerCancelled
          ? 'The seller cancelled. Your payment will be refunded, including the payment fee.'
          : 'The buyer cancelled close to the booking time. Cleer will process the agreed 30% booking deposit.', 'PAYMENT');
        return { ok: true, reason: o.cancelNowReason };
      }
      const r = o.cancelNowReason as CancelReason;
      await finalizeCancel(client, a, r, sub);
      // Cancelling an agreement the other side has accepted, before it is funded, costs the canceller points.
      if (a.status === 'AWAITING_FUNDING' && !freeToWalkAway(a, sub)) await applyTrustChange(client, sub, { points: -CANCEL_AFTER_ACCEPT_PENALTY, heading: CANCEL_AFTER_ACCEPT_HEADING, entityId: a.id });
      await notify(client, otherParty(a, sub), a, 'Agreement cancelled', reason ? `Cancelled: “${reason}”.` : 'The other side cancelled before any work started.');
      return { ok: true, reason: r, refund: r === 'BUYER_BEFORE_ACCEPT' ? o.refundPreview.BUYER_BEFORE_ACCEPT : null };
    }

    case 'cancelRequest': {
      if (o.courierLive) fail('COURIER_BOOKED', 'A courier is booked for this order. Report a problem with the delivery so Cleer can close the booking with the courier first.');
      if (o.stagePayoutDue) fail('STAGE_PAYOUT_DUE', STAGE_PAYOUT_DUE_TEXT);
      if (!o.canRequest) fail('NOT_ALLOWED', o.mustDispute ? 'The item is on its way, so cancelling needs a dispute. Tap “Report a problem”.' : 'You can’t ask to cancel right now.');
      if (reason.length < 5) fail('REASON_REQUIRED', 'Tell the other side why (at least a few words).');
      const respondBy = iso(Date.now() + C.requestReplyMs);
      const { errors } = await client.models.Agreement.update({ id: a.id, cancelRequestedById: sub, cancelRequestedAt: iso(), cancelRequestReason: reason, cancelRespondBy: respondBy, cancelRequestStatus: 'PENDING', lastUpdatedBy: sub });
      if (errors?.length) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
      await notify(client, otherParty(a, sub), a, 'Request to cancel', `They want to cancel: “${reason}”. Reply within 24h or it goes to Cleer to decide.`);
      return { ok: true, respondBy };
    }

    case 'cancelWithdraw': {
      if (a.cancelRequestStatus !== 'PENDING' || a.cancelRequestedById !== sub) fail('CANCEL_REQUEST_CLOSED', 'This cancel request has already been answered, so it can’t be withdrawn. Pull to refresh.');
      const withdrawn = await client.models.Agreement.update({ id: a.id, cancelRequestStatus: 'WITHDRAWN', lastUpdatedBy: sub });
      if (withdrawn.errors?.length) fail('WITHDRAW_FAILED', 'We couldn’t withdraw your cancel request. Try again.');
      await notify(client, otherParty(a, sub), a, 'Cancel request withdrawn', 'The agreement continues as normal.');
      return { ok: true };
    }

    case 'cancelRespond': {
      if (a.cancelRequestStatus !== 'PENDING' || a.cancelRequestedById === sub) fail('NOT_ALLOWED', 'There’s no request waiting for you.');
      if (p.accept === true && o.courierLive) fail('COURIER_BOOKED', 'A courier is booked for this order. Report a problem with the delivery so Cleer can close the booking with the courier first.');
      // A request made before the item was sent can't be accepted once it is on its way or delivered.
      if (p.accept === true && (o.shipped || a.releaseEligibleAt)) fail('ALREADY_SENT', 'The item has already been sent, so this can’t be cancelled now. If something is wrong, tap “Report a problem”.');
      if (!FUNDED_STATES.includes(a.status)) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
      if (p.accept === true && o.stagePayoutDue) fail('STAGE_PAYOUT_DUE', STAGE_PAYOUT_DUE_TEXT);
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
      await finalizeCancel(client, a, agreedCancelReason(a), sub, { cancelRequestStatus: 'APPROVED' });
      await notify(client, a.cancelRequestedById, a, 'Cancellation agreed', 'The agreement is cancelled. Any refund goes back to the payment method used.');
      return { ok: true, status: 'APPROVED' };
    }

    case 'cancelNoDelivery': {
      if (!o.canNoDelivery) fail('NOT_ALLOWED', o.noDeliveryFrom ? `You can cancel for non-delivery from ${new Date(o.noDeliveryFrom).toLocaleString('en-GB', { timeZone: 'Africa/Lagos', dateStyle: 'medium', timeStyle: 'short' })}.` : 'Not available for this agreement.');
      await finalizeCancel(client, a, 'SELLER_NO_DELIVERY', sub);
      await notify(client, sellerOf(a), a, 'Cancelled: not delivered', 'The buyer cancelled because nothing was sent by the delivery date. They are refunded, and you are not paid for this deal.');
      return { ok: true, refund: o.refundPreview.SELLER_NO_DELIVERY };
    }

    case 'refundStatus': {
      const refunds = await listAll<any>(nextToken => client.models.Refund.refundsByAgreement({ agreementId: a.id }, { nextToken }));
      refunds.sort((x: any, y: any) => String(x.createdAt ?? '').localeCompare(String(y.createdAt ?? '')));
      // A paid deal that ended with no refund row yet: the buyer is shown that the refund is being prepared, not nothing.
      // That is only said while it is true. If the refund could not start (a staff case is open) the buyer is told it is
      // being checked, and if the rules leave nothing to send back, nothing is promised.
      let refundDue = !refunds.length && ['CANCELLED', 'REJECTED'].includes(a.status) && o.isBuyer && o.paid > 0;
      let refundChecking = false;
      if (refundDue) {
        const cases = await listAll<any>(nextToken => client.models.ExceptionCase.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
        const blocked = cases.filter((c: any) => String(c.id ?? '').startsWith(`REFUND-BLOCKED-${a.id}-`));
        if (blocked.length) {
          refundDue = false;
          refundChecking = blocked.some((c: any) => c.status !== 'RESOLVED');
        } else if (a.cancelReason) {
          const tx = await successfulCharge(client, a.id);
          if (tx && refundBreakdown({ paid: o.paid, gatewayFee: refundGatewayFee(tx.gatewayFee, a.amount), reason: a.cancelReason, feeWaived: a.feeWaived,
            adminFeeToBuyer: a.adminFeeToBuyer, adminRecover: a.adminRecoverFee, deliverySpent: deliverySpentOf(a), buyerCharges: buyerChargesOf(a), creditedBack: await feeBackCredited(client, a), deliveryCoveredByCleer: cleerCoversDelivery(a) }).refund <= 0) refundDue = false;
        }
      }
      return { cancelReason: a.cancelReason, cancelledAt: a.cancelledAt, refundDue, refundChecking, refunds: refunds.map((r: any) => ({ amount: r.amount, status: r.status, feeKept: r.feeKept ?? 0, feeRefunded: !!r.feeRefunded, createdAt: r.createdAt, paidAmount: r.paidAmount })) };
    }
  }
  return undefined;
}

const LOCKED_PAYOUT_MESSAGE = 'This deal pays only into the bank account the buyer named. Add that account as your payout bank, in your own name, and choose it to accept.';

/**
 * A pay-to-a-bank-account deal: what the invited seller may know about the account the buyer named, so the app asks
 * for that account up front instead of refusing the acceptance afterwards. Enough to recognise one's own account
 * (bank, last four digits, the name the buyer checked) and never the full number. Reads only; changes nothing.
 */
export async function namedPayout(client: any, sub: string, p: any) {
  const code = String(p.shortCode ?? '');
  if (!/^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$/.test(code)) fail('LINK_UNAVAILABLE');
  const found = await client.models.Agreement.listAgreementByShortCode({ shortCode: code }, {
    selectionSet: ['id', 'status', 'initiatorId', 'initiatorRole', 'acceptedAt', 'linkRevokedAt', 'linkLocked', 'invitedPhone',
      'payoutLocked', 'expectedRecipientName', 'recipientAccountNumber', 'recipientBankCode'],
  });
  if (found.errors?.length) fail('LOOKUP_FAILED');
  const a = found.data?.[0];
  if (!a || !a.payoutLocked || a.initiatorRole !== 'SENDER' || a.status !== 'AWAITING_RECIPIENT' || a.acceptedAt || a.linkRevokedAt || a.initiatorId === sub) return { locked: false };
  // A deal locked to a phone number says which account only to that number's owner.
  if (a.linkLocked && a.invitedPhone) {
    const { data: me } = await client.models.User.get({ id: sub });
    if (!me?.phoneNumber || me.phoneNumber !== a.invitedPhone) return { locked: true };
  }
  const accountNumber = String(a.recipientAccountNumber ?? ''), bankCode = String(a.recipientBankCode ?? '');
  if (accountNumber.length < 4 || !bankCode) return { locked: false };
  // The name the buyer checked is the account holder's: only someone who has that account saved as their own payout
  // bank is told it. Anyone else gets the bank and last four, enough to recognise their own account (30 Dec 2026).
  const d = await client.models.PayoutDestination.get({ accountNumber, bankCode });
  const owner = !d.errors?.length && d.data?.userId === sub;
  return { locked: true, bankCode, last4: accountNumber.slice(-4), accountName: owner ? a.expectedRecipientName ?? null : null };
}

/**
 * A pay-to-a-bank-account deal is for whoever owns the account the buyer named: saved on Cleer as a payout bank by
 * [sub]. Anyone else is refused with DEAL_NOT_FOR_YOU (the link page says the same). One read.
 */
export async function assertOwnsNamedAccount(client: any, sub: string, a: any, message: string) {
  const accountNumber = String(a.recipientAccountNumber ?? ''), bankCode = String(a.recipientBankCode ?? '');
  const d = accountNumber && bankCode ? await client.models.PayoutDestination.get({ accountNumber, bankCode }) : { data: null };
  if (d.errors?.length) fail('LOOKUP_FAILED');
  if (!d.data || d.data.userId !== sub) fail('DEAL_NOT_FOR_YOU', message);
}

/** Possession of a share code permits reviewing an unpaid buyer invitation, not consuming it on open. */
export async function acceptBuyerInvitation(client: any, sub: string, p: any) {
  const code = String(p.shortCode ?? '');
  if (!/^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$/.test(code)) fail('LINK_UNAVAILABLE');
  // Accepting names a payout account for the buyer's money, so a locked account can't do it. growth-action has no
  // room left for the lock switch in its settings: there a stored lock counts, and a lock is only ever stored while
  // the switch is on. A function that carries the switch follows it.
  await refuseWhileLocked(sub, undefined, { ...process.env, TAKEOVER_LOCK_ENABLED: process.env.TAKEOVER_LOCK_ENABLED ?? 'true' });
  const found = await client.models.Agreement.listAgreementByShortCode({ shortCode: code }, {
    selectionSet: ['id', 'shortCode', 'amount', 'currency', 'description', 'disbursementType', 'status',
      'initiatorId', 'initiatorRole', 'senderId', 'recipientId', 'participants',
      'recipientAccountNumber', 'recipientBankCode', 'linkRevokedAt', 'linkExpiresAt',
      'linkLocked', 'invitedPhone', 'acceptedAt', 'serviceKind', 'paymentLinkId', 'acceptBy',
      'payoutLocked', 'expectedRecipientName', 'deliveryDropoff', 'deliveryChoice', 'deliveryFeeState', 'deliveryFee', 'deliveryQuote', 'storefrontListingId', 'category', 'goodsDestination'],
  });
  if (found.errors?.length) {
    console.warn('INVITATION_LOOKUP_FAILED', { errors: found.errors.map((e: any) => ({ type: e.errorType, path: e.path })) });
    fail('LOOKUP_FAILED');
  }
  const a = found.data?.[0];
  if (!a || a.initiatorRole !== 'SENDER' || a.serviceKind) fail('LINK_UNAVAILABLE');
  if (a.initiatorId === sub || buyerOf(a) === sub) fail('CANNOT_JOIN_OWN_AGREEMENT', 'You created this deal. Send the link to the seller to accept it.');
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
  let overLimit: Awaited<ReturnType<typeof checkSellerLimit>> = null;
  if (!resume) {
    // Report and block: no new deal with someone either side has blocked, also when the link was forwarded.
    await assertNotBlocked(client, buyerOf(a), sub);
    // Over the daily limit, the seller may accept anyway (Edge-Limit-Mid): their payout then waits for the part over.
    overLimit = await checkSellerLimit(client, sub, a, p.acceptOverLimit === true);
    // Pay to a bank account: the money can only go to the account the buyer named, so the seller's choice never replaces it.
    const named = a.payoutLocked ? { accountNumber: String(a.recipientAccountNumber ?? ''), bankCode: String(a.recipientBankCode ?? '') } : null;
    const chosen = { accountNumber: String(p.payoutAccountNumber ?? named?.accountNumber ?? ''), bankCode: String(p.payoutBankCode ?? named?.bankCode ?? '') };
    if (named && (chosen.accountNumber !== named.accountNumber || chosen.bankCode !== named.bankCode)) fail('PAYOUT_MISMATCH', LOCKED_PAYOUT_MESSAGE);
    const d = await client.models.PayoutDestination.get(chosen);
    if (d.errors?.length) fail('LOOKUP_FAILED');
    if (named) {
      if (!d.data || d.data.userId !== sub) fail('PAYOUT_MISMATCH', LOCKED_PAYOUT_MESSAGE);
      if (nameMatchScore(String(d.data.accountName ?? ''), String(a.expectedRecipientName ?? '')) < NAME_MATCH_AUTO) fail('NAME_MISMATCH', 'The account name does not match the name the buyer checked.');
    }
    if (!d.data || d.data.userId !== sub) fail('PAYOUT_REQUIRED', 'Choose a payout bank in your own name to accept.');
    if (!named) await assertPayoutName(client, sub, chosen);
    const patch = { id: a.id, recipientId: sub, participants: [...new Set([buyerOf(a), sub])],
      recipientAccountNumber: d.data.accountNumber, recipientBankCode: d.data.bankCode,
      acceptedAt: iso(), status: 'AWAITING_RECIPIENT', lastUpdatedBy: sub,
      // Accepting answers any price the seller proposed: the deal goes ahead at its current price.
      proposedAmount: null, proposedById: null, proposedAt: null, proposalNote: null,
      // A courier price worked out from another seller's pickup goes in the same write, so this seller never reads
      // that seller's address and no courier is booked to collect from it.
      ...(staleCourierPatch(a, sub) ?? {}) };
    const r = await client.graphql({ query: 'mutation AcceptBuyerInvitation($input: UpdateAgreementInput!, $condition: ModelAgreementConditionInput) { updateAgreement(input: $input, condition: $condition) { id } }', variables: { input: patch, condition: invitationClaimCondition(a) } });
    if (r.errors?.length || !r.data?.updateAgreement?.id) fail('CHANGED', 'This agreement changed. Refresh before accepting.');
    accepted = { ...a, ...patch };
    if (overLimit) await recordOverLimitAcceptance(client, sub, a, overLimit);
    if (staleCourierPatch(a, sub)) await createActivityRecord(client, buyerOf(a), 'DELIVERY', STALE_COURIER_NOTICE.title, STALE_COURIER_NOTICE.body, a.id, undefined, a.description).catch(() => null);
  } else if (p.acceptOverLimit === true) {
    // Accepting again finishes an acceptance that stopped before the part over the limit was recorded (once only).
    overLimit = await checkSellerLimit(client, sub, a, true);
    if (overLimit) await recordOverLimitAcceptance(client, sub, a, overLimit);
  }
  if (accepted.disbursementType === 'MILESTONES') {
    const milestones = await listAll<any>(nextToken => client.models.Milestone.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
    for (const m of milestones) {
      const r = await client.models.Milestone.update({ id: m.id, participants: accepted.participants });
      if (r.errors?.length) fail('INVITATION_SETUP_PENDING', 'Acceptance is saved. Retry to finish setting up the agreement.');
    }
  }
  // The seller is now on the deal and chooses delivery to the buyer's address; accepting again (a resume) finishes.
  if (needsDeliveryChoice(accepted)) return { accepted: false, chooseDelivery: true, agreementId: a.id };
  // Keep funding blocked until milestone access has been reconciled. A retry resumes the same seller.
  if (!await updateAgreementIf(client, { id: a.id, status: 'AWAITING_FUNDING', payBy: iso(Date.now() + payWindowMs(a)), lastUpdatedBy: sub }, invitationClaimCondition(accepted))) fail('CHANGED', 'This agreement changed. Refresh before continuing.');
  await notify(client, buyerOf(a), accepted, 'Seller accepted · review and pay', `${deliveryLine(a)}Pay ${naira(a)} within ${payWindowMs(a) / 3_600_000} hours to lock it in.`, 'PAYMENT');
  await welcomeNewSeller(client, sub);
  return { accepted: true, agreementId: a.id };
}

/**
 * A shop's first accepted deal on Cleer (often a buyer who found them on Google): one note, once, on how to get more
 * buyers through Cleer. A fixed id means it is never sent twice; a seller with completed deals never gets it.
 */
export async function welcomeNewSeller(client: any, sellerId: string) {
  try {
    const { data: u } = await client.models.User.get({ id: sellerId });
    if (!u || (u.completedCount ?? 0) > 0) return;
    await createActivityRecord(client, sellerId, 'AGREEMENT', 'Welcome to selling on Cleer',
      'Buyers trust you more when they pay through Cleer: their money is held before you deliver, so you are paid for sure. Get more buyers: create a free payment link for your WhatsApp and Instagram bio. After 5 completed deals you can open your own Cleer shop, and buyers searching near you will find it first.',
      'sell:start', undefined, undefined, `seller-welcome-${sellerId}`);
  } catch { /* a welcome note never blocks an acceptance */ }
}

/**
 * The invited person says no before any money moves: a seller turning down a buyer's offer, or a buyer turning down a
 * seller's request. Saying no never joins the deal and adds no volume, so no account limit applies. The deal ends as
 * REJECTED (cancelReason UNPAID, statusReason DECLINED) and the person who made it is told, with the reason if given.
 */
export async function declineInvitation(client: any, sub: string, p: any) {
  const code = String(p.shortCode ?? '').trim();
  if (!code || code.length > 40) fail('LINK_UNAVAILABLE');
  const found = await client.models.Agreement.listAgreementByShortCode({ shortCode: code });
  if (found.errors?.length) fail('LOOKUP_FAILED');
  const a = found.data?.[0];
  if (!a || a.serviceKind) fail('LINK_UNAVAILABLE', 'This link is not available.');
  if (a.initiatorId === sub) fail('CANNOT_DECLINE_OWN', 'You made this deal. Cancel it from the deal page instead.');
  if (a.linkRevokedAt || (a.linkExpiresAt && Date.parse(a.linkExpiresAt) <= Date.now())) fail('LINK_EXPIRED', 'This link has expired.');
  const buyerOffer = a.initiatorRole === 'SENDER';
  // A buyer's offer is answered before the seller accepts; a seller's request is answered before the buyer pays.
  const open = buyerOffer ? a.status === 'AWAITING_RECIPIENT' : ['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(a.status);
  if (!open) fail('CHANGED', 'This deal is no longer waiting for an answer.');
  if (buyerOffer) {
    if (a.acceptedAt && a.recipientId !== sub) fail('LINK_ALREADY_USED', 'Someone else has already answered this deal.');
    if (a.acceptedAt && a.recipientId === sub) fail('ALREADY_ACCEPTED', 'You already accepted this deal. Cancel it from the deal page instead.');
    if (a.paymentLinkId && a.recipientId !== sub) fail('LINK_UNAVAILABLE', 'This link is not available.');
  } else {
    const assigned = invitationAssignmentError(a, sub);
    if (assigned) fail(assigned, 'This request was sent to another Cleer account.');
  }
  // A deal paying into a bank account the buyer named is only for that account's owner, so only they can turn it down.
  if (buyerOffer && a.payoutLocked) await assertOwnsNamedAccount(client, sub, a, 'Only the owner of the account this deal pays into can decline it.');
  // A deal sent to a phone number can only be turned down by that number, so a forwarded link can't end it.
  if (a.linkLocked && a.invitedPhone && !(a.participants ?? []).includes(sub)) {
    const { data: me } = await client.models.User.get({ id: sub });
    if (!me || me.isPhoneVerified === false || me.phoneNumber !== a.invitedPhone) fail('LINK_LOCKED_TO_OTHER_NUMBER', 'Only the person this deal was sent to can decline it.');
  }
  if (await successfulCharge(client, a.id)) fail('ALREADY_PAID', 'Money has been paid on this deal. Open it from your deals to cancel.');
  const reason = String(p.reason ?? '').trim().slice(0, 300);
  const written = await updateAgreementIfStatus(client, {
    id: a.id, status: 'REJECTED', cancelReason: 'UNPAID', statusReason: 'DECLINED', cancelledAt: iso(), lastUpdatedBy: sub,
  }, a.status);
  if (!written) fail('CHANGED', 'This deal just changed. Open the link again.');
  const { data: decliner } = await client.models.User.get({ id: sub }).catch(() => ({ data: null }));
  const first = String(decliner?.legalFirstName ?? decliner?.firstName ?? '').trim();
  const who = first && first !== 'Pending' ? first : buyerOffer ? 'The seller' : 'The buyer';
  const why = reason ? ` Their reason: “${reason}”.` : '';
  await notify(client, a.initiatorId, a, buyerOffer ? 'Offer declined' : 'Request declined', buyerOffer
    ? `${who} declined your offer of ${naira(a)} for “${a.description ?? ''}”. You haven’t paid anything.${why}`
    : `${who} declined your request for ${naira(a)} for “${a.description ?? ''}”. No money moved.${why}`);
  return { ok: true, declined: true, agreementId: a.id };
}

function assertPaymentLinkAcceptanceWindow(a: any) {
  if (a.paymentLinkId && a.acceptBy && Date.parse(a.acceptBy) <= Date.now()) {
    fail('LINK_EXPIRED', 'This request has expired. Ask the buyer to send a new one.');
  }
}

/**
 * A sale of goods where the buyer gave their address: the seller must say how it gets there (a courier price, or by
 * themselves) before accepting, so the buyer reviews one total. Shop orders and payment links are priced at checkout.
 */
export function needsDeliveryChoice(a: any) {
  return !!a.deliveryDropoff && !a.deliveryChoice && !a.deliveryFeeState && !a.storefrontListingId && !a.paymentLinkId;
}
/**
 * The buyer never agreed to this total: the seller set the delivery price (or has still to set it again after the
 * buyer declined one). Walking away before paying costs the buyer nothing. The seller's own cancel is unchanged.
 */
export function freeToWalkAway(a: any, sub: string) {
  return buyerOf(a) === sub && !!a.acceptedAt && (buyerMayDeclineDelivery(a) || needsDeliveryChoice(a));
}
/** What the buyer will be charged: the deal (item plus delivery) plus their share of the payment fee. */
function buyerTotalLine(a: any) {
  const total = Number(a.amount ?? 0), delivery = deliveryFeeOf(a), fee = feeShares(total, a.feeBearer, a.feeWaived).buyer;
  const parts = [`Item ${naira(a, itemAmountOf(a))}`, ...(delivery > 0 ? [`delivery ${naira(a, delivery)}`] : []), ...(fee > 0 ? [`payment fee ${naira(a, fee)}`] : [])];
  return parts.length > 1 ? `${parts.join(' + ')} = ${naira(a, Math.round((total + fee) * 100) / 100)}` : naira(a, total);
}
const payWindowMs = (a: any) => a.goodsDestination === 'shippedAbroad' ? RULES.international.payAfterAcceptMs : C.payAfterAcceptMs;
/** The delivery part of the "seller accepted" message: what was chosen, never where it goes. */
function deliveryLine(a: any) {
  if (a.deliveryChoice === 'SELF') return Number(a.deliveryFee) > 0
    ? `The seller will send it with their own rider for ₦${Number(a.deliveryFee).toLocaleString('en-NG', { minimumFractionDigits: Number.isInteger(Number(a.deliveryFee)) ? 0 : 2, maximumFractionDigits: 2 })}, included in the total. `
    : 'The seller will deliver it themselves, with no delivery fee. ';
  const fee = Number(a.deliveryFee ?? 0);
  if (!(fee > 0)) return '';
  let q: any = null;
  try { q = typeof a.deliveryQuote === 'string' ? JSON.parse(a.deliveryQuote) : a.deliveryQuote; } catch { /* none */ }
  const by = q?.provider ? (String(q.provider).startsWith('manual:') ? q.service : courierName({ method: 'COURIER', provider: q.provider, providerRef: 'quote' })) : null;
  return `Delivery${by ? ` by ${by}` : ''}: ₦${fee.toLocaleString('en-NG', { minimumFractionDigits: Number.isInteger(fee) ? 0 : 2, maximumFractionDigits: 2 })}, included in the total. `;
}

/**
 * The seller tapped Accept on a buyer's deal (which put them on it), then chose delivery: that finishes the
 * acceptance, the same as accepting again would. Returns true when it moved the deal to waiting for payment.
 */
export async function finishAcceptanceAfterDeliveryChoice(client: any, a: any, sellerId: string) {
  if (a.initiatorRole !== 'SENDER' || a.status !== 'AWAITING_RECIPIENT' || !a.acceptedAt || a.recipientId !== sellerId) return false;
  if (a.disbursementType !== 'ONE_TIME') return false;
  if (!await updateAgreementIfStatus(client, { id: a.id, status: 'AWAITING_FUNDING', payBy: iso(Date.now() + payWindowMs(a)), lastUpdatedBy: sellerId }, 'AWAITING_RECIPIENT')) return false;
  await notify(client, buyerOf(a), a, 'Seller accepted · check the total', `${deliveryLine(a)}${buyerTotalLine(a)}. Agree and pay within ${payWindowMs(a) / 3_600_000} hours${buyerMayDeclineDelivery(a) ? ', or decline the delivery price at no cost' : ''}.`, 'PAYMENT');
  return true;
}

/** Seller accepts a buyer-created agreement → buyer has 48h to pay. Called from join-agreement. */
export async function markAcceptedAwaitingPayment(client: any, a: any, sellerId: string) {
  if (a.initiatorRole !== 'SENDER' || a.status !== 'AWAITING_RECIPIENT') return false;
  assertPaymentLinkAcceptanceWindow(a);
  if (await successfulCharge(client, a.id)) return false; // legacy pay-first agreement: old flow continues
  const payBy = iso(Date.now() + payWindowMs(a));
  // Conditional: a buyer cancelling at the same moment must not be overwritten by the acceptance.
  if (!await updateAgreementIfStatus(client, { id: a.id, status: 'AWAITING_FUNDING', acceptedAt: iso(), payBy, lastUpdatedBy: sellerId }, 'AWAITING_RECIPIENT')) fail('CHANGED', 'This agreement just changed. Pull to refresh.');
  await notify(client, buyerOf(a), a, 'Seller accepted · review and pay', `${deliveryLine(a)}${buyerTotalLine(a)}. Pay within ${payWindowMs(a) / 3_600_000} hours to lock it in. Your money stays held safely until you confirm delivery.`, 'PAYMENT');
  return true;
}

/** Every 5 minutes from evaluate-deadlines (autoRelease mode). Each step is idempotent. */
export async function sweepCancellations(client: any) {
  const now = Date.now(), sys = 'SYSTEM_CANCEL_SWEEPER';
  const byStatus = async (status: string) => {
    const out: any[] = []; let nextToken: string | undefined;
    do {
      const r = await client.models.Agreement.agreementsByStatus({ status }, { limit: 500, nextToken });
      // A failed read must not look like "nothing to do": the step fails and the alarm fires.
      if (r.errors?.length) throw new Error(`Agreements in ${status} could not be read: ${r.errors[0]?.message ?? 'unknown error'}`);
      out.push(...(r.data ?? []).filter(Boolean)); nextToken = r.nextToken ?? undefined;
    } while (nextToken);
    return out;
  };

  const unread: Error[] = [];
  // 1. Seller never accepted a buyer-created agreement
  for (const a of await byStatus('AWAITING_RECIPIENT')) {
    if (a.initiatorRole !== 'SENDER') continue;
    const acceptBy = a.acceptBy ? Date.parse(a.acceptBy) : Date.parse(a.createdAt) + C.acceptMs;
    if (now < acceptBy) {
      await remindToChooseDelivery(client, a, acceptBy, now);
      // A seller who hasn't accepted a buyer's order is reminded once, 12 hours before it ends (deal-nudges.ts).
      if (acceptSoonDue(a, acceptBy, now)) await remindSellerToAccept(client, a, acceptBy, now).catch(() => undefined);
      continue;
    }
    // One deal whose payment cannot be read is left for the next run and reported; it must not stop the deals after it.
    let paid: boolean;
    try { paid = !!(await successfulCharge(client, a.id)); } catch (error) { unread.push(new Error(`Payment lookup failed for agreement ${a.id}: ${(error as Error)?.message ?? error}`)); continue; }
    try { await finalizeCancel(client, a, paid ? 'NOT_ACCEPTED' : 'UNPAID', sys); } catch (error) { console.warn('CANCEL_SWEEP_SKIPPED', a.id, (error as Error)?.message); continue; }
    await notify(client, buyerOf(a), a, 'Seller didn’t accept', paid ? 'The deal expired. Your money is coming back to you, less the payment fee, which can’t be refunded.' : 'The agreement expired. Nothing was charged.', paid ? 'PAYMENT' : 'AGREEMENT');
    // A seller who tapped Accept but never chose delivery is told why the deal ended.
    if (a.recipientId && a.acceptedAt && needsDeliveryChoice(a)) await notify(client, a.recipientId, a, 'Deal expired', 'You didn’t choose delivery in time, so the deal ended. The buyer can send a new one.');
  }

  // 2. Accepted but not paid within 48h
  for (const a of await byStatus('AWAITING_FUNDING')) {
    if (!a.payBy || now < Date.parse(a.payBy)) {
      if ((a.paymentLinkId || a.storefrontListingId) && a.recipientId && !a.lastReminderAt && a.acceptedAt &&
          now - Date.parse(a.acceptedAt) >= 2 * 3_600_000) {
        try { await sendPendingAgreementReminder(client, a.recipientId, a.id, '', true); }
        catch (error) { console.warn('PAYMENT_LINK_REMINDER_RETRY', a.id, (error as Error).name); }
      }
      if (a.payBy) await remindToChooseDelivery(client, a, Date.parse(a.payBy), now);
      continue;
    }
    // The buyer couldn't pay because the seller never chose delivery: say so to both, rather than "buyer didn't pay".
    const sellerTurn = needsDeliveryChoice(a);
    try { await finalizeCancel(client, a, 'PAY_EXPIRED', sys); } catch (error) { console.warn('CANCEL_SWEEP_SKIPPED', a.id, (error as Error)?.message); continue; }
    await notify(client, buyerOf(a), a, 'Agreement expired', a.bookingStartsAt || a.retainerMonth
      ? 'The payment window ended before Cleer confirmed a payment.'
      : sellerTurn ? 'The seller didn’t choose delivery in time, so the deal ended. Nothing was charged.'
      : 'The time to pay ran out. Nothing was charged. Start a new one any time.');
    await notify(client, sellerOf(a), a, sellerTurn ? 'Deal expired' : 'Buyer didn’t pay', sellerTurn
      ? 'You didn’t choose delivery in time, so the buyer couldn’t pay and the deal ended.'
      : 'The agreement expired without payment. Nothing to do.');
  }

  for (const status of FUNDED_STATES) for (const a of await byStatus(status)) {
    // 3. Cancel request not answered in 24h → dispute (never an automatic refund)
    if (a.cancelRequestStatus === 'PENDING' && a.cancelRespondBy && now >= Date.parse(a.cancelRespondBy)) {
      try { if (!await escalateUnansweredCancel(client, a, now)) continue; } catch (error) { console.warn('CANCEL_SWEEP_SKIPPED', a.id, (error as Error)?.message); continue; }
      for (const u of [buyerOf(a), sellerOf(a)]) await notify(client, u, a, 'Your cancellation is being checked', 'There was no reply in 24 hours, so Cleer will decide. Nothing is released meanwhile. Add any evidence in the dispute.', 'DISPUTE');
      continue;
    }
    // 4. Delivery date + 48h passed and nothing shipped → tell the buyer once
    try {
      // A courier booked through Cleer that has still not collected by then: the deal can't be cancelled while the
      // courier holds the booking money, so staff chase the courier (never an automatic courier cancel: its refund
      // isn't confirmed). Raised once.
      if (!a.noDeliveryNotifiedAt && a.deliverBy && a.activeShipmentId && now >= await noDeliveryStart(client, a)) {
        const { data: sh } = await client.models.Shipment.get({ id: a.activeShipmentId });
        if (sh && sh.status === 'BOOKED' && await courierBookingLive(client, a)) {
          const id = `NOT-COLLECTED-${sh.id}`;
          const made = await client.models.ExceptionCase.create({ id, kind: 'DELIVERY_BOOKING', severity: 'HIGH', status: 'OPEN', agreementId: a.id, userId: buyerOf(a),
            summary: `Courier booked but never collected · delivery date passed · ${naira(a)}`,
            suggestedAction: 'Ask the courier why the parcel was not collected. Get it collected, or cancel the booking with the courier and close the delivery once their refund arrives, so the buyer can cancel.', createdAt: iso() });
          if (!made.errors?.length || (await client.models.ExceptionCase.get({ id })).data) {
            await client.models.Agreement.update({ id: a.id, noDeliveryNotifiedAt: iso(), lastUpdatedBy: sys });
            await notify(client, buyerOf(a), a, 'Courier hasn’t collected yet', 'The courier hasn’t picked up your item by the delivery date. Cleer is chasing the courier. Your money stays held.', 'PAYMENT');
          }
          continue;
        }
      }
      if (!a.noDeliveryNotifiedAt && a.deliverBy && now >= await noDeliveryStart(client, a) && !(await isShipped(client, a))) {
        await client.models.Agreement.update({ id: a.id, noDeliveryNotifiedAt: iso(), lastUpdatedBy: sys });
        await notify(client, buyerOf(a), a, 'Seller hasn’t delivered', 'You can now cancel and get your money back. The payment fee isn’t refundable. Open the agreement to cancel.', 'PAYMENT');
        await notify(client, sellerOf(a), a, 'Delivery overdue', 'The buyer can now cancel for non-delivery. If you’ve sent it, add tracking now.');
      }
    } catch (error) { console.warn('NO_DELIVERY_CHECK_RETRY', a.id, (error as Error).name); } // one unreadable deal must not stop the rest
  }
  // Everything else has run. Reporting the skipped deals lets the caller log the step as failed, which raises the alarm.
  if (unread.length) throw new AggregateError(unread, `${unread.length} unaccepted agreements could not be checked`);
}

/**
 * Unanswered cancel request → dispute, opened the same recoverable way as disputeAction.open: the agreement takes the
 * hold and records the case intent and its prior hold in one conditional write, then the case is created with a
 * deterministic id. If the case write fails, the requester's "open dispute" retry completes it.
 */
async function escalateUnansweredCancel(client: any, a: any, now: number) {
  const id = `CANCEL-${a.id}-${Date.parse(a.cancelRequestedAt ?? a.cancelRespondBy) || now}`;
  const pending = { id, agreementId: a.id, raisedById: a.cancelRequestedById, respondentId: otherParty(a, a.cancelRequestedById),
    reason: CANCEL_NOT_ANSWERED, description: `Cancel request not answered within 24h. Reason given: “${a.cancelRequestReason ?? ''}”`,
    priorReleaseBlocked: a.autoReleaseBlocked === true, priorReleaseBlockReason: a.autoReleaseBlockReason ?? null, priorAgreementStatus: a.status,
    isLateClaim: false, participants: a.participants };
  const condition: any = { status: { eq: a.status }, cancelRequestStatus: { eq: 'PENDING' } };
  const moved = await updateAgreementIf(client, { id: a.id, status: 'DISPUTED', preDisputeStatus: a.status, cancelRequestStatus: 'EXPIRED',
    activeDisputeId: id, pendingDispute: JSON.stringify(pending), autoReleaseBlocked: true, autoReleaseBlockReason: `DISPUTE:${id}`, lastUpdatedBy: 'SYSTEM_CANCEL_SWEEPER' }, condition);
  if (!moved) return false;
  const created = await client.models.Dispute.create({ ...pending, status: 'OPEN', stage: 'AWAITING_RESPONSE', respondBy: iso(now + RULES.disputes.responseMs),
    priority: a.amount >= 500_000 ? 'HIGH' : 'NORMAL', lastUpdatedBy: 'SYSTEM_CANCEL_SWEEPER' });
  // The agreement is held either way. If the case write failed, the requester's "open dispute" retry finishes it.
  if (created.errors?.length) console.warn('CANCEL_DISPUTE_CASE_PENDING', a.id);
  return true;
}

const CLAIM_RECOVERY = /* GraphQL */ `mutation ClaimFeeRecovery($input: UpdateFeeRecoveryInput!, $condition: ModelFeeRecoveryConditionInput) {
  updateFeeRecovery(input: $input, condition: $condition) { id }
}`;

/**
 * No debts (owner, 8 Dec 2026): nothing owed from an earlier deal is taken from a payout any more, so an OPEN row is
 * never claimed here. Old OPEN rows stay as history until staff write them off (admin `debt.writeOff`).
 * Two things are still taken:
 *  - a courier's extra charge on THIS deal that staff put on the seller (`DCH-…`, a re-weigh or a wasted trip): it is
 *    settled from this deal's own payout, never from another deal's;
 *  - the retry case: a deduction this same payout already claimed is applied again when that payout is retried, so a
 *    retry cannot pay the seller more than its first attempt recorded.
 */
export async function applyFeeRecoveries(client: any, sellerId: string | null | undefined, payoutAgreementId: string, grossAmount: number, payoutEntityId: string) {
  if (!sellerId) return { deduct: 0, ids: [] as string[] };
  const data = await listAll<any>((nextToken) => client.models.FeeRecovery.feeRecoveriesBySeller({ sellerId }, { limit: 200, nextToken }));
  const ownCharge = (r: any) => r.status === 'OPEN' && r.agreementId === payoutAgreementId && String(r.id).startsWith('DCH-');
  const mine = data.filter((r: any) => ownCharge(r) || (r.status === 'RECOVERED' && r.recoveredOnPayoutId === payoutEntityId))
    .sort((a: any, b: any) => Number(b.recoveredOnPayoutId === payoutEntityId) - Number(a.recoveredOnPayoutId === payoutEntityId));
  let deduct = 0; const ids: string[] = [];
  const cap = Math.max(0, grossAmount - 100); // always leave something to pay out
  // Whole debts that fit go first, so one large debt never crowds out smaller ones; then what room is left takes a
  // part of a larger one.
  const taken = new Set<string>();
  for (const pass of ['whole', 'part'] as const) for (const r of mine) {
    if (taken.has(r.id) || !Number.isFinite(r.amount) || r.amount <= 0) continue;
    if (pass === 'whole' && !(r.status === 'RECOVERED' && r.recoveredOnPayoutId === payoutEntityId) && deduct + r.amount > cap) continue;
    // A debt bigger than what this payout can carry is taken in part: the rest stays owed as its own row, so a debt
    // larger than any single sale is still collected instead of being skipped on every payout.
    const room = Math.round((cap - deduct) * 100) / 100;
    const alreadyMine = r.status === 'RECOVERED' && r.recoveredOnPayoutId === payoutEntityId;
    let take = r.amount;
    if (!alreadyMine && deduct + r.amount > cap) {
      if (room < 1) continue;
      take = room;
      // The rest is written first (fixed id, so a retry finds it), then this row is claimed for the part. A crash in
      // between leaves the debt owed twice only until the payout's retry finishes the claim; it never loses any.
      const rest = Math.round((r.amount - take) * 100) / 100;
      const restRow = await client.models.FeeRecovery.create({ id: `${r.id}~rest~${payoutEntityId}`, sellerId: r.sellerId ?? sellerId, sellerIds: r.sellerIds ?? [sellerId],
        agreementId: r.agreementId, amount: rest, reason: r.reason, status: 'OPEN', createdAt: r.createdAt ?? iso() });
      if (restRow.errors?.length) {
        const existing = await client.models.FeeRecovery.get({ id: `${r.id}~rest~${payoutEntityId}` });
        if (existing.errors?.length || !existing.data) throw new Error('Fee recovery remainder could not be saved');
      }
    }
    const result = await client.graphql({ query: CLAIM_RECOVERY, variables: {
      input: { id: r.id, status: 'RECOVERED', ...(take !== r.amount ? { amount: take } : {}), recoveredOnAgreementId: payoutAgreementId, recoveredOnPayoutId: payoutEntityId, recoveredAt: iso() },
      condition: { or: [
        { status: { eq: 'OPEN' } },
        { status: { eq: 'RECOVERED' }, recoveredOnPayoutId: { eq: payoutEntityId } },
      ] },
    } });
    if (result.errors?.length) {
      // A competing payout/waiver may have won. Read the current row; transport/auth errors must block payout.
      const current = await client.models.FeeRecovery.get({ id: r.id });
      if (current.errors?.length || !current.data || current.data.status === 'OPEN') throw new Error('Fee recovery claim could not be confirmed');
      if (current.data.status !== 'RECOVERED' || current.data.recoveredOnPayoutId !== payoutEntityId) { taken.add(r.id); continue; }
    } else if (!result.data?.updateFeeRecovery) {
      throw new Error('Fee recovery claim returned no record');
    }
    deduct += take; ids.push(r.id); taken.add(r.id);
  }
  return { deduct: Math.round(deduct * 100) / 100, ids };
}

/** Who asked is kept for the label and for trust points. The money is the same either way: the payment fee and courier money already spent stay out of the refund, and nobody owes anything afterwards. */
export const agreedCancelReason = (a: any): CancelReason => (a.cancelRequestedById && a.cancelRequestedById === sellerOf(a) ? 'SELLER_CANCEL' : 'MUTUAL');

let dayCache: { at: number; days: NonDeliveryDay[] } | null = null;
/** The non-delivery list, read at most once a minute per function instance. A failed read counts as no days. */
export async function nonDeliveryDays(client: any): Promise<NonDeliveryDay[]> {
  if (dayCache && Date.now() - dayCache.at < 60_000) return dayCache.days;
  let days: NonDeliveryDay[] = [];
  try { days = await loadNonDeliveryDays(client); } catch { days = dayCache?.days ?? []; }
  dayCache = { at: Date.now(), days };
  return days;
}

/** When the buyer may cancel for no delivery: the promised date plus grace, pushed back by days couriers were not moving. */
export async function noDeliveryStart(client: any, a: any): Promise<number> {
  const grace = a.goodsDestination === 'shippedAbroad' ? RULES.international.deliveryGraceMs : C.deliveryGraceMs;
  const deadline = Date.parse(a.deliverBy) + grace;
  const start = Date.parse(a.fundedAt ?? a.acceptedAt ?? a.createdAt ?? a.deliverBy);
  let shipment: any = null;
  if (a.activeShipmentId) { try { shipment = (await client.models.Shipment.get({ id: a.activeShipmentId })).data; } catch { /* states from the quote only */ } }
  return pausedDeadline(deadline, Number.isFinite(start) ? start : deadline - grace, await nonDeliveryDays(client), dealStates(a, shipment));
}

/**
 * The payout account must pass the same name check the payout itself uses, before the seller commits to a deal: a
 * mismatch found only after delivery leaves the seller's money held (deal DK3E-M4Q5-JZW4).
 */
export async function assertPayoutName(client: any, sub: string, acct: { accountNumber: string; bankCode: string }) {
  if (!acct.accountNumber || acct.accountNumber === PENDING_PAYOUT) return;
  const [{ data: d }, { data: u }] = await Promise.all([client.models.PayoutDestination.get(acct), client.models.User.get({ id: sub })]);
  if (!d || d.userId !== sub) return; // ownership is checked by the caller
  const name = destinationName(d);
  // An older saved account with no name on file is checked by the bank's answer at payout instead.
  if (!name.trim()) return;
  const v = payoutNameVerdict(u, name, d.nameAcceptedName);
  if (!v.ok) fail('PAYOUT_NAME_MISMATCH', `This bank account isn’t in your verified name (${v.expected}), so Cleer couldn’t pay you into it. Choose an account in your own name, or add one in Profile → Payout account.`);
}

/** Twelve hours before a deal ends while the seller still has to choose delivery, they are reminded once. */
async function remindToChooseDelivery(client: any, a: any, endsAt: number, now: number) {
  const seller = sellerOf(a);
  // Only a seller who tapped Accept is waited on: an unclaimed invitation has nobody to remind.
  if (!seller || !needsDeliveryChoice(a) || (a.status === 'AWAITING_RECIPIENT' && !a.acceptedAt) || endsAt - now > 12 * 3_600_000) return;
  const sent: string[] = Array.isArray(a.remindersSent) ? a.remindersSent : [];
  if (sent.includes('CHOOSE_DELIVERY')) return;
  try {
    await client.models.Agreement.update({ id: a.id, remindersSent: [...sent, 'CHOOSE_DELIVERY'] });
    await notify(client, seller, a, 'Choose delivery soon', `The buyer is waiting for your delivery choice. Choose a courier price or deliver it yourself before ${new Date(endsAt).toLocaleString('en-NG', { timeZone: 'Africa/Lagos', hour: 'numeric', minute: '2-digit', day: 'numeric', month: 'short' })}, or the deal ends.`);
  } catch { /* a missed reminder is retried by the next sweep */ }
}
