import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';
import { cardCountry, evaluateCharge } from '../functions/shared/funding-check';
import { collectTotal, foreignCardExtra, foreignCardFundingTarget, foreignCardTotal, fundingTarget } from '../functions/shared/level-perks';
import { toProviderCharge } from '../functions/shared/flutterwave-v3';

// A card issued outside Nigeria costs more to take. Paid through the ordinary card option it would leave Cleer paying
// the difference, so the payment is refunded instead of funding the deal.

const db = new FakeDb();
const client = db.client();
(globalThis as any).__fakeClient = client;
const { handler } = await import('../functions/flutterwave-webhook/handler');
const { refreshCollection } = await import('../functions/shared/collection-refresh');
const send = async (data: any) => {
  const body = JSON.stringify({ type: 'charge.completed', data });
  return handler({ body, headers: { 'Flutterwave-Signature': createHmac('sha256', 'hash').update(body).digest('base64') } }, {} as any, () => {}) as any;
};
const id = 'abcd1234-ffff', reference = 'abcd1234-ref';
// ₦100,000 deal, buyer pays the fee: ₦102,000 with a Nigerian card, ₦103,800 with a foreign one.
const charge = (amount: number, country?: string, shape: 'v3' | 'v4' = 'v4') => ({ id: 'chg_1', amount, currency: 'NGN', reference, status: 'succeeded', meta: { cleer_agreement_id: id },
  ...(country === undefined ? {} : shape === 'v3' ? { card: { country } } : { payment_method_details: { type: 'card', card: { country } } }) });
const seed = (status = 'AWAITING_FUNDING') => {
  db.seed('Agreement', { id, status, amount: 100000, currency: 'NGN', feeBearer: 'SENDER', senderId: 'buyer', recipientId: 'seller', initiatorRole: 'RECIPIENT', acceptedAt: '2026-01-01T00:00:00Z', disbursementType: 'ONE_TIME', description: 'Wig' });
  db.seed('Transaction', { id: 'tx', agreementId: id, reference, amount: 102000, status: 'PENDING', flutterwaveId: 'chg_1' });
};
const pay = async (c: any) => { installFlutterwave({ charges: { chg_1: c } }); return send(c); };
beforeEach(() => { db.tables.clear(); seed(); });

test('the card’s country is read from the hosted and the direct charge, and never guessed', () => {
  assert.equal(cardCountry({ card: { country: 'NIGERIA NG' } }), 'NG');
  assert.equal(cardCountry({ card: { country: 'NG' } }), 'NG');
  assert.equal(cardCountry({ card: { country: 'ng' } }), 'NG');
  assert.equal(cardCountry({ card: { country: 'Nigeria' } }), 'NG');
  assert.equal(cardCountry({ card: { country: 'UNITED STATES US' } }), 'US');
  assert.equal(cardCountry({ payment_method_details: { card: { country: 'GB' } } }), 'GB');
  for (const unknown of [{}, { card: null }, { card: {} }, { card: { country: '' } }, { card: { country: 'N/A' } }, { card: { country: 'UNITED KINGDOM' } }, { card: { country: 566 as any } }, null, undefined])
    assert.equal(cardCountry(unknown as any), null);
  // The hosted-checkout lookup keeps the card's country and nothing else about the card.
  assert.deepEqual(toProviderCharge({ id: 9, status: 'successful', amount: 1, currency: 'NGN', tx_ref: 'r', card: { country: 'NIGERIA NG', first_6digits: '123456', token: 'secret' } })?.card, { country: 'NIGERIA NG' });
  assert.equal('card' in toProviderCharge({ id: 9, status: 'successful', amount: 1, currency: 'NGN', tx_ref: 'r' })!, false);
});

test('the foreign card total is the one figure the checkout asks for and the funding check requires', () => {
  const a = { amount: 100000, feeBearer: 'SENDER', status: 'AWAITING_FUNDING' };
  assert.equal(foreignCardExtra(100000), 2800);
  assert.equal(collectTotal(a), 102000);
  assert.equal(foreignCardTotal(a), 104800);
  assert.equal(foreignCardFundingTarget(a), 104800);
  // Whoever carries the normal fee, the buyer pays the whole foreign extra.
  assert.equal(foreignCardTotal({ amount: 100000, feeBearer: 'RECIPIENT' }), 102800);
  assert.equal(foreignCardTotal({ amount: 100000, feeBearer: 'SPLIT' }), 103800);
  // A deal already funded is never held to the higher total.
  assert.equal(foreignCardFundingTarget({ ...a, status: 'FUNDED' }), fundingTarget({ ...a, status: 'FUNDED' }));
  assert.equal(foreignCardFundingTarget({ ...a, status: 'FUNDED' }), 100000);
});

test('evaluateCharge: only a card known to be foreign must cover the higher total', () => {
  const a = { id, amount: 100000, currency: 'NGN', feeBearer: 'SENDER', status: 'AWAITING_FUNDING' };
  const check = (c: any, deal: any = a) => evaluateCharge(c, deal, reference, fundingTarget(deal), foreignCardFundingTarget(deal));
  assert.equal(check(charge(102000, 'NG')).ok, true);
  assert.equal(check(charge(102000, 'NIGERIA NG', 'v3')).ok, true);
  assert.deepEqual(check(charge(102000, 'US')), { ok: false, reason: 'FOREIGN_CARD_UNDERPAID' });
  assert.deepEqual(check(charge(103799.99, 'UNITED STATES US', 'v3')), { ok: false, reason: 'FOREIGN_CARD_UNDERPAID' });
  assert.equal(check(charge(104800, 'US')).ok, true);
  assert.equal(check(charge(102000)).ok, true, 'unknown country: as before');
  assert.equal(check(charge(102000, 'somewhere')).ok, true, 'unreadable country: as before');
  assert.deepEqual(check(charge(101000, 'US')), { ok: false, reason: 'UNDERPAID' }, 'short of even the normal total stays UNDERPAID');
  const funded = { ...a, status: 'IN_PROGRESS' };
  assert.equal(check(charge(100000, 'US'), funded).ok, true, 'a funded deal still verifies');
  assert.equal(evaluateCharge(charge(100000, 'US'), funded, reference).ok, true, 'callers that pass no foreign total are unchanged');
});

