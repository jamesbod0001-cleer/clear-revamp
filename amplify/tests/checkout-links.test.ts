import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/growth-action/handler');
const { handler: preview } = await import('../functions/preview-agreement/handler');
const { assertPayable } = await import('../functions/shared/payment-eligibility');
const { lagosDay, dayRowId } = await import('../functions/shared/limits');
const { acceptBuyerInvitation, sweepCancellations } = await import('../functions/shared/cancel');
const call = (action: string, payload: any, sub = 'buyer') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string))
    // Checkout answers with the id only; read back what was stored.
    .then(r => (action === 'createAgreementFromLink' && r?.id ? db.table('Agreement').get(r.id) ?? r : r));

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Ada', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0 });
  db.seed('User', { id: 'seller', firstName: 'Tunde', lastName: 'Bello', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0 });
  for (let i = 0; i < 5; i++) db.seed('PayoutDestination', { accountNumber: `999000000${i}`, bankCode: '058', userId: `someone-${i}` });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Tunde Bello', createdAt: '2026-11-01T00:00:00Z' });
  db.seed('PaymentLink', { id: 'l', ownerId: 'seller', title: 'Phone', amount: 5000, active: true, category: 'physical_goods' });
});

test('an agreement from a payment link is payable straight away and pays the seller’s own account', async () => {
  const a = await call('createAgreementFromLink', { linkId: 'l' });
  assert.equal(a.recipientAccountNumber, '0123456789', 'found even with other accounts in the table');
  assert.ok(a.acceptedAt && a.payBy, 'the seller’s published link counts as acceptance');
  await assertPayable(db.client(), db.table('Agreement').get(a.id), 'buyer');
});

test('no payout account means no checkout', async () => {
  db.table('PayoutDestination').delete('0123456789044');
  await assert.rejects(call('createAgreementFromLink', { linkId: 'l' }), /SELLER_NO_PAYOUT/);
});

test('open payment links enforce the amount cap before creating an agreement', async () => {
  db.seed('PaymentLink', { id: 'open', ownerId: 'seller', title: 'Order', active: true });

  await assert.rejects(
    call('createAgreementFromLink', { linkId: 'open', amount: 500001 }),
    /OPEN_LINK_LIMIT/,
  );
  await assert.rejects(
    call('createAgreementFromLink', { linkId: 'open', amount: 'Infinity' }),
    /INVALID_AMOUNT/,
  );
  assert.equal(db.table('Agreement').size, 0);

  const atLimit = await call('createAgreementFromLink', { linkId: 'open', amount: 500000, purpose: 'Payment for a freezer' });
  assert.equal(atLimit.amount, 500000);
});

test('a fixed-price link may exceed the open payment link cap', async () => {
  db.seed('PaymentLink', { id: 'fixed', ownerId: 'seller', title: 'Order', amount: 700000, active: true });
  const agreement = await call('createAgreementFromLink', { linkId: 'fixed', amount: 100 });
  assert.equal(agreement.amount, 700000);
});


test('open links require a purpose and block payment until the named seller accepts', async () => {
  db.seed('PaymentLink', { id: 'open', ownerId: 'seller', title: 'Order', active: true });
  await assert.rejects(
    call('createAgreementFromLink', { linkId: 'open', amount: 5000, purpose: '   ' }),
    /PAYMENT_PURPOSE_REQUIRED/,
  );
  const agreement = await call('createAgreementFromLink', {
    linkId: 'open', amount: 5000, purpose: '  Repair a fan  ',
  });
  assert.equal(agreement.description, 'Repair a fan');
  assert.equal(agreement.status, 'AWAITING_RECIPIENT');
  assert.equal(Date.parse(agreement.acceptBy) - Date.parse(agreement.createdAt), 24 * 60 * 60 * 1000);
  await assert.rejects(assertPayable(db.client(), agreement, 'buyer'), /NOT_PAYABLE/);

  const request = { shortCode: agreement.shortCode, payoutAccountNumber: '0123456789', payoutBankCode: '044' };
  await assert.rejects(acceptBuyerInvitation(db.client(), 'other', request), /LINK_UNAVAILABLE/);
  const viewAs = (sub: string) => Promise.resolve(preview({
    arguments: { shortCode: agreement.shortCode }, identity: { sub },
  } as any, {} as any, () => {}));
  await assert.rejects(viewAs('other'), /no longer available/);
  assert.equal((await viewAs('seller') as any).description, 'Repair a fan');
  const accepted = await acceptBuyerInvitation(db.client(), 'seller', request);
  assert.equal(accepted.accepted, true);
  await assertPayable(db.client(), db.table('Agreement').get(agreement.id), 'buyer');
});

