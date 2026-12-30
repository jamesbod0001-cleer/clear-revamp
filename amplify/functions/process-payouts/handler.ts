import { getMessaging } from '../shared/providers/messaging-provider';
import { tripBackOf } from '../shared/rider-trip-back';
import { riderText } from '../shared/rider-texts';
import { advanceSellerPayments } from '../shared/delivery-seller-payment';
import { expireUnpaidReturns } from '../shared/return-shipping';
import { MAX_PAYOUT_ATTEMPTS, PAYOUT_RETRY_WAIT_MS } from '../shared/seller-cash';
import { isLateBookingSettlement } from '../shared/booking-no-show';
// amplify/functions/process-payouts/handler.ts — v5 full replacement
// Adds: SPLIT dispute decisions (pay pct%, refund the rest), payout-name check (account must be in the seller's
// legal/business name), and a hold after 3 failed attempts (finance retries from the admin console).

import { advanceRiderFees, riderServiceDelivered } from '../shared/rider-payments';
import { collaboratorIsVerified, collaboratorPayoutAmounts, collaboratorPayoutReference, collaboratorPayoutsComplete, isCollaboratorSettlement } from '../shared/collaborator-payouts';
import { sellerPayoutDestination } from '../shared/seller-checkout';
import { moneyUpdate, settleMoneyFailure, settlePayout } from '../shared/payment-settlement';
import { reserveOutflow } from '../shared/outflow-reservations';
import { feeShares } from '../shared/level-perks';
import { itemAmountOf, deliveryFeeOf, deliverySpentOf, payoutSendCost, refundSendCost, refundSendCostOfSent, RULES } from '../shared/rules';
import { advanceTopUps } from '../shared/delivery-topup';
import { buyerChargesOf } from '../shared/delivery-charges';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/process-payouts';
import type { Schema } from '../../data/resource';
import { Logger } from "@aws-lambda-powertools/logger";
import { getAccessToken, getBaseUrl, createRefund, resolveAccountName } from "../shared/flutterwave.client";
import { payoutNameVerdict, bankNameToCheck } from '../shared/payout-name';
import { createActivityRecord } from '../shared/activity.utils';
import { applyFeeRecoveries } from '../shared/cancel';
import { formatCurrency, plainMoney } from '../shared/currency.utils';
import { canPayOut, committedPayouts, partiesAreDistinct, verifyAgreementFunding, type ProviderCharge } from '../shared/funding-check';
import { heldClaimedFor, paidFromHeld } from '../shared/held-rider-fee';
import { createFundingDeps, listPayouts } from '../shared/funding-deps';
import { listAll } from '../shared/list-all';
import { isDefiniteFailure } from '../shared/payout-outcome';
import { insurancePayoutsToSend } from '../shared/insurance-payout';
import { refreshOutflow, REQUESTED_PREFIX, verifiedRefundStatus } from '../shared/outflow-refresh';
import { stuckItems } from '../shared/ledger';
import { doorItemShare, doorRefundReason } from '../shared/door-outcome';

const logger = new Logger({ serviceName: "process-payouts-sweeper" });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

// One source for the seller's payout page (shared/seller-cash.ts) and the sweeper.
const MAX_ATTEMPTS = MAX_PAYOUT_ATTEMPTS;
// A refused transfer is not sent again at once: a bank or rail that is down needs time to come back.
const RETRY_WAIT_MS = PAYOUT_RETRY_WAIT_MS;
const TRANSFER_TIMEOUT_MS = 30_000;

function generateReference(entityType: string, id: string, retryCount = 0): string {
  const cleanId = id.replace(/[^a-zA-Z0-9]/g, '');
  const prefix = entityType === 'MILESTONE' ? 'MLS' : 'AGR';
  const shortId = cleanId.length > 28 ? cleanId.substring(0, 28) : cleanId;
  return `${prefix}-${shortId}${retryCount > 0 ? `-R${retryCount}` : ''}`;
}

import { payoutReviewGate } from '../shared/payout-review';
import { liftOverLimitHold, overLimitPayoutWaits } from '../shared/over-limit-hold';
import { OVER_LIMIT_HOLD } from '../shared/limits';
import { releaseStore, holdForNewBank, newBankHoldAfterResetCheck, isFirstBank } from '../shared/new-bank-hold';
import { passwordResetAtMs } from '../shared/password-reset-guard';
const round2 = (n: number) => Math.round(n * 100) / 100;
export const splitOf = (statusReason?: string | null) => {
  const m = /^SPLIT:(\d{1,2})$/.exec(statusReason ?? '');
  return m ? Math.min(90, Math.max(10, parseInt(m[1], 10))) : null;
};

async function hold(agreementId: string, reason: string, summary: string, userId?: string | null, sellerText?: string, sellerTitle?: string, staffAction?: string) {
  await client.models.Agreement.update({ id: agreementId, payoutHold: true, payoutHoldReason: reason, lastUpdatedBy: 'PAYOUT_SWEEPER' });
  await client.models.ExceptionCase.create({ kind: reason === 'NAME_MISMATCH' ? 'NAME_MISMATCH' : 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN', agreementId, userId, summary,
    suggestedAction: staffAction ?? (reason === 'NAME_MISMATCH' ? 'Compare the bank’s name with the seller’s verified name on the transaction. Same person: use “Accept this bank name”. Different person: ask the seller for an account in their own name, then “Change payout account”.' : 'Check the bank/account, then press “Retry payout” on the transaction'), createdAt: new Date().toISOString() });
  // A name mismatch is a safety hold: nothing was sent, so it is not called a bank failure.
  if (userId) await createActivityRecord(client, userId, 'PAYMENT', sellerTitle ?? (reason === 'NAME_MISMATCH' ? 'Your payout is on hold' : 'Your payout didn’t reach your bank'),
    sellerText ?? (reason === 'NAME_MISMATCH' ? 'Your payout account name doesn’t match your verified name. Open the deal and tap “Use another account” to choose an account in your own name (add one in Profile → Payout account first if needed).' : 'We couldn’t complete your payout. Our team is on it — your money is safe.'), agreementId);
}

const ACCOUNT_GONE_TEXT = 'The bank account for this payout is no longer saved. Open the deal and tap “Use another account” to choose where to be paid. Your money is safe.';

/** Payouts must go to an account in the seller's own verified name (or verified business name). */
async function nameAllowed(sellerId: string | null | undefined, accountName: string, destination?: any) {
  if (!sellerId) return { ok: false, score: 0 };
  // Keep what the bank said, so staff can compare it with the verified name and accept it if it is the same person.
  if (destination && destination.bankResolvedName !== accountName) {
    await client.models.PayoutDestination.update({ accountNumber: destination.accountNumber, bankCode: destination.bankCode, bankResolvedName: accountName } as any).catch(() => undefined);
  }
  const { data: u } = await client.models.User.get({ id: sellerId });
  if (!u) return { ok: false, score: 0 };
  // Staff accepted this exact bank name for this account (admin action payout.acceptName, two people). If the bank
  // later returns a different name, the acceptance no longer applies.
  const { ok, score } = payoutNameVerdict(u, accountName, destination?.userId === sellerId ? destination.nameAcceptedName : null);
  return { ok, score };
}

