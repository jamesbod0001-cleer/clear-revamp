import test from 'node:test';
import assert from 'node:assert/strict';
import { activityPushRoute, agreementActivityId, confirmReceiptText, deliveryNoticeAlreadySent, milestoneReleaseNotices, paidByMilestones, releaseNotices, sellerNeedsAgreementReleaseNotice } from './agreement-activity';
import { createActivityRecord } from './activity.utils';

const now = Date.parse('2026-12-02T10:00:00.000Z');
const at = (ms: number) => new Date(now + ms).toISOString();
const H = 3_600_000;

test('a retried stream record writes each activity once', async () => {
  const rows = new Map<string, any>();
  const client = { models: { Activity: { create: async (input: any) => {
    if (rows.has(input.id)) return { errors: [{ errorType: 'DynamoDB:ConditionalCheckFailedException' }] };
    rows.set(input.id, input);
    return { data: input };
  } } } };
  const run = async () => {
    for (const [user, heading] of [['buyer', 'Funds Secured'], ['seller', 'Check your payment in Cleer']]) {
      await createActivityRecord(client, user, 'PAYMENT', heading, 'text', 'deal', undefined, undefined, agreementActivityId('event-1', user, 'PAYMENT', heading));
    }
  };
  await run();
  await run();
  assert.equal(rows.size, 2);
  assert.notEqual(agreementActivityId('event-1', 'buyer', 'PAYMENT', 'Funds Secured'), agreementActivityId('event-2', 'buyer', 'PAYMENT', 'Funds Secured'));
  assert.notEqual(agreementActivityId('event-1', 'seller', 'PAYMENT', 'Funds Released', 'Design'), agreementActivityId('event-1', 'seller', 'PAYMENT', 'Funds Released', 'Build'));
  assert.equal(agreementActivityId(undefined, 'buyer', 'PAYMENT', 'Funds Secured'), undefined);
});

test('the delivery message never states a fixed window and is not repeated after startInspection', () => {
  assert.doesNotMatch(confirmReceiptText, /\d+\s*(h|hour)/i);
  const before = { status: 'FUNDED' };
  assert.equal(deliveryNoticeAlreadySent({ status: 'READY_FOR_RELEASE', inspectionWindowSec: 86_400, releaseEligibleAt: at(24 * H) }, before), true);
  assert.equal(deliveryNoticeAlreadySent({ status: 'READY_FOR_RELEASE' }, before), false);
  // A withdrawn dispute returns the deal to READY_FOR_RELEASE without a new delivery message.
  assert.equal(deliveryNoticeAlreadySent({ status: 'READY_FOR_RELEASE', inspectionWindowSec: 86_400, releaseEligibleAt: at(30 * H) },
    { status: 'DISPUTED', inspectionWindowSec: 86_400, releaseEligibleAt: at(24 * H) }), false);
});

test('release messages follow the stored release time and who released', () => {
  const deal = { senderId: 'buyer', recipientId: 'seller', category: 'physical_goods' };
  const byBuyer = releaseNotices({ ...deal, lastUpdatedBy: 'buyer', releaseEligibleAt: at(2 * H - 4000) }, { status: 'READY_FOR_RELEASE' }, now)!;
  assert.equal(byBuyer.buyer.text, 'You confirmed receipt of the item. Funds will be released in about 2 hours.');
  assert.equal(byBuyer.seller.text, 'The buyer confirmed receipt! Funds will be released to your payout destination in about 2 hours.');

  const auto = releaseNotices({ ...deal, lastUpdatedBy: 'AUTO_RELEASE', releaseEligibleAt: at(0), inspectionWindowSec: 86_400 }, { inspectionWindowSec: 86_400 }, now)!;
  assert.doesNotMatch(auto.buyer.text + auto.seller.text, /hour|confirmed/);
  assert.match(auto.seller.text, /being released to you/);

  const service = releaseNotices({ ...deal, category: 'services', lastUpdatedBy: 'buyer', releaseEligibleAt: at(2 * H) }, null, now)!;
  assert.equal(service.seller.heading, 'Payment Approved');

  // Meetup handover: startInspection already told both sides the money went straight away.
  assert.equal(releaseNotices({ ...deal, lastUpdatedBy: 'buyer', releaseEligibleAt: at(0), inspectionWindowSec: 0 }, { status: 'FUNDED' }, now), null);
});

