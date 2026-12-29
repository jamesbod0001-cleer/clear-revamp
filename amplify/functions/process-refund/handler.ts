import { storefrontStockStore } from '../shared/storefront-stock';
import { moneyRecord, moneyUpdate } from '../shared/payment-settlement';
import { reserveOutflow } from '../shared/outflow-reservations';
import { DynamoDBStreamHandler } from 'aws-lambda';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/process-refund';
import type { Schema } from '../../data/resource';
import { Logger } from "@aws-lambda-powertools/logger";
import { getAccessToken, createRefund } from "../shared/flutterwave.client";
import { createActivityRecord } from '../shared/activity.utils';
import { formatCurrency, plainMoney } from '../shared/currency.utils';
import { buyerChargesOf } from '../shared/delivery-charges';
import { refundBreakdown, refundGatewayFee, deliverySpentOf, FEE_POLICY, type CancelReason } from '../shared/rules';
import { cleerCoversDelivery, recordCleerCoveredDelivery } from '../shared/door-outcome';
import { feeBackCredited } from '../shared/promo-use';
import { successfulCharge, sellerOf } from '../shared/cancel';
import { refundCeiling, releasedStageTotal, verifyAgreementFunding, type FundingAgreement } from '../shared/funding-check';
import { createFundingDeps, listPayouts } from '../shared/funding-deps';
import { listAll } from '../shared/list-all';
import { isDefiniteFailure } from '../shared/payout-outcome';

const logger = new Logger({ serviceName: "process-refund" });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

/** Refusals reserveOutflow throws that will not change on a retry, with the reason recorded on the staff case. */
const RESERVATION_REFUSALS: Record<string, string> = {
  OUTFLOW_EXCEEDS_VERIFIED_CHARGE: 'REFUND_EXCEEDS_CHARGE',
  REFUND_STATE_CHANGED: 'REFUND_STATE_CHANGED',
  REFUND_REQUIRES_SPLIT_PAYOUT_REVIEW: 'REFUND_REQUIRES_SPLIT_PAYOUT_REVIEW',
  'Money currency mismatch': 'CURRENCY_MISMATCH',
  'Invalid money amount': 'INVALID_AMOUNT',
  'Invalid money reservation': 'INVALID_RESERVATION',
  'Money index references a missing row': 'MONEY_ROWS_MISSING',
};

/** A paid, cancelled deal whose refund could not start goes to the staff queue, and the buyer is told it is being checked. */
async function refundBlocked(n: any, reason: string, detail: Record<string, unknown> = {}, tellBuyer = true) {
  logger.error('REFUND_BLOCKED', { reason, agreementId: n.id, ...detail });
  const buyer = n.senderId || n.initiatorId;
  const made = await client.models.ExceptionCase.create({ id: `REFUND-BLOCKED-${n.id}-${reason}`, kind: 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN', agreementId: n.id, userId: buyer,
    summary: `Refund not started: ${reason}`,
    suggestedAction: 'This paid agreement was cancelled but no refund was sent. Check the charge and any payouts in Flutterwave, then issue the refund or record why none is due.', createdAt: new Date().toISOString() });
  if (tellBuyer && !made.errors?.length && buyer) await createActivityRecord(client, buyer, 'PAYMENT', 'Refund being checked',
    'Your refund needs a check by our team before it can start. We will update you here.', n.id);
}


/**
 * A stage the buyer released but whose payout had not gone yet when the deal ended. The refund leaves its money out,
 * and the payout run no longer pays stages of a closed deal, so staff must settle it with the seller.
 * A fixed id per stage, so a redelivered stream record opens one case.
 */
async function flagUnpaidReleasedStages(n: any, stages: any[], payouts: any[]) {
  const sent = new Set(payouts.filter(p => p.milestoneId && ['PENDING', 'SUCCESSFUL'].includes(p.status)).map(p => p.milestoneId));
  for (const m of stages.filter(s => s.status === 'PROCESSING_RELEASE' && !sent.has(s.id))) {
    await client.models.ExceptionCase.create({ id: `STAGE-RELEASED-AT-CANCEL-${m.id}`, kind: 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN', agreementId: n.id, userId: n.recipientId,
      summary: `Stage “${m.name}” (${formatCurrency(m.amount, n.currency)}) was released by the buyer but not yet paid when the deal ended. It was left out of the refund.`,
      suggestedAction: 'Pay this stage to the seller, or record why it goes back to the buyer. It is not paid or refunded by itself.', createdAt: new Date().toISOString() })
      .catch((error: unknown) => logger.error('Released stage case not saved', { agreementId: n.id, milestoneId: m.id, error }));
  }
}

