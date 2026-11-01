// amplify/functions/process-payouts/handler.ts — v5 full replacement
// Adds: SPLIT dispute decisions (pay pct%, refund the rest), payout-name check (account must be in the seller's
// legal/business name), and a hold after 3 failed attempts (finance retries from the admin console).

import { feeShares } from '../shared/level-perks';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/process-payouts';
import type { Schema } from '../../data/resource';
import { Logger } from "@aws-lambda-powertools/logger";
import { getAccessToken, getBaseUrl, createRefund, resolveAccountName } from "../shared/flutterwave.client";
import { nameMatchScore, NAME_MATCH_AUTO } from '../shared/name-match';
import { createActivityRecord } from '../shared/activity.utils';
import { applyFeeRecoveries } from '../shared/cancel';
import { formatCurrency } from '../shared/currency.utils';
import { canPayOut, partiesAreDistinct, verifyAgreementFunding, type ProviderCharge } from '../shared/funding-check';
import { createFundingDeps, listPayouts } from '../shared/funding-deps';
import { listAll } from '../shared/list-all';
import { isDefiniteFailure } from '../shared/payout-outcome';

const logger = new Logger({ serviceName: "process-payouts-sweeper" });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const MAX_ATTEMPTS = 3;

function generateReference(entityType: string, id: string, retryCount = 0): string {
  const cleanId = id.replace(/[^a-zA-Z0-9]/g, '');
  const prefix = entityType === 'MILESTONE' ? 'MLS' : 'AGR';
  const shortId = cleanId.length > 28 ? cleanId.substring(0, 28) : cleanId;
  return `${prefix}-${shortId}${retryCount > 0 ? `-R${retryCount}` : ''}`;
}

const round2 = (n: number) => Math.round(n * 100) / 100;
export const splitOf = (statusReason?: string | null) => {
  const m = /^SPLIT:(\d{1,2})$/.exec(statusReason ?? '');
  return m ? Math.min(90, Math.max(10, parseInt(m[1], 10))) : null;
};

async function hold(agreementId: string, reason: string, summary: string, userId?: string | null) {
  await client.models.Agreement.update({ id: agreementId, payoutHold: true, payoutHoldReason: reason, lastUpdatedBy: 'PAYOUT_SWEEPER' });
  await client.models.ExceptionCase.create({ kind: reason === 'NAME_MISMATCH' ? 'NAME_MISMATCH' : 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN', agreementId, userId, summary,
    suggestedAction: reason === 'NAME_MISMATCH' ? 'Ask the seller to add a bank account in their own legal name, then use “Change payout account” on the transaction' : 'Check the bank/account, then press “Retry payout” on the transaction', createdAt: new Date().toISOString() });
  if (userId) await createActivityRecord(client, userId, 'PAYMENT', reason === 'NAME_MISMATCH' ? 'Payout on hold' : 'Payout delayed',
    reason === 'NAME_MISMATCH' ? 'Your payout account name doesn’t match your verified name. Add a bank account in your own name in Profile → Payout account.' : 'We couldn’t complete your payout. Our team is on it — your money is safe.', agreementId);
}

/** Payouts must go to an account in the seller's own verified name (or verified business name). */
async function nameAllowed(sellerId: string | null | undefined, accountName: string) {
  if (!sellerId) return { ok: false, score: 0 };
  const { data: u } = await client.models.User.get({ id: sellerId });
  if (!u) return { ok: false, score: 0 };
  const personal = `${u.legalFirstName ?? u.firstName} ${u.legalLastName ?? u.lastName}`;
  const score = Math.max(nameMatchScore(personal, accountName), u.businessName ? nameMatchScore(u.businessName, accountName) : 0);
  return { ok: score >= NAME_MATCH_AUTO, score };
}

/** Agreement rows are client-writable, so a payout needs a provider-verified charge behind it. */
async function fundingGate(agreement: any, amount: number, token: string, businessEnv: string): Promise<{ charge: ProviderCharge } | { blocked: string }> {
  if (!partiesAreDistinct(agreement)) return { blocked: 'SENDER_IS_RECIPIENT' };
  const funding = await verifyAgreementFunding(agreement, createFundingDeps(client, token, businessEnv));
  if (!funding.ok) return { blocked: funding.reason };
  const prior = await listPayouts(client, agreement.id);
  return canPayOut(amount, prior, agreement.amount, funding.charge.amount as number) ? { charge: funding.charge } : { blocked: 'EXCEEDS_FUNDED_AMOUNT' };
}

async function blockPayout(agreement: any, reason: string, milestoneId?: string) {
  logger.error('PAYOUT_BLOCKED', { reason, agreementId: agreement.id, milestoneId });
  await hold(agreement.id, 'PAYOUT_FAILED', `Payout blocked: ${reason}`, agreement.recipientId);
}

