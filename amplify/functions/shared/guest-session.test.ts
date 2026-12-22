import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { checkGuestCode, guestSessionPhone, maskedNumber, signGuestSession, startGuestCode } from './guest-session';

// A tiny stand-in for the DynamoDB table the codes live in.
const fakeStore = () => {
  const items = new Map<string, any>();
  return {
    items,
    send: async (cmd: any) => {
      const i = cmd.input, id = i.Item?.id ?? i.Key?.id;
      const name = cmd.constructor.name;
      if (name === 'PutCommand') { items.set(id, { ...i.Item }); return {}; }
      if (name === 'GetCommand') return { Item: items.get(id) };
      const it = items.get(id);
      if (i.ConditionExpression && !(it && it.codeHash && it.attempts < i.ExpressionAttributeValues[':max'])) throw new Error('ConditionalCheckFailed');
      if (!it) return {};
      if (i.UpdateExpression.startsWith('ADD')) it.attempts += 1;
      if (i.UpdateExpression.startsWith('REMOVE')) delete it.codeHash;
      return {};
    },
  };
};
const SECRET = 'test-secret';
const base = () => {
  const store = fakeStore(), sent: string[] = [];
  return { store, sent, opts: { store, table: 't', enabled: true, secret: SECRET, limit: async () => true, send: async (_to: string, text: string) => { sent.push(text); },
    client: new FakeDb().client(), simSwap: async () => ({ swapped: false }) } };
};
const codeIn = (text: string) => /(\d{6})/.exec(text)![1];

test('off until switched on', async () => {
  await assert.rejects(startGuestCode('+2348031234567', null, { enabled: false }), /NOT_AVAILABLE/);
  await assert.rejects(checkGuestCode('+2348031234567', '123456', { enabled: false }), /NOT_AVAILABLE/);
});

test('a texted code gives a guest session for that number only, used once', async () => {
  const { sent, opts } = base();
  assert.deepEqual(await startGuestCode('+234 803 123 4567', '1.2.3.4', opts), { sentTo: '0803 ••• 4567' });
  assert.match(sent[0], /not even the seller/);
  const r: any = await checkGuestCode('+2348031234567', codeIn(sent[0]), opts);
  assert.equal(r.number, '0803 ••• 4567');
  assert.equal(guestSessionPhone(r.session, Date.now(), SECRET, 'PHONE'), '+2348031234567');
  await assert.rejects(checkGuestCode('+2348031234567', codeIn(sent[0]), opts), /WRONG_CODE/, 'the same code can’t be used twice');
});

test('wrong codes count, and after 5 even the right one is refused', async () => {
  const { sent, opts } = base();
  await startGuestCode('+2348091112222', null, opts);
  const right = codeIn(sent[0]), wrongCode = right === '000000' ? '111111' : '000000';
  for (let i = 0; i < 5; i++) await assert.rejects(checkGuestCode('+2348091112222', wrongCode, opts), /WRONG_CODE/);
  await assert.rejects(checkGuestCode('+2348091112222', right, opts), /WRONG_CODE/);
});

test('an expired code, a bad number and too many texts are refused', async () => {
  const { sent, opts } = base();
  await startGuestCode('+2348031234567', null, { ...opts, now: Date.now() - 11 * 60_000 });
  await assert.rejects(checkGuestCode('+2348031234567', codeIn(sent[0]), opts), /WRONG_CODE/);
  await assert.rejects(startGuestCode('0803', null, opts), /BAD_NUMBER/);
  await assert.rejects(startGuestCode('+2348031234567', null, { ...opts, limit: async () => false }), /TOO_MANY/);
});

test('once the codes sent to all numbers together reach their cap, no more texts go out', async () => {
  const { sent, opts } = base();
  const onlyTotalFull = async (scope: string) => scope !== 'guestOtpAll';
  await assert.rejects(startGuestCode('+2348031234567', '203.0.113.9', { ...opts, limit: onlyTotalFull }), /BUSY/);
  assert.equal(sent.length, 0);
});

test('a session that is changed, signed with another key or out of date is not trusted', () => {
  const now = Date.now();
  const s = signGuestSession('+2348031234567', now, SECRET);
  assert.equal(guestSessionPhone(s, now, SECRET, 'PHONE'), '+2348031234567');
  assert.equal(guestSessionPhone(s, now, 'other', 'PHONE'), null);
  assert.equal(guestSessionPhone(s.replace(/^./, c => (c === 'a' ? 'b' : 'a')), now, SECRET, 'PHONE'), null);
  assert.equal(guestSessionPhone(s, now + 3 * 3600_000, SECRET, 'PHONE'), null);
  assert.equal(guestSessionPhone('nonsense', now, SECRET), null);
  assert.equal(maskedNumber('+447700900123'), '+447 ••• 0123');
});