/** The transfer may have gone through. The PENDING row stops any resend; staff get a case at once, not a day later. */
async function flagUnknownPayout(agreement: any, reference: string, userId: string | null | undefined, detail: Record<string, unknown>) {
  logger.error('PAYOUT_AMBIGUOUS', { reference, agreementId: agreement.id, ...detail });
  try {
    const made = await client.models.ExceptionCase.create({ id: `PAYOUT-UNKNOWN-${reference}`, kind: 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN', agreementId: agreement.id, userId,
      summary: `Payout outcome unknown: ${reference}`,
      suggestedAction: 'Look up this transfer reference in Flutterwave before doing anything: the money may have been sent. Do not send it again.', createdAt: new Date().toISOString() });
    if (!made.errors?.length && userId) await createActivityRecord(client, userId, 'PAYMENT', 'Payout being confirmed',
      'The bank has not confirmed your payout yet. Our team is checking it. Your money is safe.', agreement.id);
  } catch (error) { logger.error('Could not record unknown payout outcome', { reference, error }); }
}

/** Agreement rows are client-writable, so a payout needs a provider-verified charge behind it. */
async function fundingGate(agreement: any, amount: number, token: string, businessEnv: string, observedPayouts?: any[]): Promise<{ charge: ProviderCharge } | { blocked: string }> {
  if (!partiesAreDistinct(agreement)) return { blocked: 'SENDER_IS_RECIPIENT' };
  if (paidFromHeld(agreement)) return heldRiderFeeGate(agreement, amount, token, businessEnv, observedPayouts);
  const funding = await verifyAgreementFunding(agreement, createFundingDeps(client, token, businessEnv));
  if (!funding.ok) return { blocked: funding.reason };
  const prior = observedPayouts ?? await listPayouts(client, agreement.id);
  const refunds = await listAll<any>(nextToken => client.models.Refund.refundsByAgreement({ agreementId: agreement.id }, { nextToken }));
  const refunded = refunds.filter(r => r.status === 'PENDING' || r.status === 'SUCCESSFUL').reduce((sum, r) => sum + r.amount, 0);
  return canPayOut(amount, prior, agreement.amount, (funding.charge.amount as number) - refunded) ? { charge: funding.charge } : { blocked: 'EXCEEDS_FUNDED_AMOUNT' };
}

/**
 * A rider fee paid from delivery money the buyer already paid (shared/held-rider-fee.ts). Nobody paid into the fee, so
 * the payment that is verified is the item deal's. The payout goes ahead only if all of this holds:
 *  - the item deal has set aside exactly this fee's amount for exactly this fee, out of its delivery money;
 *  - the item deal's own payment verifies with the provider, as for any payout;
 *  - this fee has not been paid out before;
 *  - everything that has left or is leaving that payment (the item deal's payouts and refunds, and this fee) still fits
 *    inside it once this payout is added.
 * Anything else blocks the payout for staff to look at; it never falls back to paying without a verified payment.
 */
async function heldRiderFeeGate(fee: any, amount: number, token: string, businessEnv: string, observedPayouts?: any[]): Promise<{ charge: ProviderCharge } | { blocked: string }> {
  if (!fee.deliveryParentAgreementId || fee.deliveryParentAgreementId === fee.id) return { blocked: 'HELD_DELIVERY_NOT_SET_ASIDE' };
  const got = await client.models.Agreement.get({ id: fee.deliveryParentAgreementId });
  const parent: any = got.data;
  if (got.errors?.length || !parent) return { blocked: 'HELD_DELIVERY_NOT_SET_ASIDE' };
  if (parent.recipientId !== fee.senderId || parent.currency !== fee.currency || !heldClaimedFor(parent, fee) || round2(fee.amount) > round2(deliveryFeeOf(parent))) return { blocked: 'HELD_DELIVERY_NOT_SET_ASIDE' };
  const funding = await verifyAgreementFunding(parent, createFundingDeps(client, token, businessEnv));
  if (!funding.ok) return { blocked: funding.reason };
  const prior = observedPayouts ?? await listPayouts(client, fee.id);
  if (!canPayOut(amount, prior, fee.amount, fee.amount)) return { blocked: 'EXCEEDS_FUNDED_AMOUNT' };
  const parentPayouts = await listPayouts(client, parent.id);
  const parentRefunds = await listAll<any>(nextToken => client.models.Refund.refundsByAgreement({ agreementId: parent.id }, { nextToken }));
  const refunded = parentRefunds.filter(r => r.status === 'PENDING' || r.status === 'SUCCESSFUL').reduce((sum, r) => sum + r.amount, 0);
  const leaving = committedPayouts(parentPayouts) + refunded + committedPayouts(prior) + amount;
  if (leaving > (funding.charge.amount as number) + 0.001) return { blocked: 'EXCEEDS_FUNDED_AMOUNT' };
  // Later checks on this payout are held to the fee's own amount, not the whole of the item deal's payment.
  return { charge: { ...funding.charge, amount: fee.amount } };
}

/**
 * A payout that is waiting for a safety check says so to the seller, once (a fixed id), so a silent wait never looks
 * like lost money.
 */
async function tellSellerOnce(agreement: any, entityId: string, kind: string, title: string, body: string) {
  if (!agreement.recipientId) return;
  try {
    await createActivityRecord(client, agreement.recipientId, 'PAYMENT', title, body, agreement.id, undefined, undefined,
      `payout-wait-${kind}-${entityId}`.replace(/[^A-Za-z0-9_-]/g, '').slice(0, 120));
  } catch { /* a notice never blocks a payout sweep */ }
}

/**
 * When this person's payouts may start (ms; 0 = no wait). A payout account they saved in the last 24 hours holds
 * their payouts like any other new bank: the hold is written to their account here, where payouts are sent, because
 * the app saves a payout account with no server code in between. A hold that cannot be saved still holds this run.
 */
async function payoutHoldEndsMs(user: any, destination: any): Promise<number> {
  const existing = Date.parse(user?.firstPayoutHoldUntil ?? '') || 0;
  const fromBank = await newBankHoldAfterResetCheck(destination, user?.id, (sub) => passwordResetAtMs(sub, releaseStore.current), (error) => logger.error('New bank wait check failed', { userId: user?.id, error }),
    Date.now(), undefined, () => isFirstBank(client, user?.id, destination));
  if (fromBank <= existing || fromBank <= Date.now()) return existing;
  try { return await holdForNewBank(client, user.id, fromBank, user); } catch (error) { logger.error('New bank hold not saved', { userId: user.id, error }); return fromBank; }
}

/** Held reason for a payout a safety rule stopped before anything went to the bank: SAFETY_HOLD:<the rule's code>. */
const SAFETY_HOLD_PREFIX = 'SAFETY_HOLD:';

/** What the seller is told about a safety hold, by the rule that stopped the payout. */
function safetyHoldText(reason: string) {
  if (reason === 'SELLER_FROZEN') return 'Your Cleer account is on hold, so we paused this payout. Contact Cleer support to sort it out. Your money is safe.';
  if (reason === 'SELLER_CLOSED') return 'Your Cleer account is closed, so we can’t send this payout. Contact Cleer support. Your money is safe.';
  return 'We paused this payout for a safety check on the deal’s payment. Our team is checking it. Your money is safe.';
}

