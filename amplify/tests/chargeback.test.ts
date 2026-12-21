import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';
import { isChargebackEvent } from '../functions/shared/chargeback';

// The buyer's bank pulls a card payment back. Cleer holds the payout while the money is still here, opens one staff
// case and tells both sides once. Nothing is guessed: an event that matches no payment is only logged.

const db = new FakeDb();
const client = db.client();
(globalThis as any).__fakeClient = client;
process.env.FLW_V3_WEBHOOK_HASH = 'v3-hash';
const { handler } = await import('../functions/flutterwave-webhook/handler');
const send = async (type: string, data: any) => {
  const body = JSON.stringify({ type, data });
  return handler({ body, headers: { 'Flutterwave-Signature': createHmac('sha256', 'hash').update(body).digest('base64') } }, {} as any, () => {}) as any;
};
const sendV3 = async (event: string, data: any, hash = 'v3-hash') =>
  handler({ body: JSON.stringify({ event, data }), headers: { 'verif-hash': hash } }, {} as any, () => {}) as any;
const id = 'abcd1234-ffff', reference = 'abcd1234-ref';
const seed = (status = 'IN_PROGRESS', extra: any = {}) => {
  db.seed('Agreement', { id, status, amount: 100000, currency: 'NGN', senderId: 'buyer', recipientId: 'seller', initiatorRole: 'RECIPIENT', description: 'Wig', ...extra });
  db.seed('Transaction', { id: 'tx', agreementId: id, reference, amount: 102000, currency: 'NGN', status: 'SUCCESSFUL', flutterwaveId: 'chg_1' });
};
const errors: string[] = [];
beforeEach(() => { db.tables.clear(); seed(); installFlutterwave(); errors.length = 0; });
// The handler's logger writes straight to the process streams, so those are what is captured.
const captureLogs = (t: any) => {
  for (const m of ['error', 'log', 'info', 'warn'] as const) t.mock.method(console, m, (...args: any[]) => { errors.push(args.map(String).join(' ')); });
  for (const stream of [process.stdout, process.stderr]) { const write = stream.write.bind(stream);
    t.mock.method(stream, 'write', (chunk: any, ...rest: any[]) => { const text = String(chunk); if (text.includes('"service":"flutterwave-webhook"') || text.includes('CHARGEBACK_')) { errors.push(text); return true; } return (write as any)(chunk, ...rest); }); }
};

test('chargeback and dispute events are recognised whatever the casing', () => {
  for (const type of ['chargeback.created', 'charge.dispute.opened', 'CHARGEBACK', 'Dispute.Created', 'charge.chargeback']) assert.equal(isChargebackEvent(type), true, type);
  for (const type of ['charge.completed', 'transfer.disburse', 'refund.completed', undefined, null, '']) assert.equal(isChargebackEvent(type), false, String(type));
});

test('a chargeback on a deal still holding the money: payout held, one staff case, both sides told once', async () => {
  const event = { id: 'dsp_9', charge_id: 'chg_1', amount: 102000, currency: 'NGN' };
  assert.equal((await send('chargeback.created', event)).statusCode, 200);
  const a = db.table('Agreement').get(id)!;
  assert.equal(a.payoutHold, true);
  assert.equal(a.payoutHoldReason, 'CHARGEBACK');
  assert.equal(a.status, 'IN_PROGRESS', 'no new status is invented');
  const c = db.table('ExceptionCase').get('CHARGEBACK-chg_1')!;
  assert.equal(c.kind, 'CHARGEBACK'); assert.equal(c.status, 'OPEN'); assert.equal(c.agreementId, id);
  assert.equal(c.summary, "The buyer's bank opened a chargeback on charge chg_1 for ₦102,000. The payout is on hold.");
  assert.equal(c.suggestedAction, 'Answer the chargeback in the Flutterwave dashboard with the delivery proof on this deal. Do not release or refund until it is decided.');
  const seller = db.rows('Activity').filter(r => r.userId === 'seller'), buyer = db.rows('Activity').filter(r => r.userId === 'buyer');
  assert.equal(seller.length, 1); assert.equal(buyer.length, 1);
  assert.equal(seller[0].id, 'CHARGEBACK-chg_1-SELLER'); assert.equal(buyer[0].id, 'CHARGEBACK-chg_1-BUYER');
  // Alerts-Map: the seller is told not to send the item; the buyer is asked to pay again. Both open the deal.
  assert.equal(seller[0].heading, 'A card payment was reversed');
  assert.equal(seller[0].supportingText, 'The buyer’s bank reversed the ₦102,000 card payment, so it is no longer held. Don’t send the item, or stop the delivery if you can. If you already sent it, tell us now.');
  assert.equal(buyer[0].heading, 'Your bank reversed this payment');
  assert.equal(buyer[0].supportingText, 'Your bank has questioned this payment. The deal is paused. Contact Cleer Support if you didn’t ask for this.');
  assert.equal(seller[0].entityId, id); assert.equal(buyer[0].entityId, id);
});

