import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { restoredDisputeHold } from '../functions/shared/dispute-holds';

const db = new FakeDb();
let failDisputeCreate = false;
let redactCreate = false;
const base = db.client();
// Simulates the case write failing after the agreement hold has already been stored.
(globalThis as any).__fakeClient = { ...base, models: new Proxy({}, { get: (_t, name: string) => {
  const m = (base.models as any)[name];
  if (name !== 'Dispute') return m;
  return new Proxy(m, { get: (t: any, prop: string) => {
    if (prop === 'create' && failDisputeCreate) return async () => ({ data: null, errors: [{ message: 'Throttled' }] });
    // AppSync returns only the fields with their own rule from a create on a model with field-level rules.
    if (prop === 'create' && redactCreate) return async (input: any) => {
      const r = await t.create(input);
      const kept = ['id', 'agreementId', 'raisedById', 'reason', 'description', 'createdAt', 'updatedAt'];
      return { ...r, data: r.data && Object.fromEntries(Object.keys(r.data).map(k => [k, kept.includes(k) ? r.data[k] : null])) };
    };
    return t[prop];
  } });
} }) };
const { handler } = await import('../functions/dispute-action/handler');
const call = (disputeId: string, action: string, payload: any, sub = 'buyer') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { disputeId, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const claim = { agreementId: 'a', reason: 'NOT_AS_DESCRIBED', description: 'Screen is cracked' };

beforeEach(() => {
  db.tables.clear(); failDisputeCreate = false; redactCreate = false;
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

const unansweredCancel = async (requester: 'buyer' | 'seller', amount = 20000) => {
  const { sweepCancellations } = await import('../functions/shared/cancel');
  db.seed('Agreement', { id: 'a', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount, status: 'IN_PROGRESS',
    cancelRequestStatus: 'PENDING', cancelRequestedById: requester, cancelRequestedAt: '2026-11-01T00:00:00Z', cancelRespondBy: '2026-11-02T00:00:00Z', cancelRequestReason: 'Out of stock' });
  await sweepCancellations(base);
  return db.rows('Dispute')[0];
};

test('a buyer accepting a seller’s claim before anything was handed over goes to staff, and no money moves', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'IN_PROGRESS', autoReleaseBlocked: false, autoReleaseBlockReason: null });
  const opened = await call('new', 'open', { ...claim, reason: 'OTHER', description: 'Courier needs confirmation, tap Accept to receive your item' }, 'seller');
  const d = db.rows('Dispute')[0];
  assert.equal(d.respondentId, 'buyer', JSON.stringify(opened));
  const r = await call(d.id, 'respond', { accept: true, body: '' }, 'buyer');
  assert.equal(r.outcome, 'REVIEW');
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'DISPUTED');
  assert.ok(!a.releaseEligibleAt);
  assert.equal(db.table('Dispute').get(d.id)!.status, 'UNDER_REVIEW');
  assert.equal(db.rows('ExceptionCase').filter(c => /before anything was handed over/.test(c.summary)).length, 1);
});

test('a buyer accepting a seller’s claim after delivery releases, but only after the usual pause', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, autoReleaseBlocked: false, autoReleaseBlockReason: null });
  await call('new', 'open', { ...claim, reason: 'OTHER', description: 'Buyer has the item and has gone quiet' }, 'seller');
  const d = db.rows('Dispute')[0];
  const r = await call(d.id, 'respond', { accept: true, body: '' }, 'buyer');
  assert.equal(r.outcome, 'RELEASE_TO_SELLER');
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'PROCESSING_RELEASE');
  assert.ok(Date.parse(a.releaseEligibleAt) > Date.now() + 3_600_000, 'not sent straight away');
});

test('a buyer accepting the seller’s unanswered cancel request is refunded, never released to the seller', async () => {
  const d = await unansweredCancel('seller');
  assert.equal(d.respondentId, 'buyer');
  const r = await call(d.id, 'respond', { accept: true, body: '' }, 'buyer');
  assert.equal(r.outcome, 'REFUND_BUYER');
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'CANCELLED');
  assert.equal(a.cancelReason, 'SELLER_CANCEL');
  assert.equal(db.table('Dispute').get(d.id)!.decision, 'REFUND_BUYER');
});

test('a seller accepting the buyer’s unanswered cancel request cancels on the same terms as agreeing in time', async () => {
  const d = await unansweredCancel('buyer');
  await call(d.id, 'respond', { accept: true, body: '' }, 'seller');
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'CANCELLED');
  assert.equal(a.cancelReason, 'MUTUAL');
});

test('agreeing to a larger cancellation through the dispute goes to Cleer and moves no money', async () => {
  const d = await unansweredCancel('seller', 80000);
  const r = await call(d.id, 'respond', { accept: true, body: '' }, 'buyer');
  assert.equal(r.outcome, 'REVIEW');
  assert.equal(db.table('Agreement').get('a')!.status, 'DISPUTED');
  assert.equal(db.table('Dispute').get(d.id)!.stage, 'IN_REVIEW');
});