/**
 * v7: fee policy + guard.
 *  - "Paid" is decided by a SUCCESSFUL charge, not by the old status (fixes legacy pay-first agreements in
 *    AWAITING_RECIPIENT, which were skipped as "before funding").
 *  - The refund follows Agreement.cancelReason (server-written only) through FEE_POLICY:
 *    every reason → paid − payment fee − courier money already spent. No debt is left on the seller.
 *  - A client that writes CANCELLED/REJECTED on a paid agreement without a server reason is reverted and flagged.
 * v5 full replacement.
 * FIX: refunds were skipped when initiatorRole === 'RECIPIENT' (seller-created request), even though the buyer paid.
 * Now: refund whenever the agreement moves to CANCELLED/REJECTED from a funded state AND a SUCCESSFUL buyer
 * Transaction exists — regardless of who created it. Refund amount = agreement.amount (escrow principal);
 * fees follow your fee policy (see feeBearer) — set REFUND_FEES=true to also return the Cleer fee.
 */
export const handler: DynamoDBStreamHandler = async (event) => {
  const businessEnv = env.AMPLIFY_DATA_BUSINESS_ENV!;
  let flwToken: string | null = null;
  const ensureToken = async () => flwToken ??= await getAccessToken({
    clientId: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!,
    clientSecret: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!,
    businessEnv,
  });

  const batchItemFailures: { itemIdentifier: string }[] = [];
  for (const record of event.Records) {
    try {
      if (record.eventName !== 'INSERT' && record.eventName !== 'MODIFY') continue;
      const n = unmarshall(record.dynamodb?.NewImage as any);
      if (n.transactionId && n.chargeId && n.agreementId) {
        const stock = (client as any).storefrontStock ?? storefrontStockStore();
        await stock.restoreAfterRefund(n);
        continue;
      }
      const o = record.dynamodb?.OldImage ? unmarshall(record.dynamodb.OldImage as any) : null;
      if (!['CANCELLED', 'REJECTED'].includes(n.status) || (n.status === o?.status && (!n.refundRequestedAt || n.refundRequestedAt === o?.refundRequestedAt))) continue;
      const tx: any = await successfulCharge(client, n.id);
      if (!tx) { logger.info(`Agreement ${n.id} ${n.status} with no payment — nothing to refund`); continue; }

      const reason = (n.cancelReason as CancelReason | undefined) ?? legacyReason(o, n);
      if (!reason) {
        // Paid agreement cancelled by a client write (not the cancel flow). Put it back and flag it.
        logger.warn(`Unauthorised ${n.status} on paid agreement ${n.id} by ${n.lastUpdatedBy}. Reverting to ${o?.status}`);
        if (o?.status) await client.models.Agreement.update({ id: n.id, status: o.status, statusReason: o.statusReason ?? null, lastUpdatedBy: 'SYSTEM_REFUND_GUARD' } as any);
        await client.models.ExceptionCase.create({ kind: 'UNAUTHORISED_CANCEL', severity: 'HIGH', status: 'OPEN', agreementId: n.id, userId: n.lastUpdatedBy,
          summary: `App tried to set ${n.status} on a paid agreement outside the cancel flow (from ${o?.status}). Reverted.`,
          suggestedAction: 'Check app version and user. Old app builds must update; repeated attempts → review account', createdAt: new Date().toISOString() });
        continue;
      }

      // Amounts and charge ids come from Flutterwave: the Transaction row is client-written.
      const token = await ensureToken();
      const funding = await verifyAgreementFunding(n as FundingAgreement, createFundingDeps(client, token, businessEnv));
      if (!funding.ok) { await refundBlocked(n, funding.reason, {}, false); throw new Error(`Refund funding could not be verified: ${funding.reason}`); }
      const chargeId = funding.charge.id, charged = funding.charge.amount as number;
      if (!chargeId) { await refundBlocked(n, 'CHARGE_ID_MISSING'); continue; }

      const gatewayFee = refundGatewayFee(tx.gatewayFee, n.amount);
      const b = refundBreakdown({ paid: charged, gatewayFee, reason, feeWaived: n.feeWaived, adminFeeToBuyer: n.adminFeeToBuyer, adminRecover: n.adminRecoverFee, deliverySpent: deliverySpentOf(n as any), buyerCharges: buyerChargesOf(n), creditedBack: await feeBackCredited(client, n as any), deliveryCoveredByCleer: cleerCoversDelivery(n) });
      // This closed deal’s refund rows track what was sent. Keep charges in the calculation
      // on every attempt, including when the provider refuses or never receives a refund.
      const staged = n.disbursementType === 'MILESTONES';
      const payouts = await listPayouts(client, n.id);
      // A stage the buyer released is the seller's money, even while it waits out the pause before its payout.
      const stages = staged ? await listAll<any>((nextToken) => client.models.Milestone.list({ filter: { agreementId: { eq: n.id } }, nextToken })) : [];
      const capacity = refundCeiling(o?.status, charged, payouts, staged, releasedStageTotal(stages, payouts));
      if (staged) await flagUnpaidReleasedStages(n, stages, payouts);
      const ceiling = staged ? Math.max(0, capacity - b.feeKept - b.deliveryKept) : capacity;
      if (ceiling <= 0) { await refundBlocked(n, 'SELLER_ALREADY_PAID', { oldStatus: o?.status }); continue; }

      const existing = await listAll<any>((nextToken) => client.models.Refund.refundsByAgreement({ agreementId: n.id }, { nextToken }));
      const already = existing.filter(r => r.status === 'PENDING' || r.status === 'SUCCESSFUL').reduce((s, r) => s + r.amount, 0);
      const amount = Math.round((Math.min(b.refund, ceiling) - already) * 100) / 100;
      if (amount <= 0) { logger.info(`Refund already covered for ${n.id}`); continue; }

      // No debts: the payment fee and any courier money already spent stay out of this refund (refundBreakdown).
      // Nothing is ever owed by the seller afterwards, so no FeeRecovery row is written here.
      // A fixed id makes create fail if the row exists, so a redelivered stream record can't refund twice.
      const attempt = existing.filter(r => r.status === 'FAILED').length;
      let reserved: Awaited<ReturnType<typeof reserveOutflow>>;
      try {
        reserved = await reserveOutflow(client, 'Refund', { id: `REF-${n.id}-${attempt}`, agreementId: n.id, transactionId: tx.id, chargeId, amount, currency: n.currency,
          reason: `${FEE_POLICY[reason].label} (${n.status})`, status: 'PENDING', participants: n.participants, lastUpdatedBy: 'SYSTEM:REFUND_PROCESSOR',
          cancelReason: reason, paidAmount: charged, feeKept: b.feeKept, feeRefunded: b.feeToBuyer, createdAt: new Date().toISOString() }, charged);
      } catch (error: any) {
        // reserveOutflow throws when the refund is not allowed. A retry gives the same answer, so staff must look at it.
        // Anything else (a write conflict, a database fault) is rethrown so the stream record is tried again.
        const blocked = RESERVATION_REFUSALS[String(error?.message)];
        if (!blocked) throw error;
        await refundBlocked(n, blocked, { amount, charged });
        continue;
      }
      const { data: claim, errors: claimErrors } = reserved;
      if (claimErrors?.includes('ALREADY_RESERVED')) { logger.info(`Refund already claimed for ${n.id}`); continue; }
      if (claimErrors || !claim) { await refundBlocked(n, 'CLAIM_FAILED', { errors: claimErrors }); continue; }

      let initialStatus: 'PENDING' | 'SUCCESSFUL' | 'FAILED' = 'PENDING', refundId: string | undefined;
      try {
        const r = await createRefund({ chargeId, amount, reason: 'requested_by_customer', accessToken: token, businessEnv, idempotencyKey: claim.id });
        const st = r.data?.status?.toLowerCase();
        initialStatus = st === 'succeeded' || st === 'completed' ? 'SUCCESSFUL' : 'PENDING';
        refundId = r.data?.id;
      } catch (e: any) {
        // Only a clear refusal counts as failed. Otherwise the money may have moved, so the PENDING row stops a resend.
        const http = Number(/status (\d{3})/.exec(String(e.message))?.[1] ?? 0);
        const definite = isDefiniteFailure(http, null);
        if (definite) initialStatus = 'FAILED';
        else logger.error('REFUND_AMBIGUOUS', { agreementId: n.id, refund: claim.id });
        await client.models.ExceptionCase.create({ kind: 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN', agreementId: n.id, userId: n.senderId, summary: definite ? `Refund refused by Flutterwave (HTTP ${http})` : 'Refund outcome unknown',
          suggestedAction: definite ? 'Check the charge, then retry the refund' : 'Check Flutterwave for this charge before doing anything: the refund may have gone through', createdAt: new Date().toISOString() });
      }
      const currentRefund = await moneyRecord(client, 'Refund', claim.id);
      if (currentRefund.status === 'PENDING') await moneyUpdate(client, 'Refund', { id: claim.id, ...(refundId ? { flutterwaveRefundId: refundId } : {}), status: initialStatus, lastUpdatedBy: 'SYSTEM:REFUND_PROCESSOR', ...(initialStatus === 'FAILED' ? { failureReason: 'Refused by Flutterwave' } : {}) }, { status: { eq: 'PENDING' } });

      // The delivery Cleer paid on a parcel refused for the seller's fault: written down per seller, never billed to them.
      if (b.deliveryCovered > 0 && initialStatus !== 'FAILED') {
        await recordCleerCoveredDelivery(client, n, sellerOf(n), b.deliveryCovered).catch((error: unknown) => logger.error('Cleer-paid delivery not recorded', { agreementId: n.id, error }));
      }
      const buyer = n.senderId || n.initiatorId;
      if (buyer && initialStatus === 'FAILED') await createActivityRecord(client, buyer, 'PAYMENT', 'Refund delayed',
        'Your refund did not go through at the bank. Our team is checking it now. Your money is safe.', n.id);
      if (buyer && initialStatus !== 'FAILED') await createActivityRecord(client, buyer, 'PAYMENT', initialStatus === 'SUCCESSFUL' ? 'Refund completed' : 'Refund started',
        (initialStatus === 'SUCCESSFUL' ? 'Your refund has been sent back to your account.' : 'Your refund has been submitted to the original payment method. Completion time depends on the payment method and bank; track its status in this agreement.')
          + (b.deliveryCovered > 0 ? ` It includes the ${formatCurrency(b.deliveryCovered, n.currency)} delivery: Cleer paid it, as the parcel was refused for the seller’s fault.` : '')
          + (b.feeKept > 0 ? ` The ${formatCurrency(b.feeKept, n.currency)} payment fee isn’t refundable.` : b.feeToBuyer ? ' This includes the payment fee.' : ''), n.id, formatCurrency(amount, n.currency), n.description);
    } catch (error) {
      logger.error('Refund stream record failed', { error });
      // Retry only this record (reportBatchItemFailures is on): records that succeeded are not replayed.
      // Without a sequence number the whole batch must retry; deterministic claims prevent duplicate provider requests.
      const seq = record.dynamodb?.SequenceNumber;
      if (!seq) throw error instanceof Error ? error : new Error('Refund records require retry');
      batchItemFailures.push({ itemIdentifier: seq });
    }
  }
  return { batchItemFailures };
};

/** Older app builds and pre-v7 server paths didn't set cancelReason. Infer only the safe, unambiguous cases. */
function legacyReason(o: any, n: any): CancelReason | null {
  if (n.statusReason === 'DISPUTE:REFUND_BUYER') return 'DISPUTE_BUYER';
  if (n.statusReason === 'ADMIN_REFUND') return 'ADMIN';
  if (o?.status === 'AWAITING_RECIPIENT' && n.status === 'REJECTED') return 'SELLER_DECLINED';
  if (o?.status === 'AWAITING_RECIPIENT' && n.status === 'CANCELLED' && n.lastUpdatedBy && n.lastUpdatedBy === (n.senderId ?? n.initiatorId)) return 'BUYER_BEFORE_ACCEPT';
  return null;
}
