import test from 'node:test';
import assert from 'node:assert/strict';
import { bankNameOutcome, isBusinessName } from './bank-check-outcome';
import { disputeOutcomes } from './dispute-outcomes';
import { cleanDeliveryWhen, deliveryWhenOf } from './delivery-commit';
import { pickupStopped, WRONG_RIDER_NOTE } from './wrong-rider';

test('what the name on a bank-check transfer means', () => {
  assert.equal(bankNameOutcome('Ada', 'Okoro', 'ADA OKORO', true), 'MATCHED');
  assert.equal(bankNameOutcome('Ada', 'Okoro', 'OKORO ADA', true), 'CLOSE_MATCH');
  assert.equal(bankNameOutcome('Ada', 'Okoro', 'ADA BELLO', false), 'SURNAME_CHANGED');
  assert.equal(bankNameOutcome('Ada', 'Okoro', 'CHIDI EZE', false), 'NOT_YOURS');
  // Only a first name, nothing else: not enough to call it a new surname.
  assert.equal(bankNameOutcome('Ada', 'Okoro', 'ADA', false), 'NOT_YOURS');
  // A business account is refused even when it carries their name.
  assert.equal(bankNameOutcome('Ada', 'Okoro', 'ADA OKORO VENTURES', true), 'BUSINESS');
  assert.ok(isBusinessName('Okoro Global Concepts Ltd'));
  assert.ok(!isBusinessName('Ada Chioma Okoro'));
});

test('dispute outcomes count decided disputes only, with the median time to decide', () => {
  const rows = [
    { decision: 'REFUND_BUYER', createdAt: '2026-12-01T00:00:00Z', decidedAt: '2026-12-02T00:00:00Z' },
    { decision: 'REFUND_BUYER', createdAt: '2026-12-01T00:00:00Z', decidedAt: '2026-12-01T10:00:00Z' },
    { decision: 'RELEASE_TO_SELLER', createdAt: '2026-11-01T00:00:00Z', decidedAt: '2026-11-03T00:00:00Z' },
    { decision: 'SPLIT', createdAt: '2026-12-05T00:00:00Z', decidedAt: '2026-12-05T06:00:00Z' },
    { decision: null, createdAt: '2026-12-10T00:00:00Z', decidedAt: null },
  ];
  assert.deepEqual(disputeOutcomes(rows), { opened: 5, decided: 4, buyerPct: 50, sellerPct: 25, splitPct: 25, medianDecisionHours: 17 });
  const month = disputeOutcomes(rows, '2026-12-01T00:00:00Z');
  assert.equal(month.opened, 4);
  assert.equal(month.decided, 3);
  assert.equal(month.sellerPct, 0);
  assert.deepEqual(disputeOutcomes([]), { opened: 0, decided: 0, buyerPct: null, sellerPct: null, splitPct: null, medianDecisionHours: null });
});

test('a delivery time is as soon as possible, or a near Lagos day and a known window', () => {
  const now = Date.parse('2026-12-21T10:00:00Z');
  assert.equal(cleanDeliveryWhen(null, now), null);
  assert.deepEqual(cleanDeliveryWhen({ asap: true }, now), { asap: true });
  assert.deepEqual(cleanDeliveryWhen({ day: '2026-12-22', slot: 'MORNING' }, now), { day: '2026-12-22', slot: 'MORNING' });
  assert.throws(() => cleanDeliveryWhen({ day: '2026-12-30', slot: 'MORNING' }, now));
  assert.throws(() => cleanDeliveryWhen({ day: '2026-12-22', slot: 'MIDNIGHT' }, now));
  assert.deepEqual(deliveryWhenOf({ deliveryQuote: JSON.stringify({ total: 2500, when: { day: '2026-12-22', slot: 'EVENING' } }) }), { day: '2026-12-22', slot: 'EVENING' });
  assert.equal(deliveryWhenOf({ deliveryQuote: '{"total":2500}' }), null);
  assert.equal(deliveryWhenOf({ deliveryQuote: 'not json' }), null);
});

test('a stopped pickup is known from the seller’s note', () => {
  assert.ok(pickupStopped([{ type: 'BOOKED' }, { type: 'ISSUE', note: WRONG_RIDER_NOTE }]));
  assert.ok(!pickupStopped([{ type: 'ISSUE', note: 'Something else' }]));
});
