import { sendRatingReminders } from '../shared/completed-deal-followup';
import { tripBackOf } from '../shared/rider-trip-back';
import { isLateBookingSettlement } from '../shared/booking-no-show';
import { storefrontStockStore } from '../shared/storefront-stock';
import { formatCurrency } from '../shared/currency.utils';
import { createActivityRecord } from '../shared/activity.utils';
import { cashbackFor, feeShares } from '../shared/level-perks';
import { updateAgreementIf } from '../shared/conditional-update';
import { cashbackAllowance, partnerDealCounts } from '../shared/reward-limits';
import { awardReferral, awardCashback } from '../shared/referral-money';
import { RULES, itemAmountOf } from '../shared/rules';
import { cashbackBlock, paidInLast30Days, referralBlock, REWARD_RULES } from '../shared/reward-eligibility';
import { listAll } from '../shared/list-all';
import { DynamoDBStreamHandler } from 'aws-lambda';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/log-agreement-status';
import type { Schema } from '../../data/resource';
import { logStatusChange, logger } from '../shared/status.utils';
import { computeTrust, computeLevel, recordTrustMove } from '../shared/trust';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

async function bumpCompleted(userId: string) {
  const { data: u, errors } = await client.models.User.get({ id: userId });
  if (errors?.length) throw new Error('User read failed');
  if (!u) return;
  const next = { ...u, completedCount: (u.completedCount ?? 0) + 1 };
  const before = computeTrust(u), after = computeTrust(next);
  const saved = await client.models.User.update({ id: u.id, completedCount: next.completedCount, trustScore: after, level: computeLevel(next), lastDealAt: new Date().toISOString() });
  if (saved.errors?.length || !saved.data) throw new Error('Completed count could not be saved');
  // The count is saved. A missing trust-history line must not make it look as if the count failed.
  await recordTrustMove(client, userId, before, after, 'Completed an agreement').catch(error => logger.error('Trust history not recorded', { userId, error }));
}

/**
 * The deal is marked as counted before the two people are counted, so a stream retry can never count anyone twice.
 * That also means a retry will not come back for a person whose count failed: try again here, then alert staff.
 */
async function countCompletion(userId: string, agreementId: string) {
  for (let attempt = 1; ; attempt++) {
    try { await bumpCompleted(userId); return; } catch (error) {
      if (attempt < 3) continue;
      logger.error('REFERRAL_CREDIT_FAILED', { step: 'COMPLETED_COUNT', userId, agreementId, error });
      return;
    }
  }
}

/**
 * Referral: first RELEASED agreement with an item worth ≥ ₦10,000 by the referee pays the referrer ₦1,000 (into referralBalance).
 * The delivery fee does not count: account limits leave it out, so counting it let two unverified accounts qualify.
 * Both people must be verified (one NIN/BVN per account) with a confirmed phone, so one person cannot collect many times.
 */
async function qualifyReferral(userId: string, ag: any) {
  if (itemAmountOf(ag) < RULES.referral.minTransaction) return;
  const { data: u } = await client.models.User.get({ id: userId });
  if (!u?.referredByCode) return;
  const refs = await listAll((nextToken) => client.models.Referral.referralsByCode({ code: u.referredByCode! }, { nextToken }));
  const mine = refs.filter(x => x.refereeId === userId);
  // A retry after the referrer was paid must still be able to credit the friend.
  const r = mine.find(x => x.status === 'JOINED') ?? mine.find(x => x.status === 'PAID' && x.qualifyingAgreementId === ag.id);
  if (!r) return;
  // A deal with the referrer does not qualify, but a later genuine deal still can.
  if ([ag.senderId, ag.recipientId].includes(r.referrerId)) return;
  if (r.status === 'JOINED') {
    const { data: referrer } = await client.models.User.get({ id: r.referrerId });
    // The friend's deal must be with a separate, verified person (not one of the gamer's own accounts).
    const partnerId = ag.senderId === userId ? ag.recipientId : ag.senderId;
    const { data: partner } = partnerId ? await client.models.User.get({ id: partnerId }) : { data: null };
    // Not yet verified: the referral stays open and pays on a later qualifying deal.
    const blocked = referralBlock(u, referrer, Date.now(), partner ?? null);
    if (blocked) { logger.info('REFERRAL_NOT_PAID', { referralId: r.id, agreementId: ag.id, reason: blocked }); return; }
    const recent = await listAll((nextToken) => client.models.Referral.referralsByReferrer({ referrerId: r.referrerId }, { nextToken }));
    if (paidInLast30Days(recent) >= REWARD_RULES.referralRewardsPer30Days) {
      await client.models.ExceptionCase.create({ id: `REFCAP-${r.id}`, kind: 'DUPLICATE_ACCOUNT', severity: 'MEDIUM', status: 'OPEN', userId: r.referrerId,
        createdAt: new Date().toISOString(), summary: `Referral reward held: this person has had ${REWARD_RULES.referralRewardsPer30Days} paid referrals in 30 days`,
        suggestedAction: 'Check whether the invited accounts are different real people before paying this referral by hand.' } as any).catch(() => undefined);
      return;
    }
    await awardReferral(client, r, ag);
  }
  // The invited friend gets their welcome bonus on the same qualifying deal, once per account.
  const bonus = RULES.referral.friendDiscount;
  const credited = await awardCashback(client, { id: `FB-${userId}`, userId, agreementId: ag.id, amount: bonus, level: 'FRIEND', participants: [userId], createdAt: new Date().toISOString() });
  if (credited) await createActivityRecord(client, userId, 'PAYMENT', 'Welcome bonus earned', `${formatCurrency(bonus, ag.currency)} for joining with a friend's code. Withdraw it from Referrals.`, ag.id);
}

