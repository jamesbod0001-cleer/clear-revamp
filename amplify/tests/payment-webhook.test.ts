import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { marshall } from '@aws-sdk/util-dynamodb';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';
const db = new FakeDb();
const client = db.client();
(globalThis as any).__fakeClient = client;
const { handler } = await import('../functions/flutterwave-webhook/handler');
const send = async (type: string, data: any) => {
  const body = JSON.stringify({ type, data });
  return handler({ body, headers: { 'Flutterwave-Signature': createHmac('sha256', 'hash').update(body).digest('base64') } }, {} as any, () => {}) as any;
};
const id = 'abcd1234-ffff', reference = 'abcd1234-ref';
const charge = { id: 'chg_1', amount: 1250, currency: 'NGN', reference, status: 'succeeded', meta: { cleer_agreement_id: id } };
function seed() {
  db.seed('Agreement', { id, status: 'AWAITING_FUNDING', amount: 1000, currency: 'NGN', senderId: 'buyer', recipientId: 'seller', initiatorRole: 'SENDER', acceptedAt: '2026-01-01T00:00:00Z', disbursementType: 'ONE_TIME' });
  db.seed('Transaction', { id: 'tx', agreementId: id, reference, amount: 1000, status: 'PENDING', flutterwaveId: 'chg_1' });
  installFlutterwave({ charges: { chg_1: charge }, transferRecords: { trf_1: { id: 'trf_1', reference: 'p-ref', amount: 1000, destination_currency: 'NGN', status: 'SUCCESSFUL' } }, refundRecords: { 'flw-r2': { id: 'flw-r2', charge_id: 'chg_1', amount_refunded: 600, status: 'succeeded' } } });
}
beforeEach(() => { db.tables.clear(); seed(); });

test('a webhook retries incomplete funding even after the transaction committed success', async () => {
  const real = client.graphql; let once = true;
  client.graphql = async (args: any) => {
    if (once && args.query.includes('updateAgreement(')) { once = false; return { errors: [{ errorType: 'Unavailable' }] } as any; }
    return real(args);
  };
  try {
    assert.equal((await send('charge.completed', charge)).statusCode, 500);
    assert.equal(db.table('Transaction').get('tx')!.status, 'SUCCESSFUL');
    assert.equal(db.table('Agreement').get(id)!.status, 'AWAITING_FUNDING');
    assert.equal((await send('charge.completed', charge)).statusCode, 200);
    const a = db.table('Agreement').get(id)!;
    assert.equal(a.status, 'IN_PROGRESS'); assert.ok(a.fundedAt); assert.ok(a.deliverBy);
    await send('charge.completed', charge);
    assert.equal(db.table('Agreement').get(id)!.fundedAt, a.fundedAt);
  } finally { client.graphql = real; }
});

test('a cancelled phone transaction can settle late without reopening a cancelled agreement', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get(id), status: 'CANCELLED' });
  db.seed('Transaction', { ...db.table('Transaction').get('tx'), status: 'CANCELLED' });
  await send('charge.completed', charge); await send('charge.completed', charge);
  assert.equal(db.table('Transaction').get('tx')!.status, 'SUCCESSFUL');
  assert.equal(db.table('Agreement').get(id)!.status, 'CANCELLED');
  assert.equal(db.rows('ExceptionCase').length, 1);
});

test('duplicate successful charges hold the agreement instead of silently consuming excess funds', async () => {
  await send('charge.completed', charge);
  const second = { ...charge, id: 'chg_2', reference: 'abcd1234-second' };
  db.seed('Transaction', { id: 'tx2', agreementId: id, reference: second.reference, amount: 1000, status: 'PENDING', flutterwaveId: 'chg_2' });
  installFlutterwave({ charges: { chg_2: second } });
  await send('charge.completed', second);
  assert.equal(db.table('Agreement').get(id)!.payoutHoldReason, 'DUPLICATE_COLLECTION');
  assert.equal(db.rows('ExceptionCase').length, 1);
});