/**
 * A safety rule stopped the payout before anything was sent: a frozen or closed account, a payment that doesn't
 * cover it, a split that isn't ready. It is stored, shown to staff and told to the seller as a safety hold with its
 * real reason, never as a bank failure, so nobody chases the bank and the seller's own "try again" doesn't lift it.
 */
async function blockPayout(agreement: any, reason: string, milestoneId?: string) {
  logger.error('PAYOUT_BLOCKED', { reason, agreementId: agreement.id, milestoneId });
  await hold(agreement.id, `${SAFETY_HOLD_PREFIX}${reason}`, `Safety hold, not a bank failure: ${reason}. Nothing was sent to the bank.`, agreement.recipientId,
    safetyHoldText(reason), 'Your payout is on hold',
    reason.startsWith('SELLER_') ? 'The seller’s account is frozen or closed. Sort that out first; only then press “Retry payout”.'
      : 'Nothing was sent to the bank. Find out why the safety check stopped it (the reason above) and fix that before pressing “Retry payout”.');
}

async function createAndExecutePayout(entityType: 'AGREEMENT' | 'MILESTONE', entityId: string, agreement: any, amount: number, participants: string[], destination: any, flwBaseUrl: string, flwToken: string, businessEnv: string, verifiedChargeAmount: number, payeeId?: string, feeBase?: number, sellerFeeOverride?: number) {
  // A short hold on the first payout to a new payout bank, a day after a password reset (shared/new-bank-hold.ts). Skipped this run; retried next sweep.
  if (agreement.recipientId) {
    const { data: seller } = await client.models.User.get({ id: agreement.recipientId });
    const holdEnds = await payoutHoldEndsMs(seller, destination);
    if (holdEnds > Date.now()) {
      // A bank wait is a day at most. A longer one is the account lock (shared/takeover-lock.ts): say that, not "new bank".
      if (holdEnds - Date.now() > RULES.payouts.changedBankHoldMs) await tellSellerOnce(agreement, entityId, 'locked', 'Payout paused: account locked',
        'We locked your account to keep it safe, so payouts are paused. Open Cleer to confirm it was you, and your payout will be sent. Your money is safe.');
      else await tellSellerOnce(agreement, entityId, 'newbank', 'Payout waiting: new bank account',
        `Your first payout to a new bank account waits a short time as a safety check. It will be sent after ${new Date(holdEnds).toLocaleString('en-NG', { timeZone: 'Africa/Lagos', weekday: 'short', hour: 'numeric', minute: '2-digit' })}. You don't need to do anything.`);
      return false;
    }
    if (seller?.accountStatus === 'FROZEN' || seller?.accountStatus === 'CLOSED') { await blockPayout(agreement, `SELLER_${seller.accountStatus}`); return false; }
  }
  const agreementId = agreement.id;
  // Large payouts wait for an ops check (spec money safety). Skipped this run; retried next sweep once the case is resolved.
  // The approval is for this account only: a payout moved to another account is checked again.
  if (await payoutReviewGate(client, { entityType, entityId, agreementId, amount, userId: agreement.recipientId, account: destination }) === 'WAIT') {
    await tellSellerOnce(agreement, entityId, 'review', 'Payout being checked',
      'Large payouts get a quick safety check by the Cleer team before they are sent. Your money is safe. We will tell you as soon as it is on its way. You don\'t need to do anything.');
    return false;
  }
  const all = await listPayouts(client, agreementId);
  const relevant = entityType === 'MILESTONE' ? all.filter(p => p.milestoneId === entityId) : all.filter(p => !p.milestoneId);
  const existing = payeeId ? relevant.filter(p => p.payeeId === payeeId) : relevant;

  if (existing.some(p => p.status === 'PENDING' || p.status === 'SUCCESSFUL')) {
    logger.info(`Payout already processing/complete for ${entityType} ${entityId}`);
    return true;
  }
  const failedCount = existing.filter(p => p.status === 'FAILED').length;
  if (relevant.filter(p => p.status === 'FAILED').length - (agreement.payoutAttemptsBase ?? 0) >= MAX_ATTEMPTS) {
    await hold(agreementId, 'PAYOUT_FAILED', `${MAX_ATTEMPTS} payout attempts failed: ${existing.at(-1)?.failureReason ?? 'unknown'}`, agreement.recipientId);
    return false;
  }
  const failed = relevant.filter(p => p.status === 'FAILED');
  const sinceRetry = failed.length - (agreement.payoutAttemptsBase ?? 0);
  if (sinceRetry > 0) {
    const lastFailedAt = Math.max(...failed.map(p => Date.parse(p.updatedAt ?? p.createdAt)).filter(Number.isFinite));
    if (Date.now() - lastFailedAt < RETRY_WAIT_MS[Math.min(sinceRetry, RETRY_WAIT_MS.length) - 1]) return false;
  }

  // v7 · take any gateway fees Cleer refunded to buyers because this seller was at fault (shared/cancel.ts). Safe on retries.
  // Fee sharing is based on the agreed gross amount, before recovering debts from other transactions.
  // `feeBase` is the whole escrow when it holds a courier fee too: the seller's share of the fee is on all of it.
  const sellerFee = payeeId ? 0 : sellerFeeOverride ?? feeShares(feeBase ?? amount, agreement.feeBearer, agreement.feeWaived).seller;
  const recovery = payeeId && payeeId !== agreement.recipientId ? { deduct: 0, ids: [] } :
    await applyFeeRecoveries(client, agreement.recipientId, agreementId, amount - sellerFee, `${entityType}:${entityId}`);
  if (recovery.deduct > 0) { logger.info(`Fee recovery ₦${recovery.deduct} from ${agreementId}`, { ids: recovery.ids }); amount = Math.round((amount - recovery.deduct) * 100) / 100; }

  // If the seller agreed to carry some of the gateway fee, it comes out of their payout.
  amount = Math.round((amount - sellerFee) * 100) / 100;

  // The bank's charge for sending this transfer comes out of it, so it never lands on Cleer. Each transfer actually
  // sent carries its own charge: every stage of a staged deal and every share of a split payout.
  const sendCost = payoutSendCost(amount);
  if (!(amount > sendCost)) {
    await hold(agreementId, 'PAYOUT_FAILED',
      `Payout too small to send: ${plainMoney(Math.max(0, amount), agreement.currency)} is left after fees and money owed, and the bank transfer charge is ${plainMoney(sendCost, agreement.currency)}. Nothing was sent. Review how to settle this deal with the seller.`,
      payeeId ?? agreement.recipientId,
      `This payout is ${plainMoney(Math.max(0, amount), agreement.currency)}, which does not cover the ${plainMoney(sendCost, agreement.currency)} bank transfer charge, so it was not sent. Our team will contact you. Your money is safe.`);
    return false;
  }
  amount = Math.round((amount - sendCost) * 100) / 100;

  const reference = payeeId ? collaboratorPayoutReference(agreementId, payeeId, failedCount) :
    generateReference(entityType, entityId, failedCount);
  // The reference doubles as the row id: create fails if it exists, so only one run can send this payment.
  const { data: payout, errors } = await reserveOutflow(client, 'Payout', {
    id: reference, agreementId, reference, amount, currency: agreement.currency, status: 'PENDING', participants,
    // The bank transfer charge taken from this payout (the seller pays it).
    fee: sendCost,
    lastUpdatedBy: 'SYSTEM:PAYOUT_SWEEPER',
    recipientAccountNumber: destination.accountNumber, recipientBankCode: destination.bankCode,
    ...(payeeId ? { payeeId } : {}),
    ...(entityType === 'MILESTONE' ? { milestoneId: entityId } : {}),
    narration: splitOf(agreement.statusReason) || tripBackOf(agreement.statusReason) != null ? `Cleer split settlement ${agreement.shortCode}` : `Cleer ${agreement.shortCode}`,
  }, verifiedChargeAmount);
  if (errors?.includes('ALREADY_RESERVED')) return true;
  if (errors || !payout) { logger.error('Could not claim payout, not sending', { reference, errors }); return false; }

  const headers: Record<string, string> = { Authorization: `Bearer ${flwToken}`, 'Content-Type': 'application/json', 'X-Idempotency-Key': reference };
  if (businessEnv !== 'prod') headers['X-Scenario-Key'] = 'scenario:successful';
  let res: Response;
  let body: any;
  try {
    res = await fetch(`${flwBaseUrl}/direct-transfers`, {
      method: 'POST', headers,
      body: JSON.stringify({ action: 'instant', type: 'bank', reference, payment_instruction: {
        source_currency: agreement.currency, destination_currency: agreement.currency,
        amount: { applies_to: 'destination_currency', value: amount },
        recipient: { bank: { account_number: destination.accountNumber, code: destination.bankCode } },
      } }),
      signal: AbortSignal.timeout(TRANSFER_TIMEOUT_MS),
    });
    body = await res.json().catch(() => null);
  } catch (error) {
    await flagUnknownPayout(agreement, reference, payeeId ?? agreement.recipientId, { error });
    return false;
  }
  if (!res.ok || body?.status === 'failed') {
    if (!isDefiniteFailure(res.status, body)) {
      await flagUnknownPayout(agreement, reference, payeeId ?? agreement.recipientId, { httpStatus: res.status });
      return false;
    }
    const code = body?.error?.code || String(res.status), msg = body?.error?.message || body?.message || 'Payout failed to initiate';
    await settleMoneyFailure(client, 'Payout', payout.id, 'FAILED', `[${code}] ${msg}`, 'SYSTEM:PAYOUT_SWEEPER');
    logger.error(`Transfer rejected for ${entityType} ${entityId}: ${msg}`);
    return false;
  }
  if (typeof body?.data?.id !== 'string') { await flagUnknownPayout(agreement, reference, payeeId ?? agreement.recipientId, { httpStatus: res.status }); return false; }
  // The provider has the transfer either way. A failed save must not stop the seller being told: the sweep
  // (refreshSentOutflows) finds the transfer by its reference, and the pending row stops it being sent again.
  const linked = await client.models.Payout.update({ id: payout.id, flutterwaveId: body.data.id }).catch((error: unknown) => ({ errors: [error] }));
  if (linked.errors?.length) logger.error('PAYOUT_ID_NOT_SAVED', { reference, flutterwaveId: body.data.id, errors: linked.errors });
  // A rider has no app: their fee's payout is texted to them, with where it went. This run claimed the payout, so it is said once.
  if (agreement.serviceKind === 'RIDER_DELIVERY') await textRiderPaid(agreement, amount, destination);
  // The seller sees what was sent and what the bank charge was. A fixed id, so a repeat run says it once.
  const paidTo = payeeId ?? agreement.recipientId;
  // Back-4: every payout is announced with what it was for, also when no transfer charge was taken.
  if (paidTo) {
    try {
      await createActivityRecord(client, paidTo, 'PAYMENT', 'Payout sent',
        `${plainMoney(amount, agreement.currency)} sent to your bank account${payoutFor(agreement.description)}.${sendCost > 0 ? ` ${plainMoney(sendCost, agreement.currency)} bank transfer charge taken.` : ''}`,
        agreementId, formatCurrency(amount, agreement.currency), agreement.description ?? undefined,
        `payout-sent-${reference}`.replace(/[^A-Za-z0-9_-]/g, '').slice(0, 120));
    } catch { /* a notice never fails a payout that was sent */ }
  }
  return true;
}

