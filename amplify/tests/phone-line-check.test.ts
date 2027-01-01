import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { LINE_LOOKUP_CACHE_DAYS, lookupLineRefusal, phoneLineRefusal, refuseNonMobile } from '../functions/shared/phone-line-check';

/**
 * Someone opens account after account with numbers from "virtual number" websites. Only a SIM-card mobile gets a code
 * that proves a number (shared/phone-line-check.ts).
 */
const quiet = () => {};

test('Nigerian mobiles on every network get a code', () => {
  for (const phone of ['+2348035550519', '+2347061234567', '+2348161234567', '+2349051234567', '+2349011234567']) {
    assert.equal(phoneLineRefusal(phone, quiet), null, phone);
  }
});

test('landlines, VoIP and other non-mobile ranges are refused', () => {
  const refused: Record<string, string> = {
    '+2342012345678': 'Lagos landline', '+2348001234567': 'Nigerian toll-free', '+2347001234567': 'Nigerian UAN',
    '+445612345678': 'UK VoIP', '+447024123456': 'UK personal number', '+448001234567': 'UK toll-free', '+449012345678': 'UK premium rate',
  };
  for (const [phone, what] of Object.entries(refused)) assert.equal(phoneLineRefusal(phone, quiet), 'NUMBER_NOT_MOBILE', what);
});

test('a UK mobile gets a code, and a US number passes here (the US gate is NANP_SMS_READY)', () => {
  assert.equal(phoneLineRefusal('+447911123456', quiet), null);
  assert.equal(phoneLineRefusal('+12025550123', quiet), null);
});

test('numbers that aren’t real are refused as invalid', () => {
  for (const phone of ['+23412345678', '+2348031', '08035550519', '', '+0123456789', '+2348035550519 ', 'not a number']) {
    assert.equal(phoneLineRefusal(phone, quiet), 'NUMBER_INVALID', JSON.stringify(phone));
  }
  assert.equal(phoneLineRefusal(undefined as any, quiet), 'NUMBER_INVALID');
});

test('a refusal reads "CODE: words", the form the app looks for', () => {
  assert.throws(() => refuseNonMobile('+445612345678'), (e: any) => /^NUMBER_NOT_MOBILE: Use a mobile number on a SIM card\./.test(e.message));
  assert.throws(() => refuseNonMobile('+2348031'), (e: any) => e.message.startsWith('NUMBER_INVALID: '));
  assert.doesNotThrow(() => refuseNonMobile('+2348035550519'));
});

// ---- Termii live check --------------------------------------------------------------------------------------------

const ON = { TERMII_LOOKUP_ENABLED: 'true', TERMII_SMS_BASE_URL: 'https://v3.api.termii.com', TERMII_API_KEY: 'key123' };
const PHONE = '+2348035550519';
const NOW = Date.parse('2027-01-01T10:00:00Z');

function termii(lineType: string | null, extra: Record<string, unknown> = {}) {
  const calls: string[] = [];
  const request = (async (url: string) => {
    calls.push(url);
    return new Response(JSON.stringify({ status: true, result: [{ status: 200, operatorDetail: lineType == null ? {} : { lineType }, ...extra }] }), { status: 200 });
  }) as any;
  return { calls, request };
}
function table() {
  const rows = new Map<string, any>();
  return { rows, send: async (command: any) => {
    if (command.constructor.name === 'PutCommand') { rows.set(command.input.Item.id, command.input.Item); return {}; }
    return { Item: rows.get(command.input.Key.id) };
  } };
}
function logs() {
  const seen: Array<[string, Record<string, unknown>]> = [];
  return { seen, log: (msg: string, info: Record<string, unknown>) => { seen.push([msg, info]); } };
}

test('the live check is off unless switched on, and then asks nobody', async () => {
  const { calls, request } = termii('VoIP');
  assert.equal(await lookupLineRefusal(PHONE, { source: { ...ON, TERMII_LOOKUP_ENABLED: 'false' }, request }), null);
  assert.equal(await lookupLineRefusal(PHONE, { source: {}, request }), null);
  assert.equal(calls.length, 0);
});

test('Termii saying the line is VoIP refuses it; "Mobile" lets it through', async () => {
  const voip = termii('VoIP'), { seen, log } = logs();
  assert.equal(await lookupLineRefusal(PHONE, { source: ON, request: voip.request, log, now: NOW }), 'NUMBER_NOT_MOBILE');
  const asked = new URL(voip.calls[0]);
  assert.equal(asked.origin + asked.pathname, 'https://v3.api.termii.com/api/insight/number/query');
  assert.equal(asked.searchParams.get('phone_number'), '2348035550519');
  assert.equal(asked.searchParams.get('country_code'), 'NG');
  assert.deepEqual(seen, [['LINE_LOOKUP_REFUSED', { number: '•••0519', refusal: 'NUMBER_NOT_MOBILE' }]]);
  assert.equal(await lookupLineRefusal(PHONE, { source: ON, request: termii('Mobile').request, now: NOW }), null);
  assert.equal(await lookupLineRefusal(PHONE, { source: ON, request: termii('MOBILE').request, now: NOW }), null);
});

