import test from 'node:test';
import { SELFIE_MATCH_THRESHOLD } from '../functions/shared/providers/dojah';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { hmac } from '../functions/shared/limits';
import { businessNamesMatch, identityNamesMatch } from '../functions/shared/name-match';
import { verifyIdentityRequest, registerName } from '../functions/shared/identity-verification-flow';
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
    assert.deepEqual(body, { nin, selfie_image: '/9j/2Q==', threshold: 90 });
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
      // AppSync takes a.json() fields only as JSON strings.
      assert.equal(typeof db.rows('RiskAssessment')[0].features, 'string');
      assert.equal(JSON.parse(db.rows('RiskAssessment')[0].reasons)[0].code, 'IDENTITY_LIVENESS_FAILED');
    } else {
      assert.equal(db.rows('ExceptionCase').length, 0);
    }
  });
}

// Dojah's sandbox returns this same reply for every image, including one with no face in it (seen 2026-11-29).
const cannedSandboxLiveness = { face: { detected: true, message: 'Face detected' }, liveness: { spoof: true, confidence: 99.99 } };

test('the canned sandbox liveness reply does not decide the outcome; the NIN selfie and name checks still do', async t => {
  const passes = setup(t, path => reply(path.endsWith('liveness') ? cannedSandboxLiveness : identity));
  assert.equal((await passes.run()).status, 'VERIFIED');
  assert.equal(passes.calls.length, 2);
  assert.equal(passes.db.rows('ExceptionCase').length, 0);
  const mismatch = setup(t, path => reply(path.endsWith('liveness') ? cannedSandboxLiveness :
    { ...identity, selfie_verification: { match: false, confidence_value: 40 } }));
  assert.partialDeepStrictEqual(await mismatch.run(), { reason: 'FACE_MISMATCH' });
  assert.equal(mismatch.db.rows('User')[0].kycTier, 'PHONE');
});

test('a sandbox liveness reply in neither shape is a provider error, with a reason for the log', async t => {
  const { run, calls, alerts } = setup(t, () => reply({ face: { detected: true }, liveness: { confidence: 90 } }));
  await assert.rejects(run(), /IDENTITY_SERVICE_BUSY/);
  assert.equal(calls.length, 1);
  assert.deepEqual(alerts, ['IDENTITY_PROVIDER_UNAVAILABLE']);
});

test('live Dojah never accepts the canned sandbox shape and needs the documented liveness fields', async t => {
  const provider = new DojahIdentityProvider('https://api.dojah.io', 'raw-test-key', 'live-app', async () => {});
  t.after(() => { globalThis.fetch = originalFetch; });
  for (const entity of [cannedSandboxLiveness, { face: { detected: true }, liveness: { spoof: false, confidence: 90 } },
    { liveness: { liveness_check: true }, face: { face_detected: true } }]) {
    globalThis.fetch = (async () => reply(entity)) as typeof fetch;
    await assert.rejects(provider.verifyNinWithSelfie(nin, bytes), (e: any) => e.status === 502 && /^liveness_shape:/.test(e.detail));
  }
  globalThis.fetch = (async () => reply({ ...liveness, liveness: { liveness_check: false } })) as typeof fetch;
  assert.partialDeepStrictEqual(await provider.verifyNinWithSelfie(nin, bytes), { captureRejection: 'LIVENESS_FAILED' });
});

test('match false cannot promote even with high confidence; name mismatches go to review', async t => {
  const first = setup(t, path => reply(path.endsWith('liveness') ? liveness :
    { ...identity, selfie_verification: { match: false, confidence_value: 95 } }));
  assert.partialDeepStrictEqual(await first.run(), { reason: 'FACE_MISMATCH' });
  assert.equal(first.db.rows('User')[0].kycTier, 'PHONE');
  const second = setup(t, path => reply(path.endsWith('liveness') ? liveness : identity), { firstName: 'Different', lastName: 'Person' });
  const review: any = await second.run();
  assert.equal(review.status, 'MANUAL_REVIEW');
  assert.equal(second.db.rows('IdentityVerification')[0].failureReason, 'NAME_MISMATCH');
  // The review page may show the register's name only as far as registerName allows for the saved row.
  assert.deepEqual({ legalFirstName: review.legalFirstName, legalLastName: review.legalLastName },
    { legalFirstName: undefined, legalLastName: undefined, ...registerName(second.db.rows('IdentityVerification')[0]) });
  assert.equal(second.db.rows('User')[0].kycTier, 'PHONE');
});

