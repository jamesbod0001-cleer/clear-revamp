import test, { beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// A guest (paying without an account) back from Flutterwave's card page waits on their order page. If the webhook is
// lost, the page asks the server to check: it opens only with the order's tracking key, asks Flutterwave about the
// guest's own card attempts, settles through the same path as the webhook, and says no more than the tracking page.
const SECRET = 'handover-secret', NG = '+2348031234567';
process.env.HANDOVER_CODE_KEY = SECRET;
process.env.FLW_HOSTED_CARDS_ENABLED = 'true';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: lookup } = await import('../functions/public-lookup/handler');
const { guestTrackKey } = await import('../functions/shared/guest-texts');

const id = 'deal-guest-1', code = 'HEAD-45AB-CD12', guest = 'guest-abc123';
const ref = 'a'.repeat(32), txId = `HOSTED-COL-${ref}`;
const key = guestTrackKey(SECRET, id, NG);
const check = async (k = key, shortCode = code): Promise<any> =>
  JSON.parse(await lookup({ arguments: { kind: 'guestCheckPayment', params: { shortCode, key: k } }, request: { headers: { 'x-forwarded-for': '203.0.113.9' } } } as any) as string);

let hosted: Record<string, any>;
let asked: string[];
const realFetch = globalThis.fetch;
beforeEach(() => {
  db.tables.clear(); asked = [];
  process.env.FLW_V3_SECRET_KEY = 'fake-test-key';
  (globalThis as any).__rateCounts = new Map();
  db.seed('User', { id: guest, firstName: 'Ada', lastName: '', accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'seller', firstName: 'Tunde', lastName: 'Bello', accountStatus: 'ACTIVE' });
  db.seed('Agreement', { id, shortCode: code, status: 'AWAITING_FUNDING', amount: 1000, currency: 'NGN', senderId: guest, initiatorId: guest, recipientId: 'seller',
    initiatorRole: 'SENDER', acceptedAt: '2026-01-01T00:00:00Z', disbursementType: 'ONE_TIME', invitedPhone: NG, participants: [guest, 'seller'], description: 'Headphones', deliveryChoice: 'SELF' });
  db.seed('Transaction', { id: txId, agreementId: id, reference: ref, amount: 1250, gatewayFee: 250, status: 'PENDING', flutterwaveId: `hosted_${ref}`, owner: guest,
    paymentMethodType: 'CARD', createdAt: new Date().toISOString() });
  hosted = { [ref]: { id: 991, tx_ref: ref, amount: 1250, currency: 'NGN', status: 'pending', meta: { cleer_agreement_id: id } } };
  globalThis.fetch = (async (url: string) => {
    const u = String(url);
    if (!u.includes('/v3/transactions/verify_by_reference')) throw new Error(`unexpected call ${u}`);
    const r = new URL(u).searchParams.get('tx_ref')!;
    asked.push(r);
    return hosted[r] ? new Response(JSON.stringify({ status: 'success', data: hosted[r] }), { status: 200 }) : new Response('{}', { status: 404 });
  }) as typeof fetch;
});
afterEach(() => { globalThis.fetch = realFetch; delete (globalThis as any).__rateCounts; delete process.env.FLW_V3_SECRET_KEY; });

test('a wrong key, or a deal that is not a guest’s, gets the tracking page’s answer and asks Flutterwave nothing', async () => {
  await assert.rejects(check('wrongwrongwrong1'), /NOT_FOUND/);
  await assert.rejects(check(key, 'ZZZZ-ZZZZ-ZZZZ'), /NOT_FOUND/);
  db.seed('Agreement', { ...db.table('Agreement').get(id), senderId: 'someone' });
  await assert.rejects(check(), /NOT_FOUND/);
  assert.deepEqual(asked, []);
});

test('not yet confirmed by Flutterwave: nothing is marked paid, whatever the page thinks', async () => {
  const r = await check();
  assert.equal(r.step, 'WAITING_PAYMENT');
  assert.deepEqual(asked, [ref]);
  assert.equal(db.table('Transaction').get(txId)!.status, 'PENDING');
  assert.equal(db.table('Agreement').get(id)!.status, 'AWAITING_FUNDING');
});

test('confirmed by Flutterwave: the deal is settled as the webhook would, once, and the page shows it paid', async () => {
  hosted[ref].status = 'successful';
  const r = await check();
  assert.equal(r.step, 'PAID');
  assert.equal(db.table('Transaction').get(txId)!.status, 'SUCCESSFUL');
  assert.equal(db.table('Agreement').get(id)!.status, 'IN_PROGRESS');
  // Asked again (the page keeps asking until it sees the change): the deal is no longer waiting, so nothing is asked.
  assert.equal((await check()).step, 'PAID');
  assert.deepEqual(asked, [ref]);
});

test('says no more than the tracking page: no payment ids, references or provider answers', async () => {
  hosted[ref].status = 'successful';
  const shown = JSON.stringify(await check());
  for (const hidden of [ref, txId, '991', 'v3_', 'hosted_', NG, '8031234567']) assert.ok(!shown.includes(hidden), hidden);
});

test('only the guest’s own card attempts on this deal are checked, newest first and at most two', async () => {
  const at = (minutes: number) => new Date(Date.now() - minutes * 60_000).toISOString();
  const tx = (r: string, extra: Record<string, unknown>) => db.seed('Transaction', { id: `HOSTED-COL-${r}`, agreementId: id, reference: r, amount: 1250, status: 'PENDING',
    flutterwaveId: `hosted_${r}`, owner: guest, paymentMethodType: 'CARD', createdAt: at(1), ...extra });
  db.seed('Transaction', { ...db.table('Transaction').get(txId), createdAt: at(30) });
  tx('b'.repeat(32), { createdAt: at(5) });
  tx('c'.repeat(32), { createdAt: at(2) });
  tx('d'.repeat(32), { owner: 'someone-else' });
  tx('e'.repeat(32), { status: 'FAILED' });
  tx('f'.repeat(32), { createdAt: at(7 * 60) });
  db.seed('Transaction', { id: 'TX-transfer', agreementId: id, reference: 'transfer-ref', amount: 1250, status: 'PENDING', flutterwaveId: 'van_1', owner: guest, createdAt: at(1) });
  await check();
  assert.deepEqual(asked, ['c'.repeat(32), 'b'.repeat(32)]);
});

test('each order’s checks are limited, so a busy page can’t run up calls to Flutterwave', async () => {
  for (let i = 0; i < 45; i++) await check();
  assert.equal(asked.length, 40);
  assert.equal((await check()).step, 'WAITING_PAYMENT', 'the page still gets its answer');
});