/**
 * Sends approved courier insurance payouts. Each is marked as handed to the bank (flutterwaveId "requested_<ref>")
 * before the call, under a condition that it was not marked already, so no later run sends it again. The row id is
 * also the bank's idempotency key. An unclear answer is never retried here: the transfer is looked up by its
 * reference (refreshSentOutflows) until the provider says how it ended. Only a definite refusal marks it failed. A
 * frozen or closed seller is held for staff.
 */
async function sendInsurancePayouts(flwBaseUrl: string, flwToken: string, businessEnv: string) {
  for (const p of await insurancePayoutsToSend(client)) {
    let marked = false;
    try {
      const { data: seller } = await client.models.User.get({ id: p.payeeId });
      if (!seller || seller.accountStatus === 'FROZEN' || seller.accountStatus === 'CLOSED') {
        logger.warn('Insurance payout held: seller not active', { id: p.id });
        continue;
      }
      const requested = `${REQUESTED_PREFIX}${p.reference}`;
      try {
        await moneyUpdate(client, 'Payout', { id: p.id, flutterwaveId: requested }, { status: { eq: 'PENDING' },
          or: [{ flutterwaveId: { attributeExists: false } }, { flutterwaveId: { attributeType: '_null' } }] });
      } catch { continue; } // another run marked it first, or the mark wasn't saved: either way it is not sent from here
      marked = true;
      const headers: Record<string, string> = { Authorization: `Bearer ${flwToken}`, 'Content-Type': 'application/json', 'X-Idempotency-Key': p.reference };
      if (businessEnv !== 'prod') headers['X-Scenario-Key'] = 'scenario:successful';
      const res = await fetch(`${flwBaseUrl}/direct-transfers`, {
        method: 'POST', headers,
        body: JSON.stringify({ action: 'instant', type: 'bank', reference: p.reference, payment_instruction: {
          source_currency: p.currency, destination_currency: p.currency,
          amount: { applies_to: 'destination_currency', value: p.amount },
          recipient: { bank: { account_number: p.recipientAccountNumber, code: p.recipientBankCode } },
        } }),
        signal: AbortSignal.timeout(TRANSFER_TIMEOUT_MS),
      });
      const body: any = await res.json().catch(() => null);
      if (!res.ok || body?.status === 'failed') {
        if (isDefiniteFailure(res.status, body)) await settleMoneyFailure(client, 'Payout', p.id, 'FAILED', `[${body?.error?.code ?? res.status}] ${body?.error?.message ?? 'Insurance payout refused'}`, 'SYSTEM:PAYOUT_SWEEPER');
        else logger.error('PAYOUT_AMBIGUOUS', { reference: p.reference, httpStatus: res.status });
        continue;
      }
      if (typeof body?.data?.id === 'string') {
        await moneyUpdate(client, 'Payout', { id: p.id, flutterwaveId: body.data.id }, { flutterwaveId: { eq: requested } })
          .catch((error: unknown) => logger.error('PAYOUT_ID_NOT_SAVED', { reference: p.reference, flutterwaveId: body.data.id, error }));
      }
      await createActivityRecord(client, p.payeeId, 'PAYMENT', 'Insurance payout sent',
        `${plainMoney(p.amount, p.currency)} sent to your bank account: the courier’s insurance for your lost parcel. ${plainMoney(Number(p.fee ?? 0), p.currency)} bank transfer charge taken.`,
        undefined, formatCurrency(p.amount, p.currency), undefined, `insurance-sent-${p.id}`.replace(/[^A-Za-z0-9_-]/g, '').slice(0, 120)).catch(() => {});
    } catch (error) {
      // Once marked, no answer means it may have gone: it is looked up by its reference, never sent again.
      // Before the mark, nothing was sent and the next run tries again.
      logger.error(marked ? 'PAYOUT_AMBIGUOUS' : 'Insurance payout try failed', { reference: p.reference, id: p.id, error });
    }
  }
}