test('a larger cancellation agreed late is reviewed as an agreed cancellation, on the agreed terms', async () => {
  const { isAgreedCancelInReview, closeAgreedCancelReview } = await import('../functions/shared/cancel');
  const d = await unansweredCancel('buyer', 80000);
  assert.equal(await isAgreedCancelInReview(base, db.table('Agreement').get('a')!, d), false, 'not agreed until the other side says yes');
  await call(d.id, 'respond', { accept: true, body: '' }, 'seller');
  await call(d.id, 'respond', { accept: true, body: '' }, 'seller');
  const cases = db.rows('ExceptionCase').filter(e => e.kind === 'CANCEL_REVIEW');
  assert.equal(cases.length, 1, 'one review case for staff, even if the button is tapped again');
  assert.equal(db.rows('DisputeMessage').length, 0, 'no words are put in the user’s mouth');
  for (const u of ['buyer', 'seller']) assert.equal(db.rows('Activity').filter(r => r.userId === u && r.heading === 'Cancellation agreed').length, 1, `${u} is told once`);
  // What staff's "Refund buyer" decision reads: agreed terms (MUTUAL here), never the seller-at-fault terms.
  assert.equal(await isAgreedCancelInReview(base, db.table('Agreement').get('a')!, d), true);
  await closeAgreedCancelReview(base, d, 'Dispute decided');
  assert.equal(db.rows('ExceptionCase')[0].status, 'RESOLVED');
  assert.equal(await isAgreedCancelInReview(base, db.table('Agreement').get('a')!, d), false);
});

test('a contested cancel request is not treated as agreed, and withdrawing closes the review case', async () => {
  const { isAgreedCancelInReview } = await import('../functions/shared/cancel');
  const contested = await unansweredCancel('buyer', 80000);
  await call(contested.id, 'respond', { accept: false, body: 'The work is already done.' }, 'seller');
  assert.equal(db.rows('ExceptionCase').length, 0);
  assert.equal(await isAgreedCancelInReview(base, db.table('Agreement').get('a')!, contested), false);
  db.tables.clear();
  const d = await unansweredCancel('buyer', 80000);
  await call(d.id, 'respond', { accept: true, body: '' }, 'seller');
  await call(d.id, 'withdraw', {}, 'buyer');
  assert.equal(db.rows('ExceptionCase').filter(e => e.status !== 'RESOLVED').length, 0);
});

test('accepting an ordinary claim before anything was sent still follows the respondent’s side', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'IN_PROGRESS' });
  const d = await call('new', 'open', claim);
  await call(d.id, 'respond', { accept: true, body: '' }, 'seller');
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'CANCELLED');
  assert.equal(a.cancelReason, 'DISPUTE_BUYER');
});

test('a seller agreeing to refund after the item was delivered goes to staff, who arrange the return first', async () => {
  const d = await call('new', 'open', claim);
  const r = await call(d.id, 'respond', { accept: true, body: '' }, 'seller');
  assert.equal(r.outcome, 'REVIEW');
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'DISPUTED', 'money stays held');
  assert.equal(db.rows('ExceptionCase').filter(e => e.kind === 'RETURN_REVIEW' && e.status === 'OPEN').length, 1);
  assert.equal(db.table('Dispute').get(d.id)!.stage, 'IN_REVIEW');
});

test('a case that is not the one holding the money cannot release, refund or lift the hold', async () => {
  const forged = { agreementId: 'a', reason: 'other', description: 'x', status: 'OPEN', stage: 'AWAITING_RESPONSE', participants: ['buyer', 'seller'] };
  db.table('Agreement').get('a')!.status = 'FUNDED';
  db.seed('Dispute', { ...forged, id: 'forged-1', raisedById: 'buyer', respondentId: 'buyer' });
  await assert.rejects(call('forged-1', 'respond', { accept: true, body: '' }, 'buyer'), /CHANGED/);
  assert.equal(db.table('Agreement').get('a')!.status, 'FUNDED');
  db.table('Dispute').delete('forged-1');
  const real = await call('new', 'open', claim);
  db.seed('Dispute', { ...forged, id: 'forged-2', raisedById: 'seller', respondentId: 'seller' });
  await assert.rejects(call('forged-2', 'withdraw', {}, 'seller'), /CHANGED/);
  await assert.rejects(call('forged-2', 'respond', { accept: true, body: '' }, 'seller'), /CHANGED/);
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'DISPUTED');
  assert.equal(a.activeDisputeId, real.id);
});

test('opening a case answers with the full case even when the create response is trimmed', async () => {
  redactCreate = true;
  const d = await call('new', 'open', claim);
  assert.equal(d.respondentId, 'seller');
  assert.equal(d.status, 'OPEN');
  assert.equal(d.stage, 'AWAITING_RESPONSE');
  assert.deepEqual(d.participants, ['buyer', 'seller']);
  assert.equal(db.rows('Dispute')[0].respondentId, 'seller');
});