test('an unanswered open link expires without a charge', async () => {
  db.seed('PaymentLink', { id: 'open', ownerId: 'seller', title: 'Order', active: true });
  const agreement = await call('createAgreementFromLink', {
    linkId: 'open', amount: 5000, purpose: 'Order of fabrics',
  });
  const pending = db.table('Agreement').get(agreement.id);
  assert.ok(pending);
  pending.acceptBy = new Date(Date.now() - 1000).toISOString();
  await assert.rejects(acceptBuyerInvitation(db.client(), 'seller', {
    shortCode: agreement.shortCode, payoutAccountNumber: '0123456789', payoutBankCode: '044',
  }), /LINK_EXPIRED/);

  await sweepCancellations(db.client());
  const expired = db.table('Agreement').get(agreement.id);
  assert.ok(expired);
  assert.equal(expired.status, 'CANCELLED');
  assert.equal(expired.cancelReason, 'UNPAID');
  assert.equal(db.table('Transaction').size, 0);
});

test('monthly service links start just one agreement per buyer and Nigeria month', async () => {
  const { retainerPeriod } = await import('../functions/shared/retainer-period');
  assert.equal(retainerPeriod('2026-10-31T22:59:59.999Z').month, '2026-10');
  assert.equal(retainerPeriod('2026-10-31T23:00:00.000Z').month, '2026-11');
  const period = retainerPeriod(new Date().toISOString());
  await assert.rejects(call('createPaymentLink', { title: 'Design retainer', monthlyRetainer: true }, 'seller'), /INVALID_AMOUNT/);
  const link = await call('createPaymentLink', { title: 'Design retainer', amount: 4200, monthlyRetainer: true }, 'seller');
  assert.equal(link.category, 'service_work');
  assert.equal(link.monthlyRetainer, true);

  await assert.rejects(call('createAgreementFromLink', { linkId: link.id, retainerMonth: '2024-10' }), /RETAINER_MONTH_CHANGED/);
  const payload = { linkId: link.id, retainerMonth: period.month, amount: 100 };
  const [first, retry] = await Promise.all([
    call('createAgreementFromLink', payload),
    call('createAgreementFromLink', payload),
  ]);
  assert.equal(first.id, retry.id);
  assert.equal(db.table('Agreement').size, 1);
  assert.equal(first.amount, 4200);
  assert.equal(first.payBy, period.endsAt);
  assert.equal(first.deliverBy, period.dueAt);
  assert.equal(first.expectedReleaseDate, undefined);
  await assertPayable(db.client(), first, 'buyer');

  await call('setPaymentLinkActive', { id: link.id, active: false }, 'seller');
  await assert.rejects(call('createAgreementFromLink', payload), /UNAVAILABLE/);
});

test('a payment confirmed after a retainer month ends starts one refund, less the payment fee', async () => {
  const { settleFunding } = await import('../functions/shared/payment-settlement');
  const { refundBreakdown } = await import('../functions/shared/rules');
  db.seed('Agreement', {
    id: 'monthly', status: 'CANCELLED', cancelReason: 'PAY_EXPIRED', retainerMonth: '2024-10',
    payBy: '2024-10-31T23:00:00.000Z', paymentLinkId: 'l',
  });
  db.seed('Transaction', { id: 'late-month', status: 'PENDING', agreementId: 'monthly' });
  const result = await settleFunding(db.client(), 'late-month', 'charge-month');
  assert.equal(result.agreement.cancelReason, 'RETAINER_EXPIRED');
  assert.equal(result.late, false);
  const retry = await settleFunding(db.client(), 'late-month', 'charge-month');
  assert.equal(retry.agreement.refundRequestedAt, result.agreement.refundRequestedAt);
  // The buyer paid late: the payment fee is not returned, the same as their own cancellation, and no seller is charged.
  const b = refundBreakdown({ paid: 4284, gatewayFee: 84, reason: 'RETAINER_EXPIRED' });
  assert.deepEqual([b.refund, b.feeKept, b.recoverFromSeller], [4200, 84, 0]);
});