/** Back-4: the notice says what the money was for ("₦22,500 sent to your bank account for Cake deposit."). */
function payoutFor(description: unknown) {
  const d = String(description ?? '').replace(/\s+/g, ' ').trim().replace(/[.!?]+$/, '');
  return d ? ` for ${d.length > 60 ? `${d.slice(0, 59)}…` : d}` : '';
}

/** "Cleer job 7KQ2: ₦2,500 sent to your bank Opay •••• 3321." Best effort: a text never fails a payout that was sent. */
async function textRiderPaid(fee: any, amount: number, destination: any) {
  try {
    const { data: s } = await client.models.Shipment.get({ id: fee.deliveryShipmentId });
    if (!s?.riderPhone) return;
    const bank = [destination.bankName, `•••• ${String(destination.accountNumber).slice(-4)}`].filter(Boolean).join(' ');
    await getMessaging().sendSms(s.riderPhone, riderText(s.riderLang, 'paid', { ref: s.riderRef ?? '', fee: plainMoney(amount, fee.currency), bank }));
  } catch (error) { logger.warn('Rider payout text not sent', { error }); }
}

async function payCollaborators(a: any, prior: any[], flwBaseUrl: string, token: string, businessEnv: string) {
  if (collaboratorPayoutsComplete(a, prior)) {
    await settlePayout(client, prior.find(p => p.payeeId && p.status === 'SUCCESSFUL').id, 'SYSTEM:PAYOUT_SWEEPER');
    return;
  }
  if (prior.some(p => p.status === 'PENDING')) return;
  const unpaid = collaboratorPayoutAmounts(a).filter(part =>
    !prior.some(p => p.payeeId === part.id && p.status === 'SUCCESSFUL'));
  const ready: Array<{ part: typeof unpaid[number]; destination: any }> = [];
  for (const part of unpaid) {
    const isSeller = part.id === a.recipientId;
    const { data: payee, errors } = await client.models.User.get({ id: part.id });
    if (errors?.length) throw new Error('Payout recipient lookup failed');
    const destination = isSeller
      ? (await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber, bankCode: a.recipientBankCode })).data
      : await sellerPayoutDestination(client, part.id);
    if (await payoutHoldEndsMs(payee, destination) > Date.now()) return;
    if (!part.meetsMinimum || !destination || destination.currency !== 'NGN' || destination.userId !== part.id ||
      (!isSeller && !collaboratorIsVerified(payee))) {
      await blockPayout(a, 'SPLIT_PAYEE_NOT_READY');
      return;
    }
    const bankName = bankNameToCheck(await resolveAccountName(destination.accountNumber, destination.bankCode, token, businessEnv), destination.accountName, businessEnv);
    if (!(await nameAllowed(part.id, bankName, destination)).ok) {
      await hold(a.id, 'NAME_MISMATCH', isSeller ? 'The seller’s payout bank name does not match.' :
        'A collaborator’s payout bank name does not match. Check their latest payout account before retrying.', part.id);
      return;
    }
    ready.push({ part, destination });
  }
  if (!ready.length) return;
  const gate = await fundingGate(a, round2(unpaid.reduce((sum, part) => sum + part.amount, 0)), token, businessEnv, prior);
  if ('blocked' in gate) { await blockPayout(a, gate.blocked); return; }
  // Wait for each provider confirmation before sending the next share. Retrying one payee never resends a settled share.
  const { part, destination } = ready[0];
  await createAndExecutePayout('AGREEMENT', a.id, a, part.amount,
    part.id === a.recipientId ? a.participants : [part.id],
    destination, flwBaseUrl, token, businessEnv, gate.charge.amount as number, part.id);
}

/**
 * Settles what is owed back to the buyer at release: their share of a SPLIT decision, or a courier fee that was held
 * and never used, less any courier charges they owe and the bank's charge for sending it (the same tiers as a payout).
 * The refund amount is fixed by the first attempt, so a later sweep can never work out a different figure. The buyer's
 * side counts as settled, and the charges kept from it as taken, in one write once the provider has the refund.
 * Returns the courier charges kept in this settlement, or null while the seller must not be paid yet.
 */