test('payout projection resumes after a partial failure, and late failure cannot erase success', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get(id), status: 'PROCESSING_RELEASE' });
  db.seed('Payout', { id: 'p', reference: 'p-ref', agreementId: id, amount: 1000, currency: 'NGN', status: 'PENDING', flutterwaveId: 'trf_1' });
  const data = { id: 'trf_1', reference: 'p-ref', amount: 1000, destination_currency: 'NGN', status: 'SUCCESSFUL' };
  const real = client.graphql; let once = true;
  client.graphql = async (args: any) => {
    if (once && args.query.includes('updateAgreement(')) { once = false; return { errors: [{ errorType: 'Unavailable' }] } as any; }
    return real(args);
  };
  try {
    assert.equal((await send('transfer.disburse', data)).statusCode, 500);
    assert.equal(db.table('Payout').get('p')!.status, 'SUCCESSFUL');
    assert.equal((await send('transfer.disburse', data)).statusCode, 200);
    assert.equal(db.table('Agreement').get(id)!.status, 'RELEASED');
    await send('transfer.disburse', { ...data, status: 'FAILED' });
    assert.equal(db.table('Payout').get('p')!.status, 'SUCCESSFUL');
    assert.equal((await send('transfer.disburse', { ...data, reference: 'wrong-reference' })).statusCode, 500);
  } finally { client.graphql = real; }
});

test('partial refund callbacks match provider IDs rather than the first refund on a charge', async () => {
  for (const [id, amount] of [['r1', 400], ['r2', 600]] as const) db.seed('Refund', { id, agreementId: 'abcd1234-ffff', transactionId: 'tx', chargeId: 'chg_1', flutterwaveRefundId: `flw-${id}`, amount, currency: 'NGN', status: 'PENDING' });
  await send('refund.completed', { id: 'flw-r2', charge_id: 'chg_1', amount_refunded: 600, status: 'succeeded' });
  assert.equal(db.table('Refund').get('r1')!.status, 'PENDING');
  assert.equal(db.table('Refund').get('r2')!.status, 'SUCCESSFUL');
  await send('refund.completed', { id: 'unknown', charge_id: 'chg_1', amount_refunded: 600, status: 'succeeded' });
  assert.equal(db.table('Refund').get('r1')!.status, 'PENDING');
});

test('a valid delayed callback never resets a disputed agreement', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get(id), status: 'DISPUTED' });
  await send('charge.completed', charge);
  assert.equal(db.table('Agreement').get(id)!.status, 'DISPUTED');
});

test('a transfer already accepted by the provider preserves a new dispute and raises a review', async () => {
  db.seed('Agreement', { ...db.rows('Agreement')[0], status: 'DISPUTED' });
  db.seed('Payout', { id: 'p', reference: 'p-ref', agreementId: id, amount: 1000, currency: 'NGN', status: 'PENDING', flutterwaveId: 'trf_1' });
  const data = { id: 'trf_1', reference: 'p-ref', amount: 1000, destination_currency: 'NGN', status: 'SUCCESSFUL' };
  await send('transfer.disburse', data); await send('transfer.disburse', data);
  assert.equal(db.rows('Agreement')[0].status, 'DISPUTED');
  assert.equal(db.rows('Payout')[0].status, 'SUCCESSFUL');
  assert.equal(db.rows('ExceptionCase').length, 1);
});

test('an underpaid charge is never funded, raises one refund review and tells the buyer', async () => {
  const short = { ...charge, amount: 400 };
  installFlutterwave({ charges: { chg_1: short } });
  assert.equal((await send('charge.completed', short)).statusCode, 200);
  assert.equal(db.table('Agreement').get(id)!.status, 'AWAITING_FUNDING');
  await send('charge.completed', short);
  const cases = db.rows('ExceptionCase').filter(c => c.id === 'FUNDING-REJECTED-chg_1');
  assert.equal(cases.length, 1);
  assert.match(cases[0].summary, /UNDERPAID/);
  assert.equal(db.rows('Activity').filter(r => r.userId === 'buyer').length, 1, 'buyer told once');
});

