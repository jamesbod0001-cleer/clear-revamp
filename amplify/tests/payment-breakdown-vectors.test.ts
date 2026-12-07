import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { feeShares } from '../functions/shared/level-perks';
import { payoutSendCost } from '../functions/shared/rules';

// The app checks its own fee calculation against this same file (packages/cleer_core/test/payment_breakdown_test.dart),
// so a change to the server's fee rule fails here until the figures, and then the app, are updated.
test('the fee figures the app is checked against are what the server charges', () => {
  const vectors = JSON.parse(readFileSync(join(dirname(fileURLToPath(import.meta.url)), '../../packages/cleer_core/test/fixtures/payment_breakdown_vectors.json'), 'utf8'));
  assert.ok(vectors.length > 50);
  for (const v of vectors) assert.deepEqual(feeShares(v.total, v.feeBearer, v.feeWaived), { buyer: v.buyerFee, seller: v.sellerFee }, JSON.stringify(v));
});

// "You receive" in the app must be the transfer the seller gets: the deal less their fee share and the bank transfer charge.
test('the payout figures the app is checked against are what the server sends', () => {
  const saved = process.env.PAYOUT_SEND_COST_NGN;
  delete process.env.PAYOUT_SEND_COST_NGN;
  try {
    const vectors = JSON.parse(readFileSync(join(dirname(fileURLToPath(import.meta.url)), '../../packages/cleer_core/test/fixtures/payment_breakdown_vectors.json'), 'utf8'));
    const kobo = (n: number) => Math.round(n * 100) / 100;
    for (const v of vectors) {
      const before = kobo(v.total - feeShares(v.total, v.feeBearer, v.feeWaived).seller), cost = payoutSendCost(before);
      assert.equal(cost, v.sendCost, JSON.stringify(v));
      assert.equal(Math.max(0, kobo(before - cost)), v.sellerReceives, JSON.stringify(v));
    }
  } finally { if (saved === undefined) delete process.env.PAYOUT_SEND_COST_NGN; else process.env.PAYOUT_SEND_COST_NGN = saved; }
});