test('an account with no name yet ("Pending Verification") takes its name from the ID instead of going to review', async t => {
  for (const user of [{ firstName: 'Pending', lastName: 'Verification' }, { firstName: 'Pending', lastName: 'V' }, { firstName: '', lastName: '' }]) {
    const { db, run } = setup(t, path => reply(path.endsWith('liveness') ? liveness : identity), user);
    assert.equal((await run()).status, 'VERIFIED');
    const profile = db.rows('User')[0], row = db.rows('IdentityVerification')[0];
    assert.equal(profile.kycTier, 'NIN');
    assert.deepEqual([profile.firstName, profile.lastName, profile.nameLocked], ['Tunde', 'Bakare', true]);
    assert.equal(row.failureReason, undefined);
    assert.equal(row.nameMatchScore, undefined);
  }
});

test('with no name yet, a weak face match still goes to review, and a real name that differs still counts', async t => {
  const weak = setup(t, path => reply(path.endsWith('liveness') ? liveness :
    { ...identity, selfie_verification: { match: true, confidence_value: SELFIE_MATCH_THRESHOLD - 5 } }),
    { firstName: 'Pending', lastName: 'Verification' });
  const review: any = await weak.run();
  assert.equal(review.status, 'MANUAL_REVIEW');
  assert.equal(weak.db.rows('IdentityVerification')[0].failureReason, 'FACE_MATCH_REVIEW');
  assert.notEqual(weak.db.rows('User')[0].kycTier, 'NIN');
  const pendingSurname = setup(t, path => reply(path.endsWith('liveness') ? liveness : identity), { firstName: 'Pending', lastName: 'Okafor' });
  assert.equal((await pendingSurname.run()).status, 'MANUAL_REVIEW');
  assert.equal(pendingSurname.db.rows('IdentityVerification')[0].failureReason, 'NAME_MISMATCH');
});