test('a late payment on a closed agreement tells the buyer it will be refunded', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get(id)!, status: 'CANCELLED', cancelReason: 'PAY_EXPIRED' });
  await send('charge.completed', charge);
  assert.equal(db.table('Agreement').get(id)!.status, 'CANCELLED');
  assert.ok(db.table('ExceptionCase').get('LATE-PAYMENT-tx'));
  assert.equal(db.rows('Activity').filter(r => r.userId === 'buyer').length, 1);
});

test('a failed transfer is recorded whatever the status casing', async () => {
  db.seed('Payout', { id: 'p', reference: 'p-ref', agreementId: id, amount: 1000, currency: 'NGN', status: 'PENDING', flutterwaveId: 'trf_1' });
  installFlutterwave({ transferRecords: { trf_1: { id: 'trf_1', reference: 'p-ref', amount: 1000, destination_currency: 'NGN', status: 'failed' } } });
  await send('transfer.disburse', { id: 'trf_1', reference: 'p-ref' });
  assert.equal(db.table('Payout').get('p')!.status, 'FAILED');
});

test('a transfer handed to the provider before its id was known settles from the webhook by its reference', async () => {
  db.seed('Payout', { id: 'INSURE-a1', reference: 'INSURE-a1', agreementId: 'INSURANCE', amount: 1000, currency: 'NGN', status: 'PENDING', flutterwaveId: 'requested_INSURE-a1' });
  installFlutterwave({ transferRecords: { trf_1: { id: 'trf_1', reference: 'INSURE-a1', amount: 1000, destination_currency: 'NGN', status: 'SUCCESSFUL' } } });
  assert.equal((await send('transfer.disburse', { id: 'trf_1', reference: 'INSURE-a1' })).statusCode, 200);
  assert.equal(db.table('Payout').get('INSURE-a1')!.status, 'SUCCESSFUL');
});

test('a superseded checkout payment never funds the edited deal, even on webhook replay', async () => {
  db.seed('Transaction', { ...db.table('Transaction').get('tx'), status: 'CANCELLED', lastUpdatedBy: 'SYSTEM:SUPERSEDED_CHECKOUT' });
  assert.equal((await send('charge.completed', charge)).statusCode, 200);
  assert.equal((await send('charge.completed', charge)).statusCode, 200);
  assert.equal(db.table('Agreement').get(id)!.status, 'AWAITING_FUNDING');
  assert.equal(db.table('Transaction').get('tx')!.status, 'CANCELLED');
  assert.equal(db.rows('ExceptionCase').length, 1);
  assert.equal(db.rows('ExceptionCase')[0].id, 'SUPERSEDED-COLLECTION-chg_1');
});

test('a payment on a replaced checkout tells the buyer once that it did not pay for the deal', async () => {
  db.seed('Transaction', { ...db.table('Transaction').get('tx'), status: 'CANCELLED', lastUpdatedBy: 'SYSTEM:SUPERSEDED_CHECKOUT', owner: 'buyer' });
  const { refreshCollection } = await import('../functions/shared/collection-refresh');
  await send('charge.completed', charge);
  await send('charge.completed', charge);
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  const told = db.rows('Activity').filter(r => r.userId === 'buyer');
  assert.equal(told.length, 1, 'once per charge, whichever path sees it');
  assert.equal(told[0].type, 'PAYMENT');
  assert.equal(told[0].entityId, id);
  assert.match(told[0].supportingText, /old payment page/);
  assert.match(told[0].supportingText, /hasn’t paid for the deal/);
  // No refund starts by itself: staff return it from the case, as the message says.
  assert.match(told[0].supportingText, /send it back to you, or our support team will contact you/);
  assert.equal(db.rows('Refund').length, 0);
  assert.equal(db.table('Agreement').get(id)!.status, 'AWAITING_FUNDING');
});

