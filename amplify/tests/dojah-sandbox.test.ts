import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { hmac } from '../functions/shared/limits';
import { businessNamesMatch, identityNamesMatch } from '../functions/shared/name-match';
import { verifyIdentityRequest } from '../functions/shared/identity-verification-flow';
import { DojahError, DojahIdentityProvider, dojahConfiguration } from '../functions/shared/providers/dojah';

const originalFetch = globalThis.fetch;
const nin = '70123456789';
const input = { nin, selfieKey: 'kyc/identity/photo.jpg' };
const bytes = Buffer.from('data:image/jpeg;base64,/9j/2Q==');
const liveness = { liveness: { liveness_check: true, liveness_probability: 65 }, face: { face_detected: true, multiface_detected: false } };
const identity = { firstname: 'TUNDE', surname: 'BAKARE', middlename: 'KUNLE', birthdate: '15-04-1990',
  nin: '*******6789', selfie_verification: { match: true, confidence_value: 92 } };

function setup(t: any, handler: (path: string, init?: RequestInit) => Response | Promise<Response>, user = {}) {
  const db = new FakeDb();
  db.seed('User', { id: 'buyer', identityId: 'identity', firstName: 'Bakare', lastName: 'Tunde Kunle', kycTier: 'PHONE', ...user });
  const calls: string[] = [], alerts: string[] = [], delays: number[] = [];
  globalThis.fetch = (async (url: string, init?: RequestInit) => {
    const path = url.replace('https://sandbox.dojah.io', '');
    calls.push(path);
    assert.equal(new Headers(init?.headers).get('AppId'), 'sandbox-app');
    assert.equal(new Headers(init?.headers).get('Authorization'), 'raw-test-key');
    return handler(path, init);
  }) as typeof fetch;
  t.after(() => { globalThis.fetch = originalFetch; });
  const provider = new DojahIdentityProvider('https://sandbox.dojah.io', 'raw-test-key', 'sandbox-app', async ms => { delays.push(ms); });
  const run = () => verifyIdentityRequest(db.client(), 'buyer', input, { pepper: 'sandbox-pepper', readSelfie: async () => bytes,
    provider: () => provider, alert: code => alerts.push(code) });
  return { db, run, calls, alerts, delays, provider };
}

const reply = (entity: any) => Response.json({ entity });

test('happy path strips the JPEG prefix, sends raw auth, promotes once and retains the NIN only as a hash', async t => {
  const { db, run, calls } = setup(t, (path, init) => {
    const body = JSON.parse(String(init?.body));
    assert.equal(new Headers(init?.headers).get('Content-Type'), 'application/json');
    if (path.endsWith('liveness')) {
      assert.equal(body.image, '/9j/2Q==');
      return reply(liveness);
    }
    assert.deepEqual(body, { nin, selfie_image: '/9j/2Q==' });
    return reply(identity);
  });
  const simultaneous = await Promise.allSettled([run(), run()]);
  assert.equal(simultaneous.filter(r => r.status === 'fulfilled').length, 1);
  assert.equal((await run()).status, 'VERIFIED');
  assert.equal(calls.length, 2);
  assert.equal(db.rows('User')[0].kycTier, 'NIN');
  assert.equal(db.rows('IdentityVerification').length, 1);
  const row = db.rows('IdentityVerification')[0];
  assert.equal(row.ninHash, hmac(nin, 'sandbox-pepper'));
  assert.equal(row.ninLast4, undefined);
  assert.ok(!JSON.stringify(row).includes(nin));
  assert.ok(!JSON.stringify(row).includes('/9j/2Q=='));
});

for (const [label, live, reason] of [
  ['spoof', { ...liveness, liveness: { liveness_check: false } }, 'LIVENESS_FAILED'],
  ['multiple faces', { ...liveness, face: { face_detected: true, multiface_detected: true } }, 'MULTIPLE_FACES'],
  ['no face', { ...liveness, face: { face_detected: false, multiface_detected: false } }, 'FACE_NOT_DETECTED'],
] as const) {
  test(`${label} stops before NIN; an identical failing submission reuses its stored outcome`, async t => {
    const { run, calls, db } = setup(t, () => reply(live));
    assert.partialDeepStrictEqual(await run(), { reason: reason });
    assert.partialDeepStrictEqual(await run(), { reason: reason });
    assert.equal(calls.length, 1);
    assert.equal(db.rows('User')[0].kycTier, 'PHONE');
    assert.equal(db.rows('IdentityVerification').length, 1);
    if (reason === 'LIVENESS_FAILED') {
      assert.equal(db.rows('ExceptionCase').length, 1);
      assert.equal(db.rows('RiskAssessment').length, 1);
      assert.partialDeepStrictEqual(db.rows('RiskAssessment')[0], { priority: 35, band: 'MEDIUM', mode: 'SHADOW_RULES' });
    } else {
      assert.equal(db.rows('ExceptionCase').length, 0);
    }
  });
}

test('a Dojah sandbox spoof fixture is rejected even when it omits the multiple-face field', async t => {
  const { run, calls } = setup(t, () => reply({ face: { detected: true }, liveness: { spoof: true, confidence: 90 } }));
  assert.partialDeepStrictEqual(await run(), { reason: 'LIVENESS_FAILED' });
  assert.equal(calls.length, 1);
});

test('a Dojah sandbox response without a single-face result cannot approve identity', async t => {
  const { run, calls } = setup(t, () => reply({ face: { detected: true }, liveness: { spoof: false, confidence: 90 } }));
  await assert.rejects(run(), /IDENTITY_SERVICE_BUSY/);
  assert.equal(calls.length, 1);
});

