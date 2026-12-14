import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/growth-action/handler');
const { decidePayCode, payCodeQueue } = await import('../functions/shared/pay-code-review');
const call = (action: string, payload: any, sub = 'buyer') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string))
    .then(r => (action === 'createAgreementFromLink' && r?.id ? db.table('Agreement').get(r.id) ?? r : r));

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Ada', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0 });
  db.seed('User', { id: 'seller', firstName: 'Tunde', lastName: 'Bello', accountStatus: 'ACTIVE', lifetimeVolume: 0, reservedVolume: 0, identityId: 'idt' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Tunde Bello', createdAt: '2026-11-01T00:00:00Z' });
});

test('a new goods link gets a pay code and stays closed until the seller passes the checks', async () => {
  const link = await call('createPaymentLink', { title: 'Wireless headphones', amount: 45000, category: 'physical_goods' }, 'seller');
  assert.match(link.payCode, /^HEAD\d{2}$/);
  assert.equal(link.guardState, 'SETUP', 'no verified ID yet');
  await assert.rejects(call('createAgreementFromLink', { linkId: link.id }), /PAY_CODE_NOT_OPEN/);
});

test('services, open amounts and older links keep opening straight away', async () => {
  const service = await call('createPaymentLink', { title: 'Logo design', category: 'service_work' }, 'seller');
  assert.equal(service.guardState ?? null, null);
  assert.ok(service.payCode);
  const deal = await call('createAgreementFromLink', { linkId: service.id, amount: 20000, purpose: 'Logo for my shop' });
  assert.ok(deal.id);
  db.seed('PaymentLink', { id: 'old', ownerId: 'seller', title: 'Phone', amount: 5000, active: true, category: 'physical_goods' });
  assert.ok((await call('createAgreementFromLink', { linkId: 'old' })).id, 'a link made before pay codes is not closed');
});

test('a new verified seller’s code under the cap opens at once; an often-copied item still waits for staff', async () => {
  db.seed('User', { ...db.table('User').get('seller'), kycTier: 'NIN' });
  const link = await call('createPaymentLink', { title: 'Wireless headphones', amount: 45000, category: 'physical_goods' }, 'seller');
  assert.equal(link.guardState, 'LIVE', 'no photo and no staff wait for a verified new seller under the cap');
  const deal = await call('createAgreementFromLink', { linkId: link.id });
  assert.equal(deal.status, 'AWAITING_FUNDING');
  const phone = await call('createPaymentLink', { title: 'iPhone 11 case and phone', amount: 45000, category: 'physical_goods' }, 'seller');
  assert.equal(phone.guardState, 'REVIEW', 'phones and other often-copied items are always looked at');
});

test('a costly item needs a live photo, staff approve it, and buyers can pay; the order keeps where it came from', async () => {
  db.seed('User', { ...db.table('User').get('seller'), kycTier: 'NIN', completedCount: 6, trustScore: 70 });
  const link = await call('createPaymentLink', { title: 'Wireless headphones', amount: 300000, category: 'physical_goods' }, 'seller');
  assert.equal(link.guardState, 'PROOF', 'above the photo price a live photo is needed');
  const { code } = await call('payCodeChallenge', { linkId: link.id }, 'seller');
  assert.match(code, /^[A-Z2-9]{4}$/);
  await assert.rejects(call('submitPayCodeProof', { linkId: link.id, photo: 'storefronts/idt/listing/1.jpg' }, 'seller'), /INVALID_MEDIA_KEY/);
  const sent = await call('submitPayCodeProof', { linkId: link.id, photo: 'storefronts/idt/paycode/1.jpg' }, 'seller');
  assert.equal(sent.link.guardState, 'REVIEW');
  const queue = await payCodeQueue(db.client());
  assert.equal(queue.rows.length, 1);
  assert.equal(queue.rows[0].proofCode, code);
  assert.equal(queue.rows[0].seller.band, 'GOOD');
  const told: string[] = [];
  await decidePayCode(db.client(), { id: 'staff', name: 'Staff' }, { linkId: link.id, decision: 'APPROVE' }, async (userId) => { told.push(userId); });
  assert.deepEqual(told, ['seller']);
  assert.equal(db.table('PaymentLink').get(link.id)!.guardState, 'LIVE');
  const deal = await call('createAgreementFromLink', { linkId: link.id, channel: 'VIDEO' });
  assert.equal(deal.paymentLinkChannel, 'VIDEO');
  await assert.rejects(decidePayCode(db.client(), { id: 'staff', name: 'Staff' }, { linkId: link.id, decision: 'REJECT' }, async () => {}), /ALREADY_DECIDED/);
});