async function createAndExecutePayout(entityType: 'AGREEMENT' | 'MILESTONE', entityId: string, agreement: any, amount: number, participants: string[], destination: any, flwBaseUrl: string, flwToken: string, businessEnv: string) {
  // v6 · 24h hold on the first payout to a new payout bank (bank check / bank change). Skipped this run; retried next sweep.
  if (agreement.recipientId) {
    const { data: seller } = await client.models.User.get({ id: agreement.recipientId });
    if (seller?.firstPayoutHoldUntil && Date.parse(seller.firstPayoutHoldUntil) > Date.now()) return false;
    if (seller?.accountStatus === 'FROZEN' || seller?.accountStatus === 'CLOSED') { await blockPayout(agreement, `SELLER_${seller.accountStatus}`); return false; }
  }
  const agreementId = agreement.id;
  const all = await listPayouts(client, agreementId);
  const existing = entityType === 'MILESTONE' ? all.filter(p => p.milestoneId === entityId) : all.filter(p => !p.milestoneId);

  if (existing.some(p => p.status === 'PENDING' || p.status === 'SUCCESSFUL')) {
    logger.info(`Payout already processing/complete for ${entityType} ${entityId}`);
    return true;
  }
  const failedCount = existing.filter(p => p.status === 'FAILED').length;
  if (failedCount - (agreement.payoutAttemptsBase ?? 0) >= MAX_ATTEMPTS) {
    await hold(agreementId, 'PAYOUT_FAILED', `${MAX_ATTEMPTS} payout attempts failed: ${existing.at(-1)?.failureReason ?? 'unknown'}`, agreement.recipientId);
    return false;
  }

  // v7 · take any gateway fees Cleer refunded to buyers because this seller was at fault (shared/cancel.ts). Safe on retries.
  // Fee sharing is based on the agreed gross amount, before recovering debts from other transactions.
  const sellerFee = feeShares(amount, agreement.feeBearer).seller;
  const recovery = await applyFeeRecoveries(client, agreement.recipientId, agreementId, amount - sellerFee, `${entityType}:${entityId}`);
  if (recovery.deduct > 0) { logger.info(`Fee recovery ₦${recovery.deduct} from ${agreementId}`, { ids: recovery.ids }); amount = Math.round((amount - recovery.deduct) * 100) / 100; }

  // If the seller agreed to carry some of the gateway fee, it comes out of their payout.
  amount = Math.round((amount - sellerFee) * 100) / 100;

  const reference = generateReference(entityType, entityId, failedCount);
  // The reference doubles as the row id: create fails if it exists, so only one run can send this payment.
  const { data: payout, errors } = await client.models.Payout.create({
    id: reference, agreementId, reference, amount, currency: agreement.currency, status: 'PENDING', participants,
    recipientAccountNumber: destination.accountNumber, recipientBankCode: destination.bankCode,
    ...(entityType === 'MILESTONE' ? { milestoneId: entityId } : {}),
    narration: splitOf(agreement.statusReason) ? `Cleer split settlement ${agreement.shortCode}` : `Cleer ${agreement.shortCode}`,
  });
  if (errors || !payout) { logger.error('Could not claim payout, not sending', { reference, errors }); return false; }

  const headers: Record<string, string> = { Authorization: `Bearer ${flwToken}`, 'Content-Type': 'application/json' };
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
    });
    body = await res.json().catch(() => null);
  } catch (error) {
    // The transfer may have gone through. The PENDING row stops any resend; the webhook or a person settles it.
    logger.error('PAYOUT_AMBIGUOUS', { reference, agreementId, error });
    return false;
  }
  if (!res.ok || body?.status === 'failed') {
    if (!isDefiniteFailure(res.status, body)) {
      logger.error('PAYOUT_AMBIGUOUS', { reference, agreementId, httpStatus: res.status });
      return false;
    }
    const code = body?.error?.code || String(res.status), msg = body?.error?.message || body?.message || 'Payout failed to initiate';
    await client.models.Payout.update({ id: payout.id, status: 'FAILED', failureReason: `[${code}] ${msg}` });
    logger.error(`Transfer rejected for ${entityType} ${entityId}: ${msg}`);
    return false;
  }
  await client.models.Payout.update({ id: payout.id, flutterwaveId: body?.data?.id });
  return true;
}

