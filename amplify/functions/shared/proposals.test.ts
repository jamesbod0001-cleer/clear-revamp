import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { RULES } from './rules';
import { collectTotal } from './level-perks';
import { countingDeals, feeOfferFor, monthlyFeeBack, nextProposedLevel, proposedLevel, settleFeeOffer, slotId, type ProposalRules } from './proposals';

// The two pricing proposals are built switched off. These prove off changes nothing, and on works as designed
// (Fee-2-Checkout "Free · deal 3 of your first 5"; Back-5-Level "2 more deals to Gold").
// The tests use five free deals and a fee ceiling between the two deal sizes below, whatever the live settings are.
const ON = {
  ...RULES.proposals,
  firstDealsFree: { on: true, deals: 5, maxFeePerDeal: 3_900 },
  levelPerks: { ...RULES.proposals.levelPerks, on: true },
} as ProposalRules;
const OFF = { ...RULES.proposals, firstDealsFree: { ...RULES.proposals.firstDealsFree, on: false } } as ProposalRules;

const setup = () => {
  const db = new FakeDb();
  const deal = (id: string, extra = {}): any => db.seed('Agreement', { id, senderId: 'ada', recipientId: 'seller', amount: 150_000, feeBearer: 'SENDER', status: 'AWAITING_FUNDING', ...extra });
  return { db, client: db.client(), deal };
};

test('the free first deal is on for one deal and level perks are off, the same in the app', async () => {
  assert.equal(RULES.proposals.firstDealsFree.on, true);
  assert.equal(RULES.proposals.firstDealsFree.deals, 1);
  assert.equal(RULES.proposals.levelPerks.on, false);
  const { readFile } = await import('node:fs/promises');
  const dart = await readFile(new URL('../../../packages/cleer_core/lib/config/cleer_rules.dart', import.meta.url), 'utf8');
  assert.match(dart, /firstDealsFreeOn = true/);
  assert.match(dart, /levelPerksOn = false/);
  assert.match(dart, new RegExp(`firstDealsFreeCount = ${RULES.proposals.firstDealsFree.deals};`));
});

test('off: the payment guard only takes an old waiver off, and the buyer pays the fee', async () => {
  const { db, client, deal } = setup();
  const a = deal('d1', { feeWaived: true });
  const after: any = await settleFeeOffer(client, a, OFF);
  assert.equal(after.feeWaived, false);
  assert.equal(collectTotal({ ...after, feeWaived: true }, OFF), 153_900, 'a waiver on an unpaid deal never counts while off');
  assert.equal(db.rows('IdentityClaim').length, 0);
  assert.equal(await feeOfferFor(client, a, OFF), null);
});

test('on: a buyer’s first 5 deals are free, the same deal keeps its slot, and the 6th is charged', async () => {
  const { db, client, deal } = setup();
  for (let i = 1; i <= 6; i++) deal(`d${i}`);
  assert.deepEqual(await feeOfferFor(client, (db.table('Agreement') as any).get('d1')!, ON), { dealNo: 1, of: 5 });
  for (let i = 1; i <= 5; i++) {
    const a: any = await settleFeeOffer(client, (db.table('Agreement') as any).get(`d${i}`)!, ON);
    assert.equal(a.feeWaived, true, `deal ${i} is free`);
    assert.equal(collectTotal(a, ON), 150_000, 'the buyer pays the price alone');
  }
  const again = await settleFeeOffer(client, (db.table('Agreement') as any).get('d3')!, ON);
  assert.equal(again.feeWaived, true);
  assert.equal(db.rows('IdentityClaim').length, 5, 'paying twice for the same deal takes no new slot');
  const sixth: any = await settleFeeOffer(client, (db.table('Agreement') as any).get('d6')!, ON);
  assert.equal(sixth.feeWaived ?? false, false);
  assert.equal(collectTotal(sixth, ON), 153_900);
  assert.equal(await feeOfferFor(client, (db.table('Agreement') as any).get('d6')!, ON), null);
});