async function settleBuyerSide(agreement: any, owedToBuyer: number, charge: ProviderCharge, flwToken: string, businessEnv: string, reasonText?: string): Promise<{ chargesTaken: number } | null> {
  const prefix = `REF-${agreement.id}-SPLIT`;
  const rows = (await listAll<any>((nextToken) => client.models.Refund.refundsByAgreement({ agreementId: agreement.id }, { nextToken })))
    .filter(r => String(r.id).startsWith(prefix));
  const charges = buyerChargesOf(agreement);
  let chargesTaken = 0, amount = 0, sendCost = 0;
  if (rows.length) {
    amount = Number(rows[0].amount);
    sendCost = refundSendCostOfSent(amount);
    if (!agreement.splitRefundDone) chargesTaken = Math.min(charges, owedToBuyer, Math.max(0, round2(owedToBuyer - amount - sendCost)));
  } else if (!agreement.splitRefundDone) {
    chargesTaken = Math.min(owedToBuyer, charges);
    sendCost = refundSendCost(round2(owedToBuyer - chargesTaken));
    amount = Math.max(0, round2(owedToBuyer - chargesTaken - sendCost));
  }
  const settled = async () => {
    if (agreement.splitRefundDone) return { chargesTaken: 0 };
    const saved = await client.models.Agreement.update({ id: agreement.id, splitRefundDone: true, deliveryChargesTaken: round2(Number(agreement.deliveryChargesTaken ?? 0) + chargesTaken) } as any);
    if (saved.errors?.length) throw new Error('Buyer settlement could not be saved');
    return { chargesTaken };
  };
  if (rows.some(r => r.status === 'SUCCESSFUL' || (r.status === 'PENDING' && (r.flutterwaveRefundId || agreement.splitRefundDone)))) return settled();
  if (rows.some(r => r.status === 'PENDING')) {
    // Sent with no answer. The seller is not paid until the buyer's refund is known to be with the provider.
    await hold(agreement.id, 'PAYOUT_FAILED', 'Buyer refund outcome unknown: check Flutterwave for this charge. The seller is not paid until the refund is confirmed.', agreement.recipientId);
    return null;
  }
  if (!(amount > 0)) return settled();
  const txs = await listAll<any>((nextToken) => client.models.Transaction.transactionsByAgreement({ agreementId: agreement.id }, { filter: { status: { eq: 'SUCCESSFUL' } }, nextToken }));
  const tx = txs[0], chargeId = charge.id;
  if (!tx || !chargeId) { await blockPayout(agreement, 'SPLIT_NO_CHARGE'); return null; }
  let reserved: Awaited<ReturnType<typeof reserveOutflow>>;
  try {
    reserved = await reserveOutflow(client, 'Refund', { id: rows.length ? `${prefix}-R${rows.length}` : prefix, agreementId: agreement.id, transactionId: tx.id, chargeId, amount, currency: agreement.currency,
      reason: reasonText ?? (isLateBookingSettlement(agreement) ? 'Late booking cancellation (70% of booking price)' : `Dispute split (${100 - (splitOf(agreement.statusReason) ?? 0)}% to buyer)`), status: 'PENDING', participants: agreement.participants, lastUpdatedBy: 'SYSTEM:PAYOUT_SWEEPER' }, charge.amount as number);
  } catch (error: any) {
    if (/conflicted/.test(String(error?.message))) throw error;
    await blockPayout(agreement, `BUYER_REFUND_${String(error?.message ?? 'NOT_RESERVED')}`);
    return null;
  }
  const { data: claim, errors } = reserved;
  if (errors || !claim) { logger.error('REFUND_BLOCKED', { reason: 'CLAIM_FAILED', agreementId: agreement.id, errors }); return null; }
  let r: any;
  try {
    r = await createRefund({ chargeId, amount, reason: 'requested_by_customer', accessToken: flwToken, businessEnv, idempotencyKey: claim.id });
  } catch (error: any) {
    const http = Number(/status (\d{3})/.exec(String(error?.message))?.[1] ?? 0);
    if (isDefiniteFailure(http, null)) {
      // A clear refusal: nothing moved. The row is closed so that "Retry payout" sends a new refund, not the seller's share alone.
      await moneyUpdate(client, 'Refund', { id: claim.id, status: 'FAILED', failureReason: 'Refused by Flutterwave', lastUpdatedBy: 'SYSTEM:PAYOUT_SWEEPER' }, { status: { eq: 'PENDING' } });
      logger.error('REFUND_BLOCKED', { reason: 'REFUSED', agreementId: agreement.id, httpStatus: http });
      await hold(agreement.id, 'PAYOUT_FAILED', `Buyer refund refused by Flutterwave (HTTP ${http}). Nothing was sent to the buyer or the seller.`, agreement.recipientId);
      return null;
    }
    logger.error('REFUND_AMBIGUOUS', { agreementId: agreement.id, error });
    await hold(agreement.id, 'PAYOUT_FAILED', 'Split refund outcome unknown: check Flutterwave before retrying', agreement.recipientId);
    return null;
  }
  const st = r.data?.status?.toLowerCase();
  const updatedRefund = await client.models.Refund.update({ id: claim.id, flutterwaveRefundId: r.data?.id, status: st === 'succeeded' || st === 'completed' ? 'SUCCESSFUL' : 'PENDING', lastUpdatedBy: 'SYSTEM:PAYOUT_SWEEPER' });
  if (updatedRefund.errors?.length || !updatedRefund.data) throw new Error('Split refund status could not be saved');
  const done = await settled();
  if (agreement.senderId) await createActivityRecord(client, agreement.senderId, 'PAYMENT', 'Partial refund started',
    `${plainMoney(amount, agreement.currency)} is on its way back to you.${sendCost > 0 ? ` ${plainMoney(sendCost, agreement.currency)} bank transfer charge taken.` : ''}`, agreement.id);
  return done;
}

/** Return any unspent delivery money and account for outstanding buyer courier charges before seller payouts. */
async function settleDeliveryAndBuyer(a: any, owedToBuyer: number, unusedDelivery: number, charge: ProviderCharge,
  token: string, businessEnv: string, reasonText?: string) {
  const charges = buyerChargesOf(a);
  let chargesTaken = 0;
  if (owedToBuyer > 0) {
    const buyerSide = await settleBuyerSide(a, owedToBuyer, charge, token, businessEnv, reasonText);
    if (!buyerSide) return false;
    chargesTaken = buyerSide.chargesTaken;
  }
  if (unusedDelivery > 0 && a.deliveryFeeState !== 'RETURNED') await client.models.Agreement.update({ id: a.id, deliveryFeeState: 'RETURNED' } as any);
  const stillOwed = round2(charges - chargesTaken);
  if (stillOwed > 0 && a.senderId) {
    // No debts: this is not carried to the buyer's later payouts. What the deal's own money could not cover is
    // put in front of staff once (a fixed id), who ask the buyer to pay it. Nothing is hidden and nothing repeats.
    const caseId = `DCB-${a.id}`;
    const seen = await client.models.ExceptionCase.get({ id: caseId });
    if (seen.errors?.length) throw new Error(`Buyer courier charge could not be checked for ${a.id}`);
    if (!seen.data) {
      const made = await client.models.ExceptionCase.create({ id: caseId, kind: 'FEE_RECOVERY', severity: 'MEDIUM', status: 'OPEN', agreementId: a.id, userId: a.senderId,
        summary: `Courier charge of ${plainMoney(stillOwed, a.currency)} on the buyer was not covered by this deal`,
        suggestedAction: 'The money going back to the buyer was less than the courier charge put on them. Ask the buyer to pay the difference. It is not taken from any later payout.', createdAt: new Date().toISOString() } as any);
      // Never pay out with the buyer's courier charge unrecorded: stop here and try again on the next run.
      if (made.errors?.length && !(await client.models.ExceptionCase.get({ id: caseId })).data) throw new Error(`Buyer courier charge could not be recorded for ${a.id}`);
    }
    await client.models.Agreement.update({ id: a.id, deliveryChargesTaken: round2(Number(a.deliveryChargesTaken ?? 0) + charges) } as any);
  }
  return true;
}

/** Give the provider this long to answer by itself before asking. */
const REFRESH_AFTER_MS = 2 * 60_000;
/** Ask the provider about transfers and refunds that were sent and are still unanswered. One failure never stops the rest. */
async function refreshSentOutflows(nowMs: number, ensureToken: () => Promise<string>, businessEnv: string) {
  for (const kind of ['Payout', 'Refund'] as const) {
    const byStatus = kind === 'Payout' ? 'payoutsByStatus' : 'refundsByStatus';
    const pending = await listAll<any>(nextToken => (client.models as any)[kind][byStatus]({ status: 'PENDING' }, { nextToken }));
    for (const row of stuckItems(pending, nowMs, REFRESH_AFTER_MS)) {
      // A refund with no provider id never reached the provider: staff case, not a lookup. A payout with none may have
      // (its id was not saved), so it is looked up by its reference (shared/outflow-refresh.ts).
      if (kind === 'Refund' && !row.flutterwaveRefundId) continue;
      try { await refreshOutflow(client, kind, row.id, await ensureToken(), businessEnv); }
      catch (error) { logger.error('OUTFLOW_REFRESH_FAILED', { kind, id: row.id, agreementId: row.agreementId, error }); }
    }
  }
}

