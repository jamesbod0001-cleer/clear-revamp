import test from 'node:test';
import assert from 'node:assert/strict';
import { toKobo, fromKobo, isWholeKobo } from '../functions/shared/money';
import { ledgerMismatch } from '../functions/shared/ledger';

test('naira converts to whole kobo without float drift', () => {
  assert.equal(toKobo(0.1 + 0.2), 30);
  assert.equal(toKobo(1234.56), 123456);
  assert.equal(fromKobo(123456), 1234.56);
  assert.ok(isWholeKobo(10.25) && isWholeKobo(0.1 + 0.2) && !isWholeKobo(1.005) && !isWholeKobo(NaN));
});

test('reconciliation compares whole kobo: exact equality passes, one kobo over fails', () => {
  const row = (amount: number, status = 'SUCCESSFUL') => ({ amount, status });
  assert.equal(ledgerMismatch(100, [row(0.1 + 0.2 + 99.7)], []), null);
  assert.equal(ledgerMismatch(100.0, [row(60), row(40)], []), null);
  assert.match(ledgerMismatch(100, [row(100.01)], [])!, /exceeds charge/);
  assert.match(ledgerMismatch(null, [row(5)], [])!, /no verified charge/);
  assert.equal(ledgerMismatch(null, [row(5, 'FAILED')], []), null);
});