test('a new seller cannot take more than the new-account limit through one code', async () => {
  db.seed('User', { ...db.table('User').get('seller'), kycTier: 'NIN' });
  db.seed('PaymentLink', { id: 'big', ownerId: 'seller', title: 'Generator', amount: 60000, active: true, category: 'physical_goods', guardState: 'LIVE', payCode: 'GENE10' });
  await assert.rejects(call('createAgreementFromLink', { linkId: 'big' }), /PAY_CODE_LIMIT/);
});

test('a payout account in someone else’s name blocks the code', async () => {
  db.seed('User', { ...db.table('User').get('seller'), kycTier: 'NIN', legalFirstName: 'Tunde', legalLastName: 'Bello' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Musa Ibrahim', createdAt: '2026-11-01T00:00:00Z' });
  const status = await call('payCodeStatus', { linkId: (await call('createPaymentLink', { title: 'Phone case', amount: 5000 }, 'seller')).id }, 'seller');
  assert.ok(status.guard.blockers.includes('PAYOUT_NOT_IN_NAME'), JSON.stringify(status.guard.blockers));
});

test('a seller sees why a payout failed, and may ask for another try once the automatic tries are used up', async () => {
  db.seed('Agreement', { id: 'g', shortCode: '7KQ2M', recipientId: 'seller', senderId: 'buyer', participants: ['buyer', 'seller'], status: 'PROCESSING_RELEASE', amount: 450000, recipientAccountNumber: '0123456789', recipientBankCode: '044', payoutHold: true, payoutHoldReason: 'PAYOUT_FAILED' });
  for (const m of [200, 100, 10]) db.seed('Payout', { id: `p${m}`, agreementId: 'g', status: 'FAILED', amount: 449950, fee: 50, failureReason: 'Account restricted', createdAt: new Date(Date.now() - m * 60_000).toISOString() });
  const f = await call('payoutFailure', { agreementId: 'g' }, 'seller');
  assert.equal(f.reason, 'Account restricted');
  assert.equal(f.amount, 450000);
  assert.equal(f.last4, '6789');
  assert.equal(f.mayRetry, true);
  await assert.rejects(call('payoutFailure', { agreementId: 'g' }, 'buyer'), /NOT_FOUND/);
  assert.deepEqual(await call('retryPayout', { agreementId: 'g' }, 'seller'), { retrying: true });
  const a = db.table('Agreement').get('g')!;
  assert.equal(a.payoutHold, false);
  assert.equal(a.payoutAttemptsBase, 3);
  await assert.rejects(call('retryPayout', { agreementId: 'g' }, 'seller'), /NOT_FAILED|STILL_TRYING|TOO_SOON/);
});

test('money coming lists the seller’s held deals by day', async () => {
  db.seed('Agreement', { id: 'h', recipientId: 'seller', senderId: 'buyer', participants: ['buyer', 'seller'], status: 'FUNDED', amount: 45000, description: 'Headphones', expectedReleaseDate: new Date(Date.now() + 2 * 86400_000).toISOString().slice(0, 10), createdAt: new Date().toISOString() });
  db.seed('Agreement', { id: 'x', recipientId: 'other', senderId: 'buyer', participants: ['buyer', 'other'], status: 'FUNDED', amount: 99000, createdAt: new Date().toISOString() });
  const r = await call('moneyComing', {}, 'seller');
  assert.deepEqual(r.items.map((i: any) => i.id), ['h']);
  assert.equal(r.nextDaysTotal, 45000);
});
