import { DynamoDBStreamHandler } from 'aws-lambda';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/process-refund';
import type { Schema } from '../../data/resource';
import { Logger } from "@aws-lambda-powertools/logger";
import { getAccessToken, createRefund, listChargesByVirtualAccount } from "../shared/flutterwave.client";
import { createActivityRecord } from '../shared/activity.utils';
import { formatCurrency } from '../shared/currency.utils';
import { refundBreakdown, gatewayFeeFor, FEE_POLICY, type CancelReason } from '../shared/rules';
import { successfulCharge, sellerOf } from '../shared/cancel';

const logger = new Logger({ serviceName: "process-refund" });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();


/**
 * v7: fee policy + guard.
 *  - "Paid" is decided by a SUCCESSFUL charge, not by the old status (fixes legacy pay-first agreements in
 *    AWAITING_RECIPIENT, which were skipped as "before funding").
 *  - The refund follows Agreement.cancelReason (server-written only) through FEE_POLICY:
 *    buyer's choice → paid − gateway fee; seller at fault → paid in full + FeeRecovery on the seller.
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

  for (const record of event.Records) {
    try {
      if (record.eventName !== 'INSERT' && record.eventName !== 'MODIFY') continue;
      const n = unmarshall(record.dynamodb?.NewImage as any);
      const o = record.dynamodb?.OldImage ? unmarshall(record.dynamodb.OldImage as any) : null;
      if (!['CANCELLED', 'REJECTED'].includes(n.status) || n.status === o?.status) continue;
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

      const b = refundBreakdown({ paid: tx.amount, gatewayFee: tx.gatewayFee ?? gatewayFeeFor(n.amount), reason, feeWaived: n.feeWaived, adminFeeToBuyer: n.adminFeeToBuyer, adminRecover: n.adminRecoverFee });
      const { data: existing } = await client.models.Refund.list({ filter: { agreementId: { eq: n.id } } });
      const already = existing.filter(r => r.status === 'PENDING' || r.status === 'SUCCESSFUL').reduce((s, r) => s + r.amount, 0);
      const amount = Math.round((b.refund - already) * 100) / 100;
      if (amount <= 0) { logger.info(`Refund already covered for ${n.id}`); continue; }

      // Seller at fault → Cleer returns the fee now and takes it from the seller's next payout (process-payouts).
      const sellerId = sellerOf(n);
      if (b.recoverFromSeller > 0 && sellerId) {
        const { data: rec } = await client.models.FeeRecovery.list({ filter: { agreementId: { eq: n.id } } });
        if (!rec.length) await client.models.FeeRecovery.create({ sellerId, sellerIds: [sellerId], agreementId: n.id, amount: b.recoverFromSeller, reason, status: 'OPEN', createdAt: new Date().toISOString() });
      }

      const token = await ensureToken();
      let chargeId = tx.flutterwaveId;
      if (chargeId?.startsWith('van_')) {
        const charges = await listChargesByVirtualAccount(chargeId, token, businessEnv).catch(() => []);
        chargeId = (charges.find((c: any) => c.status === 'successful' || c.status === 'succeeded') ?? charges[0])?.id ?? chargeId;
      }
      if (!chargeId) { logger.error(`Transaction ${tx.id} has no charge id`); continue; }

      let initialStatus: 'PENDING' | 'SUCCESSFUL' | 'FAILED' = 'PENDING', refundId: string | undefined, failure: string | undefined;
      try {
        const r = await createRefund({ chargeId, amount, reason: 'requested_by_customer', accessToken: token, businessEnv });
        const st = r.data?.status?.toLowerCase();
        initialStatus = st === 'succeeded' || st === 'completed' ? 'SUCCESSFUL' : 'PENDING';
        refundId = r.data?.id;
      } catch (e: any) {
        initialStatus = 'FAILED'; failure = e.message;
        await client.models.ExceptionCase.create({ kind: 'PAYOUT_FAILED', severity: 'HIGH', status: 'OPEN', agreementId: n.id, userId: n.senderId, summary: `Refund failed: ${e.message}`, suggestedAction: 'Retry from Flutterwave dashboard or issue a manual bank transfer; record it on the transaction', createdAt: new Date().toISOString() });
      }
      await client.models.Refund.create({ agreementId: n.id, transactionId: tx.id, chargeId, flutterwaveRefundId: refundId, amount, currency: n.currency,
        reason: `${FEE_POLICY[reason].label} (${n.status})`, status: initialStatus, failureReason: failure, participants: n.participants,
        cancelReason: reason, paidAmount: tx.amount, feeKept: b.feeKept, feeRefunded: b.feeToBuyer, createdAt: new Date().toISOString() });

      const buyer = n.senderId || n.initiatorId;
      if (buyer && initialStatus !== 'FAILED') await createActivityRecord(client, buyer, 'PAYMENT', initialStatus === 'SUCCESSFUL' ? 'Refund completed' : 'Refund started',
        (initialStatus === 'SUCCESSFUL' ? 'Your refund has been sent back to your account.' : 'Your refund is on its way: within 24h for transfer/USSD/OPay, 3–7 working days for cards.')
          + (b.feeKept > 0 ? ` The ${formatCurrency(b.feeKept, n.currency)} payment fee isn’t refundable.` : b.feeToBuyer ? ' This includes the payment fee.' : ''), n.id, formatCurrency(amount, n.currency), n.description);
    } catch (error) {
      logger.error('Refund stream record failed', { error });
    }
  }
};

/** Older app builds and pre-v7 server paths didn't set cancelReason. Infer only the safe, unambiguous cases. */
function legacyReason(o: any, n: any): CancelReason | null {
  if (n.statusReason === 'DISPUTE:REFUND_BUYER') return 'DISPUTE_BUYER';
  if (n.statusReason === 'ADMIN_REFUND') return 'ADMIN';
  if (o?.status === 'AWAITING_RECIPIENT' && n.status === 'REJECTED') return 'SELLER_DECLINED';
  if (o?.status === 'AWAITING_RECIPIENT' && n.status === 'CANCELLED' && n.lastUpdatedBy && n.lastUpdatedBy === (n.senderId ?? n.initiatorId)) return 'BUYER_BEFORE_ACCEPT';
  return null;
}