test('on: a free slot taken by a deal that was never paid and was cancelled goes to the next deal', async () => {
  const { db, client, deal } = setup();
  for (let i = 1; i <= 5; i++) await settleFeeOffer(client, deal(`d${i}`), ON);
  (db.table('Agreement') as any).get('d2')!.status = 'CANCELLED';
  const next = await settleFeeOffer(client, deal('d7'), ON);
  assert.equal(next.feeWaived, true);
  assert.equal((db.table('IdentityClaim').get(slotId('ada', 2)) as any).userId, 'freedeal:d7');
});

test('on: a deal whose fee is above the cap is charged, and keeps the free deals for later', async () => {
  const { client, deal } = setup();
  const big = await settleFeeOffer(client, deal('big', { amount: 1_000_000 }), ON);
  assert.equal(big.feeWaived ?? false, false);
  assert.deepEqual(await feeOfferFor(client, deal('small'), ON), { dealNo: 1, of: 5 });
});

test('Back-5 levels: deals and Trust Score both count, and the next level says what is left', () => {
  assert.equal(proposedLevel(9, 95, ON), null);
  assert.equal(proposedLevel(10, 50, ON)?.level, 'SILVER');
  assert.equal(proposedLevel(40, 79, ON)?.level, 'SILVER', 'Gold needs Trust 80');
  assert.equal(proposedLevel(40, 82, ON)?.level, 'GOLD');
  assert.equal(proposedLevel(200, 89, ON)?.level, 'GOLD', 'Platinum needs Trust 90');
  assert.deepEqual(nextProposedLevel(38, 82, ON), { level: 'GOLD', dealsLeft: 2, trustNeeded: 80, trustMet: true });
  assert.equal(nextProposedLevel(150, 95, ON), null);
});

test('what counts: finished deals of ₦2,000 or more, no lost dispute, at most 3 a year with one person', () => {
  const d = (id: string, other: string, extra = {}) => ({ id, senderId: 'ada', recipientId: other, amount: 5_000, status: 'RELEASED', createdAt: '2026-03-01T00:00:00Z', ...extra });
  const deals = [
    d('a', 'bimbo'), d('b', 'bimbo'), d('c', 'bimbo'), d('d', 'bimbo'),
    d('e', 'tobi', { amount: 1_500 }), d('f', 'tobi', { status: 'CANCELLED' }), d('g', 'tobi'),
    { ...d('h', 'kemi'), senderId: 'kemi', recipientId: 'ada' }, d('i', 'ngozi'),
  ];
  assert.equal(countingDeals('ada', deals, new Set(['i']), ON), 5, 'bimbo ×3, tobi ×1, kemi ×1 (selling counts too)');
});

test('Silver gets the fee back on one deal a month, only while the proposal is on', () => {
  assert.equal(monthlyFeeBack('SILVER', 900, 0, ON), 900);
  assert.equal(monthlyFeeBack('SILVER', 900, 1, ON), 0);
  assert.equal(monthlyFeeBack(null, 900, 0, ON), 0);
  assert.equal(monthlyFeeBack('SILVER', 900, 0), 0, 'off by default');
});

test('live setting: a buyer’s first deal up to ₦100,000 is free, a bigger one is charged, and the second is charged', async () => {
  const { db, client, deal } = setup();
  const big: any = await settleFeeOffer(client, deal('big', { amount: 150_000 }));
  assert.equal(big.feeWaived ?? false, false, 'above ₦100,000 the fee is charged and the free deal is kept');
  const first: any = await settleFeeOffer(client, deal('first', { amount: 100_000 }));
  assert.equal(first.feeWaived, true);
  assert.equal(collectTotal(first), 100_000);
  const second: any = await settleFeeOffer(client, deal('second', { amount: 100_000 }));
  assert.equal(second.feeWaived ?? false, false);
  assert.equal(collectTotal(second), 102_650);
  assert.equal(db.rows('IdentityClaim').length, 1);
});
