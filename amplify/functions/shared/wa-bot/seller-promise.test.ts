import { test } from 'node:test';
import assert from 'node:assert/strict';
import { waitWords, payoutTimeLine, sellerPromiseLines } from './seller-promise';
import { RULES } from '../rules';

test('wait words read naturally', () => {
  assert.equal(waitWords(30 * 60_000), '30 minutes');
  assert.equal(waitWords(60 * 60_000), '1 hour');
  assert.equal(waitWords(2 * 3600_000), '2 hours');
});

test('the payout line follows the release rules, not fixed text', () => {
  assert.equal(RULES.release.coolOffCodeMs, 0);
  assert.match(payoutTimeLine(), /^You’re paid the moment your buyer gives you the code\. If they release without the code, it’s sent 2 hours later\.$/);
  assert.equal(sellerPromiseLines().length, 3);
  assert.match(sellerPromiseLines()[2], /No fake alerts/);
});