test('the same chargeback twice changes nothing, even after staff lifted the hold', async () => {
  const event = { id: 'dsp_9', charge_id: 'chg_1', amount: 102000, currency: 'NGN' };
  await send('chargeback.created', event);
  const before = JSON.stringify([db.rows('ExceptionCase'), db.rows('Activity'), db.rows('Agreement')]);
  assert.equal((await send('chargeback.created', event)).statusCode, 200);
  assert.equal(JSON.stringify([db.rows('ExceptionCase'), db.rows('Activity'), db.rows('Agreement')]), before);
  // Staff decided it and lifted the hold: a late copy of the event (or its "resolved" follow-up) must not put it back.
  db.seed('Agreement', { ...db.table('Agreement').get(id)!, payoutHold: false, payoutHoldReason: null });
  db.seed('ExceptionCase', { ...db.table('ExceptionCase').get('CHARGEBACK-chg_1')!, status: 'RESOLVED' });
  await send('chargeback.resolved', event);
  assert.equal(db.table('Agreement').get(id)!.payoutHold, false);
  assert.equal(db.rows('ExceptionCase').length, 1);
  assert.equal(db.rows('Activity').length, 2);
});

test('a hold already on the deal for another reason is kept, not relabelled', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get(id)!, payoutHold: true, payoutHoldReason: 'NAME_MISMATCH' });
  await send('chargeback.created', { charge_id: 'chg_1', amount: 102000, currency: 'NGN' });
  const a = db.table('Agreement').get(id)!;
  assert.equal(a.payoutHold, true); assert.equal(a.payoutHoldReason, 'NAME_MISMATCH');
  assert.ok(db.table('ExceptionCase').get('CHARGEBACK-chg_1'));
  assert.equal(db.rows('Activity').length, 2);
});