test('milestone release messages: buyer approval has the cool-off, auto-release is not repeated', () => {
  const deal = { senderId: 'buyer', recipientId: 'seller' };
  assert.match(milestoneReleaseNotices({ ...deal, lastUpdatedBy: 'buyer' }, 'Design')!.buyer.text, /^You approved payment for Design\. Funds will be released in about 2 hours\.$/);
  // Released soon after a password reset: the message gives the real wait, not the usual two hours.
  const t0 = Date.parse('2026-12-08T10:00:00Z');
  assert.match(milestoneReleaseNotices({ ...deal, lastUpdatedBy: 'buyer', releaseEligibleAt: new Date(t0 + 23 * 3_600_000).toISOString() }, 'Design', t0)!.seller.text, /Funds will be released in about 23 hours\.$/);
  assert.match(milestoneReleaseNotices({ ...deal, lastUpdatedBy: 'buyer', releaseEligibleAt: new Date(t0 + 2 * 3_600_000).toISOString() }, 'Design', t0)!.seller.text, /about 2 hours\.$/);
  assert.equal(milestoneReleaseNotices({ ...deal, lastUpdatedBy: 'AUTO_RELEASE' }, 'Design'), null);
  assert.doesNotMatch(milestoneReleaseNotices({ ...deal, lastUpdatedBy: 'admin-1' }, 'Design')!.seller.text, /hour|approved/);
});

test('the seller is not told twice about the final milestone', () => {
  assert.equal(paidByMilestones({ disbursementType: 'MILESTONES' }), true);
  assert.equal(paidByMilestones({ disbursementType: 'ONE_TIME', activeMilestoneId: 'm3' }), true);
  assert.equal(paidByMilestones({ disbursementType: 'ONE_TIME' }), false);
});

test('a milestone deal released as a whole still tells the seller the money was released', () => {
  const milestoneDeal = { disbursementType: 'MILESTONES', activeMilestoneId: 'm2', status: 'RELEASED' };
  // Last milestone paid: the agreement goes straight from IN_PROGRESS to RELEASED and the milestone message covers it.
  assert.equal(sellerNeedsAgreementReleaseNotice(milestoneDeal, { ...milestoneDeal, status: 'IN_PROGRESS' }), false);
  // Dispute decided for the seller, or the buyer accepted the claim: one agreement-level payout, no milestone message.
  assert.equal(sellerNeedsAgreementReleaseNotice(milestoneDeal, { ...milestoneDeal, status: 'PROCESSING_RELEASE' }), true);
  assert.equal(sellerNeedsAgreementReleaseNotice({ disbursementType: 'ONE_TIME', status: 'RELEASED' }, { status: 'PROCESSING_RELEASE' }), true);
});

test('a push only opens an agreement when the activity points at one', () => {
  const agreement = '3f0c2b9e-52a1-4a67-9d0e-2f6b8f1c7a11';
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', entityId: agreement }), `/agreements/details/${agreement}`);
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001' }), '/home/activity/a1');
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', entityId: null }), '/home/activity/a1');
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', entityId: 'user-000001' }), '/home/activity/a1');
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', entityId: 'storefront:ada-shoes' }), '/s/ada-shoes');
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', entityId: 'retainer:adashoes/monthly-care' }), '/p/adashoes/monthly-care');
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', entityId: 'something:else' }), '/home/activity/a1');
  // Each alert opens the screen where it is acted on.
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', entityId: agreement, type: 'DELIVERY' }), `/agreements/details/${agreement}/delivery`);
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', entityId: agreement, type: 'DISPUTE' }), `/agreements/details/${agreement}/dispute`);
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', entityId: 'trust:score' }), '/profile/trust_score');
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', heading: 'That account isn’t in your name' }), '/profile/payout_destination');
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', heading: 'NIN check not approved' }), '/profile/verify_id');
  assert.equal(activityPushRoute({ id: 'a1', userId: 'user-000001', heading: 'We couldn’t verify your ID' }), '/profile/verify_id');
});

test('an automatic release tells the buyer they can still report a problem, and the seller when they are paid', () => {
  const deal = { senderId: 'buyer', recipientId: 'seller', category: 'services' };
  const n = Date.now();
  const auto = releaseNotices({ ...deal, lastUpdatedBy: 'AUTO_RELEASE', releaseEligibleAt: new Date(n + 2 * 3_600_000).toISOString() }, { status: 'READY_FOR_RELEASE' }, n)!;
  assert.equal(auto.buyer.text, 'Your check time ended, so the payment is being released to the seller. You can still report a problem for about 2 hours.');
  assert.match(auto.seller.text, /in about 2 hours, once their time to report a problem has passed/);
  // A delivered item: auto-release writes both messages itself, with the reason.
  assert.equal(releaseNotices({ ...deal, activeShipmentId: 'sh1', lastUpdatedBy: 'AUTO_RELEASE', releaseEligibleAt: new Date(n + 2 * 3_600_000).toISOString() }, null, n), null);
});
