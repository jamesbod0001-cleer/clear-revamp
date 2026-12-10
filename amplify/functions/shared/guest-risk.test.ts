import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { assertGuestNumberSafe, countryAllowed, httpSimSwap } from './guest-risk';
import { startGuestCode } from './guest-session';
import { RULES } from './rules';

// Guest pay is treated as high risk: every check fails closed.
const clean = async () => ({ swapped: false });
const NG = '+2348031234567';

test('the limits are strict: Nigerian numbers only, one report blocks, a week of SIM history', () => {
  assert.deepEqual(RULES.guestPay.countries, ['+234']);
  assert.equal(RULES.guestPay.reportsBlockAt, 1);
  assert.equal(RULES.guestPay.simSwapHours, 168);
  assert.ok(RULES.guestPay.perDeal <= RULES.limits.PHONE, 'never above a phone-only account');
  assert.ok(countryAllowed(NG));
  assert.ok(!countryAllowed('+447700900123'));
});

test('a clean Nigerian number may pay as a guest', async () => {
  await assertGuestNumberSafe(new FakeDb().client(), NG, { simSwap: clean });
});

test('refused: another country, a recent SIM swap, or a SIM check that can’t be made', async () => {
  const client = new FakeDb().client();
  await assert.rejects(assertGuestNumberSafe(client, '+447700900123', { simSwap: clean }), /GUEST_NOT_HERE/);
  await assert.rejects(assertGuestNumberSafe(client, NG, { simSwap: async () => ({ swapped: true }) }), /GUEST_REFUSED/);
  await assert.rejects(assertGuestNumberSafe(client, NG, { simSwap: async () => ({ unknown: true }) }), /GUEST_REFUSED/);
});

test('refused: a number with a scam report, or a restricted account on it', async () => {
  const db = new FakeDb();
  db.seed('ScamReport', { id: 'r1', subjectKey: `PHONE:${NG}`, reporterId: 'x', createdAt: new Date().toISOString() });
  await assert.rejects(assertGuestNumberSafe(db.client(), NG, { simSwap: clean }), /GUEST_REFUSED/);
  const db2 = new FakeDb();
  db2.seed('User', { id: 'u1', phoneNumber: NG, accountStatus: 'FROZEN' });
  await assert.rejects(assertGuestNumberSafe(db2.client(), NG, { simSwap: clean }), /GUEST_REFUSED/);
});

test('no code is texted when the number is refused, or when there is nothing to check it with', async () => {
  const sent: string[] = [];
  const opts = { store: { send: async () => ({}) }, table: 't', enabled: true, limit: async () => true, send: async (_: string, t: string) => { sent.push(t); } };
  await assert.rejects(startGuestCode(NG, null, { ...opts, client: new FakeDb().client(), simSwap: async () => ({ swapped: true }) }), /GUEST_REFUSED/);
  await assert.rejects(startGuestCode(NG, null, opts), /UNAVAILABLE/);
  assert.equal(sent.length, 0);
});

test('the SIM-swap provider: a clear answer is used, anything else is unknown', async () => {
  const reply = (status: number, body: unknown) => (async () => new Response(JSON.stringify(body), { status })) as unknown as typeof fetch;
  assert.deepEqual(await httpSimSwap('https://p.example/check', 'k', reply(200, { swapped: false }))(NG, 168), { swapped: false });
  assert.deepEqual(await httpSimSwap('https://p.example/check', 'k', reply(200, { entity: { swapped: true } }))(NG, 168), { swapped: true });
  assert.deepEqual(await httpSimSwap('https://p.example/check', 'k', reply(500, {}))(NG, 168), { unknown: true });
  assert.deepEqual(await httpSimSwap('https://p.example/check', 'k', reply(200, { status: 'ok' }))(NG, 168), { unknown: true });
  assert.deepEqual(await httpSimSwap('', '')(NG, 168), { unknown: true }, 'no provider set');
  const boom = (async () => { throw new Error('timeout'); }) as unknown as typeof fetch;
  assert.deepEqual(await httpSimSwap('https://p.example/check', 'k', boom)(NG, 168), { unknown: true });
});
