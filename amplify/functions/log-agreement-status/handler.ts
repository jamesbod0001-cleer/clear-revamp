import { formatCurrency } from '../shared/currency.utils';
import { createActivityRecord } from '../shared/activity.utils';
import { cashbackFor, feeShares } from '../shared/level-perks';
import { creditReferralBalance, updateAgreementIf, updateReferralIfStatus } from '../shared/conditional-update';
import { DynamoDBStreamHandler } from 'aws-lambda';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/log-agreement-status';
import type { Schema } from '../../data/resource';
import { logStatusChange, logger } from '../shared/status.utils';
import { computeTrust, computeLevel } from '../shared/trust';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

async function bumpCompleted(userId: string) {
  const { data: u } = await client.models.User.get({ id: userId });
  if (!u) return;
  const next = { ...u, completedCount: (u.completedCount ?? 0) + 1 };
  await client.models.User.update({ id: u.id, completedCount: next.completedCount, trustScore: computeTrust(next), level: computeLevel(next) });
}

/** Referral: first RELEASED agreement ≥ ₦10,000 by the referee pays the referrer ₦1,000 (into referralBalance). */
async function qualifyReferral(userId: string, ag: any) {
  if (ag.amount < 10_000) return;
  const { data: u } = await client.models.User.get({ id: userId });
  if (!u?.referredByCode) return;
  const { data: refs } = await client.models.Referral.referralsByCode({ code: u.referredByCode });
  const r = refs.find(x => x.refereeId === userId && x.status === 'JOINED');
  if (!r) return;
  if (r.referrerId === ag.senderId || r.referrerId === ag.recipientId) { await client.models.Referral.update({ id: r.id, status: 'REJECTED' }); return; } // self-dealing
  // Conditional on JOINED, so a redelivered stream record or a second agreement can't reward twice.
  if (!(await updateReferralIfStatus(client, { id: r.id, status: 'QUALIFIED', qualifyingAgreementId: ag.id, qualifyingAmount: ag.amount }, 'JOINED'))) return;
  if (!(await creditReferralBalance(client, r.referrerId, r.rewardAmount ?? 1000))) { logger.error('REFERRAL_CREDIT_FAILED', { referralId: r.id }); throw new Error('Referral credit failed'); }
  await client.models.Referral.update({ id: r.id, status: 'PAID' });
}

/** Fee cashback for Silver and above, credited to the withdrawable balance. Row id makes it once per person per deal. */
async function payCashback(ag: any) {
  const shares = feeShares(ag.amount, ag.feeBearer);
  for (const [userId, fee] of [[ag.senderId, shares.buyer], [ag.recipientId, shares.seller]] as [string, number][]) {
    if (!userId) continue;
    const { data: u } = await client.models.User.get({ id: userId });
    const amount = cashbackFor(u?.level, fee, ag.feeWaived);
    if (amount <= 0) continue;
    const { errors } = await client.models.CashbackCredit.create({ id: `CB-${ag.id}-${userId}`, userId, agreementId: ag.id, amount, level: u!.level, participants: [userId], createdAt: new Date().toISOString() });
    if (errors?.length) continue; // already paid
    if (!(await creditReferralBalance(client, userId, amount))) { logger.error('REFERRAL_CREDIT_FAILED', { agreementId: ag.id, userId }); continue; }
    await createActivityRecord(client, userId, 'PAYMENT', 'Cashback earned', `${formatCurrency(amount, ag.currency)} fee cashback for your ${String(u!.level).toLowerCase()} level. Withdraw it from Referrals.`, ag.id);
  }
}

/**
 * v5 full replacement. Status history (unchanged) + completedCount / trust / level on RELEASED,
 * trust/level refresh when a dispute is decided against someone (lostDisputes changes are written by admin-action).
 */
export const handler: DynamoDBStreamHandler = async (event) => {
  const batchItemFailures: { itemIdentifier: string }[] = [];
  for (const record of event.Records) {
    try {
      const n = unmarshall(record.dynamodb?.NewImage as any);
      const o = record.dynamodb?.OldImage ? unmarshall(record.dynamodb.OldImage as any) : null;

      if (!o || o.status !== n.status) {
        await logStatusChange(client, n.id, 'AGREEMENT', 'CORE_STATUS', o ? o.status : null, n.status, n.lastUpdatedBy || 'SYSTEM');
      }
      const nd = n.physicalDeliveryContext?.status, od = o?.physicalDeliveryContext?.status;
      if (nd && nd !== od) await logStatusChange(client, n.id, 'AGREEMENT', 'DELIVERY_STATUS', od || null, nd, n.lastUpdatedBy || 'SYSTEM');

      if (n.status === 'RELEASED' && o?.status !== 'RELEASED'
        && await updateAgreementIf(client, { id: n.id, completionCountedAt: new Date().toISOString() }, { completionCountedAt: { attributeExists: false } })) {
        for (const uid of [n.senderId, n.recipientId].filter(Boolean)) { await bumpCompleted(uid); await qualifyReferral(uid, n); }
        await payCashback(n);
        if (n.storefrontListingId) {
          const { data: l } = await client.models.Listing.get({ id: n.storefrontListingId });
          if (l) await client.models.Listing.update({ id: l.id, soldCount: (l.soldCount ?? 0) + 1, ...(l.stock != null ? { stock: Math.max(0, l.stock - 1) } : {}) });
        }
      }
      // Dispute decided → refresh trust for both (lostDisputes may have changed).
      if (o?.status === 'DISPUTED' && n.status !== 'DISPUTED') {
        for (const uid of [n.senderId, n.recipientId].filter(Boolean)) {
          const { data: u } = await client.models.User.get({ id: uid });
          if (u) await client.models.User.update({ id: u.id, trustScore: computeTrust(u), level: computeLevel(u) });
        }
      }
    } catch (error) {
      logger.error('Error processing record', { error, recordId: record.eventID });
      if (record.dynamodb?.SequenceNumber) batchItemFailures.push({ itemIdentifier: record.dynamodb.SequenceNumber });
    }
  }
  return { batchItemFailures };
};