test('money already paid out: only the staff case, saying so', async () => {
  for (const [status, words] of [['RELEASED', /already paid out to the seller/], ['PROCESSING_RELEASE', /already being sent/]] as const) {
    db.tables.clear(); seed(status);
    assert.equal((await send('chargeback.created', { charge_id: 'chg_1', amount: 102000, currency: 'NGN' })).statusCode, 200);
    const a = db.table('Agreement').get(id)!;
    assert.equal(a.payoutHold, undefined); assert.equal(a.status, status);
    const c = db.table('ExceptionCase').get('CHARGEBACK-chg_1')!;
    assert.match(c.summary, /^The buyer's bank opened a chargeback on charge chg_1 for ₦102,000\./);
    assert.match(c.summary, words);
    assert.equal(db.rows('Activity').length, 0);
  }
});

test('a cancelled deal has no payout to hold: only the staff case, warning about a double refund', async () => {
  db.tables.clear(); seed('CANCELLED');
  await send('chargeback.created', { charge_id: 'chg_1' });
  assert.equal(db.table('Agreement').get(id)!.payoutHold, undefined);
  assert.match(db.table('ExceptionCase').get('CHARGEBACK-chg_1')!.summary, /deal is cancelled.*not paid twice/);
  assert.equal(db.rows('Activity').length, 0);
});

test('the payment is found by reference when the event carries no charge id', async () => {
  assert.equal((await send('charge.dispute.opened', { id: 'dsp_1', reference, amount: 102000, currency: 'NGN' })).statusCode, 200);
  assert.equal(db.table('Agreement').get(id)!.payoutHoldReason, 'CHARGEBACK');
  assert.ok(db.table('ExceptionCase').get('CHARGEBACK-chg_1'));
});

test('a hosted-card (v3) chargeback is tied by transaction id or tx_ref, never by its own number', async () => {
  db.seed('Transaction', { ...db.table('Transaction').get('tx')!, flutterwaveId: 'v3_4455' });
  // The chargeback's own id happens to be another payment's number: it must not be read as the charge.
  db.seed('Agreement', { id: 'other', status: 'IN_PROGRESS', amount: 5000, currency: 'NGN', senderId: 'b2', recipientId: 's2' });
  db.seed('Transaction', { id: 'tx-other', agreementId: 'other', reference: 'other-ref', amount: 5100, currency: 'NGN', status: 'SUCCESSFUL', flutterwaveId: 'v3_777' });
  assert.equal((await sendV3('chargeback.created', { id: 777, transaction_id: 4455, amount: 102000, currency: 'NGN' })).statusCode, 200);
  assert.equal(db.table('Agreement').get('other')!.payoutHold, undefined);
  assert.equal(db.table('Agreement').get(id)!.payoutHoldReason, 'CHARGEBACK');
  const c = db.table('ExceptionCase').get('CHARGEBACK-v3_4455')!;
  // A hosted event carries only a shared code, not a signature: the payout is held, but nobody is told and the deal
  // is not marked reversed until staff confirm it with Flutterwave. A leaked code can't message buyers and sellers.
  assert.match(c.summary, /^UNVERIFIED: /);
  assert.match(c.summary, /Neither person has been told\.$/);
  assert.match(c.suggestedAction, /^Check the Flutterwave dashboard/);
  assert.equal(db.rows('Activity').length, 0);
  assert.equal(db.table('Agreement').get(id)!.paymentIssue, undefined);
  // A wrong hash is refused before anything is read.
  assert.equal((await sendV3('chargeback.created', { transaction_id: 4455 }, 'wrong')).statusCode, 401);
});

test('a chargeback that matches no payment is acknowledged and logged as CHARGEBACK_UNMATCHED', async (t) => {
  captureLogs(t);
  assert.equal((await send('chargeback.created', { id: 'dsp_2', charge_id: 'chg_unknown', reference: 'nothing', amount: 5000 })).statusCode, 200);
  assert.equal((await send('chargeback.created', {})).statusCode, 200);
  assert.equal((await sendV3('chargeback.created', { id: 1 })).statusCode, 200);
  assert.equal(db.rows('ExceptionCase').length, 0);
  assert.equal(db.rows('Activity').length, 0);
  assert.equal(db.table('Agreement').get(id)!.payoutHold, undefined);
  assert.equal(errors.filter(e => e.includes('CHARGEBACK_UNMATCHED')).length, 3);
});

test('an unsigned chargeback is refused', async () => {
  const body = JSON.stringify({ type: 'chargeback.created', data: { charge_id: 'chg_1' } });
  assert.equal((await handler({ body, headers: { 'Flutterwave-Signature': 'forged' } }, {} as any, () => {}) as any).statusCode, 401);
  assert.equal(db.rows('ExceptionCase').length, 0);
});

test('a failed message never undoes the hold or the staff case', async (t) => {
  captureLogs(t);
  const model = db.model.bind(db);
  t.mock.method(db, 'model', (name: string) => name === 'Activity' ? { ...model(name), get: async () => ({ data: null }), create: async () => ({ data: null, errors: [{ message: 'down' }] }) } : model(name));
  assert.equal((await send('chargeback.created', { charge_id: 'chg_1' })).statusCode, 200);
  assert.equal(db.table('Agreement').get(id)!.payoutHoldReason, 'CHARGEBACK');
  assert.ok(db.table('ExceptionCase').get('CHARGEBACK-chg_1'));
});
