import test from 'node:test';
import assert from 'node:assert/strict';
import { guestQuote } from './guest-quote';
import { guestUserId } from './guest-deal';

const NG = '+2348031234567';

test('a rider price is asked for as the guest’s own buyer record, for this link and address only', async () => {
  const calls: any[] = [];
  const r = await guestQuote(NG, 'l1', { address: '14 Adeniyi Jones Ave', state: 'Lagos', phone: '08031234567' }, {
    fn: 'delivery-action', invoke: async (fn, payload) => { calls.push({ fn, payload }); return JSON.stringify({ quotes: [{ price: 2000, quoteToken: 't' }] }); },
  });
  assert.deepEqual(r, { quotes: [{ price: 2000, quoteToken: 't' }] });
  assert.equal(calls[0].fn, 'delivery-action');
  assert.equal(calls[0].payload.identity.sub, guestUserId(NG), 'priced for the guest, so only the guest can commit it');
  assert.equal(calls[0].payload.arguments.action, 'prequote');
  assert.deepEqual(JSON.parse(calls[0].payload.arguments.payload).linkId, 'l1');
});

test('no delivery service set: a plain refusal, collect instead', async () => {
  await assert.rejects(guestQuote(NG, 'l1', {}, { fn: '' }), /UNAVAILABLE/);
});
