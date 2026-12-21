import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { RULES } from '../functions/shared/rules';
import { enterServiceCode, serviceCodeRow, showServiceCode } from '../functions/shared/service-code';

// Svc-6: the customer's 4-digit service code, built like the delivery handover code.
const KEY = 'test-handover-key';
const started = new Date(Date.now() - 10 * 60_000).toISOString();

function seed(over: Record<string, unknown> = {}) {
  const db = new FakeDb();
  db.seed('User', { id: 'seller', firstName: 'Sunny' });
  db.seed('User', { id: 'buyer', firstName: 'Tobi' });
  db.seed('Agreement', {
    id: 'job', status: 'IN_PROGRESS', currency: 'NGN', disbursementType: 'ONE_TIME', category: 'service_work', amount: 5000,
    senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], bookingStartsAt: started, ...over,
  });
  return { db, client: db.client() };
}
const wrongOf = (code: string) => String((Number(code) + 1) % 10_000).padStart(4, '0');

test('the customer gets a 4-digit code that is kept only hashed and sealed, and the same one each time', async () => {
  const { db, client } = seed();
  const first = await showServiceCode(client, 'buyer', 'job', KEY);
  assert.match(first.code, /^\d{4}$/);
  assert.deepEqual((await showServiceCode(client, 'buyer', 'job', KEY)).code, first.code);
  const row = db.table('HandoverCode').get(serviceCodeRow('job'))!;
  assert.ok(row.hash.startsWith('h2:') && row.sealed.startsWith('enc:v1:'));
  assert.ok(!JSON.stringify(row).includes(`"${first.code}"`), 'the code itself is never stored');
  assert.ok(!JSON.stringify(db.rows('Agreement')).includes(first.code));
  assert.deepEqual(db.rows('AdminAuditLog').map(r => [r.action, r.actorId, r.targetId]), [['serviceCode.issued', 'buyer', 'job']]);
});

test('only the customer sees the code, and only the seller enters it', async () => {
  const { client } = seed();
  const { code } = await showServiceCode(client, 'buyer', 'job', KEY);
  await assert.rejects(showServiceCode(client, 'seller', 'job', KEY), /FORBIDDEN/);
  await assert.rejects(showServiceCode(client, 'stranger', 'job', KEY), /NOT_FOUND/);
  await assert.rejects(enterServiceCode(client, 'buyer', { agreementId: 'job', code }, KEY), /FORBIDDEN/);
  await assert.rejects(enterServiceCode(client, 'stranger', { agreementId: 'job', code }, KEY), /NOT_FOUND/);
});

test('the right code marks the job done and starts the customer’s short check, like a handover code', async () => {
  const { db, client } = seed();
  const { code } = await showServiceCode(client, 'buyer', 'job', KEY);
  const now = Date.now();
  const r = await enterServiceCode(client, 'seller', { agreementId: 'job', code }, KEY, now);
  const a = db.table('Agreement').get('job')!;
  assert.equal(a.status, 'READY_FOR_RELEASE');
  assert.equal(a.inspectionWindowSec, RULES.inspection.codeMs / 1000);
  assert.equal(r.releaseEligibleAt, a.releaseEligibleAt);
  assert.ok(Math.abs(Date.parse(a.releaseEligibleAt) - (Date.now() + RULES.inspection.codeMs)) < 5_000);
  assert.ok(db.rows('AdminAuditLog').some(l => l.action === 'serviceCode.confirmed' && l.actorId === 'seller'));
  assert.ok(db.rows('Activity').some(x => x.userId === 'buyer' && /service code/.test(x.heading)));
  assert.ok(db.rows('Activity').some(x => x.userId === 'seller' && x.heading === 'Service code accepted'));
});

