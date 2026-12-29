import { fetchOutflow } from '../shared/outflow-refresh';
import { fetchV3Charge, V3_PREFIX } from '../shared/flutterwave-v3';
import { Amplify } from 'aws-amplify';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/flutterwave-webhook';
import type { Handler } from 'aws-lambda';
import { Logger } from "@aws-lambda-powertools/logger";
import * as crypto from 'crypto';
import * as flw from '../shared/flutterwave.client';
import * as db from './db.utils';
import { evaluateCharge } from '../shared/funding-check';
import { foreignCardFundingTarget, fundingTarget } from '../shared/level-perks';
import { isChargebackEvent } from '../shared/chargeback';

const safeEqual = (a: string, b: string) => { const x = Buffer.from(a), y = Buffer.from(b); return x.length === y.length && x.length > 0 && crypto.timingSafeEqual(x, y); };

const logger = new Logger({ logLevel: "INFO", serviceName: "flutterwave-webhook" });
let isConfigured = false;

export const handler: Handler = async (event) => {
    if (!isConfigured) {
        const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
        Amplify.configure(resourceConfig, libraryOptions);
        isConfigured = true;
    }

    logger.info("--- WEBHOOK INVOCATION START ---");

    const rawBody = event.isBase64Encoded
        ? Buffer.from(event.body, 'base64').toString()
        : event.body;

    if (typeof rawBody !== 'string' || !rawBody || Buffer.byteLength(rawBody) > 1_000_000) return { statusCode: 400 };

    // Hosted checkout (v3) sends its own hash in verif-hash. Everything else is signed by v4.
    const headers = Object.fromEntries(Object.entries(event.headers ?? {}).map(([k, v]) => [k.toLowerCase(), v]));
    const v3Hash = headers['verif-hash'];
    const isV3Event = !!v3Hash && safeEqual(String(v3Hash), process.env.FLW_V3_WEBHOOK_HASH ?? '');
    const signature = headers['flutterwave-signature'];
    const secretHash = env.FLW_SECRET_HASH;

    if (!isV3Event && (!signature || !secretHash)) {
        logger.error('Missing signature or secret hash');
        return { statusCode: 401 };
    }

    if (!isV3Event) {
        const expectedSignature = crypto.createHmac('sha256', secretHash).update(rawBody).digest('base64');
        if (!safeEqual(String(signature), expectedSignature)) {
            logger.error('Unauthorized. Signature match failed.');
            return { statusCode: 401 };
        }
    }

    try {
        const payload = JSON.parse(rawBody);
        logger.info(`Processing event type: ${payload.event || payload.type}`);

        const eventType = payload.type || payload.event;

        // Inflow (Collections / Charges / Virtual Accounts)
        if (eventType === 'charge.completed') {
            await processCharge(payload.data, isV3Event);
        }
        // Outflow (Payouts / Transfers)
        else if (eventType === 'transfer.disburse') {
            const verified = await fetchOutflow('Payout', payload.data?.id, await providerToken(), env.AMPLIFY_DATA_BUSINESS_ENV!);
            if (verified.reference !== payload.data?.reference) throw new Error('TRANSFER_REFERENCE_MISMATCH');
            await processTransfer(verified);
        }
        // Refunds
        else if (eventType === 'refund.completed' || eventType === 'refund.succeeded' || eventType === 'refund.failed') {
            // Hosted (v3) refunds have no provider lookup we can verify, so their payload is never trusted to set a
            // refund's status. The refund stays as it is for staff to check against the provider; nothing is marked paid.
            if (isV3Event) {
                logger.error('REFUND_WEBHOOK_UNVERIFIED', { eventType, refundId: payload.data?.id });
                return { statusCode: 200, body: 'Refund not applied: unverified hosted refund' };
            }
            const verified = await fetchOutflow('Refund', payload.data?.id, await providerToken(), env.AMPLIFY_DATA_BUSINESS_ENV!);
            await processRefundWebhook(verified, eventType);
        }
        // Chargebacks and card disputes: the buyer's bank is pulling a payment back.
        else if (isChargebackEvent(eventType)) {
            await processChargeback(payload.data, String(eventType), isV3Event);
        }

        return { statusCode: 200, body: 'Webhook received' };
    } catch (error) {
        logger.error('Webhook processing failed', { error });
        return { statusCode: 500 };
    }
};