/**
 * Fee cashback for Silver and above, credited to the withdrawable balance. Row id makes it once per person per deal.
 * Only on a deal that counted toward levels (so not the 4th+ deal with the same person this year), only for a verified
 * person trading with someone on another phone, and within the 30-day allowance.
 */
async function payCashback(ag: any) {
  const shares = feeShares(ag.amount, ag.feeBearer, ag.feeWaived);
  const people = [[ag.senderId, shares.buyer, ag.recipientId], [ag.recipientId, shares.seller, ag.senderId]] as [string, number, string][];
  for (const [userId, fee, partnerId] of people) {
    if (!userId) continue;
    const { data: u } = await client.models.User.get({ id: userId });
    const full = cashbackFor(u?.level, fee, ag.feeWaived);
    if (full <= 0) continue;
    const { data: partner } = partnerId ? await client.models.User.get({ id: partnerId }) : { data: null };
    const blocked = cashbackBlock(u, partner ?? null);
    if (blocked) { logger.info('CASHBACK_NOT_PAID', { agreementId: ag.id, userId, reason: blocked }); continue; }
    const amount = await cashbackAllowance(userId, full);
    if (amount <= 0) { logger.info('CASHBACK_NOT_PAID', { agreementId: ag.id, userId, reason: 'MONTHLY_LIMIT' }); continue; }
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

      // One history row per stream event, however many times the event is retried.
      const historyId = (kind: string) => record.eventID ? `SH-${n.id}-${record.eventID}-${kind}` : undefined;
      if (!o || o.status !== n.status) {
        await logStatusChange(client, n.id, 'AGREEMENT', 'CORE_STATUS', o ? o.status : null, n.status, n.lastUpdatedBy || 'SYSTEM', n.participants ?? [], historyId('CORE'));
      }
      const nd = n.physicalDeliveryContext?.status, od = o?.physicalDeliveryContext?.status;
      if (nd && nd !== od) await logStatusChange(client, n.id, 'AGREEMENT', 'DELIVERY_STATUS', od || null, nd, n.lastUpdatedBy || 'SYSTEM', n.participants ?? [], historyId('DELIVERY'));

      // A late booking cancellation or a parcel sent back (trip-back settlement) is not a completed sale.
      const isDeal = !n.serviceKind && !isLateBookingSettlement(n) && tripBackOf(n.statusReason) == null;
      if (isDeal && n.status === 'RELEASED' && o?.status !== 'RELEASED' && n.storefrontListingId) {
        await storefrontStockStore().countSale(n as { id: string; storefrontListingId: string; storefrontQuantity?: number });
      }
      // Whether this deal counted toward levels; cashback follows it. Decided once, on the first run that marks the deal.
      let counted = false;
      if (isDeal && n.status === 'RELEASED' && o?.status !== 'RELEASED'
        && await updateAgreementIf(client, { id: n.id, completionCountedAt: new Date().toISOString() }, { completionCountedAt: { attributeExists: false } })) {
        // Tiny deals don't raise a level, and only the first few deals with the same person each year count:
        // otherwise two accounts could trade back and forth to reach Gold and its faster release.
        counted = itemAmountOf(n as any) >= REWARD_RULES.levelCountMinItem && await partnerDealCounts(n.senderId, n.recipientId);
        if (counted) for (const uid of [n.senderId, n.recipientId].filter(Boolean)) await countCompletion(uid, n.id);
        else logger.info('LEVEL_NOT_COUNTED', { agreementId: n.id, reason: itemAmountOf(n as any) < REWARD_RULES.levelCountMinItem ? 'SMALL_DEAL' : 'SAME_PARTNER_LIMIT' });
      }
      if (isDeal && n.status === 'RELEASED' && o?.status !== 'RELEASED') {
        try {
          for (const uid of [n.senderId, n.recipientId].filter(Boolean)) await qualifyReferral(uid, n);
          if (counted) await payCashback(n);
        } catch (error) {
          // Credits are safe to repeat, so the record is retried; staff are alerted in case every retry fails.
          logger.error('REFERRAL_CREDIT_FAILED', { step: 'REFERRAL_OR_CASHBACK', agreementId: n.id, error });
          throw error;
        }
        // Ask both people to rate each other. A failed reminder never blocks the deal's other steps.
        await sendRatingReminders(client, n).catch(error => logger.warn('RATING_REMINDER_FAILED', { agreementId: n.id, error }));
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
