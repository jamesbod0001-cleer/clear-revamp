import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { hmac } from '../functions/shared/limits';
import { personClaimId, personKey } from '../functions/shared/identity-policy';
import { ageBand, maskName, previewIdentityRequest, PREVIEWS_PER_DAY } from '../functions/shared/identity-preview';
import { DojahError } from '../functions/shared/providers/dojah';

const now = Date.parse('2026-12-20T10:00:00Z');
const nin = '70123456789';
const pepper = 'test-pepper';

/** The per-user counter, as DynamoDB would keep it: ADD tries, refused once the condition fails. */
class CapStore {
  rows = new Map<string, any>();
  async send(c: any) {
    const a = c.input, old = this.rows.get(a.Key.id);
    if ((old?.tries ?? 0) >= a.ExpressionAttributeValues[':max']) throw Object.assign(new Error('condition'), { name: 'ConditionalCheckFailedException' });
    this.rows.set(a.Key.id, { ...old, id: a.Key.id, tries: (old?.tries ?? 0) + 1, expiresAt: a.ExpressionAttributeValues[':exp'] });
    return {};
  }
}

function setup(lookup: (n: string) => Promise<any> = async () => ({ found: true, firstName: 'TUNDE', middleName: 'Adewale', lastName: 'BAKARE', dob: '14-03-1991', state: 'LAGOS STATE' })) {
  const db = new FakeDb();
  db.seed('User', { id: 'me', kycTier: 'PHONE', identityId: 'identity' });
  const store = new CapStore(), alerts: string[] = [], calls: string[] = [];
  const provider = { name: 'fake', lookupNin: async (n: string) => { calls.push(n); return lookup(n); },
    lookupBvn: async (n: string) => { calls.push(`BVN:${n}`); return lookup(n); } } as any;
  const run = (input: any = { nin }) => previewIdentityRequest(db.client(), 'me', input, {
    pepper, provider: () => provider, store, table: 'security', alert: code => alerts.push(code), now });
  return { db, run, store, alerts, calls };
}

test('masking shows initials only, with the same number of stars whatever the length', () => {
  assert.equal(maskName('TUNDE', 'Adewale', 'BAKARE'), 'T**** A**** B****');
  assert.equal(maskName('  ada ', null, 'OKAFOR-NWOSU'), 'A**** O****');
  assert.equal(ageBand('14-03-1991', now), '30–39');
  assert.equal(ageBand('1990-12-21', now), '30–39');
  assert.equal(ageBand('2000-01-01', now), '20–29');
  assert.equal(ageBand('not a date', now), undefined);
});

test('a found record comes back masked: no full name, no date of birth, only the last 3 digits', async () => {
  const { run, calls } = setup();
  const result: any = await run();
  assert.deepEqual(result, { found: true, maskedName: 'T**** A**** B****', ageBand: '30–39', state: 'Lagos', idLast3: '789' });
  const text = JSON.stringify(result);
  for (const secret of ['TUNDE', 'BAKARE', 'Adewale', '1991', nin]) assert.ok(!text.includes(secret), secret);
  assert.deepEqual(calls, [nin]);
});

test('a BVN uses the BVN lookup', async () => {
  const { run, calls } = setup();
  assert.equal((await run({ nin, idType: 'BVN' })).found, true);
  assert.deepEqual(calls, [`BVN:${nin}`]);
});

test('3 lookups a day, then the same generic answer without paying the provider', async () => {
  const { run, calls, store } = setup();
  for (let i = 0; i < PREVIEWS_PER_DAY; i++) assert.equal((await run()).found, true);
  assert.deepEqual(await run(), { found: false });
  assert.equal(calls.length, PREVIEWS_PER_DAY);
  const [row] = [...store.rows.values()];
  assert.equal(row.tries, PREVIEWS_PER_DAY);
  assert.ok(row.expiresAt > now / 1000);
});

test('no table to count in: no lookup at all', async () => {
  const db = new FakeDb();
  db.seed('User', { id: 'me', kycTier: 'PHONE' });
  let called = false;
  const result = await previewIdentityRequest(db.client(), 'me', { nin }, { pepper, store: new CapStore(), table: undefined, alert: () => {}, now,
    provider: () => ({ lookupNin: async () => { called = true; return { found: true }; } }) as any });
  assert.deepEqual(result, { found: false });
  assert.equal(called, false);
});

test('a verified account (name locked) or one out of attempts gets the generic answer', async () => {
  const verified = setup();
  verified.db.seed('User', { id: 'me', kycTier: 'NIN' });
  assert.deepEqual(await verified.run(), { found: false });
  assert.equal(verified.calls.length, 0);

  const locked = setup();
  locked.db.seed('IdentityLock', { id: 'me', lockedAt: new Date(now - 1000).toISOString() });
  assert.deepEqual(await locked.run(), { found: false });
  assert.equal(locked.calls.length, 0);

  const used = setup();
  for (let i = 0; i < 3; i++) used.db.seed('IdentityVerification', { id: `iv-${i}`, userId: 'me', status: 'FAILED', failureReason: 'FACE_MISMATCH', createdAt: new Date(now - (i + 1) * 3_600_000).toISOString() });
  assert.deepEqual(await used.run(), { found: false });
  assert.equal(used.calls.length, 0);
});

test('a number another account is verified with gets the same answer as a wrong number, and costs one of the 3', async () => {
  const { db, run, calls, store } = setup();
  db.seed('IdentityClaim', { id: hmac(nin, pepper), userId: 'someone-else' });
  const claimed = await run();
  assert.deepEqual(claimed, { found: false });
  assert.equal(calls.length, 0);
  assert.equal([...store.rows.values()][0].tries, 1);

  const notFound = setup(async () => ({ found: false }));
  assert.deepEqual(await notFound.run(), claimed);
});

test('the same person verified on another account through the other ID: generic answer', async () => {
  const { db, run } = setup();
  db.seed('IdentityClaim', { id: personClaimId(hmac(personKey('TUNDE', 'BAKARE', '14-03-1991')!, pepper)), userId: 'someone-else' });
  assert.deepEqual(await run(), { found: false });
});

test('the caller\'s own earlier claim does not hide the record', async () => {
  const { db, run } = setup();
  db.seed('IdentityClaim', { id: hmac(nin, pepper), userId: 'me' });
  assert.equal((await run()).found, true);
});

test('the provider failing gives the generic answer and an alert that holds no number or name', async () => {
  const wallet = setup(async () => { throw new DojahError(402, 'http:/api/v1/kyc/nin'); });
  assert.deepEqual(await wallet.run(), { found: false });
  assert.deepEqual(wallet.alerts, ['DOJAH_WALLET_LOW']);

  const down = setup(async () => { throw new DojahError(503); });
  assert.deepEqual(await down.run(), { found: false });
  assert.deepEqual(down.alerts, ['IDENTITY_PREVIEW_UNAVAILABLE']);

  const incomplete = setup(async () => ({ found: true, firstName: 'TUNDE' }));
  assert.deepEqual(await incomplete.run(), { found: false });
});

test('a malformed number is refused before anything is counted or paid for', async () => {
  const { run, calls, store } = setup();
  assert.deepEqual(await run({ nin: '1234' }), { found: false });
  assert.equal(calls.length, 0);
  assert.equal(store.rows.size, 0);
});
