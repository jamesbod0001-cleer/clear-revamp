import test from 'node:test';
import assert from 'node:assert/strict';
import { waIdAction, ID_SELFIE_MAX_BYTES, type IdPageDeps } from './id-page';

const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(2000, 7)]).toString('base64');
const TOKEN = 'a'.repeat(24);

function page(over: Partial<{ action: string; verified: boolean; result: any; limited: boolean; refuse: string }> = {}) {
  const calls: any[] = [];
  let name: { first: string; last: string } | null = over.verified ? { first: 'TUNDE', last: 'BAKARE' } : null;
  const deps: IdPageDeps = {
    store: {
      pinToken: async (t: string) => t === TOKEN ? { number: '2348021234567', userId: 'user-1', action: (over.action ?? 'identity') as any, dealId: '', tries: 0 } : null,
      pinTokenTry: async () => { calls.push(['try']); },
      usePinToken: async () => { calls.push(['used']); return true as any; },
    } as any,
    verifiedName: async () => name,
    saveSelfie: async (userId, jpeg) => { calls.push(['selfie', userId, jpeg.length]); return `kyc/wa/${userId}/1.jpg`; },
    verify: async (userId, input) => {
      calls.push(['verify', userId, input]);
      if (over.refuse) throw new Error(over.refuse);
      const r = over.result ?? { status: 'VERIFIED', legalFirstName: 'TUNDE', legalLastName: 'BAKARE' };
      if (r.status === 'VERIFIED') name = { first: r.legalFirstName, last: r.legalLastName };
      return r;
    },
    done: async (number, _u, first) => { calls.push(['done', number, first]); },
    limit: async () => !over.limited,
    chatNumber: '2349000000000',
  };
  return { deps, calls };
}
const ok = { idType: 'NIN', number: '123 4567 8901', consent: true, selfie: JPEG };

test('the ID page opens only from an unused identity link, and shows nothing about the person before the check', async () => {
  const { deps } = page();
  assert.deepEqual(await waIdAction(TOKEN, 'idView', {}, deps), { action: 'identity', step: 'enter', chatLink: 'https://wa.me/2349000000000' });
  await assert.rejects(waIdAction('b'.repeat(24), 'idView', {}, deps), /^Error: EXPIRED\|/);
  // A link made for releasing a payment cannot open the ID page.
  await assert.rejects(waIdAction(TOKEN, 'idView', {}, page({ action: 'release' }).deps), /^Error: EXPIRED\|/);
  await assert.rejects(waIdAction(TOKEN, 'idDelete', {}, deps), /^Error: NOT_ALLOWED\|/);
  await assert.rejects(waIdAction(TOKEN, 'idView', {}, page({ limited: true }).deps), /^Error: TOO_MANY\|/);
});

test('a good number and selfie verify the account, use the link up and tell the chat; the name appears only then', async () => {
  const { deps, calls } = page();
  const view = await waIdAction(TOKEN, 'idVerify', ok, deps);
  assert.deepEqual(view, { action: 'identity', step: 'done', firstName: 'TUNDE', lastName: 'BAKARE', dailyLimit: 50000, nextLimit: 200000, chatLink: 'https://wa.me/2349000000000' });
  assert.deepEqual(calls.map(c => c[0]), ['selfie', 'verify', 'used', 'done']);
  assert.deepEqual(calls[1], ['verify', 'user-1', { nin: '12345678901', idType: 'NIN', selfieKey: 'kyc/wa/user-1/1.jpg' }]);
  assert.deepEqual(calls[3], ['done', '2348021234567', 'TUNDE']);
  // Opened again (or by BVN on an already verified account): done, with no second check.
  const again = page({ verified: true });
  assert.equal((await waIdAction(TOKEN, 'idVerify', { ...ok, idType: 'BVN' }, again.deps)).step, 'done');
  assert.deepEqual(again.calls, []);
});

test('bad input never reaches the paid check: wrong length, no consent, no selfie, not a JPEG, too large', async () => {
  for (const [payload, code] of [
    [{ ...ok, number: '1234567890' }, 'INVALID_NUMBER'], [{ ...ok, number: '1234567890a' }, 'INVALID_NUMBER'],
    [{ ...ok, consent: 'yes' }, 'CONSENT_NEEDED'], [{ ...ok, selfie: '' }, 'SELFIE_NEEDED'],
    [{ ...ok, selfie: Buffer.from('<svg onload=alert(1)>').toString('base64') }, 'SELFIE_NEEDED'],
    [{ ...ok, selfie: 'not base64 !!' }, 'SELFIE_NEEDED'],
    [{ ...ok, selfie: Buffer.concat([Buffer.from([0xff, 0xd8, 0xff]), Buffer.alloc(ID_SELFIE_MAX_BYTES + 10)]).toString('base64') }, 'SELFIE_NEEDED'],
  ] as const) {
    const { deps, calls } = page();
    await assert.rejects(waIdAction(TOKEN, 'idVerify', payload as any, deps), new RegExp(`^Error: ${code}\\|`));
    assert.deepEqual(calls, [], code);
  }
});

test('a check that does not pass counts a try on the link and says what to change, in Cleer’s words', async () => {
  const miss = page({ result: { status: 'FAILED', failureReason: 'FACE_MISMATCH', attemptsLeft: 2 } });
  const view = await waIdAction(TOKEN, 'idVerify', ok, miss.deps);
  assert.equal(view.step, 'enter'); assert.equal(view.attemptsLeft, 2);
  assert.match(view.problem!, /didn’t match the photo on your ID record/);
  assert.equal(view.firstName, undefined, 'no name is shown when the face did not match');
  assert.deepEqual(miss.calls.map(c => c[0]), ['selfie', 'verify', 'try']);
  const odd = page({ result: { status: 'FAILED', failureReason: 'PROVIDER_SAID_SOMETHING' } });
  assert.match((await waIdAction(TOKEN, 'idVerify', ok, odd.deps)).problem!, /^We couldn’t verify you this time\./);
});

test('a case for a person at Cleer ends the link without more tries; the app’s own refusals pass through as written', async () => {
  const review = page({ result: { status: 'MANUAL_REVIEW', failureReason: 'POSSIBLE_DUPLICATE' } });
  assert.deepEqual(await waIdAction(TOKEN, 'idVerify', ok, review.deps), { action: 'identity', step: 'review', chatLink: 'https://wa.me/2349000000000' });
  assert.deepEqual(review.calls.map(c => c[0]), ['selfie', 'verify', 'used']);
  const locked = page({ refuse: 'IDENTITY_LOCKED|Too many tries today. Try again tomorrow.' });
  await assert.rejects(waIdAction(TOKEN, 'idVerify', ok, locked.deps), /^Error: IDENTITY_LOCKED\|Too many tries today/);
});
