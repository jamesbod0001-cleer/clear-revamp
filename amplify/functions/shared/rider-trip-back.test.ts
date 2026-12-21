import { test } from 'node:test';
import assert from 'node:assert/strict';
import { CLEER_CALLED_NOTE, UNREACHABLE_REASON, settleTripBack, tripBackAmount, tripBackDue, tripBackOf, tripBackReason } from './rider-trip-back';
import { RULES } from './rules';

const at = (m: number) => new Date(Date.UTC(2026, 11, 21, 9, m)).toISOString();
const failed = { type: 'NOT_DELIVERED', note: UNREACHABLE_REASON, occurredAt: at(0) };
const called = { type: 'ADMIN_NOTE', note: CLEER_CALLED_NOTE, occurredAt: at(0) };

test('due only when the buyer didn’t pick up, Cleer called, and the rider never went again', () => {
  assert.equal(RULES.deliveryReturns.riderTripBack, true);
  assert.equal(tripBackDue([failed, called]), true);
  assert.equal(tripBackDue([failed]), false, 'Cleer must have called');
  assert.equal(tripBackDue([{ ...failed, note: 'Buyer refused the item' }, called]), false, 'refused stays with staff');
  assert.equal(tripBackDue([failed, called, { type: 'OUT_FOR_DELIVERY', occurredAt: at(20) }]), false, 'the buyer called back');
  // An older call does not count for a later failure.
  assert.equal(tripBackDue([{ ...called, occurredAt: at(0) }, { ...failed, occurredAt: at(30) }]), false);
});

test('the trip back is the delivery fee, else the rider fee, never more than the item; kept to the kobo in the reason', () => {
  assert.equal(tripBackAmount({ amount: 28500, deliveryFee: 3500 }), 3500);
  assert.equal(tripBackAmount({ amount: 25000 }, 3000), 3000);
  assert.equal(tripBackAmount({ amount: 2000 }, 3000), 2000);
  assert.equal(tripBackAmount({ amount: 25000 }), 0);
  assert.equal(tripBackReason(3500.5), 'TRIPBACK:350050');
  assert.equal(tripBackOf('TRIPBACK:350050'), 3500.5);
  assert.equal(tripBackOf('SPLIT:50'), null);
  assert.equal(tripBackOf('TRIPBACK:0'), null);
});

function fakeClient() {
  const updates: any[] = [], notes: any[] = [];
  const client = { graphql: async (q: any) => { updates.push(q.variables); return { data: { updateAgreement: { id: 'a1' } } }; },
    models: { Agreement: { update: async (x: any) => { updates.push(x); return { data: x }; } }, Activity: { create: async (x: any) => { notes.push(x); return { data: x }; } } } };
  return { client, updates, notes };
}
const deal = { id: 'a1', status: 'IN_PROGRESS', amount: 28500, deliveryFee: 3500, senderId: 'buyer', recipientId: 'seller', autoReleaseBlocked: true, autoReleaseBlockReason: 'DELIVERY_FAILED' };

test('settles a rider deal to PROCESSING_RELEASE with the trip back; anything else is left for staff', async () => {
  const f = fakeClient();
  const got = await settleTripBack(f.client, deal, { method: 'RIDER' }, [failed, called], 'seller');
  assert.equal(got, 3500);
  const input = JSON.stringify(f.updates);
  assert.match(input, /PROCESSING_RELEASE/);
  assert.match(input, /TRIPBACK:350000/);
  assert.match(input, /"autoReleaseBlockReason":\{"eq":"DELIVERY_FAILED"\}/, 'only if the hold is still the failed delivery');
  assert.equal(await settleTripBack(fakeClient().client, deal, { method: 'COURIER' }, [failed, called], 'x'), null, 'couriers stay with staff');
  assert.equal(await settleTripBack(fakeClient().client, { ...deal, activeDisputeId: 'd1' }, { method: 'RIDER' }, [failed, called], 'x'), null);
  assert.equal(await settleTripBack(fakeClient().client, { ...deal, autoReleaseBlockReason: 'STAFF' }, { method: 'RIDER' }, [failed, called], 'x'), null);
  assert.equal(await settleTripBack(fakeClient().client, { ...deal, status: 'RELEASED' }, { method: 'RIDER' }, [failed, called], 'x'), null);
  assert.equal(await settleTripBack(fakeClient().client, deal, { method: 'RIDER' }, [failed], 'x'), null);
});
