import test from 'node:test';
import assert from 'node:assert/strict';
import { decidePayCode, priceVerdict, queueOrder, similarPrices } from './pay-code-review';

test('similar listings share a word in the title', () => {
  const others = [
    { id: 'a', title: 'iPhone 12 64GB', amount: 350_000 }, { id: 'b', title: 'iPhone 12 Pro', amount: 420_000 },
    { id: 'c', title: 'Sofa', amount: 90_000 }, { id: 'self', title: 'iPhone 12', amount: 1 }, { id: 'd', title: 'iphone case', amount: null },
  ];
  assert.deepEqual(similarPrices('iPhone 12, 128 GB', others, 'self'), [350_000, 420_000]);
});

test('price check needs three comparisons and flags far-off prices', () => {
  assert.equal(priceVerdict(385_000, [350_000, 420_000]), 'UNKNOWN');
  assert.equal(priceVerdict(385_000, [350_000, 420_000, 400_000]), 'WITHIN');
  assert.equal(priceVerdict(150_000, [350_000, 420_000, 400_000]), 'LOW');
  assert.equal(priceVerdict(900_000, [350_000, 420_000, 400_000]), 'HIGH');
  assert.equal(priceVerdict(null, [1, 2, 3]), 'UNKNOWN');
});

test('the queue is oldest first', () => {
  assert.deepEqual(queueOrder([{ submittedAt: '2026-12-08T10:00:00Z' }, { submittedAt: '2026-12-08T09:00:00Z' }]).map(r => r.submittedAt), ['2026-12-08T09:00:00Z', '2026-12-08T10:00:00Z']);
});

function fakeClient(link: any) {
  const updates: any[] = [];
  return { updates, client: { models: { PaymentLink: {
    get: async () => ({ data: link }),
    update: async (u: any) => { updates.push(u); return { data: { ...link, ...u } }; },
  } } } };
}

test('approving opens the code, clears reports and tells the seller and watchers', async () => {
  const { client, updates } = fakeClient({ id: 'l1', ownerId: 'seller', guardState: 'PAUSED', watchers: ['b1'] });
  const told: string[] = [];
  const r = await decidePayCode(client, { id: 'staff', name: 'Ada' }, { linkId: 'l1', decision: 'APPROVE' }, async (u, h) => { told.push(`${u}:${h}`); });
  assert.equal(r.after.guardState, 'LIVE');
  assert.equal(updates[0].reportCount, 0);
  assert.deepEqual(updates[0].watchers, []);
  assert.deepEqual(told, ['seller:Your pay code is live', 'b1:A pay code you reported was checked']);
});

test('asking for a new photo clears it; rejecting turns the link off; a decided code is refused', async () => {
  const a = fakeClient({ id: 'l1', ownerId: 's', guardState: 'REVIEW', proofPhoto: 'k' });
  await decidePayCode(a.client, { id: 'x', name: 'x' }, { linkId: 'l1', decision: 'NEW_PHOTO' }, async () => undefined);
  assert.equal(a.updates[0].guardState, 'PROOF');
  assert.equal(a.updates[0].proofPhoto, null);
  const b = fakeClient({ id: 'l1', ownerId: 's', guardState: 'REVIEW' });
  await decidePayCode(b.client, { id: 'x', name: 'x' }, { linkId: 'l1', decision: 'REJECT' }, async () => undefined);
  assert.equal(b.updates[0].active, false);
  const c = fakeClient({ id: 'l1', ownerId: 's', guardState: 'LIVE' });
  await assert.rejects(decidePayCode(c.client, { id: 'x', name: 'x' }, { linkId: 'l1', decision: 'APPROVE' }, async () => undefined), /ALREADY_DECIDED/);
  await assert.rejects(decidePayCode(c.client, { id: 'x', name: 'x' }, { linkId: 'l1', decision: 'MAYBE' }, async () => undefined), /INVALID/);
});
