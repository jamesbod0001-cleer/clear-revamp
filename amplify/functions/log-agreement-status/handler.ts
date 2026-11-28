import { isLateBookingSettlement } from '../shared/booking-no-show';
import { storefrontStockStore } from '../shared/storefront-stock';
import { formatCurrency } from '../shared/currency.utils';
import { createActivityRecord } from '../shared/activity.utils';
import { cashbackFor, feeShares } from '../shared/level-perks';
import { updateAgreementIf } from '../shared/conditional-update';
import { awardReferral, awardCashback } from '../shared/referral-money';
import { RULES } from '../shared/rules';
import { listAll } from '../shared/list-all';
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
  await client.models.User.update({ id: u.id, completedCount: next.completedCount, trustScore: computeTrust(next), level: computeLevel(next), lastDealAt: new Date().toISOString() });
}

/** Referral: first RELEASED agreement ≥ ₦10,000 by the referee pays the referrer ₦1,000 (into referralBalance). */
async function qualifyReferral(userId: string, ag: any) {
  if (ag.amount < 10_000) return;
  const { data: u } = await client.models.User.get({ id: userId });
  if (!u?.referredByCode) return;
  const refs = await listAll((nextToken) => client.models.Referral.referralsByCode({ code: u.referredByCode! }, { nextToken }));
  const mine = refs.filter(x => x.refereeId === userId);
  // A retry after the referrer was paid must still be able to credit the friend.
  const r = mine.find(x => x.status === 'JOINED') ?? mine.find(x => x.status === 'PAID' && x.qualifyingAgreementId === ag.id);
  if (!r) return;
  // A deal with the referrer does not qualify, but a later genuine deal still can.
  if ([ag.senderId, ag.recipientId].includes(r.referrerId)) return;
  if (r.status === 'JOINED') await awardReferral(client, r, ag);
  // The invited friend gets their welcome bonus on the same qualifying deal, once per account.
  const bonus = RULES.referral.friendDiscount;
  const credited = await awardCashback(client, { id: `FB-${userId}`, userId, agreementId: ag.id, amount: bonus, level: 'FRIEND', participants: [userId], createdAt: new Date().toISOString() });
  if (credited) await createActivityRecord(client, userId, 'PAYMENT', 'Welcome bonus earned', `${formatCurrency(bonus, ag.currency)} for joining with a friend's code. Withdraw it from Referrals.`, ag.id);
}

/** Fee cashback for Silver and above, credited to the withdrawable balance. Row id makes it once per person per deal. */
async function payCashback(ag: any) {
  const shares = feeShares(ag.amount, ag.feeBearer, ag.feeWaived);
  for (const [userId, fee] of [[ag.senderId, shares.buyer], [ag.recipientId, shares.seller]] as [string, number][]) {
    if (!userId) continue;
    const { data: u } = await client.models.User.get({ id: userId });
    const amount = cashbackFor(u?.level, fee, ag.feeWaived);
    if (amount <= 0) continue;
    const credited = await awardCashback(client, { id: `CB-${ag.id}-${userId}`, userId, agreementId: ag.id, amount, level: u!.level, participants: [userId], createdAt: new Date().toISOString() });
    if (!credited) continue;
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
        await logStatusChange(client, n.id, 'AGREEMENT', 'CORE_STATUS', o ? o.status : null, n.status, n.lastUpdatedBy || 'SYSTEM', n.participants ?? []);
      }
      const nd = n.physicalDeliveryContext?.status, od = o?.physicalDeliveryContext?.status;
      if (nd && nd !== od) await logStatusChange(client, n.id, 'AGREEMENT', 'DELIVERY_STATUS', od || null, nd, n.lastUpdatedBy || 'SYSTEM', n.participants ?? []);

      const isDeal = n.serviceKind !== 'RIDER_DELIVERY' && !isLateBookingSettlement(n);
      if (isDeal && n.status === 'RELEASED' && o?.status !== 'RELEASED' && n.storefrontListingId) {
        await storefrontStockStore().countSale(n as { id: string; storefrontListingId: string; storefrontQuantity?: number });
      }
      if (isDeal && n.status === 'RELEASED' && o?.status !== 'RELEASED'
        && await updateAgreementIf(client, { id: n.id, completionCountedAt: new Date().toISOString() }, { completionCountedAt: { attributeExists: false } })) {
        for (const uid of [n.senderId, n.recipientId].filter(Boolean)) await bumpCompleted(uid);
      }
      if (isDeal && n.status === 'RELEASED' && o?.status !== 'RELEASED') {
        for (const uid of [n.senderId, n.recipientId].filter(Boolean)) await qualifyReferral(uid, n);
        await payCashback(n);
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
