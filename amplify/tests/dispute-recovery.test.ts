import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { restoredDisputeHold } from '../functions/shared/dispute-holds';

const db = new FakeDb();
let failDisputeCreate = false;
const base = db.client();
// Simulates the case write failing after the agreement hold has already been stored.
(globalThis as any).__fakeClient = { ...base, models: new Proxy({}, { get: (_t, name: string) => {
  const m = (base.models as any)[name];
  if (name !== 'Dispute') return m;
  return new Proxy(m, { get: (t: any, prop: string) => prop === 'create' && failDisputeCreate ? async () => ({ data: null, errors: [{ message: 'Throttled' }] }) : t[prop] });
} }) };
const { handler } = await import('../functions/dispute-action/handler');
const call = (disputeId: string, action: string, payload: any, sub = 'buyer') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { disputeId, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const claim = { agreementId: 'a', reason: 'NOT_AS_DESCRIBED', description: 'Screen is cracked' };

beforeEach(() => {
  db.tables.clear(); failDisputeCreate = false;
  db.seed('Agreement', { id: 'a', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 50000, status: 'READY_FOR_RELEASE', autoReleaseBlocked: true, autoReleaseBlockReason: 'RISK_REVIEW' });
});

test('a failed case write leaves funds held and a retry finishes the same case', async () => {
  failDisputeCreate = true;
  await assert.rejects(call('new', 'open', claim), /CASE_RETRY_REQUIRED/);
  const held = db.table('Agreement').get('a')!;
  assert.equal(held.status, 'DISPUTED');
  assert.equal(held.autoReleaseBlocked, true);
  assert.ok(held.pendingDispute);
  await assert.rejects(call('new', 'open', claim, 'seller'), /ALREADY_OPEN/, 'the other party cannot hijack the pending case');
  failDisputeCreate = false;
  const d = await call('new', 'open', claim);
  assert.equal(d.id, held.activeDisputeId);
  assert.equal(db.rows('Dispute').length, 1);
  const again = await call('new', 'open', claim);
  assert.equal(again.id, d.id, 'repeating the request is idempotent');
  assert.equal(db.rows('Dispute').length, 1);
});

test('withdrawing restores the risk hold that existed before the dispute', async () => {
  const d = await call('new', 'open', claim);
  await call(d.id, 'withdraw', {});
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'READY_FOR_RELEASE');
  assert.equal(a.autoReleaseBlocked, true);
  assert.equal(a.autoReleaseBlockReason, 'RISK_REVIEW');
  assert.equal(a.activeDisputeId, null);
});

test('hold restoration keeps unrelated holds and retains legacy cases for review', () => {
  const d = { id: 'd1', priorReleaseBlocked: false, priorReleaseBlockReason: null };
  assert.deepEqual(restoredDisputeHold({ autoReleaseBlockReason: 'DISPUTE:d1' }, d), { autoReleaseBlocked: false, autoReleaseBlockReason: null });
  assert.deepEqual(restoredDisputeHold({ autoReleaseBlockReason: 'ADMIN_FREEZE' }, d), {}, 'hold placed during the dispute by someone else stays');
  assert.deepEqual(restoredDisputeHold({ autoReleaseBlockReason: 'DISPUTE' }, d), { autoReleaseBlocked: true, autoReleaseBlockReason: 'DISPUTE_HOLD_REVIEW' });
  assert.deepEqual(restoredDisputeHold({ autoReleaseBlockReason: 'LATE_CLAIM' }, d), { autoReleaseBlocked: true, autoReleaseBlockReason: 'DISPUTE_HOLD_REVIEW' });
  assert.deepEqual(restoredDisputeHold({ autoReleaseBlockReason: 'DISPUTE:d1' }, { id: 'd1' }), { autoReleaseBlocked: true, autoReleaseBlockReason: 'DISPUTE_HOLD_REVIEW' });
});

test('an unanswered cancel request becomes a recoverable dispute that keeps an earlier risk hold', async () => {
  const { sweepCancellations } = await import('../functions/shared/cancel');
  db.seed('Agreement', { id: 'a', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 50000, status: 'IN_PROGRESS',
    autoReleaseBlocked: true, autoReleaseBlockReason: 'RISK_REVIEW', cancelRequestStatus: 'PENDING', cancelRequestedById: 'buyer',
    cancelRequestedAt: '2026-11-01T00:00:00Z', cancelRespondBy: '2026-11-02T00:00:00Z', cancelRequestReason: 'Changed my mind' });
  await sweepCancellations(base);
  await sweepCancellations(base);
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'DISPUTED');
  assert.equal(db.rows('Dispute').length, 1, 'one case even if the sweep runs again');
  const d = db.rows('Dispute')[0];
  assert.equal(d.priorReleaseBlockReason, 'RISK_REVIEW');
  await call(d.id, 'withdraw', {});
  const back = db.table('Agreement').get('a')!;
  assert.equal(back.status, 'IN_PROGRESS');
  assert.equal(back.autoReleaseBlockReason, 'RISK_REVIEW', 'the risk hold survives the dispute');
});

test('a stale dispute snapshot cannot clear a hold added by staff', async () => {
  const {moveAfterDispute}=await import('../functions/shared/dispute-holds');
  const snapshot={id:'race',status:'DISPUTED',autoReleaseBlocked:true,autoReleaseBlockReason:'DISPUTE:d'};
  db.seed('Agreement',{...snapshot,autoReleaseBlockReason:'ADMIN_FREEZE'});
  assert.equal(await moveAfterDispute(db.client(),snapshot,'IN_PROGRESS',{autoReleaseBlocked:false,autoReleaseBlockReason:null},'buyer'),false);
  assert.equal(db.table('Agreement').get('race')!.autoReleaseBlockReason,'ADMIN_FREEZE');
});