/** Refund the buyer's share of a SPLIT decision. A fixed row id means only one run can send it. */
async function refundSplitRemainder(agreement: any, refundAmount: number, charge: ProviderCharge, flwToken: string, businessEnv: string) {
  if (agreement.splitRefundDone || refundAmount <= 0) return true;
  const refunds = await listAll<any>((nextToken) => client.models.Refund.list({ filter: { agreementId: { eq: agreement.id } }, nextToken }));
  if (refunds.some(r => r.status === 'PENDING' || r.status === 'SUCCESSFUL')) {
    await client.models.Agreement.update({ id: agreement.id, splitRefundDone: true });
    return true;
  }
  const txs = await listAll<any>((nextToken) => client.models.Transaction.list({ filter: { agreementId: { eq: agreement.id }, status: { eq: 'SUCCESSFUL' } }, nextToken }));
  const tx = txs[0], chargeId = charge.id;
  if (!tx || !chargeId) { await blockPayout(agreement, 'SPLIT_NO_CHARGE'); return false; }
  const { data: claim, errors } = await client.models.Refund.create({ id: `REF-${agreement.id}-SPLIT`, agreementId: agreement.id, transactionId: tx.id, chargeId, amount: refundAmount, currency: agreement.currency,
    reason: `Dispute split (${100 - (splitOf(agreement.statusReason) ?? 0)}% to buyer)`, status: 'PENDING', participants: agreement.participants });
  if (errors || !claim) { logger.error('REFUND_BLOCKED', { reason: 'CLAIM_FAILED', agreementId: agreement.id, errors }); return false; }
  let r: any;
  try {
    r = await createRefund({ chargeId, amount: refundAmount, reason: 'requested_by_customer', accessToken: flwToken, businessEnv });
  } catch (error) {
    logger.error('REFUND_AMBIGUOUS', { agreementId: agreement.id, error });
    await hold(agreement.id, 'PAYOUT_FAILED', 'Split refund outcome unknown: check Flutterwave before retrying', agreement.recipientId);
    return false;
  }
  const st = r.data?.status?.toLowerCase();
  await client.models.Refund.update({ id: claim.id, flutterwaveRefundId: r.data?.id, status: st === 'succeeded' || st === 'completed' ? 'SUCCESSFUL' : 'PENDING' });
  await client.models.Agreement.update({ id: agreement.id, splitRefundDone: true });
  if (agreement.senderId) await createActivityRecord(client, agreement.senderId, 'PAYMENT', 'Partial refund started', `${formatCurrency(refundAmount, agreement.currency)} is on its way back to you.`, agreement.id);
  return true;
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
    // 1. One-time agreements (incl. SPLIT decisions)
    const agreements = await listAll<any>((nextToken) => client.models.Agreement.agreementsByStatus({ status: 'PROCESSING_RELEASE' }, { nextToken }));
    for (const a of agreements) {
      try {
        if (!a.releaseEligibleAt || new Date(a.releaseEligibleAt) > now || a.payoutHold) continue;
        const { data: dest } = await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber, bankCode: a.recipientBankCode });
        if (!dest) { await hold(a.id, 'PAYOUT_FAILED', 'Payout destination missing', a.recipientId); continue; }
        const token = await ensureToken();
        const bankName = await resolveAccountName(dest.accountNumber, dest.bankCode, token, businessEnv);
        const nm = await nameAllowed(a.recipientId, bankName);
        if (!nm.ok) { await hold(a.id, 'NAME_MISMATCH', `Payout account name “${bankName}” doesn’t match the seller (score ${nm.score.toFixed(2)})`, a.recipientId); continue; }
        const pct = splitOf(a.statusReason);
        const sellerAmount = pct ? round2(a.amount * pct / 100) : a.amount;
        const gate = await fundingGate(a, sellerAmount, token, businessEnv);
        if ('blocked' in gate) { await blockPayout(a, gate.blocked); continue; }
        if (pct && !(await refundSplitRemainder(a, round2(a.amount - sellerAmount), gate.charge, token, businessEnv))) continue;
        await createAndExecutePayout('AGREEMENT', a.id, a, sellerAmount, a.participants as string[], dest, flwBaseUrl, token, businessEnv);
      } catch (error) { logger.error(`Agreement ${a.id} failed`, { error }); }
    }

    // 2. Milestones
    const milestones = await listAll<any>((nextToken) => client.models.Milestone.milestonesByStatus({ status: 'PROCESSING_RELEASE' }, { nextToken }));
    for (const m of milestones) {
      try {
        if (!m.releaseEligibleAt || new Date(m.releaseEligibleAt) > now) continue;
        const { data: a } = await m.agreement();
        if (!a || a.payoutHold) continue;
        const { data: dest } = await client.models.PayoutDestination.get({ accountNumber: a.recipientAccountNumber, bankCode: a.recipientBankCode });
        if (!dest) { await hold(a.id, 'PAYOUT_FAILED', 'Payout destination missing', a.recipientId); continue; }
        const token = await ensureToken();
        const bankName = await resolveAccountName(dest.accountNumber, dest.bankCode, token, businessEnv);
        const nm = await nameAllowed(a.recipientId, bankName);
        if (!nm.ok) { await hold(a.id, 'NAME_MISMATCH', `Payout account name “${bankName}” doesn’t match the seller`, a.recipientId); continue; }
        const gate = await fundingGate(a, m.amount, token, businessEnv);
        if ('blocked' in gate) { await blockPayout(a, gate.blocked, m.id); continue; }
        await createAndExecutePayout('MILESTONE', m.id, a, m.amount, m.participants as string[], dest, flwBaseUrl, token, businessEnv);
      } catch (error) { logger.error(`Milestone ${m.id} failed`, { error }); }
    }
  } catch (error) {
    logger.error('CRON Sweeper critical failure', { error });
    return { success: false, reason: 'Critical failure' };
  }
  return { success: true };
};