test('link checkout answers with the deal id only, never the seller’s bank details', async () => {
  const raw = JSON.parse(await Promise.resolve(handler({ identity: { sub: 'buyer' }, arguments: { action: 'createAgreementFromLink', payload: JSON.stringify({ linkId: 'l' }) } } as any, {} as any, () => {})) as string);
  assert.deepEqual(Object.keys(raw), ['id']);
});

test('a buyer blocked by the seller’s limit is told so without the seller’s figures, and the seller is told once', async () => {
  const a = await call('createAgreementFromLink', { linkId: 'l' });
  db.seed('User', { ...db.table('User').get('seller'), kycTier: 'PHONE', lifetimeVolume: 48000 });
  db.seed('VolumeLedger', { id: dayRowId('seller'), userId: 'seller', agreementId: `DAY#${lagosDay()}`, amount: 48000, status: 'COUNTED' });
  db.seed('User', { ...db.table('User').get('buyer'), kycTier: 'NIN' });
  const attempt = () => assertPayable(db.client(), db.table('Agreement').get(a.id), 'buyer');
  await assert.rejects(attempt(), (e: Error) => e.name === 'SELLER_LIMIT_REACHED' && /^SELLER_LIMIT_REACHED\|The seller cannot take this payment yet\./.test(e.message) && !/₦|NIN/.test(e.message));
  await assert.rejects(attempt(), /SELLER_LIMIT_REACHED/);
  const told = db.rows('Activity').filter(r => r.userId === 'seller' && r.entityId === a.id);
  assert.equal(told.length, 1);
  assert.match(told[0].supportingText, /Verify your NIN/);
  assert.equal(db.rows('Activity').filter(r => r.userId === 'buyer' && r.id === told[0].id).length, 0);
});

test('a buyer over their own limit still gets their own limit message', async () => {
  const a = await call('createAgreementFromLink', { linkId: 'l' });
  db.seed('User', { ...db.table('User').get('seller'), kycTier: 'NIN' });
  db.seed('User', { ...db.table('User').get('buyer'), kycTier: 'PHONE', lifetimeVolume: 48000 });
  db.seed('VolumeLedger', { id: dayRowId('buyer'), userId: 'buyer', agreementId: `DAY#${lagosDay()}`, amount: 48000, status: 'COUNTED' });
  await assert.rejects(assertPayable(db.client(), db.table('Agreement').get(a.id), 'buyer'), /LIMIT_EXCEEDED\|.*Verify your NIN to continue\./);
});

test('a payment link is saved as the product or service the seller chose, and the buyer’s deal follows it', async () => {
  const service = await call('createPaymentLink', { title: 'Logo design', category: 'service_work' }, 'seller');
  assert.equal(service.category, 'service_work');
  const deal = await call('createAgreementFromLink', { linkId: service.id, amount: 20000, purpose: 'Logo for my shop' });
  assert.equal(deal.category, 'service_work');
  const goods = await call('createPaymentLink', { title: 'Ankara fabric', amount: 5000, category: 'physical_goods' }, 'seller');
  assert.equal(goods.category, 'physical_goods');
  const older = await call('createPaymentLink', { title: 'Old app link', amount: 5000 }, 'seller');
  assert.equal(older.category, 'physical_goods', 'apps that send no choice keep making goods links');
  await assert.rejects(call('createPaymentLink', { title: 'Odd', amount: 5000, category: 'crypto' }, 'seller'), /INVALID_CATEGORY/);
  await assert.rejects(call('createPaymentLink', { title: 'Retainer', amount: 5000, monthlyRetainer: true, category: 'physical_goods' }, 'seller'), /INVALID_CATEGORY/);
  await assert.rejects(call('createPaymentLink', { title: 'Coaching', amount: 5000, category: 'service_work', deliveryEnabled: true, pickup: {}, weightKg: 1 }, 'seller'), /COURIER_NOT_OFFERED/);
});

test('payment link retry keeps the original order after a lost response; stale displayed prices are rejected',async()=>{
  const p={linkId:'l',expectedAmount:5000,requestId:'a1234567-1234-1234-1234-123456789012'};
  await assert.rejects(call('createAgreementFromLink',{...p,expectedAmount:4999}),/PRICE_CHANGED/);
  const a=await call('createAgreementFromLink',p);
  db.table('PaymentLink').get('l')!.active=false;
  const b=await call('createAgreementFromLink',p);
  assert.equal(a.id,b.id);
  assert.equal(db.table('Agreement').size,1);
});
