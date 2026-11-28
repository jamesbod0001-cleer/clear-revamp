import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/client-write/handler');
const create = (input: any, sub = 'buyer') => handler({ identity: { sub }, arguments: { action: 'createAgreement', input: JSON.stringify(input) } });
const base = { initiatorRole: 'SENDER', amount: 5000, currency: 'NGN', disbursementType: 'ONE_TIME', category: 'physical_goods', description: 'Phone', expectedReleaseDate: '2030-01-01', recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING' };
beforeEach(() => {
  db.tables.clear();
  for (const id of ['buyer', 'seller']) db.seed('User', { id, firstName: id });
  db.seed('User', { id: 'invitee', firstName: 'Ada', phoneNumber: '+2348030000000', isPhoneVerified: true });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Seller' });
});

test('a buyer offer is created, configured and published in one call, with the caller as buyer', async () => {
  const out = JSON.parse(await create({ agreement: { ...base, senderId: 'someone-else', status: 'FUNDED', initiatorId: 'x', serviceKind: 'RIDER_DELIVERY' }, options: { feeBearer: 'SPLIT', invitedPhone: '+2348030000000' } }));
  const a = db.table('Agreement').get(out.id)!;
  assert.equal(a.status, 'AWAITING_RECIPIENT');
  assert.equal(a.senderId, 'buyer'); assert.equal(a.initiatorId, 'buyer');
  assert.deepEqual(a.participants, ['buyer']);
  assert.equal('recipientId' in a, false, 'null index keys are refused by DynamoDB');
  assert.equal(a.serviceKind ?? null, null);
  assert.equal(a.feeBearer, 'SPLIT'); assert.equal(a.invitedPhone, '+2348030000000'); assert.equal(a.linkLocked, true);
  assert.match(out.shortCode, /^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$/);
  assert.equal(db.rows('Activity').filter((r: any) => r.userId === 'invitee').length, 1);
});

test('milestones are saved before publishing and must add up to the amount', async () => {
  await assert.rejects(create({ agreement: { ...base, disbursementType: 'MILESTONES' }, milestones: [{ name: 'A', amount: 1000, expectedReleaseDate: '2030-01-01' }] }), /MILESTONES_MUST_EQUAL_AMOUNT/);
  await assert.rejects(create({ agreement: { ...base, disbursementType: 'MILESTONES' }, milestones: [{ name: 'A', amount: 5000 }] }), /INVALID_MILESTONES/);
  assert.equal(db.rows('Agreement').length, 0);
  const out = JSON.parse(await create({ agreement: { ...base, disbursementType: 'MILESTONES' }, milestones: [{ name: 'Design', amount: 2000, expectedReleaseDate: '2030-01-01' }, { name: 'Build', amount: 3000, expectedReleaseDate: '2030-02-01' }] }));
  const ms = db.rows('Milestone').filter((m: any) => m.agreementId === out.id);
  assert.equal(ms.length, 2); assert.ok(ms.every((m: any) => m.status === 'PENDING'));
  assert.equal(db.table('Agreement').get(out.id)!.status, 'AWAITING_RECIPIENT');
});

test('a seller request needs the seller’s own payout account and goes straight to awaiting payment', async () => {
  const req = { ...base, initiatorRole: 'RECIPIENT', recipientAccountNumber: '0123456789', recipientBankCode: '044' };
  await assert.rejects(create({ agreement: req }, 'buyer'), /PAYOUT_NOT_YOURS/);
  const out = JSON.parse(await create({ agreement: req }, 'seller'));
  const a = db.table('Agreement').get(out.id)!;
  assert.equal(a.status, 'AWAITING_FUNDING'); assert.equal(a.recipientId, 'seller'); assert.equal('senderId' in a, false);
});

test('bad input is refused before anything is written', async () => {
  for (const bad of [{ amount: 0 }, { amount: 'x' }, { currency: 'USD' }, { description: '' }, { initiatorRole: 'ADMIN' }, { recipientAccountNumber: null }]) {
    await assert.rejects(create({ agreement: { ...base, ...bad } }));
  }
  assert.equal(db.rows('Agreement').length, 0);
});