/** Retry only a second-admin-approved refund confirmed failed by Flutterwave. */
async function retryReleasedRefunds(ensureToken: () => Promise<string>, businessEnv: string) {
  const failed = await listAll<any>(nextToken => client.models.Refund.refundsByStatus({ status: 'FAILED' },
    { filter: { lastUpdatedBy: { beginsWith: 'REFUND_RETRY_APPROVED:' } }, nextToken }));
  for (const refund of failed) {
    try {
      if (!refund.flutterwaveRefundId) continue;
      const a = (await client.models.Agreement.get({ id: refund.agreementId })).data;
      if (a?.status !== 'RELEASED') continue;
      const id = `${refund.id}-RETRY`;
      const existing = await client.models.Refund.get({ id });
      if (existing.errors?.length) throw new Error('Could not check previous refund retry');
      if (existing.data) continue;
      const token = await ensureToken();
      if (await verifiedRefundStatus(refund, token, businessEnv) !== 'failed') continue;
      const funding = await verifyAgreementFunding(a, createFundingDeps(client, token, businessEnv));
      if (!funding.ok || funding.charge.id !== refund.chargeId) continue;
      const reservation = await reserveOutflow(client, 'Refund', {
        id, agreementId: a.id, transactionId: refund.transactionId, chargeId: refund.chargeId, amount: refund.amount,
        currency: refund.currency, participants: refund.participants, reason: refund.reason, status: 'PENDING',
        retriesRefundId: refund.id, lastUpdatedBy: 'SYSTEM:PAYOUT_SWEEPER',
      }, funding.charge.amount as number);
      if (!reservation.data) continue;
      let result;
      try {
        result = await createRefund({ chargeId: refund.chargeId, amount: refund.amount, reason: 'requested_by_customer',
          accessToken: token, businessEnv, idempotencyKey: id });
      } catch (error) {
        const http = Number(/status (\d{3})/.exec(String((error as Error).message))?.[1] ?? 0);
        if (isDefiniteFailure(http, null)) await settleMoneyFailure(client, 'Refund', id, 'FAILED', 'Refused by Flutterwave', 'SYSTEM:PAYOUT_SWEEPER');
        throw error;
      }
      const status = String(result.data?.status).toLowerCase();
      await moneyUpdate(client, 'Refund', { id, flutterwaveRefundId: result.data?.id,
        status: ['succeeded', 'completed'].includes(status) ? 'SUCCESSFUL' : 'PENDING',
      }, { status: { eq: 'PENDING' } });
    } catch (error) {
      logger.error('RELEASED_REFUND_RETRY_FAILED', { refundId: refund.id, agreementId: refund.agreementId, error });
    }
  }
}