test('when Termii can’t answer, the code still goes and the failure is logged (never the whole number)', async () => {
  const cases: Array<[string, any]> = [
    ['timeout', (async () => { const e = new Error('slow'); e.name = 'TimeoutError'; throw e; }) as any],
    ['server error', (async () => new Response('no', { status: 503 })) as any],
    ['unreadable', (async () => new Response('<html>', { status: 200 })) as any],
    ['no line type', termii(null).request],
    ['unknown per-number status', termii('Mobile', { status: 404 }).request],
  ];
  for (const [what, request] of cases) {
    const { seen, log } = logs();
    assert.equal(await lookupLineRefusal(PHONE, { source: ON, request, log, now: NOW }), null, what);
    assert.equal(seen[0]?.[0], 'LINE_LOOKUP_FAILED', what);
    assert.doesNotMatch(JSON.stringify(seen), /8035550519/, what);
  }
});

test('the key only ever goes to a termii.com address', async () => {
  for (const base of ['http://v3.api.termii.com', 'https://termii.com.evil.example', 'https://v3.api.termii.com/x', '']) {
    const { calls, request } = termii('VoIP'), { seen, log } = logs();
    assert.equal(await lookupLineRefusal(PHONE, { source: { ...ON, TERMII_SMS_BASE_URL: base }, request, log }), null, base);
    assert.equal(calls.length, 0, base);
    assert.equal(seen[0]?.[0], 'LINE_LOOKUP_FAILED');
  }
});

test('an answer is kept for 30 days, so a resend doesn’t pay for another check', async () => {
  const store = table(), voip = termii('VoIP');
  const deps = { source: ON, request: voip.request, store, table: 'limits', log: quiet, now: NOW };
  assert.equal(await lookupLineRefusal(PHONE, deps), 'NUMBER_NOT_MOBILE');
  assert.equal(await lookupLineRefusal(PHONE, deps), 'NUMBER_NOT_MOBILE');
  assert.equal(voip.calls.length, 1);
  assert.equal(store.rows.get(`line#${PHONE}`).expiresAt, NOW / 1000 + LINE_LOOKUP_CACHE_DAYS * 86_400);

  const mobile = termii('Mobile');
  const other = '+2347061234567';
  assert.equal(await lookupLineRefusal(other, { ...deps, request: mobile.request }), null);
  assert.equal(await lookupLineRefusal(other, { ...deps, request: mobile.request }), null);
  assert.equal(mobile.calls.length, 1, 'a mobile answer is kept too');

  const later = termii('Mobile');
  assert.equal(await lookupLineRefusal(PHONE, { ...deps, request: later.request, now: NOW + (LINE_LOOKUP_CACHE_DAYS * 86_400 + 1) * 1000 }), null);
  assert.equal(later.calls.length, 1, 'asked again once the answer is old');
});

test('a failed check isn’t kept, so the next code asks again', async () => {
  const store = table();
  const failing = (async () => new Response('no', { status: 503 })) as any;
  await lookupLineRefusal(PHONE, { source: ON, request: failing, store, table: 'limits', log: quiet, now: NOW });
  assert.equal(store.rows.size, 0);
});

// ---- Where the checks run -----------------------------------------------------------------------------------------

test('the code sender sends nothing that proves a non-mobile number', async () => {
  process.env.KMS_KEY_ARN ??= 'arn:aws:kms:eu-west-1:111111111111:key/00000000-0000-0000-0000-000000000000';
  const { handler } = await import('../functions/cognito-custom-sms/handler');
  const sent: string[] = [];
  const realFetch = globalThis.fetch;
  globalThis.fetch = (async (url: any) => { sent.push(String(url)); throw new Error('no network in tests'); }) as any;
  try {
    for (const trigger of ['CustomSMSSender_SignUp', 'CustomSMSSender_ResendCode', 'CustomSMSSender_UpdateUserAttribute', 'CustomSMSSender_AdminCreateUser']) {
      const event = { triggerSource: trigger, userPoolId: 'pool', request: { code: 'AAAA', userAttributes: { sub: 'u1', phone_number: '+445612345678' } } };
      await assert.rejects((handler as any)(event, {} as any, () => {}), (e: any) => e.message.startsWith('NUMBER_NOT_MOBILE: '), trigger);
    }
  } finally { globalThis.fetch = realFetch; }
  assert.deepEqual(sent, []);
});

test('the code sender runs the library check first and Termii after the allowance', () => {
  const src = readFileSync(new URL('../functions/cognito-custom-sms/handler.ts', import.meta.url), 'utf8');
  const order = ['refuseNonMobile(phone)', 'refuseNumberMove(', 'requireOtpAllowance(', 'lookupLineRefusal(', 'decrypt(keyring'].map(s => src.indexOf(s));
  assert.ok(order.every(i => i > 0), String(order));
  assert.deepEqual([...order].sort((a, b) => a - b), order);
  const resource = readFileSync(new URL('../functions/cognito-custom-sms/resource.ts', import.meta.url), 'utf8');
  assert.match(resource, /TERMII_LOOKUP_ENABLED: process\.env\.TERMII_LOOKUP_ENABLED \?\? 'false'/);
  assert.match(resource, /process\.env\.TERMII_LOOKUP_ENABLED === 'true' \? secret\('TERMII_API_KEY'\)/);
});

test('a failing live check raises an alarm', () => {
  const backend = readFileSync(new URL('../backend.ts', import.meta.url), 'utf8');
  assert.match(backend, /FilterPattern\.stringValue\('\$\.message', '=', 'LINE_LOOKUP_FAILED'\)/);
  assert.match(backend, /new Alarm\(stack, 'LineLookupFailedAlarm'/);
});
