import test from 'node:test';
import assert from 'node:assert/strict';
import { RULES } from './rules';
import { depositCancelOutcome, depositOf, eventCancelOutcome, eventPlan, maxStartDays, orderTermsAtCreate, splitByPercents } from './order-terms';

const deal = { amount: 45_000, disbursementType: 'MILESTONES', initiatorRole: 'RECIPIENT' };
const stages = [
  { name: 'Deposit', amount: 22_500, expectedReleaseDate: '2026-12-17' },
  { name: 'Balance', amount: 22_500, expectedReleaseDate: '2026-12-19' },
];
const deposit = { kind: 'DEPOSIT', order: 'cake', percent: 50, startDate: '2026-12-17', collectionDate: '2026-12-19', collectionTime: '10:00' };

test('a deposit and its balance split the price in whole naira', () => {
  assert.equal(depositOf(45_000, 50), 22_500);
  assert.deepEqual(splitByPercents(25_000, RULES.orders.tailorStagePercents), [10_000, 8_000, 7_000]);
  const parts = splitByPercents(99_999, [33, 33, 34]);
  assert.equal(parts.reduce((a, b) => a + b, 0), 99_999);
});

test('cancelling a deposit order: all back before the start day, the deposit is the seller’s from it', () => {
  const t = { price: 45_000, deposit: 22_500, startDate: '2026-12-17' };
  assert.deepEqual(depositCancelOutcome(t, '2026-12-16', 22_500), { backToBuyer: 22_500, sellerKeeps: 0, notOwed: 22_500, started: false });
  assert.deepEqual(depositCancelOutcome(t, '2026-12-17', 22_500), { backToBuyer: 0, sellerKeeps: 22_500, notOwed: 22_500, started: true });
  assert.equal(depositCancelOutcome(t, '2026-12-18', 45_000).backToBuyer, 22_500);
});

test('an event is paid in three dated parts with tiered cancellation', () => {
  const plan = eventPlan(850_000, '2026-12-26', '2026-12-06');
  assert.deepEqual(plan.parts.map(p => p.amount), [170_000, 425_000, 255_000]);
  assert.deepEqual(plan.parts.map(p => p.due), ['2026-12-06', '2026-12-22', '2026-12-24']);
  assert.deepEqual(plan.parts.map(p => p.release), ['2026-12-13', '2026-12-23', null]);
  assert.equal(eventCancelOutcome(850_000, '2026-12-26', '2026-12-06', '2026-12-10', 170_000).sellerKeeps, plan.earlyCancelKeep);
  assert.equal(eventCancelOutcome(850_000, '2026-12-26', '2026-12-06', '2026-12-15', 170_000).sellerKeeps, 170_000);
  assert.equal(eventCancelOutcome(850_000, '2026-12-26', '2026-12-06', '2026-12-22', 850_000).backToBuyer, 255_000);
});

test('an Excellent trust score may start a deposit order earlier', () => {
  assert.equal(maxStartDays(10), RULES.orders.depositStartDaysMax);
  assert.equal(maxStartDays(RULES.orders.depositEarlyStartTrustMin), RULES.orders.depositStartDaysMaxExcellent);
});