test('a 404 misses once; 424 and 429 back off without consuming identity attempts', async t => {
  const found = setup(t, path => path.endsWith('liveness') ? reply(liveness) : new Response(null, { status: 404 }));
  assert.partialDeepStrictEqual(await found.run(), { reason: 'NIN_NOT_FOUND' });
  assert.partialDeepStrictEqual(await found.run(), { reason: 'NIN_NOT_FOUND' });
  assert.equal(found.calls.length, 3, 'the selfie check and the register lookup, once');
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

test('a matching BVN is accepted and keyed by the BVN, since Dojah BVN replies carry no NIN', async t => {
  const { db, provider, calls } = setup(t, path => reply(path.endsWith('liveness') ? liveness : identity));
  const result = await verifyIdentityRequest(db.client(), 'buyer', { nin: '22123456789', idType: 'BVN', selfieKey: 'kyc/identity/photo.jpg' },
    { pepper: 'sandbox-pepper', readSelfie: async () => bytes, provider: () => provider, alert: () => undefined });
  assert.equal(result.status, 'VERIFIED');
  assert.equal(calls.length, 2);
  assert.equal(db.rows('User')[0].kycTier, 'NIN');
  assert.equal(db.rows('User')[0].idType, 'BVN');
  const claims = db.rows('IdentityClaim').map((c: any) => c.id);
  assert.ok(claims.includes(hmac('BVN:22123456789', 'sandbox-pepper')));
  assert.ok(claims.some((id: string) => id.startsWith('PERSON#')), 'the person (name and date of birth) is claimed too');
});

test('the same person verified by BVN on one account cannot verify by NIN on another: it goes to a reviewer', async t => {
  const { db, provider } = setup(t, path => reply(path.endsWith('liveness') ? liveness : identity));
  db.seed('User', { id: 'second', identityId: 'identity2', firstName: 'Bakare', lastName: 'Tunde Kunle', kycTier: 'PHONE' });
  const deps = { pepper: 'sandbox-pepper', readSelfie: async () => bytes, provider: () => provider, alert: () => undefined };
  assert.equal((await verifyIdentityRequest(db.client(), 'buyer', { nin: '22123456789', idType: 'BVN', selfieKey: 'kyc/identity/photo.jpg' }, deps)).status, 'VERIFIED');
  const second: any = await verifyIdentityRequest(db.client(), 'second', { nin, selfieKey: 'kyc/identity2/photo.jpg' }, deps);
  assert.deepEqual({ status: second.status, reason: second.reason }, { status: 'MANUAL_REVIEW', reason: 'POSSIBLE_DUPLICATE' });
  assert.equal(db.rows('User').find((u: any) => u.id === 'second')!.kycTier, 'PHONE');
  const row: any = db.rows('IdentityVerification').find((r: any) => r.userId === 'second');
  assert.equal(row.possibleDuplicateOf, 'buyer');
  assert.ok(!JSON.stringify(second).includes('buyer'), 'the customer is never told about the other account');
});

test('a selfie-check 404 for a NIN the register holds goes to review with the ID photo, not "not found"', async t => {
  const saved: string[] = [];
  const { db, provider, calls } = setup(t, path => path.endsWith('liveness') ? reply(liveness)
    : path.startsWith('/api/v1/kyc/nin?') ? reply({ first_name: 'TUNDE', last_name: 'BAKARE', date_of_birth: '1990-04-15', photo: 'A'.repeat(200) })
    : new Response('{"error":"selfie verification unavailable"}', { status: 404 }));
  const result: any = await verifyIdentityRequest(db.client(), 'buyer', input, { pepper: 'sandbox-pepper', readSelfie: async () => bytes,
    provider: () => provider, alert: () => undefined, savePhoto: async key => { saved.push(key); } });
  assert.deepEqual({ status: result.status, reason: result.reason, attemptsLeft: result.attemptsLeft }, { status: 'MANUAL_REVIEW', reason: 'FACE_CHECK_UNAVAILABLE', attemptsLeft: 3 });
  assert.deepEqual(calls, ['/api/v1/ml/liveness', '/api/v1/kyc/nin/verify', `/api/v1/kyc/nin?nin=${nin}`]);
  const row = db.rows('IdentityVerification')[0];
  assert.equal(row.adultVerified, true);
  assert.equal(row.livenessPassed, true);
  assert.equal(row.registerPhotoKey, saved[0]);
  assert.ok(saved[0].startsWith('kyc/identity/register-'));
  assert.equal(db.rows('User')[0].kycTier, 'PHONE', 'a reviewer decides');
});

test('a NIN the register confirms is missing is not paid for again that day', async t => {
  const { run, calls } = setup(t, path => path.endsWith('liveness') ? reply(liveness) : new Response(null, { status: 404 }));
  assert.partialDeepStrictEqual(await run(), { status: 'FAILED', reason: 'NIN_NOT_FOUND' });
  assert.equal(calls.length, 3);
  assert.partialDeepStrictEqual(await run(), { status: 'FAILED', reason: 'NIN_NOT_FOUND' });
  assert.equal(calls.length, 3, 'the same number is not sent again');
});

test('a charged ID check that gets no answer is not sent again; the liveness call still retries', async t => {
  const slow = setup(t, path => { if (path.endsWith('liveness')) return reply(liveness); throw new DOMException('timed out', 'TimeoutError'); });
  await assert.rejects(slow.run(), /IDENTITY_SERVICE_BUSY/);
  assert.deepEqual(slow.calls, ['/api/v1/ml/liveness', '/api/v1/kyc/nin/verify']);
  assert.deepEqual(slow.alerts, ['IDENTITY_PROVIDER_UNAVAILABLE']);
  assert.equal(slow.db.rows('IdentityVerification').length, 0, 'no attempt is used');
  const offline = setup(t, () => { throw new TypeError('fetch failed'); });
  await assert.rejects(offline.run(), /IDENTITY_SERVICE_BUSY/);
  assert.deepEqual(offline.calls, ['/api/v1/ml/liveness', '/api/v1/ml/liveness', '/api/v1/ml/liveness']);
});

test('the register name is shown on a review only for a name mismatch with a clear face match', () => {
  const pass = SELFIE_MATCH_THRESHOLD / 100;
  const row = { status: 'MANUAL_REVIEW', failureReason: 'NAME_MISMATCH', faceMatchScore: pass, legalFirstName: 'Tunde A.', legalLastName: 'Bakare' };
  assert.deepEqual(registerName(row), { legalFirstName: 'Tunde A.', legalLastName: 'Bakare' });
  // A weaker match is itself the reason for the review: that person has not shown they are the holder.
  assert.deepEqual(registerName({ ...row, faceMatchScore: pass - 0.01 }), {});
  assert.deepEqual(registerName({ ...row, failureReason: 'FACE_MATCH_REVIEW' }), {});
  assert.deepEqual(registerName({ ...row, faceMatchScore: null }), {});
  // Never on a failed check, whatever was saved with it.
  assert.deepEqual(registerName({ ...row, status: 'FAILED' }), {});
  assert.deepEqual(registerName({ ...row, legalLastName: '' }), {});
});
