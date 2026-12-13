import test from 'node:test';
import assert from 'node:assert/strict';
import { checkoutAmount, HOSTED_COLLECTION_ID_PREFIX } from './checkout-attempt-policy';

test('only known server-issued checkout attempts supply historical totals', () => {
  assert.equal(checkoutAmount({ id: 'COL-server-issued', amount: 1020 }), 1020);
  assert.equal(checkoutAmount({ id: `${HOSTED_COLLECTION_ID_PREFIX}reference`, amount: 1048 }), 1048);
  assert.equal(checkoutAmount({ id: 'TX-legacy', amount: 1000 }), undefined);
  assert.equal(checkoutAmount({ id: 'COL-server-issued', amount: -1 }), undefined);
});