test('match false cannot promote even with high confidence; name mismatches go to review', async t => {
  const first = setup(t, path => reply(path.endsWith('liveness') ? liveness :
    { ...identity, selfie_verification: { match: false, confidence_value: 95 } }));
  assert.partialDeepStrictEqual(await first.run(), { reason: 'FACE_MISMATCH' });
  assert.equal(first.db.rows('User')[0].kycTier, 'PHONE');
  const second = setup(t, path => reply(path.endsWith('liveness') ? liveness : identity), { firstName: 'Different', lastName: 'Person' });
  assert.equal((await second.run()).status, 'MANUAL_REVIEW');
  assert.equal(second.db.rows('IdentityVerification')[0].failureReason, 'NAME_MISMATCH');
  assert.equal(second.db.rows('User')[0].kycTier, 'PHONE');
});

test('a 404 misses once; 424 and 429 back off without consuming identity attempts', async t => {
  const found = setup(t, path => path.endsWith('liveness') ? reply(liveness) : new Response(null, { status: 404 }));
  assert.partialDeepStrictEqual(await found.run(), { reason: 'NIN_NOT_FOUND' });
  assert.partialDeepStrictEqual(await found.run(), { reason: 'NIN_NOT_FOUND' });
  assert.equal(found.calls.length, 2);
  const busy = setup(t, path => path.endsWith('liveness') ? reply(liveness)
    : new Response('could contain sensitive provider data', { status: 424 }));
  await assert.rejects(busy.run(), /IDENTITY_SERVICE_BUSY/);
  assert.deepEqual(busy.delays, [250, 500]);
  assert.equal(busy.db.rows('IdentityVerification').length, 0);
  const limited = setup(t, () => new Response(null, { status: 429, headers: { 'Retry-After': '1' } }));
  await assert.rejects(limited.run(), /IDENTITY_SERVICE_BUSY/);
  assert.deepEqual(limited.delays, [1000, 1000]);
  assert.equal(limited.calls.length, 3);
});

for (const status of [408, 500, 504]) {
  test(`HTTP ${status} retries up to three requests and leaves the identity tier unchanged`, async t => {
    const { run, db, calls, delays } = setup(t, () => new Response(null, { status }));
    await assert.rejects(run(), /IDENTITY_SERVICE_BUSY/);
    assert.equal(calls.length, 3);
    assert.deepEqual(delays, [250, 500]);
    assert.equal(db.rows('IdentityVerification').length, 0);
    assert.equal(db.rows('User')[0].kycTier, 'PHONE');
  });
}

for (const [status, expected] of [[400, 'IDENTITY_BAD_INPUT'], [401, 'DOJAH_CONFIGURATION_ERROR'],
  [402, 'DOJAH_WALLET_LOW'], [403, 'DOJAH_CONFIGURATION_ERROR']] as const) {
  test(`HTTP ${status} is not retried or recorded as failed identity`, async t => {
    const { run, db, calls, alerts } = setup(t, () => new Response('sensitive provider body', { status }));
    await assert.rejects(run(), status === 400 ? /IDENTITY_BAD_INPUT/ : /IDENTITY_SERVICE_BUSY/);
    assert.equal(calls.length, 1);
    assert.equal(db.rows('IdentityVerification').length, 0);
    if (status !== 400) assert.deepEqual(alerts, [expected]);
  });
}

test('configuration isolates sandbox from live and refuses Bearer credentials', async () => {
  assert.equal(dojahConfiguration({ AMPLIFY_DATA_BUSINESS_ENV: 'sandbox' }).base, 'https://sandbox.dojah.io');
  assert.throws(() => dojahConfiguration({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', DOJAH_BASE_URL: 'https://sandbox.dojah.io' }), DojahError);
  assert.throws(() => dojahConfiguration({ DOJAH_BASE_URL: 'https://api.dojah.io' }), DojahError);
  const adapter = new DojahIdentityProvider('https://sandbox.dojah.io', 'Bearer key', 'app');
  await assert.rejects(adapter.resolveAccountName('3046507407', '011'), (e: any) => e.status === 401);
});

test('CAC uses documented company types; bank lookup preserves leading zeros and evaluates the verified name', async t => {
  const { provider, calls } = setup(t, url => {
    if (url.includes('cac/')) return reply({ company_name: 'TUNDE STORES LIMITED', status: 'Active',
      affiliates: [{ first_name: 'TUNDE', last_name: 'BAKARE', affiliate_type: 'DIRECTOR' }] });
    return reply({ account_number: '3046507407', account_name: 'BAKARE TUNDE KUNLE' });
  });
  assert.equal((await provider.lookupCac('RC', '1261103')).status, 'ACTIVE');
  assert.equal(calls.length, 1);
  assert.match(calls[0], /cac\/basic\?rc_number=1261103&company_type=COMPANY/);
  assert.equal((await provider.lookupCac('BN', '14320749', true)).people?.[0]?.role, 'director');
  assert.match(calls[2], /cac\/advance\?rc_number=14320749&company_type=BUSINESS_NAME/);
  const accountName = await provider.resolveAccountName('3046507407', '011');
  assert.match(calls[3], /general\/account\?account_number=3046507407&bank_code=011/);
  assert.equal(identityNamesMatch(accountName!, 'Tunde', 'Bakare'), true);
  assert.equal(identityNamesMatch(accountName!, 'Tunde', 'Bakari'), false);
  assert.equal(businessNamesMatch('Tunde Stores Ltd', 'TUNDE STORES LIMITED'), true);
});