test('a duplicate-payment hold staff lifted stays lifted when the payment is checked again', async () => {
  await send('charge.completed', charge);
  const second = { ...charge, id: 'chg_2', reference: 'abcd1234-second' };
  db.seed('Transaction', { id: 'tx2', agreementId: id, reference: second.reference, amount: 1000, status: 'PENDING', flutterwaveId: 'chg_2' });
  installFlutterwave({ charges: { chg_2: second } });
  await send('charge.completed', second);
  assert.equal(db.table('Agreement').get(id)!.payoutHold, true);
  // Staff refunded the extra payment and lifted the hold. The provider sends the event again.
  db.seed('Agreement', { ...db.table('Agreement').get(id), payoutHold: false, payoutHoldReason: null });
  await send('charge.completed', second);
  assert.equal(db.table('Agreement').get(id)!.payoutHold, false);
  // A charge repeating the first payment's reference is held once, the same way.
  const repeat = { ...charge, id: 'chg_3' };
  installFlutterwave({ charges: { chg_3: repeat } });
  const { settleFunding } = await import('../functions/shared/payment-settlement');
  await settleFunding(client, 'tx', 'chg_3');
  assert.equal(db.table('Agreement').get(id)!.payoutHoldReason, 'DUPLICATE_COLLECTION');
  db.seed('Agreement', { ...db.table('Agreement').get(id), payoutHold: false, payoutHoldReason: null });
  await settleFunding(client, 'tx', 'chg_3');
  assert.equal(db.table('Agreement').get(id)!.payoutHold, false);
});

test('a card payment whose webhook never came is settled by the payment check, from Flutterwave’s answer only', async () => {
  const { refreshCollection } = await import('../functions/shared/collection-refresh');
  const ref = 'a'.repeat(32), txId = `HOSTED-COL-${ref}`;
  db.table('Transaction').delete('tx');
  db.seed('Transaction', { id: txId, agreementId: id, reference: ref, amount: 1250, gatewayFee: 250, status: 'PENDING', flutterwaveId: `hosted_${ref}`, owner: 'buyer', paymentMethodType: 'CARD' });
  const hosted: any = { id: 991, tx_ref: ref, amount: 1250, currency: 'NGN', status: 'pending', meta: { cleer_agreement_id: id } };
  const previousKey = process.env.FLW_V3_SECRET_KEY, realFetch = globalThis.fetch;
  process.env.FLW_V3_SECRET_KEY = 'fake-test-key';
  globalThis.fetch = (async (url: string, init?: RequestInit) => String(url).includes('/v3/transactions/verify_by_reference')
    ? new Response(JSON.stringify({ status: 'success', data: hosted }), { status: 200 }) : realFetch(url, init)) as typeof fetch;
  try {
    // The buyer is back from the card page and the app asks (clientWrite updateTransaction runs refreshCollection).
    // Flutterwave has not confirmed it: whatever the app thinks, nothing is marked paid.
    await refreshCollection(client, txId, 'token', 'sandbox');
    assert.equal(db.table('Transaction').get(txId)!.status, 'PENDING');
    assert.equal(db.table('Agreement').get(id)!.status, 'AWAITING_FUNDING');
    hosted.status = 'successful';
    await refreshCollection(client, txId, 'token', 'sandbox');
    assert.equal(db.table('Transaction').get(txId)!.status, 'SUCCESSFUL');
    assert.equal(db.table('Transaction').get(txId)!.flutterwaveId, 'v3_991');
    assert.equal(db.table('Agreement').get(id)!.status, 'IN_PROGRESS');
  } finally {
    globalThis.fetch = realFetch;
    if (previousKey === undefined) delete process.env.FLW_V3_SECRET_KEY; else process.env.FLW_V3_SECRET_KEY = previousKey;
  }
});