async function processCharge(data: any, isV3Event: boolean) {
    const reference = data.tx_ref || data.reference;

    // Look up transaction by reference (works for Card, USSD, OPay, and Bank Transfers)
    const transaction = await db.findTransactionByRef(reference);

    if (!transaction || !transaction.id || !transaction.agreementId) {
        logger.info('Transaction invalid, already processed, cancelled, or not found. Skipping.');
        return;
    }

    // 2. Query Flutterwave API to verify charge authenticity and exact amount
    const businessEnv = env.AMPLIFY_DATA_BUSINESS_ENV!;
    const verification = isV3Event
        ? { data: await fetchV3Charge(`${V3_PREFIX}${data.id}`) as any }
        : await flw.verifyCharge(data.id, await flw.getAccessToken({
            clientId: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!,
            clientSecret: businessEnv === 'prod' ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!,
            businessEnv: businessEnv
        }), businessEnv);

    const flwStatus = verification.data?.status?.toLowerCase();

    // 3. Evaluate the verified charge against the Agreement; the Transaction row is client-written
    if (flwStatus === 'succeeded' || flwStatus === 'successful') {
        const agreement = await db.getAgreement(transaction.agreementId);
        const check = agreement
            ? evaluateCharge(verification.data, agreement, transaction.reference, fundingTarget(agreement), foreignCardFundingTarget(agreement))
            : { ok: false as const, reason: 'AGREEMENT_NOT_FOUND' };
        if (!agreement || !check.ok) {
            const reason = check.ok ? 'UNKNOWN' : check.reason;
            logger.error('FUNDING_REJECTED', { reason, transactionId: transaction.id, agreementId: transaction.agreementId });
            // The provider holds the payer's money: raise a refund review instead of silently dropping it.
            if (agreement) await db.flagRejectedCharge(agreement, verification.data, reason);
            return;
        }
        logger.info(`Charge verified successfully. Updating DB for Agreement: ${transaction.agreementId}`);

        // v7: buyer-created agreements are paid only after the seller accepts (acceptedAt) → straight to FUNDED.
        // Legacy pay-first agreements (no acceptedAt) keep the old AWAITING_RECIPIENT step.
        const nextStatus = agreement?.initiatorRole === 'SENDER' && !agreement?.acceptedAt ? 'AWAITING_RECIPIENT' : 'FUNDED';

        // Extract actual app fee from Flutterwave fees breakdown if available
        const feesList: Array<{ type: string; amount: number }> = verification.data.fees || [];
        const appFee = (feesList.find(f => f.type === 'app')?.amount ?? transaction.gatewayFee) ?? undefined;
        const actualChargeId = verification.data?.id || data.id;

        const settled = await db.updatePaymentSuccess(
            transaction.id,
            transaction.agreementId,
            nextStatus,
            agreement?.disbursementType ?? 'ONE_TIME',
            appFee,
            actualChargeId
        );
        // Too much money, or a transfer from someone else's account: the deal is funded, and the problem is shown on it.
        if (!settled.late && !settled.closed) await db.flagFundingIssues(settled.agreement, agreement, verification.data, transaction);
        // A card the buyer asked to keep is saved only here, after Flutterwave verified the payment and it settled.
        if (isV3Event && !settled.closed) await db.saveCardIfAsked(transaction.id, actualChargeId);
        // v7: start the delivery clock (buyer can cancel for non-delivery at deliverBy + 48h).
        // Funding clocks and milestone initialization are part of retryable settlement.

    } else if (flwStatus === 'failed') {
        logger.warn(`Charge verification returned failed. Marking Transaction as FAILED: ${transaction.id}`);
        await db.updateTransactionFailed(transaction.id);
    } else if (flwStatus === 'voided') {
        logger.warn(`Charge voided/expired. Marking Transaction as CANCELLED: ${transaction.id}`);
        await db.updateTransactionCancelled(transaction.id);
    } else {
        logger.error('Charge verification pending', { status: flwStatus, transactionId: transaction.id });
    }
}