test('a code works once: entering it again, or showing it after, is refused', async () => {
  const { db, client } = seed();
  const { code } = await showServiceCode(client, 'buyer', 'job', KEY);
  await enterServiceCode(client, 'seller', { agreementId: 'job', code }, KEY);
  await assert.rejects(enterServiceCode(client, 'seller', { agreementId: 'job', code }, KEY), /ALREADY_DONE/);
  await assert.rejects(showServiceCode(client, 'buyer', 'job', KEY), /CODE_NOT_AVAILABLE/);
  // Even if the deal were put back, the used code has been closed.
  db.seed('Agreement', { ...db.table('Agreement').get('job')!, status: 'IN_PROGRESS' });
  await assert.rejects(enterServiceCode(client, 'seller', { agreementId: 'job', code }, KEY), /CODE_EXPIRED/);
});

test('a wrong code is counted and logged; five wrong tries lock it and tell staff', async () => {
  const { db, client } = seed();
  const { code } = await showServiceCode(client, 'buyer', 'job', KEY);
  await assert.rejects(enterServiceCode(client, 'seller', { agreementId: 'job', code: wrongOf(code) }, KEY), /WRONG_CODE\|That code is not correct. 4 tries left/);
  await assert.rejects(enterServiceCode(client, 'seller', { agreementId: 'job', code: 'abcd' }, KEY), /INVALID_CODE/);
  for (let i = 0; i < RULES.orders.serviceCodeAttempts - 1; i++) {
    await assert.rejects(enterServiceCode(client, 'seller', { agreementId: 'job', code: wrongOf(code) }, KEY), /WRONG_CODE/);
  }
  // Locked: even the right code is refused until the lock ends.
  await assert.rejects(enterServiceCode(client, 'seller', { agreementId: 'job', code }, KEY), /CODE_LOCKED/);
  assert.equal(db.table('Agreement').get('job')!.status, 'IN_PROGRESS');
  assert.equal(db.rows('AdminAuditLog').filter(l => l.action === 'serviceCode.wrong').length, RULES.orders.serviceCodeAttempts);
  assert.equal(db.rows('ExceptionCase').length, 1);
  assert.match(db.rows('ExceptionCase')[0].summary, /service code/);
  // After the lock the count starts again and the right code works.
  const later = Date.now() + RULES.orders.serviceCodeLockMs + 1_000;
  await enterServiceCode(client, 'seller', { agreementId: 'job', code }, KEY, later);
  assert.equal(db.table('Agreement').get('job')!.status, 'READY_FOR_RELEASE');
});

test('no code until the customer opens it, none before the appointment, and none on goods or unpaid deals', async () => {
  const { client } = seed();
  await assert.rejects(enterServiceCode(client, 'seller', { agreementId: 'job', code: '1234' }, KEY), /NO_CODE/);
  const early = seed({ bookingStartsAt: new Date(Date.now() + 3_600_000).toISOString() });
  const { code } = await showServiceCode(early.client, 'buyer', 'job', KEY);
  await assert.rejects(enterServiceCode(early.client, 'seller', { agreementId: 'job', code }, KEY), /BOOKING_NOT_STARTED/);
  await assert.rejects(showServiceCode(seed({ category: 'physical_goods' }).client, 'buyer', 'job', KEY), /NO_SERVICE_CODE/);
  await assert.rejects(showServiceCode(seed({ disbursementType: 'MILESTONES' }).client, 'buyer', 'job', KEY), /NO_SERVICE_CODE/);
  await assert.rejects(showServiceCode(seed({ status: 'AWAITING_FUNDING' }).client, 'buyer', 'job', KEY), /CODE_NOT_AVAILABLE/);
  await assert.rejects(enterServiceCode(seed({ status: 'DISPUTED' }).client, 'seller', { agreementId: 'job', code: '1234' }, KEY), /CODE_NOT_AVAILABLE/);
});

test('an expired code is refused and the customer is given a new one', async () => {
  const { client } = seed();
  const { code } = await showServiceCode(client, 'buyer', 'job', KEY);
  const after = Date.now() + RULES.orders.serviceCodeValidMs + 1_000;
  await assert.rejects(enterServiceCode(client, 'seller', { agreementId: 'job', code }, KEY, after), /CODE_EXPIRED/);
  const fresh = await showServiceCode(client, 'buyer', 'job', KEY, after);
  assert.match(fresh.code, /^\d{4}$/);
  assert.ok(Date.parse(fresh.expiresAt) > after);
});