export const handler = async (_event: any) => {
  logger.info('Starting CRON Sweeper for Escrow Payouts');
  const now = new Date();
  const businessEnv = env.AMPLIFY_DATA_BUSINESS_ENV!;
  const flwBaseUrl = getBaseUrl(businessEnv);
  let flwToken: string | null = null;
  const ensureToken = async () => flwToken ??= await getAccessToken({
    clientId: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!,
    clientSecret: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!,
    businessEnv,
  });

  try {
    // Rider-fee bookkeeping must never block seller payouts in the same run.
    try { await advanceRiderFees(client, env.HANDOVER_CODE_KEY); } catch (error) { logger.error('Rider fee sweep failed', { error }); }
    try { await advanceTopUps(client); } catch (error) { logger.error('Delivery top-up sweep failed', { error }); }
    await advanceSellerPayments(client).catch((error: unknown) => logger.error('seller courier payments failed', { error }));
    // A seller who hasn't paid for a return courier in time: the buyer keeps the item and is refunded (return-shipping.ts).
    await expireUnpaidReturns(client).catch((error: unknown) => logger.error('unpaid returns failed', { error }));
    // A transfer or refund already sent is finished by asking the provider how it ended, on every run. The provider's
    // own message (webhook) does the same when it arrives, but a deal must not sit at "processing" for a day, until
    // the daily reconciliation, when that message is late or lost. Only the provider's answer settles anything.
    try { await refreshSentOutflows(now.getTime(), ensureToken, businessEnv); } catch (error) { logger.error('Outflow refresh failed', { error }); }
    try { await retryReleasedRefunds(ensureToken, businessEnv); } catch (error) { logger.error('Refund retry sweep failed', { error }); }
    // Courier insurance payouts a second admin approved (shared/insurance-payout.ts). One failure never stops the rest.
    try { await sendInsurancePayouts(flwBaseUrl, await ensureToken(), businessEnv); } catch (error) { logger.error('Insurance payouts failed', { error }); }
    // 1. One-time agreements (incl. SPLIT decisions)
    const agreements = await listAll<any>((nextToken) => client.models.Agreement.agreementsByStatus({ status: 'PROCESSING_RELEASE' }, { nextToken }));
    for (const a of agreements) {
      try {
        if (!a.releaseEligibleAt || new Date(a.releaseEligibleAt) > now || a.autoReleaseBlocked) continue;
        // A payout held for the seller's limit (Edge-Limit-Mid accept anyway) is let go once the part that was over
        // fits within a day's limit; the next sweep pays it.
        if (a.payoutHold) { if (a.payoutHoldReason === OVER_LIMIT_HOLD) await liftOverLimitHold(client, a); continue; }
        // Read it again: a problem reported in the pause after release (shared/release-pause.ts) moves it out of
        // PROCESSING_RELEASE, and the list above may be older than that.
        const fresh = (await client.models.Agreement.get({ id: a.id })).data;
        if (!fresh || fresh.status !== 'PROCESSING_RELEASE' || fresh.payoutHold || fresh.autoReleaseBlocked || fresh.releaseEligibleAt !== a.releaseEligibleAt) continue;
        if (await overLimitPayoutWaits(client, fresh)) continue;
        if (!await riderServiceDelivered(client, a)) continue;
        const payouts = await listPayouts(client, a.id);
        const prior = payouts.filter(p => !p.milestoneId);
        const split = isCollaboratorSettlement(a);
        if (prior.some(p => !!p.payeeId !== split && ['PENDING', 'SUCCESSFUL'].includes(p.status))) {
          if (a.collaboratorPayoutPlan) await blockPayout(a, 'PAYOUT_PLAN_CHANGED_AFTER_TRANSFER');
          continue;
        }
        if (split) {
          const token = await ensureToken();
          const shipping = a.deliveryFeeState === 'SELLER_SHIPS' && a.activeShipmentId ? deliveryFeeOf(a) : 0;
          const unused = a.deliveryFeeState === 'RETURNED' ? 0 : round2(deliveryFeeOf(a) - deliverySpentOf(a) - shipping);
          if (unused > 0 || buyerChargesOf(a) > 0) {
            const funding = await verifyAgreementFunding(a, createFundingDeps(client, token, businessEnv));
            if (!funding.ok) { await blockPayout(a, funding.reason); continue; }
            if (!await settleDeliveryAndBuyer(a, unused, unused, funding.charge, token, businessEnv, 'Delivery fee not used')) continue;
          }
          await payCollaborators(a, prior, flwBaseUrl, token, businessEnv);
          continue;
        }
        if (prior.some(p => ['PENDING', 'SUCCESSFUL'].includes(p.status))) continue;
        const { data: dest } = await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber, bankCode: a.recipientBankCode });
        if (!dest || dest.userId !== a.recipientId) { await hold(a.id, 'PAYOUT_FAILED', 'Payout destination missing', a.recipientId, ACCOUNT_GONE_TEXT); continue; }
        const token = await ensureToken();
        const bankName = bankNameToCheck(await resolveAccountName(dest.accountNumber, dest.bankCode, token, businessEnv), dest.accountName, businessEnv);
        const nm = await nameAllowed(a.recipientId, bankName, dest);
        if (!nm.ok) { await hold(a.id, 'NAME_MISMATCH', `Payout account name “${bankName}” doesn’t match the seller (score ${nm.score.toFixed(2)})`, a.recipientId); continue; }
        const pct = splitOf(a.statusReason);
        // A trip back for the seller's own rider (shared/rider-trip-back.ts): a fixed amount to the seller, the rest to the buyer.
        const trip = tripBackOf(a.statusReason), partial = !!pct || trip != null;
        // The seller is paid from the item price only. A courier fee held with it goes to the courier if one was
        // booked, and back to the buyer if not: it is never the seller's and never Cleer's.
        // A decision on a milestone deal covers only what earlier milestones have not already paid out.
        const milestonePayouts = payouts.filter(p => p.milestoneId && ['PENDING', 'SUCCESSFUL'].includes(p.status));
        if (milestonePayouts.some(p => p.status === 'PENDING')) continue;
        const milestonesPaid = await milestoneTotal(milestonePayouts.map(p => p.milestoneId));
        const item = round2(itemAmountOf(a) - milestonesPaid), delivery = deliveryFeeOf(a);
        // A carrier price the seller entered and paid themselves (a parcel sent abroad) is theirs once the deal releases.
        // Only once the parcel was actually sent (the seller added the carrier's tracking): otherwise it was never spent
        // and goes back to the buyer like any unused delivery fee.
        const sellerShipping = a.deliveryFeeState === 'SELLER_SHIPS' && a.activeShipmentId ? delivery : 0;
        const unusedDelivery = a.deliveryFeeState === 'RETURNED' ? 0 : round2(delivery - deliverySpentOf(a) - sellerShipping);
        if (milestonesPaid > 0 && item <= 0) { await blockPayout(a, 'NOTHING_LEFT_AFTER_MILESTONES'); continue; }
        // The buyer accepted only some items at the door, or refused a parcel the seller carried themselves
        // (shared/door-outcome.ts): the seller's item share is fixed to the kobo, and settles exactly like a SPLIT.
        // A deal carries one outcome code, so a door outcome and a trip back never both apply.
        const doorShare = milestonesPaid > 0 ? null : doorItemShare(item, a.statusReason);
        const shared = partial || doorShare != null;
        const itemShare = doorShare != null ? doorShare : pct ? round2(item * pct / 100) : trip != null ? round2(Math.min(item, trip)) : item;
        const sellerAmount = round2(itemShare + sellerShipping);
        const gate = await fundingGate(a, sellerAmount, token, businessEnv);
        if ('blocked' in gate) { await blockPayout(a, gate.blocked); continue; }
        // Sending money back costs a bank charge, and the buyer may owe courier charges. Both come out of what
        // returns to them, so neither lands on Cleer. Anything the buyer still owes after that stays as their debt.
        const wholeSellerFee = shared ? feeShares(item + delivery, a.feeBearer, a.feeWaived).seller : 0;
        const sellerFeeCap = Math.max(0, round2(sellerAmount - payoutSendCost(sellerAmount) - 1));
        const splitSellerFee = shared ? Math.min(wholeSellerFee, sellerFeeCap) : undefined;
        const feeFromRefund = splitSellerFee == null ? 0 : round2(wholeSellerFee - splitSellerFee);
        const owedToBuyer = Math.max(0, round2((shared ? item - itemShare : 0) + unusedDelivery - feeFromRefund));
        if (!await settleDeliveryAndBuyer(a, owedToBuyer, unusedDelivery, gate.charge, token, businessEnv,
          doorShare != null ? doorRefundReason(a.statusReason) : trip != null ? 'Parcel came back: the trip back went to the seller, the rest to you' : pct ? undefined : 'Delivery fee not used')) continue;
        await createAndExecutePayout('AGREEMENT', a.id, a, sellerAmount, a.participants as string[], dest, flwBaseUrl, token, businessEnv, gate.charge.amount as number, undefined, shared || !delivery ? undefined : round2(a.amount - milestonesPaid), splitSellerFee);
      } catch (error) { logger.error(`Agreement ${a.id} failed`, { error }); }
    }

    // 2. Milestones
    const milestones = await listAll<any>((nextToken) => client.models.Milestone.milestonesByStatus({ status: 'PROCESSING_RELEASE' }, { nextToken }));
    for (const m of milestones) {
      try {
        if (!m.releaseEligibleAt || new Date(m.releaseEligibleAt) > now) continue;
        // Read the stage and its deal again and check every hold the one-off payout checks: a dispute, a hold or a
        // cancel placed in the pause after release must stop this payout, and the list above may be older than that.
        const fresh = (await client.models.Milestone.get({ id: m.id })).data;
        if (!fresh || fresh.status !== 'PROCESSING_RELEASE' || fresh.releaseEligibleAt !== m.releaseEligibleAt) continue;
        const a: any = (await client.models.Agreement.get({ id: fresh.agreementId })).data;
        if (!a || !['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE'].includes(a.status)) continue;
        // A payout held for the seller's limit is let go once the part over fits within a day's limit; the next sweep pays it.
        if (a.payoutHold) { if (a.payoutHoldReason === OVER_LIMIT_HOLD) await liftOverLimitHold(client, a); continue; }
        if (a.autoReleaseBlocked) continue;
        if (await overLimitPayoutWaits(client, a)) continue;
        if ((await listPayouts(client, a.id)).some(p => p.milestoneId === m.id && ['PENDING', 'SUCCESSFUL'].includes(p.status))) continue;
        const { data: dest } = await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber, bankCode: a.recipientBankCode });
        if (!dest || dest.userId !== a.recipientId) { await hold(a.id, 'PAYOUT_FAILED', 'Payout destination missing', a.recipientId, ACCOUNT_GONE_TEXT); continue; }
        const token = await ensureToken();
        const bankName = bankNameToCheck(await resolveAccountName(dest.accountNumber, dest.bankCode, token, businessEnv), dest.accountName, businessEnv);
        const nm = await nameAllowed(a.recipientId, bankName, dest);
        if (!nm.ok) { await hold(a.id, 'NAME_MISMATCH', `Payout account name “${bankName}” doesn’t match the seller`, a.recipientId); continue; }
        const gate = await fundingGate(a, fresh.amount, token, businessEnv);
        if ('blocked' in gate) { await blockPayout(a, gate.blocked, m.id); continue; }
        await createAndExecutePayout('MILESTONE', m.id, a, fresh.amount, fresh.participants as string[], dest, flwBaseUrl, token, businessEnv, gate.charge.amount as number);
      } catch (error) { logger.error(`Milestone ${m.id} failed`, { error }); }
    }
  } catch (error) {
    logger.error('CRON Sweeper critical failure', { error });
    return { success: false, reason: 'Critical failure' };
  }
  return { success: true };
};

/** The agreed amounts of milestones that have already been paid out (payout rows hold the figure after fees). */
async function milestoneTotal(ids: string[]): Promise<number> {
  let total = 0;
  for (const id of new Set(ids)) {
    const { data: m, errors } = await client.models.Milestone.get({ id });
    if (errors?.length || !m || !Number.isFinite(m.amount)) throw new Error('Paid milestone could not be read');
    total += m.amount;
  }
  return round2(total);
}
