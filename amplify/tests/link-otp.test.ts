import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { FakeDb } from '../test-support/fake-backend';
import { startLinkOtp, checkLinkOtp } from '../functions/shared/link-otp';

const db = new FakeDb();
const client = db.client() as any;
const items = new Map<string, any>();
const store = { send: async (c: any) => {
  if (c instanceof PutCommand) { items.set(c.input.Item!.id, { ...c.input.Item }); return {}; }
  if (c instanceof GetCommand) return { Item: items.get(c.input.Key!.id as string) };
  if (c instanceof UpdateCommand) { const i = items.get(c.input.Key!.id as string); if (i) i.attempts += 1; return {}; }
} };
const sent: [string, string][] = [];
const opts = { store, table: 'T', limit: async () => true, send: async (to: string, text: string) => { sent.push([to, text]); } };

beforeEach(() => {
  db.tables.clear(); items.clear(); sent.length = 0;
  db.seed('Agreement', { id: 'a1', shortCode: 'ABCD-EFGH-JKLM', status: 'AWAITING_RECIPIENT', linkLocked: true, invitedPhone: '+2348035551234' });
});

test('the code goes only to the invited number, and the right code unlocks once', async () => {
  const r = await startLinkOtp(client, 'abcd-efgh-jklm', '1.2.3.4', opts);
  assert.equal(r.sentTo, '+234803 ••• 1234');
  assert.equal(sent[0][0], '+2348035551234');
  const code = /(\d{6})/.exec(sent[0][1])![1];
  assert.equal(await checkLinkOtp('a1', code, { store, table: 'T' }), true);
  assert.equal(await checkLinkOtp('a1', '000000' === code ? '111111' : '000000', { store, table: 'T' }), false);
});

test('five wrong tries spend the code, and expired codes fail', async () => {
  await startLinkOtp(client, 'ABCD-EFGH-JKLM', null, opts);
  const code = /(\d{6})/.exec(sent[0][1])![1];
  const wrong = code === '123456' ? '654321' : '123456';
  for (let i = 0; i < 5; i++) assert.equal(await checkLinkOtp('a1', wrong, { store, table: 'T' }), false);
  assert.equal(await checkLinkOtp('a1', code, { store, table: 'T' }), false, 'spent after 5 wrong tries');
  await startLinkOtp(client, 'ABCD-EFGH-JKLM', null, opts);
  const fresh = /(\d{6})/.exec(sent[1][1])![1];
  assert.equal(await checkLinkOtp('a1', fresh, { store, table: 'T', now: Date.now() + 11 * 60_000 }), false, 'expired');
});

test('open links, revoked links and paid deals never send codes', async () => {
  for (const patch of [{ linkLocked: false }, { linkRevokedAt: '2026-11-01T00:00:00Z' }, { status: 'FUNDED' }, { invitedPhone: null }]) {
    db.seed('Agreement', { id: 'a1', shortCode: 'ABCD-EFGH-JKLM', status: 'AWAITING_RECIPIENT', linkLocked: true, invitedPhone: '+2348035551234', ...patch });
    await assert.rejects(startLinkOtp(client, 'ABCD-EFGH-JKLM', null, opts), /NOT_AVAILABLE/);
  }
  db.seed('Agreement', { id: 'a1', shortCode: 'ABCD-EFGH-JKLM', status: 'AWAITING_RECIPIENT', linkLocked: true, invitedPhone: '+2348035551234' });
  await assert.rejects(startLinkOtp(client, 'ABCD-EFGH-JKLM', null, { ...opts, limit: async () => false }), /TOO_MANY/);
});

test('once the codes sent to everyone together reach their cap, no more texts go out', async () => {
  const onlyTotalFull = async (scope: string) => scope !== 'linkOtpAll';
  await assert.rejects(startLinkOtp(client, 'ABCD-EFGH-JKLM', '203.0.113.9', { ...opts, limit: onlyTotalFull }), /BUSY/);
  assert.equal(sent.length, 0);
});
