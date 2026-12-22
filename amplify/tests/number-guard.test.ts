import test from 'node:test';
import assert from 'node:assert/strict';
import { numberMoveRefusal, refuseNumberMove } from '../functions/shared/number-guard';
import { RULES } from '../functions/shared/rules';

/**
 * Ngozi signs in to Cleer with +2348035550519. Someone else is now trying to make that number theirs: by signing up
 * on it, or by adding it to an account they are signed in to.
 */
const PHONE = '+2348035550519', NOW = Date.parse('2026-12-21T21:30:00Z'), DAY = 86_400_000;
const WINDOW = RULES.security.numberInUseWindowMs;

type Holder = { sub?: string; email?: string; verified?: boolean; enabled?: boolean; created?: number; modified?: number; devices?: any[] };
function signIn(holder: Holder | null | 'down') {
  const asked: string[] = [];
  return {
    asked,
    async send(command: any) {
      const kind = command.constructor.name; asked.push(kind);
      if (holder === 'down') { const e = new Error('throttled'); e.name = 'TooManyRequestsException'; throw e; }
      if (kind === 'AdminGetUserCommand') {
        if (!holder) { const e = new Error('none'); e.name = 'UserNotFoundException'; throw e; }
        return {
          Username: 'ngozi-login', Enabled: holder.enabled ?? true,
          UserCreateDate: new Date(holder.created ?? NOW - 400 * DAY), UserLastModifiedDate: new Date(holder.modified ?? NOW - 400 * DAY),
          UserAttributes: [{ Name: 'sub', Value: holder.sub ?? 'ngozi' }, { Name: 'phone_number', Value: PHONE },
            { Name: 'phone_number_verified', Value: String(holder.verified ?? true) }, ...(holder.email ? [{ Name: 'email', Value: holder.email }] : [])],
        };
      }
      if (kind === 'AdminListDevicesCommand') return { Devices: holder?.devices ?? [] };
      throw new Error(`unexpected ${kind}`);
    },
  };
}
const refusal = (holder: Holder | null | 'down', requester: { sub?: string; email?: string } = { sub: 'emeka' }) =>
  numberMoveRefusal(signIn(holder), 'pool', PHONE, requester, NOW);
const device = (lastAuthMsAgo: number) => ({ DeviceKey: 'k', DeviceCreateDate: new Date(NOW - 500 * DAY), DeviceLastModifiedDate: new Date(NOW - 500 * DAY), DeviceLastAuthenticatedDate: new Date(NOW - lastAuthMsAgo) });

test('a number nobody signs in with, or that the asker already signs in with, is free', async () => {
  assert.equal(await refusal(null), null);
  assert.equal(await refusal({ sub: 'emeka' }), null);
  // An abandoned sign-up that never verified the number holds nothing.
  assert.equal(await refusal({ verified: false, created: NOW - DAY }), null);
});

test('an account in use keeps its number', async () => {
  assert.equal(await refusal({ devices: [device(3 * DAY)] }), 'IN_USE', 'signed in on a phone this week');
  assert.equal(await refusal({ devices: [device(WINDOW - DAY)] }), 'IN_USE', 'signed in near the end of the window');
  assert.equal(await refusal({ created: NOW - 10 * DAY }), 'IN_USE', 'opened this month');
  assert.equal(await refusal({ modified: NOW - 10 * DAY }), 'IN_USE', 'changed this month');
});

test('an account unused for the whole window can lose its number to its new holder', async () => {
  assert.equal(await refusal({ devices: [device(WINDOW + DAY)] }), null);
  assert.equal(await refusal({}), null);
  // A switched-off account holds its number for nobody.
  assert.equal(await refusal({ enabled: false, devices: [device(DAY)] }), null);
});

test('the same person with a second account is sent to log in, however long ago they last did', async () => {
  assert.equal(await refusal({ email: 'ngozi@example.com' }, { sub: 'ngozi-2', email: ' NGOZI@example.com' }), 'OWN_ACCOUNT');
  assert.equal(await refusal({ email: 'ngozi@example.com', enabled: false }, { sub: 'ngozi-2', email: 'ngozi@example.com' }), 'OWN_ACCOUNT');
  assert.equal(await refusal({ email: 'ngozi@example.com' }, { sub: 'emeka', email: 'emeka@example.com' }), null);
});

test('when the sign-in service can\'t be asked, nothing moves', async () => {
  await assert.rejects(refusal('down'), /throttled/);
});

test('the refusal reaches the app as a code it can read, with a sentence for anyone else', async () => {
  await assert.rejects(refuseNumberMove(signIn({ devices: [device(DAY)] }), 'pool', PHONE, { sub: 'emeka' }, NOW),
    (e: Error) => e.message.startsWith('NUMBER_IN_USE: ') && /still in use/.test(e.message));
  await assert.rejects(refuseNumberMove(signIn({ email: 'a@b.co' }), 'pool', PHONE, { email: 'a@b.co' }, NOW), /^Error: NUMBER_OWN_ACCOUNT: /);
  await refuseNumberMove(signIn(null), 'pool', PHONE, { sub: 'emeka' }, NOW);
  // Something that isn't a phone number is not this check's business.
  assert.equal(await numberMoveRefusal(signIn('down'), 'pool', 'not-a-number', {}, NOW), null);
});