test('deposit terms are kept only when they match the deal’s own stages', () => {
  const ok = orderTermsAtCreate(deposit, deal, stages, '2026-12-08');
  assert.ok('orderTerms' in ok);
  assert.deepEqual(JSON.parse((ok as any).orderTerms), { ...deposit, deposit: 22_500 });
  assert.deepEqual(orderTermsAtCreate(undefined, deal, stages, '2026-12-08'), {});
  // A buyer's offer, or a one-off payment, can't carry them.
  assert.deepEqual(orderTermsAtCreate(deposit, { ...deal, initiatorRole: 'SENDER' }, stages, '2026-12-08'), { refusal: 'INVALID_ORDER_TERMS' });
  assert.deepEqual(orderTermsAtCreate(deposit, { ...deal, disbursementType: 'ONE_TIME' }, stages, '2026-12-08'), { refusal: 'INVALID_ORDER_TERMS' });
  assert.deepEqual(orderTermsAtCreate({ ...deposit, percent: 95 }, deal, stages, '2026-12-08'), { refusal: 'INVALID_DEPOSIT' });
  assert.deepEqual(orderTermsAtCreate(deposit, deal, [{ ...stages[0], amount: 20_000 }, stages[1]], '2026-12-08'), { refusal: 'INVALID_DEPOSIT' });
  assert.deepEqual(orderTermsAtCreate(deposit, deal, stages, '2026-12-17'), { refusal: 'INVALID_DEPOSIT_DATES' });
  const early = { ...deposit, startDate: '2026-12-12' };
  const earlyStages = [{ ...stages[0], expectedReleaseDate: '2026-12-12' }, stages[1]];
  assert.deepEqual(orderTermsAtCreate(early, deal, earlyStages, '2026-12-08'), { refusal: 'INVALID_DEPOSIT_DATES' });
  assert.ok('orderTerms' in orderTermsAtCreate(early, deal, earlyStages, '2026-12-08', RULES.orders.depositEarlyStartTrustMin));
  assert.deepEqual(orderTermsAtCreate({ ...deposit, order: 'car' }, deal, stages, '2026-12-08'), { refusal: 'INVALID_ORDER_TERMS' });
});

test('staged terms carry each stage’s trigger and the job’s details, cleaned', () => {
  const quote = { amount: 300_000, disbursementType: 'MILESTONES', initiatorRole: 'RECIPIENT' };
  const three = [
    { name: 'Materials', amount: 140_000, expectedReleaseDate: '2026-12-10' },
    { name: 'Walls', amount: 100_000, expectedReleaseDate: '2026-12-15' },
    { name: 'Final', amount: 60_000, expectedReleaseDate: '2026-12-20' },
  ];
  const r = orderTermsAtCreate({ kind: 'STAGED', stages: [{ trigger: 'START' }, { trigger: 'APPROVE' }, { trigger: 'APPROVE' }],
    materials: 140_000, labour: 160_000, measurements: { Bust: '36', Waist: ' 30 ', '': 'x' }, readyDate: '2026-12-19', style: '  Mermaid gown ' }, quote, three, '2026-12-08');
  assert.deepEqual(JSON.parse((r as any).orderTerms), { kind: 'STAGED', stages: [{ trigger: 'START' }, { trigger: 'APPROVE' }, { trigger: 'APPROVE' }],
    materials: 140_000, labour: 160_000, measurements: { Bust: '36', Waist: '30' }, style: 'Mermaid gown', readyDate: '2026-12-19' });
  assert.deepEqual(orderTermsAtCreate({ kind: 'STAGED', stages: [{ trigger: 'SOON' }, {}, {}] }, quote, three, '2026-12-08'), { refusal: 'INVALID_ORDER_TERMS' });
  assert.deepEqual(orderTermsAtCreate({ kind: 'STAGED', stages: [{ trigger: 'START' }] }, quote, three, '2026-12-08'), { refusal: 'INVALID_ORDER_TERMS' });
  assert.deepEqual(orderTermsAtCreate({ kind: 'STAGED', stages: three.map(() => ({ trigger: 'DATE' })), materials: 1, labour: 1 }, quote, three, '2026-12-08'), { refusal: 'INVALID_ORDER_TERMS' });
  assert.deepEqual(orderTermsAtCreate({ kind: 'STAGED', stages: three.map(() => ({ trigger: 'DATE' })), readyDate: '2026-12-01' }, quote, three, '2026-12-08'), { refusal: 'INVALID_ORDER_TERMS' });
  assert.deepEqual(orderTermsAtCreate({ kind: 'OTHER' }, quote, three, '2026-12-08'), { refusal: 'INVALID_ORDER_TERMS' });
});
