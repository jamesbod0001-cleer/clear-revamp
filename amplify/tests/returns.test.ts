// Run: npx tsx --test amplify/tests/returns.test.ts
// Edge-Del-Return, with the money rule decided for Nigeria: the seller pays the return courier for a wrong or faulty
// item (before it is booked, or the buyer keeps it); the buyer pays when they asked to cancel; Cleer never pays.
import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { returnCaseAction, returnPayer } from '../functions/shared/returns';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/dispute-action/handler');
const act = (sub: string, action: string, payload: any = {}) =>
  Promise.resolve(handler({ identity: { sub }, arguments: { disputeId: 'd', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {}))
    .then(r => JSON.parse(r as string));

// Tunde bought Adaeze's iPhone 13. It came with a cracked screen; Adaeze agreed to refund, so it has to come back.
beforeEach(() => {
  db.tables.clear();
  db.seed('Agreement', { id: 'a', senderId: 'tunde', recipientId: 'adaeze', participants: ['tunde', 'adaeze'], amount: 450000, category: 'physical_goods', status: 'DISPUTED', activeDisputeId: 'd' });
  db.seed('Dispute', { id: 'd', agreementId: 'a', raisedById: 'tunde', respondentId: 'adaeze', participants: ['tunde', 'adaeze'], reason: 'not_as_described', status: 'UNDER_REVIEW', stage: 'IN_REVIEW', awaitingReturn: true, returnPayer: 'SELLER' });
});

test('who pays the return courier', () => {
  assert.equal(returnPayer({ senderId: 'tunde' }, false), 'SELLER', 'the seller agreed to a problem the buyer reported');
  assert.equal(returnPayer({ senderId: 'tunde', cancelRequestedById: 'tunde' }, true), 'BUYER', 'the buyer asked to cancel');
  assert.equal(returnPayer({ senderId: 'tunde', cancelRequestedById: 'adaeze' }, true), 'SELLER');
  assert.match(returnCaseAction('SELLER', 48), /within 48 hours, let the buyer keep the item and refund them/);
  assert.match(returnCaseAction('BUYER', 48), /Return to sender/);
});

test('Book the return: one staff case, and the seller is asked to pay for the courier', async () => {
  assert.deepEqual(await act('tunde', 'bookReturn'), { ok: true, requested: true });
  assert.deepEqual(await act('tunde', 'bookReturn'), { ok: true, requested: true });
  const cases = db.rows('ExceptionCase').filter((c: any) => /book the return/.test(c.summary));
  assert.equal(cases.length, 1);
  assert.match(cases[0].suggestedAction, /The seller pays the return courier/);
  assert.equal(db.rows('Activity').filter((x: any) => x.userId === 'adaeze' && x.heading === 'Pay for the return courier').length, 1);
  await assert.rejects(act('adaeze', 'bookReturn'), /NOT_AVAILABLE/);
});

test('"Adaeze said I can keep it": nothing moves on the buyer’s word; the seller confirms and the refund goes out', async () => {
  await act('tunde', 'askKeep');
  assert.equal(db.table('Agreement').get('a')!.status, 'DISPUTED');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'adaeze' && x.heading === 'Can the buyer keep the item?'));
  await assert.rejects(act('tunde', 'letKeep'), /NOT_AVAILABLE/);
  assert.deepEqual(await act('adaeze', 'letKeep'), { ok: true, outcome: 'REFUND_BUYER' });
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'CANCELLED');
  assert.equal(a.cancelReason, 'DISPUTE_BUYER');
  assert.equal(db.table('Dispute').get('d')!.decision, 'REFUND_BUYER');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'tunde' && x.heading === 'You can keep the item'));
});

test('the seller confirms the item is back: the refund goes out', async () => {
  assert.deepEqual(await act('adaeze', 'itemBack'), { ok: true, outcome: 'REFUND_BUYER' });
  assert.equal(db.table('Agreement').get('a')!.status, 'CANCELLED');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'tunde' && x.heading === 'The seller has the item back'));
});
