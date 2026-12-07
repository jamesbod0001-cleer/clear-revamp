import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { parseSubject, scamCheck, addScamReport } from '../functions/shared/scam-shield';

const db = new FakeDb();
const client = db.client() as any;
const now = Date.parse('2026-11-26T10:00:00Z');
const allow = async () => true;

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'tunde', firstName: 'Tunde', lastName: 'Bakare', phoneNumber: '+2348031234567', kycTier: 'NIN', completedCount: 34, accountStatus: 'ACTIVE', createdAt: '2024-03-10T00:00:00Z' });
  db.seed('User', { id: 'newbie', firstName: 'Quick', lastName: 'Gadgets', phoneNumber: '+2348030000009', kycTier: 'NIN', completedCount: 0, accountStatus: 'ACTIVE', createdAt: '2026-11-23T00:00:00Z' });
  db.seed('Storefront', { id: 'st', ownerId: 'newbie', handle: 'quickgadgets-ng' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '999', userId: 'tunde' });
});

test('phones, account numbers and handles are recognised', () => {
  assert.deepEqual(parseSubject('0803 123 4567')?.key, 'PHONE:+2348031234567');
  assert.deepEqual(parseSubject('+234 803 123 4567')?.key, 'PHONE:+2348031234567');
  assert.deepEqual(parseSubject('0123456789 · OPay')?.key, 'ACCOUNT:0123456789');
  assert.deepEqual(parseSubject('@QuickGadgets_ng')?.key, 'HANDLE:quickgadgets_ng');
  assert.equal(parseSubject('??'), null);
});

test('a verified seller with history is clean, and only a masked name is shown', async () => {
  const r = await scamCheck(client, { sub: 'me' }, '0803 123 4567', now, allow);
  assert.equal(r.kind, 'clean');
  const text = JSON.stringify(r);
  assert.match(text, /Tunde B/);
  assert.doesNotMatch(text, /Bakare|2348031234567|tunde"/);
  assert.equal((await scamCheck(client, { sub: 'me' }, '0123456789', now, allow)).kind, 'clean', 'found by payout account too');
});

test('new sellers and people not on Cleer get a caution, not a pass', async () => {
  assert.equal((await scamCheck(client, { sub: 'me' }, '@quickgadgets_ng', now, allow)).title, 'New, no history yet');
  assert.equal((await scamCheck(client, { sub: 'me' }, '08099999999', now, allow)).title, 'Not on Cleer · no history');
});

test('three different reporters turn a check red; one person cannot do it alone, and staff removal counts', async () => {
  const q = '0803 123 4567';
  for (let i = 0; i < 3; i++) await addScamReport(client, 'me', { q, note: 'took my money' }, now, allow);
  assert.equal(db.rows('ScamReport').length, 1, 'one report per person per subject');
  assert.equal((await scamCheck(client, { sub: 'x' }, q, now, allow)).kind, 'fresh');
  await addScamReport(client, 'b', { q }, now, allow); await addScamReport(client, 'c', { q }, now, allow);
  const bad = await scamCheck(client, { sub: 'x' }, q, now, allow);
  assert.equal(bad.kind, 'bad'); assert.equal(bad.title, '3 scam reports');
  assert.doesNotMatch(JSON.stringify(bad), /"me"|"b"|"c"/, 'reporters are never shown');
  db.seed('ScamReport', { ...db.rows('ScamReport')[0], removedAt: '2026-11-26T11:00:00Z' });
  assert.equal((await scamCheck(client, { sub: 'x' }, q, now, allow)).kind, 'fresh');
  await assert.rejects(addScamReport(client, 'tunde', { q }, now, allow), /SELF/);
});

test('checks are limited, and signed-out checks need an IP', async () => {
  await assert.rejects(scamCheck(client, { sub: 'me' }, '08031234567', now, async () => false), /TOO_MANY/);
  await assert.rejects(scamCheck(client, {}, '08031234567', now, allow), /TOO_MANY/);
  await assert.rejects(scamCheck(client, { sub: 'me' }, '??', now, allow), /INVALID_QUERY/);
});
