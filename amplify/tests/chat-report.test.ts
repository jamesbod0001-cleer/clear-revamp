// Run: npx tsx --test amplify/tests/chat-report.test.ts
// Scam-Fake-Staff and Scam-Off-Platform: someone in a deal chat is reported to Cleer.
import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { reportChatPerson, reportShopPage } from '../functions/shared/chat-report';
import { scanChatMessage, CHAT_WARNINGS } from '../functions/shared/chat-scan';

const db = new FakeDb();
const client = db.client();

beforeEach(() => {
  db.tables.clear();
  // Tunde is buying Adaeze's iPhone 13. "Adaeze" says she is Cleer support, then asks to be paid on OPay.
  db.seed('Agreement', { id: 'a', senderId: 'tunde', recipientId: 'adaeze', participants: ['tunde', 'adaeze'], amount: 450000, status: 'FUNDED' });
});

test('the messages on the boards are caught as they should be', () => {
  assert.equal(scanChatMessage('Hello, this is Cleer support. Please release the payment now so we can verify your order.')?.flag, 'FAKE_STAFF');
  assert.equal(scanChatMessage('Just transfer to my OPay 0812••• directly, it’s faster and I’ll give you ₦5,000 off')?.flag, 'PAY_DIRECT');
  assert.match(CHAT_WARNINGS.FAKE_STAFF, /never in a deal chat, and never ask for a release, PIN or code/);
});

test('a report names the other person and the reason, once', async () => {
  assert.deepEqual(await reportChatPerson(client, 'tunde', { agreementId: 'a', reason: 'FAKE_STAFF' }), { ok: true, reported: true });
  await reportChatPerson(client, 'tunde', { agreementId: 'a', reason: 'FAKE_STAFF' });
  const cases = db.rows('ExceptionCase');
  assert.equal(cases.length, 1, 'reporting twice does not add a second case');
  assert.equal(cases[0].kind, 'USER_REPORT');
  assert.equal(cases[0].userId, 'adaeze');
  assert.equal(cases[0].agreementId, 'a');
  assert.match(cases[0].summary, /said they were Cleer staff/);
  await reportChatPerson(client, 'tunde', { agreementId: 'a', reason: 'PAY_DIRECT' });
  assert.equal(db.rows('ExceptionCase').length, 2, 'another reason is another case');
  // The report changes nothing on the deal.
  assert.equal(db.table('Agreement').get('a')!.status, 'FUNDED');
});

test('only someone on the deal can report, and only for a known reason', async () => {
  await assert.rejects(reportChatPerson(client, 'stranger', { agreementId: 'a', reason: 'FAKE_STAFF' }), /NOT_FOUND/);
  await assert.rejects(reportChatPerson(client, 'tunde', { agreementId: 'a', reason: 'RUDE' }), /INVALID_REPORT/);
  await assert.rejects(reportChatPerson(client, 'tunde', { agreementId: 'nope', reason: 'FAKE_STAFF' }), /NOT_FOUND/);
  assert.equal(db.rows('ExceptionCase').length, 0);
});

test('Trust-Public "Report this page": a seller page report reaches staff once and changes nothing on the shop', async () => {
  db.seed('Storefront', { id: 'shop1', handle: 'bimbosbakes', ownerId: 'bimbo', status: 'LIVE' });
  assert.deepEqual(await reportShopPage(client, 'visitor1', { handle: 'BimbosBakes', reason: 'NOT_DELIVERED', note: 'Paid, no cake.' }), { ok: true, reported: true });
  await reportShopPage(client, 'visitor1', { handle: 'bimbosbakes', reason: 'NOT_DELIVERED' });
  const cases = db.rows('ExceptionCase');
  assert.equal(cases.length, 1);
  assert.equal(cases[0].userId, 'bimbo');
  assert.equal(cases[0].severity, 'HIGH');
  assert.match(cases[0].summary, /paid and did not get the item \(\/s\/bimbosbakes\): Paid, no cake\./);
  assert.equal(db.table('Storefront').get('shop1')!.status, 'LIVE');
  await assert.rejects(reportShopPage(client, 'visitor1', { handle: 'nobodyhere' }), /NOT_FOUND/);
});

test('Scam-Fake-Alert "Report a fake alert": only the seller of an unpaid deal, once, naming the buyer', async () => {
  db.seed('Agreement', { id: 'u', senderId: 'tunde', recipientId: 'adaeze', participants: ['tunde', 'adaeze'], amount: 450000, status: 'AWAITING_FUNDING' });
  await assert.rejects(reportChatPerson(client, 'tunde', { agreementId: 'u', reason: 'FAKE_ALERT' }), /INVALID_REPORT/, 'the buyer cannot');
  await assert.rejects(reportChatPerson(client, 'adaeze', { agreementId: 'a', reason: 'FAKE_ALERT' }), /INVALID_REPORT/, 'not once the money is held');
  assert.deepEqual(await reportChatPerson(client, 'adaeze', { agreementId: 'u', reason: 'FAKE_ALERT' }), { ok: true, reported: true });
  await reportChatPerson(client, 'adaeze', { agreementId: 'u', reason: 'FAKE_ALERT' });
  const cases = db.rows('ExceptionCase');
  assert.equal(cases.length, 1);
  assert.equal(cases[0].userId, 'tunde');
  assert.equal(cases[0].severity, 'HIGH');
  assert.match(cases[0].summary, /showed a bank alert or screenshot as payment/);
  assert.equal(db.table('Agreement').get('u')!.status, 'AWAITING_FUNDING');
});
