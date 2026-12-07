import test from 'node:test';
import assert from 'node:assert/strict';
import { ageRejection, providerBirthDate, identityEvidenceRejection, canonicalNin, claimIdentity } from './identity-policy';
import { DojahIdentityProvider } from './providers/dojah';

const now = new Date('2026-11-01T00:00:00Z');
const adult = { found: true, firstName: 'Tunde', lastName: 'Bakare', dob: '1990-04-15', livenessScore: 0.95, faceMatchScore: 0.95 };
test('age uses the exact eighteenth birthday in Lagos, with strict provider date formats', () => {
  assert.equal(ageRejection('2008-11-01', now), null);
  assert.equal(ageRejection('2008-11-02', now), 'UNDERAGE');
  assert.equal(ageRejection('01-Nov-2008', now), null);
  assert.equal(ageRejection('01-11-2008', now), null);
  assert.equal(ageRejection('2008-11-02', new Date('2026-11-01T23:00:00Z')), null);
  for (const value of [null, '', '2000-02-30', '2001-02-29', 'tomorrow', '2030-01-01']) assert.equal(ageRejection(value, now), 'DOB_UNVERIFIED');
  assert.deepEqual(providerBirthDate('29-Feb-2000'), { year: 2000, month: 2, day: 29 });
});
test('missing, nonfinite and out-of-range liveness evidence never passes verification', () => {
  assert.equal(identityEvidenceRejection(adult, now), null);
  for (const score of [undefined, NaN, Infinity, -1, 0.79, 90, '0.99']) {
    assert.equal(identityEvidenceRejection({ ...adult, livenessScore: score as number }, now), 'LIVENESS_FAILED');
  }
  assert.equal(identityEvidenceRejection({ ...adult, dob: '2010-01-01' }, now), 'UNDERAGE');
});
test('BVN must resolve an authoritative full NIN; masked IDs and names are not identity keys', () => {
  assert.equal(canonicalNin('NIN', '12345678901', adult), '12345678901');
  assert.equal(canonicalNin('BVN', '22222222222', adult), null);
  assert.equal(canonicalNin('BVN', '22222222222', { ...adult, nin: '1*****8901' }), null);
  assert.equal(canonicalNin('BVN', '22222222222', { ...adult, nin: '12345678901' }), '12345678901');
});
test('canonical identity claim is exclusive and idempotent for the same account', async () => {
  let owner: string | undefined;
  const client = { models: { IdentityClaim: {
    create: async (row: any) => owner ? { errors: [{}] } : (owner = row.userId, { data: row }),
    get: async () => ({ data: owner ? { userId: owner } : null }),
  } } };
  const results = await Promise.all([claimIdentity(client, 'same-nin', 'one'), claimIdentity(client, 'same-nin', 'two')]);
  assert.equal(results.filter(Boolean).length, 1);
  assert.equal(await claimIdentity(client, 'same-nin', owner!), true);
});
test('Dojah checks liveness before mapping documented NIN names and match fields', async t => {
  const original = globalThis.fetch;
  t.after(() => { globalThis.fetch = original; });
  const calls: string[] = [];
  globalThis.fetch = (async (url: string) => {
    calls.push(new URL(url).pathname);
    return Response.json({ entity: url.endsWith('liveness')
      ? { liveness: { liveness_check: true, liveness_probability: 0.6 }, face: { face_detected: true, multiface_detected: false } }
      : { firstname: 'TUNDE', surname: 'BAKARE', birthdate: '15-04-1990', selfie_verification: { confidence_value: 99.81, match: true } },
    });
  }) as typeof fetch;
  const r = await new DojahIdentityProvider('https://example.invalid', 'key', 'app').verifyNinWithSelfie('70123456789', Buffer.from('selfie'));
  assert.deepEqual(calls, ['/api/v1/ml/liveness', '/api/v1/kyc/nin/verify']);
  assert.equal(r.firstName, 'TUNDE');
  assert.equal(r.lastName, 'BAKARE');
  assert.equal(r.dob, '15-04-1990');
  assert.equal(r.faceMatch, true);
  assert.equal(r.livenessPassed, true);
  assert.equal(identityEvidenceRejection(r, now), null);
});