test('the webhook and the payment check store the same fee for the same charge, so the refund is the same', async () => {
  const { refreshCollection } = await import('../functions/shared/collection-refresh');
  const { handler: refunds } = await import('../functions/process-refund/handler');
  // Flutterwave's own fee breakdown on the verified charge. Its app fee is not the ₦250 fee the buyer was charged.
  const withFees = { ...charge, fees: [{ type: 'app', amount: 17.5 }] };
  const outcome = async (settle: () => Promise<unknown>) => {
    db.tables.clear(); seed();
    db.seed('Transaction', { ...db.table('Transaction').get('tx'), gatewayFee: 250 });
    const flw = installFlutterwave({ charges: { chg_1: withFees } });
    await settle();
    const paid = { ...db.table('Agreement').get(id)!, participants: ['buyer', 'seller'] };
    const cancelled = { ...paid, status: 'CANCELLED', cancelReason: 'MUTUAL', cancelledAt: new Date().toISOString() };
    db.seed('Agreement', cancelled);
    await refunds({ Records: [{ eventName: 'MODIFY', dynamodb: { SequenceNumber: '1', OldImage: marshall(paid, { removeUndefinedValues: true }),
      NewImage: marshall(cancelled, { removeUndefinedValues: true }) } }] } as any, {} as any, () => {});
    return { fee: db.table('Transaction').get('tx')!.gatewayFee, refunds: flw.refunds.map(r => r.amount) };
  };
  const byWebhook = await outcome(() => send('charge.completed', withFees));
  const byCheck = await outcome(() => refreshCollection(client, 'tx', 'token', 'sandbox'));
  assert.deepEqual(byWebhook, byCheck);
  assert.deepEqual(byCheck, { fee: 250, refunds: [1000] }, 'charged 1,250 less the 250 fee');
});

test('a late payment on a cancelled deal starts its refund through the normal refund path, once', async () => {
  const { refreshCollection } = await import('../functions/shared/collection-refresh');
  const { handler: refunds } = await import('../functions/process-refund/handler');
  const closed = { ...db.table('Agreement').get(id)!, status: 'CANCELLED', cancelReason: 'PAY_EXPIRED', cancelledAt: '2026-01-02T00:00:00Z', participants: ['buyer', 'seller'] };
  db.seed('Agreement', closed);
  db.seed('Transaction', { ...db.table('Transaction').get('tx'), gatewayFee: 250 });
  const flw = installFlutterwave({ charges: { chg_1: charge } });
  await send('charge.completed', charge);
  const asked = db.table('Agreement').get(id)!;
  assert.equal(asked.status, 'CANCELLED');
  assert.ok(asked.refundRequestedAt, 'the refund is requested, as staff’s “Issue refund” does');
  // The agreement stream hands the change to process-refund.
  const stream = (o: any, n: any) => ({ Records: [{ eventName: 'MODIFY', dynamodb: { SequenceNumber: '1',
    OldImage: marshall(o, { removeUndefinedValues: true }), NewImage: marshall(n, { removeUndefinedValues: true }) } }] }) as any;
  await refunds(stream(closed, asked), {} as any, () => {});
  assert.equal(flw.refunds.length, 1);
  assert.equal(flw.refunds[0].amount, 1000, 'charged 1,250 less the 250 fee, as for any refund');
  const told = db.rows('Activity').filter(r => r.userId === 'buyer').map(r => r.supportingText);
  assert.ok(told.some(t => /arrived after this deal closed/.test(t) && /started sending it back/.test(t)), 'the buyer is told it is going back');
  assert.match(db.table('ExceptionCase').get('LATE-PAYMENT-tx')!.suggestedAction, /started automatically/);
  // The webhook again, the payment check and a replayed stream record never ask for or send a second refund.
  await send('charge.completed', charge);
  await refreshCollection(client, 'tx', 'token', 'sandbox');
  assert.equal(db.table('Agreement').get(id)!.refundRequestedAt, asked.refundRequestedAt);
  await refunds(stream(closed, asked), {} as any, () => {});
  assert.equal(flw.refunds.length, 1);
  assert.equal(db.rows('Refund').length, 1);
});

test('a late payment on a deal closed without a reason is left to staff, and the buyer is told that', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get(id)!, status: 'CANCELLED' });
  await send('charge.completed', charge);
  assert.equal(db.table('Agreement').get(id)!.refundRequestedAt, undefined);
  assert.ok(db.table('ExceptionCase').get('LATE-PAYMENT-tx'));
  const told = db.rows('Activity').filter(r => r.userId === 'buyer');
  assert.equal(told.length, 1);
  assert.match(told[0].supportingText, /Our team will send it back to you, or our support team will contact you/);
});