async function processTransfer(data: any) {
    if (await db.settleReferralTransfer(data)) return;
    logger.info(`Processing transfer webhook for reference: ${data.reference}`);

    const payout = await db.findPayoutByRef(data.reference);

    if (!payout || !payout.id) {
        logger.info('Payout invalid, already processed, or not found. Skipping.');
        return;
    }

    // A "requested_" id marks a transfer handed to the provider whose id we never got: the reference matched, so it is this one.
    const knownId = payout.flutterwaveId && !String(payout.flutterwaveId).startsWith('requested_') ? payout.flutterwaveId : null;
    if ((knownId && knownId !== data.id) ||
        !Number.isFinite(data.amount) || Math.abs(data.amount - payout.amount) > 0.005 ||
        String(data.destination_currency ?? data.currency ?? '').toUpperCase() !== payout.currency) throw new Error('TRANSFER_DETAILS_MISMATCH');

    if (String(data.status).toUpperCase() === 'SUCCESSFUL') {
        logger.info(`Transfer successful. Finalizing Payout: ${payout.id}`);
        await db.updatePayoutSuccess(
            payout.id,
            payout.agreementId,
            payout.milestoneId
        );
    } else if (String(data.status).toUpperCase() === 'FAILED') {
        logger.error(`Transfer failed by banking partner.`, { reference: data.reference });
        const failureReason = 'Transfer failed at the provider or bank level.';
        await db.updatePayoutFailed(payout.id, failureReason);
    }
}

async function processRefundWebhook(data: any, eventType: string) {
    const refundId = data.id;
    const chargeId = data.charge_id;
    const status = data.status?.toLowerCase();
    logger.info(`Processing refund webhook (event: ${eventType}) for refund ID: ${refundId}, charge ID: ${chargeId}, status: ${status}`);

    const refund = await db.findRefundByFlwIdOrChargeId(refundId != null ? String(refundId) : undefined, chargeId, data.amount_refunded ?? data.amount);

    if (!refund || !refund.id || refund.status === 'SUCCESSFUL') {
        logger.info('Refund invalid, already processed, or not found. Skipping.');
        return;
    }

    if (status === 'succeeded' || status === 'completed' || status === 'successful') {
        logger.info(`Refund successful. Finalizing Refund: ${refund.id}`);
        await db.updateRefundSuccess(refund.id);
    } else if (status === 'failed') {
        logger.error(`Refund failed by Flutterwave.`, { refundId });
        await db.updateRefundFailed(refund.id, 'Refund failed at provider level.');
    }
}

/** Never throws for a chargeback it cannot place: the event is acknowledged and logged for staff to find. */
async function processChargeback(data: any, eventType: string, isV3Event: boolean) {
    const found = await db.findChargebackDeal(data, isV3Event);
    if (!found) {
        logger.error('CHARGEBACK_UNMATCHED', { eventType, id: data?.id ?? null, chargeId: data?.charge_id ?? data?.transaction_id ?? null, reference: data?.tx_ref ?? data?.reference ?? null, amount: data?.amount ?? null });
        return;
    }
    // Hosted (v3) events carry only a shared code, not a signature over the body: the payout is held, nobody is told.
    const outcome = await db.openChargeback(found.transaction, found.agreement, data, !isV3Event);
    if (outcome === 'ALREADY_OPEN') { logger.info('Chargeback already recorded. Skipping.', { agreementId: found.agreement.id }); return; }
    logger.error('CHARGEBACK_OPENED', { eventType, outcome, agreementId: found.agreement.id, transactionId: found.transaction.id, chargeId: found.transaction.flutterwaveId });
}

async function providerToken() {
  const prod = env.AMPLIFY_DATA_BUSINESS_ENV === 'prod';
  return flw.getAccessToken({ clientId: prod ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!, clientSecret: prod ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!, businessEnv: env.AMPLIFY_DATA_BUSINESS_ENV! });
}