test('a Nigerian card at the normal total funds the deal', async () => {
  assert.equal((await pay(charge(102000, 'NG'))).statusCode, 200);
  assert.equal(db.table('Transaction').get('tx')!.status, 'SUCCESSFUL');
  assert.notEqual(db.table('Agreement').get(id)!.status, 'AWAITING_FUNDING');
  assert.equal(db.rows('ExceptionCase').length, 0);
});

test('a foreign card at the normal total is refunded, not funded: one refund review and one message to the buyer', async () => {
  const foreign = charge(102000, 'US');
  assert.equal((await pay(foreign)).statusCode, 200);
  await send(foreign);
  assert.equal(db.table('Agreement').get(id)!.status, 'AWAITING_FUNDING');
  assert.equal(db.table('Transaction').get('tx')!.status, 'PENDING');
  const cases = db.rows('ExceptionCase');
  assert.equal(cases.length, 1);
  assert.equal(cases[0].id, 'FUNDING-REJECTED-chg_1');
  assert.match(cases[0].summary, /FOREIGN_CARD_UNDERPAID/);
  assert.match(cases[0].suggestedAction, /refund it in full/);
  const notes = db.rows('Activity').filter(r => r.userId === 'buyer');
  assert.equal(notes.length, 1);
  assert.equal(notes[0].supportingText, 'This card was issued outside Nigeria, which costs more to process. Your payment will be refunded. Pay again and choose “card from outside Nigeria”.');
});

test('a foreign card at the foreign card total funds the deal', async () => {
  assert.equal((await pay(charge(104800, 'US'))).statusCode, 200);
  assert.equal(db.table('Transaction').get('tx')!.status, 'SUCCESSFUL');
  assert.notEqual(db.table('Agreement').get(id)!.status, 'AWAITING_FUNDING');
  assert.equal(db.rows('ExceptionCase').length, 0);
});

test('a charge that does not say where the card is from funds as before', async () => {
  assert.equal((await pay(charge(102000))).statusCode, 200);
  assert.equal(db.table('Transaction').get('tx')!.status, 'SUCCESSFUL');
  assert.equal(db.rows('ExceptionCase').length, 0);
});

test('checking a paid deal again does not call the buyer’s fee an overpayment', async () => {
  installFlutterwave({ charges: { chg_1: charge(102000) } });
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  assert.equal(db.table('Agreement').get(id)!.status, 'IN_PROGRESS');
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  assert.equal(db.rows('ExceptionCase').length, 0);
  assert.ok(!db.table('Agreement').get(id)!.paymentIssue);
  // A real overpayment is still caught on a later check.
  installFlutterwave({ charges: { chg_1: charge(105000) } });
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  assert.deepEqual(db.rows('ExceptionCase').map(c => c.id), ['OVERPAID-chg_1']);
});

test('a deal that was paid and then cancelled is not reported as a late payment when checked again', async () => {
  installFlutterwave({ charges: { chg_1: charge(102000) } });
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  db.seed('Agreement', { ...db.table('Agreement').get(id)!, status: 'CANCELLED', cancelReason: 'SELLER_DECLINED' });
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  assert.equal(db.rows('ExceptionCase').length, 0);
  assert.equal(db.rows('Activity').filter(r => r.userId === 'buyer' && /refund/i.test(r.supportingText ?? '')).length, 0);
  // An older deal with no paid-at time: the refund already started for this charge shows it was paid before.
  db.seed('Agreement', { ...db.table('Agreement').get(id)!, fundedAt: null });
  db.seed('Refund', { id: 'r', agreementId: id, chargeId: 'chg_1', amount: 100000, status: 'SUCCESSFUL' });
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  assert.equal(db.rows('ExceptionCase').length, 0);
});

test('a first payment that lands on a closed deal is still reported as late, also on a retry', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get(id)!, status: 'CANCELLED', cancelReason: 'SELLER_DECLINED' });
  installFlutterwave({ charges: { chg_1: charge(100000) } });
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  assert.deepEqual(db.rows('ExceptionCase').map(c => c.id), ['LATE-PAYMENT-tx']);
});

test('the payment check that polls treats a foreign card the same way as the webhook', async () => {
  installFlutterwave({ charges: { chg_1: charge(102000, 'GB') } });
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  assert.equal(db.table('Agreement').get(id)!.status, 'AWAITING_FUNDING');
  assert.equal(db.table('Transaction').get('tx')!.status, 'PENDING');
  assert.equal(db.rows('ExceptionCase').filter(c => /FOREIGN_CARD_UNDERPAID/.test(c.summary)).length, 1);
  assert.equal(db.rows('Activity').filter(r => r.userId === 'buyer').length, 1);

  db.tables.clear(); seed();
  installFlutterwave({ charges: { chg_1: charge(104800, 'GB') } });
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  assert.equal(db.table('Transaction').get('tx')!.status, 'SUCCESSFUL');
  assert.equal(db.rows('ExceptionCase').length, 0);
});
