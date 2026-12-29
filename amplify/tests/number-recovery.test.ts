import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { hmac } from '../functions/shared/limits';
import { SELFIE_MATCH_THRESHOLD } from '../functions/shared/providers/dojah';
import { claimContact, claimNewProfileContacts, contactClaimId } from '../functions/shared/contact-claims';
import { isOwnDuplicate, maskPhone, verifyIdentityRequest } from '../functions/shared/identity-verification-flow';
import { confirmFreshStart, numberHolder, numberMovedTo, recoverAccount, settleNumberMove } from '../functions/shared/number-recovery';
import { dispatchNotifications } from '../functions/shared/notification-dispatch';

/**
 * Sample people.
 *   Ngozi   opened her Cleer account in March on 0803 555 0519 and verified it with her NIN. She has money in a deal.
 *   Emeka   was given 0803 555 0519 by the network after Ngozi stopped using it. He has his own NIN.
 *   Ngozi now uses 0812 555 7788.
 */
const OLD = '+2348035550519', NEW = '+2348125557788';
const NGOZI_NIN = '70123456789', EMEKA_NIN = '70987654321';
const PEPPER = 'test-pepper';
const NEW_PASSWORD = 'Market-day-2026';
const PASS = SELFIE_MATCH_THRESHOLD / 100;
const ON = { NUMBER_RECOVERY_ENABLED: 'true', USER_POOL_CLIENT_ID: 'app-client' };
const uuid = (n: number) => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
process.env.USER_POOL_ID = 'pool';

/** A small sign-in service that keeps Cognito's rule: one verified phone number signs in to one account. */
class SignIn {
  users: any[] = [];
  failNext: string | null = null;
  add(sub: string, username: string, phone: string, o: { confirmed?: boolean; verified?: boolean; code?: string; email?: string; created?: Date; devices?: any[] } = {}) {
    this.users.push({ sub, username, phone, confirmed: o.confirmed ?? true, verified: o.verified ?? true, code: o.code, enabled: true, signedOut: 0,
      email: o.email, created: o.created ?? new Date('2026-03-04T09:00:00Z'), devices: o.devices ?? [] });
  }
  user = (sub: string) => this.users.find(u => u.sub === sub);
  private holder = (phone: string) => this.users.find(u => u.phone === phone && u.verified && u.confirmed);
  private error(name: string): never { const e = new Error(name); e.name = name; throw e; }
  private attributes = (u: any) => [{ Name: 'sub', Value: u.sub }, { Name: 'phone_number', Value: u.phone }, { Name: 'phone_number_verified', Value: String(u.verified) },
    ...(u.email ? [{ Name: 'email', Value: u.email }] : [])];
  async send(command: any): Promise<any> {
    const kind = command.constructor.name, input = command.input;
    if (this.failNext === kind) { this.failNext = null; this.error('InternalErrorException'); }
    const named = () => this.users.find(u => u.username === input.Username) ?? this.error('UserNotFoundException');
    switch (kind) {
      case 'ConfirmSignUpCommand': {
        const u = named();
        if (u.code !== input.ConfirmationCode) this.error('CodeMismatchException');
        const other = this.holder(u.phone);
        if (other && other !== u) { if (!input.ForceAliasCreation) this.error('AliasExistsException'); other.verified = false; }
        u.confirmed = true; u.verified = true;
        return {};
      }
      case 'AdminGetUserCommand': {
        const u = this.users.find(x => x.username === input.Username) ?? this.holder(input.Username) ?? this.error('UserNotFoundException');
        return { Username: u.username, UserAttributes: this.attributes(u), Enabled: u.enabled, UserCreateDate: u.created, UserLastModifiedDate: u.modified ?? u.created };
      }
      case 'AdminListDevicesCommand': return { Devices: named().devices };
      case 'ListUsersCommand': {
        const sub = /sub = "(.+)"/.exec(input.Filter)?.[1];
        return { Users: this.users.filter(u => u.sub === sub).map(u => ({ Username: u.username, Attributes: this.attributes(u) })) };
      }
      case 'AdminUpdateUserAttributesCommand': {
        const u = named(), next = Object.fromEntries(input.UserAttributes.map((a: any) => [a.Name, a.Value]));
        const phone = next.phone_number ?? u.phone, verified = next.phone_number_verified === undefined ? u.verified : next.phone_number_verified === 'true';
        const other = this.holder(phone);
        if (verified && other && other !== u) this.error('AliasExistsException');
        // Like the real service, a change to an account counts as using it (number-guard.ts accountInUse).
        u.phone = phone; u.verified = verified; u.modified = new Date();
        return {};
      }
      case 'AdminSetUserPasswordCommand': {
        // The pool's rule, in short: eight or more characters with a digit.
        if (!/^(?=.*\d).{8,}$/.test(input.Password)) this.error('InvalidPasswordException');
        named().password = input.Password;
        return {};
      }
      case 'AdminUserGlobalSignOutCommand': named().signedOut++; return {};
      case 'AdminDisableUserCommand': named().enabled = false; return {};
    }
    throw new Error(`unexpected ${kind}`);
  }
}

/** Ngozi's account as it stands, and Emeka part-way through sign-up on her old number. */
function world() {
  const db = new FakeDb(), client = db.client(), signIn = new SignIn();
  db.seed('User', { id: 'ngozi', identityId: 'id-ngozi', firstName: 'Ngozi', lastName: 'Okafor', phoneNumber: OLD, isPhoneVerified: true,
    kycTier: 'NIN', accountStatus: 'ACTIVE', lifetimeVolume: 180_000, reservedVolume: 45_000, createdAt: '2026-03-04T09:00:00.000Z' });
  db.seed('IdentityClaim', { id: hmac(NGOZI_NIN, PEPPER), userId: 'ngozi', createdAt: '2026-03-04T09:05:00.000Z' });
  db.seed('IdentityClaim', { id: contactClaimId('PHONE', OLD)!, userId: 'ngozi', createdAt: '2026-03-04T09:00:00.000Z' });
  signIn.add('ngozi', uuid(1), OLD);
  return { db, client, signIn };
}

test('the masked number shows only enough for its owner to recognise it', () => {
  assert.equal(maskPhone(OLD), '+234 80• ••• 0519');
  assert.equal(maskPhone('+447911123456'), '+44 ••• ••• 3456');
});

test('starting fresh needs the code texted to the number, and moves only the sign-in', async () => {
  const { signIn } = world();
  signIn.add('emeka', uuid(2), OLD, { confirmed: false, verified: false, code: '482913' });
  // Switched off, the number stays where it is and the person is sent to log in.
  await assert.rejects(confirmFreshStart({ username: uuid(2), code: '482913' }, signIn, {}), /NOT_AVAILABLE/);
  // A wrong code changes nothing, and neither does anything that is not the hidden sign-up name.
  await assert.rejects(confirmFreshStart({ username: uuid(2), code: '000000' }, signIn, ON), /CODE_MISMATCH/);
  await assert.rejects(confirmFreshStart({ username: OLD, code: '482913' }, signIn, ON), /INVALID_REQUEST/);
  await assert.rejects(confirmFreshStart({ username: uuid(2), code: '4829' }, signIn, ON), /CODE_MISMATCH/);
  assert.equal(await numberHolder(signIn, OLD), 'ngozi');
  assert.equal(await numberMovedTo('emeka', OLD, signIn, ON), false);

  assert.deepEqual(await confirmFreshStart({ username: uuid(2), code: '482913' }, signIn, ON), { ok: true });
  assert.equal(await numberHolder(signIn, OLD), 'emeka');
  assert.equal(await numberMovedTo('emeka', OLD, signIn, ON), true);
  assert.equal(await numberMovedTo('emeka', OLD, signIn, {}), false, 'off means the old rule: one number, one account');
  // Ngozi's account is still there with everything on it; it just cannot be reached through this number any more.
  assert.equal(signIn.user('ngozi').enabled, true);
  assert.equal(signIn.user('ngozi').verified, false);
});

test('the number never moves off an account that is in use, nor to a second account of the same person', async () => {
  const day = 86_400_000;
  // Ngozi signed in on her phone last week: whoever is signing up on her number, it is not a recycled number.
  const inUse = world();
  inUse.signIn.user('ngozi').devices = [{ DeviceKey: 'ngozi-phone', DeviceCreateDate: new Date('2026-03-04T09:00:00Z'), DeviceLastAuthenticatedDate: new Date(Date.now() - 7 * day) }];
  inUse.signIn.add('emeka', uuid(2), OLD, { confirmed: false, verified: false, code: '482913' });
  await assert.rejects(confirmFreshStart({ username: uuid(2), code: '482913' }, inUse.signIn, ON), /NUMBER_IN_USE/);
  assert.equal(await numberHolder(inUse.signIn, OLD), 'ngozi', 'the number stays with Ngozi');
  assert.equal(inUse.signIn.user('emeka').confirmed, false);

  // An account opened in the last three months counts as in use too, even before its first device is recorded.
  const fresh = world();
  fresh.signIn.user('ngozi').created = new Date(Date.now() - 20 * day);
  fresh.signIn.add('emeka', uuid(2), OLD, { confirmed: false, verified: false, code: '482913' });
  await assert.rejects(confirmFreshStart({ username: uuid(2), code: '482913' }, fresh.signIn, ON), /NUMBER_IN_USE/);

  // Ngozi herself, signing up again on a second phone with her own email: she is sent to log in, even if unused for months.
  const again = world();
  again.signIn.user('ngozi').email = 'ngozi@example.com';
  again.signIn.add('ngozi-2', uuid(3), OLD, { confirmed: false, verified: false, code: '482913', email: 'Ngozi@Example.com ' });
  await assert.rejects(confirmFreshStart({ username: uuid(3), code: '482913' }, again.signIn, ON), /NUMBER_OWN_ACCOUNT/);
  assert.equal(await numberHolder(again.signIn, OLD), 'ngozi');

  // A sign-up that doesn't exist is refused before anything is checked or moved.
  await assert.rejects(confirmFreshStart({ username: uuid(9), code: '482913' }, again.signIn, ON), /INVALID_REQUEST/);
});

test('when a number does move, its previous account is told at once and staff see it', async () => {
  const { db, client, signIn } = world();
  signIn.add('emeka', uuid(2), OLD, { confirmed: false, verified: false, code: '482913' });
  assert.deepEqual(await confirmFreshStart({ username: uuid(2), code: '482913' }, signIn, ON, { client }), { ok: true });
  const told = db.rows('Activity').filter(a => a.userId === 'ngozi');
  assert.equal(told.length, 1);
  assert.equal(told[0].heading, 'Your phone number was moved to a new account');
  assert.match(told[0].supportingText, /If this wasn’t you, contact Cleer Support now/);
  assert.doesNotMatch(told[0].supportingText, /0519.*0519/);
  const cases = db.rows('ExceptionCase').filter(c => c.userId === 'ngozi');
  assert.equal(cases.length, 1);
  assert.equal(cases[0].severity, 'MEDIUM');
  assert.equal(db.rows('Activity').filter(a => a.userId === 'emeka').length, 0, 'the new holder learns nothing about the old account');
});

test('the new holder gets a profile, but the number passes to them only after their own ID is verified', async () => {
  const { db, client, signIn } = world();
  signIn.add('emeka', uuid(2), OLD, { confirmed: false, verified: false, code: '482913' });
  const profile = { id: 'emeka', phoneNumber: OLD, isPhoneVerified: true };
  // Before the code is confirmed the number is simply in use.
  assert.deepEqual(await claimNewProfileContacts(client, 'emeka', profile, { phoneMoved: () => numberMovedTo('emeka', OLD, signIn, ON) }), { inUse: 'PHONE' });
  await confirmFreshStart({ username: uuid(2), code: '482913' }, signIn, ON);
  assert.deepEqual(await claimNewProfileContacts(client, 'emeka', profile, { phoneMoved: () => numberMovedTo('emeka', OLD, signIn, ON) }),
    { returning: false, phonePending: true });
  db.seed('User', { ...profile, identityId: 'id-emeka', firstName: 'Emeka', lastName: 'Eze', kycTier: 'PHONE', accountStatus: 'ACTIVE' });
  const claim = () => db.table('IdentityClaim').get(contactClaimId('PHONE', OLD)!)!.userId;
  assert.equal(claim(), 'ngozi');

  // Not verified yet: nothing moves, however often it is asked.
  assert.equal(await settleNumberMove(client, 'emeka', signIn, ON), null);
  assert.equal(claim(), 'ngozi');
  assert.equal(db.table('User').get('ngozi')!.isPhoneVerified, true);

  // Emeka verifies his own NIN and selfie.
  db.seed('User', { ...db.table('User').get('emeka'), kycTier: 'NIN' });
  assert.equal(await settleNumberMove(client, 'emeka', signIn, {}), null, 'switched off');
  assert.deepEqual(await settleNumberMove(client, 'emeka', signIn, ON), { movedFrom: 'ngozi' });
  assert.equal(claim(), 'emeka');
  const ngozi = db.table('User').get('ngozi')!;
  assert.equal(ngozi.isPhoneVerified, false);
  // Her deals, money and verified identity are untouched.
  assert.deepEqual([ngozi.kycTier, ngozi.accountStatus, ngozi.lifetimeVolume, ngozi.reservedVolume], ['NIN', 'ACTIVE', 180_000, 45_000]);
  assert.equal(db.table('IdentityClaim').get(hmac(NGOZI_NIN, PEPPER))!.userId, 'ngozi');
  const told = db.rows('Activity').filter(a => a.userId === 'ngozi');
  assert.equal(told.length, 1);
  assert.equal(told[0].heading, 'Your phone number has a new owner');
  assert.match(told[0].supportingText, /\+234 80• ••• 0519/);
  assert.doesNotMatch(told[0].supportingText, /Emeka|5550519/);
  assert.equal(db.rows('ExceptionCase').filter(c => c.userId === 'ngozi').length, 1);
  // Asking again changes nothing more.
  assert.equal(await settleNumberMove(client, 'emeka', signIn, ON), null);
  assert.equal(db.rows('Activity').filter(a => a.userId === 'ngozi').length, 1);
});

test('a verified account cannot take a number that the sign-in service has not moved to it', async () => {
  const { db, client, signIn } = world();
  // Emeka claims to be on Ngozi's number, but Cognito still signs it in to her.
  signIn.add('emeka', uuid(2), OLD, { confirmed: true, verified: false });
  db.seed('User', { id: 'emeka', phoneNumber: OLD, isPhoneVerified: true, kycTier: 'NIN', accountStatus: 'ACTIVE' });
  assert.equal(await settleNumberMove(client, 'emeka', signIn, ON), null);
  assert.equal(db.table('IdentityClaim').get(contactClaimId('PHONE', OLD)!)!.userId, 'ngozi');
  assert.equal(db.table('User').get('ngozi')!.isPhoneVerified, true);
});

test('no texts go to a number the account no longer holds', async () => {
  const sent: string[] = [];
  const deps = { available: { push: false, email: false, sms: true, whatsapp: false }, claim: async () => true, sent: async () => {},
    send: async (channel: string) => { sent.push(channel); } } as any;
  const prefs = { push: false, email: false, sms: true };
  await dispatchNotifications({ id: 'a1' }, { phoneNumber: OLD, isPhoneVerified: true, notificationPreferences: prefs }, deps);
  assert.deepEqual(sent, ['sms']);
  await dispatchNotifications({ id: 'a2' }, { phoneNumber: OLD, isPhoneVerified: false, notificationPreferences: prefs }, deps);
  assert.deepEqual(sent, ['sms'], 'the old owner’s updates must not reach the number’s new holder');
});

// ---- The ID check: who is told that an ID is already on another account ----

const evidence = (o: Record<string, unknown> = {}) => ({ found: true, firstName: 'NGOZI', lastName: 'OKAFOR', dob: '1990-04-15', nin: NGOZI_NIN,
  faceMatch: true, faceMatchScore: 0.95, livenessPassed: true, livenessScore: 0.97, ref: 'ref-1', ...o });
function check(db: FakeDb, sub: string, nin: string, result: Record<string, unknown>, selfie = 'selfie-1') {
  let asked = 0;
  const run = () => verifyIdentityRequest(db.client(), sub, { nin, selfieKey: `kyc/id-${sub}/${selfie}.jpg` }, {
    pepper: PEPPER, readSelfie: async () => Buffer.from(selfie),
    provider: () => ({ name: 'stub', verifyNinWithSelfie: async () => { asked++; return result; }, verifyBvnWithSelfie: async () => { asked++; return result; } }) as any,
    alert: () => {},
  });
  return { run, asked: () => asked };
}
const newcomer = (db: FakeDb, sub: string, phone: string, name = ['Ngozi', 'Okafor']) =>
  db.seed('User', { id: sub, identityId: `id-${sub}`, firstName: name[0], lastName: name[1], phoneNumber: phone, isPhoneVerified: true, kycTier: 'PHONE', accountStatus: 'ACTIVE' });

test('a stranger who types someone’s NIN is never told it is on Cleer', async () => {
  const { db } = world();
  newcomer(db, 'stranger', '+2348090000001', ['Tunde', 'Bakare']);
  // The selfie is checked first, and it is not Ngozi's face.
  const attempt = check(db, 'stranger', NGOZI_NIN, evidence({ faceMatch: false, faceMatchScore: 0.41 }));
  const result: any = await attempt.run();
  assert.equal(attempt.asked(), 1);
  assert.deepEqual([result.status, result.reason], ['FAILED', 'FACE_MISMATCH']);
  for (const field of ['otherAccountPhone', 'otherAccountSince', 'otherAccountSameNumber']) assert.equal(result[field], undefined, field);
  assert.ok(!JSON.stringify(result).includes('0519'));
  // The same answer as for an ID nobody has used: nothing distinguishes the two.
  const unused = check(db, 'stranger', '70555555555', evidence({ faceMatch: false, faceMatchScore: 0.41 }), 'selfie-2');
  assert.deepEqual(Object.keys(await unused.run() as any).sort(), Object.keys(result).sort());
});

test('a face that is close but not clear goes to review, with no word of the other account', async () => {
  const { db } = world();
  newcomer(db, 'lookalike', '+2348090000002');
  const result: any = await check(db, 'lookalike', NGOZI_NIN, evidence({ faceMatchScore: PASS - 0.05 })).run();
  assert.equal(result.status, 'MANUAL_REVIEW');
  assert.equal(result.otherAccountPhone, undefined);
  assert.equal(db.table('User').get('lookalike')!.kycTier, 'PHONE');
});

test('the holder of the ID is told they already have an account, with its masked number and when it opened', async () => {
  const { db } = world();
  newcomer(db, 'ngozi-new', NEW);
  const attempt = check(db, 'ngozi-new', NGOZI_NIN, evidence());
  const result: any = await attempt.run();
  assert.deepEqual([result.status, result.reason], ['FAILED', 'NIN_IN_USE']);
  assert.equal(result.otherAccountPhone, '+234 80• ••• 0519');
  assert.equal(result.otherAccountSince, '2026-03-04T09:00:00.000Z');
  assert.equal(result.otherAccountSameNumber, false);
  assert.ok(!JSON.stringify(result).includes('8035550519'), 'never the whole number');
  assert.equal(db.table('User').get('ngozi-new')!.kycTier, 'PHONE');
  assert.equal(isOwnDuplicate(db.rows('IdentityVerification').find(r => r.userId === 'ngozi-new')!), true);
  // Opening the page again shows the same thing without paying for another check.
  const again: any = await attempt.run();
  assert.equal(attempt.asked(), 1);
  assert.deepEqual([again.reason, again.otherAccountPhone, again.otherAccountSince], ['NIN_IN_USE', '+234 80• ••• 0519', '2026-03-04T09:00:00.000Z']);
});

test('when the other account is on this same number, the page is told so', async () => {
  const { db } = world();
  newcomer(db, 'ngozi-again', OLD);
  const result: any = await check(db, 'ngozi-again', NGOZI_NIN, evidence()).run();
  assert.deepEqual([result.reason, result.otherAccountSameNumber], ['NIN_IN_USE', true]);
});

test('a closed account is not shown: the ID is simply in use', async () => {
  const { db } = world();
  db.seed('User', { ...db.table('User').get('ngozi'), accountStatus: 'CLOSED' });
  newcomer(db, 'ngozi-new', NEW);
  const result: any = await check(db, 'ngozi-new', NGOZI_NIN, evidence()).run();
  assert.deepEqual([result.reason, result.otherAccountPhone], ['NIN_IN_USE', undefined]);
});

test('an ID nobody else has still verifies as before', async () => {
  const { db } = world();
  newcomer(db, 'emeka', OLD, ['Emeka', 'Eze']);
  const result: any = await check(db, 'emeka', EMEKA_NIN, evidence({ firstName: 'EMEKA', lastName: 'EZE', nin: EMEKA_NIN })).run();
  assert.equal(result.status, 'VERIFIED');
  assert.equal(db.table('User').get('emeka')!.kycTier, 'NIN');
});

// ---- Recovering an account onto the number its owner has now ----

/** Ngozi has signed up again on her new number and her selfie has just matched the NIN her old account holds. */
async function ngoziOnHerNewNumber(score = 0.95) {
  const w = world();
  w.signIn.add('ngozi-new', uuid(3), NEW);
  newcomer(w.db, 'ngozi-new', NEW);
  await claimContact(w.client, 'PHONE', NEW, 'ngozi-new');
  await check(w.db, 'ngozi-new', NGOZI_NIN, evidence({ faceMatchScore: score })).run();
  const recovered: string[] = [];
  const recover = (source: Record<string, string | undefined> = ON, now = Date.now(), password: unknown = NEW_PASSWORD) =>
    recoverAccount(w.client, 'ngozi-new', { cognito: w.signIn, password, now: () => now, recordRecovery: async id => { recovered.push(id); } }, source);
  return { ...w, recover, recovered };
}

test('the owner of an account gets it back on the number they use now', async () => {
  const { db, signIn, recover, recovered } = await ngoziOnHerNewNumber();
  assert.deepEqual(await recover(), { ok: true, phone: NEW, maskedPhone: '+234 81• ••• 7788', passwordSet: true });
  // The password she chose is on the older account, so she can log in at once with no code sent anywhere.
  assert.equal(signIn.user('ngozi').password, NEW_PASSWORD);
  // The older account now signs in with her new number, and every old session is ended.
  assert.equal(await numberHolder(signIn, NEW), 'ngozi');
  assert.equal(await numberHolder(signIn, OLD), null);
  assert.ok(signIn.user('ngozi').signedOut >= 1);
  assert.equal(signIn.user('ngozi-new').enabled, false);
  const ngozi = db.table('User').get('ngozi')!;
  assert.deepEqual([ngozi.phoneNumber, ngozi.isPhoneVerified, ngozi.kycTier, ngozi.lifetimeVolume, ngozi.reservedVolume], [NEW, true, 'NIN', 180_000, 45_000]);
  assert.equal(db.table('User').get('ngozi-new')!.accountStatus, 'CLOSED');
  // One number, one account: her new number is hers, and her old one is free for whoever holds it now.
  assert.equal(db.table('IdentityClaim').get(contactClaimId('PHONE', NEW)!)!.userId, 'ngozi');
  assert.equal(db.table('IdentityClaim').has(contactClaimId('PHONE', OLD)!), false);
  // Money released today waits until tomorrow, and both she and the team have a record of it.
  assert.deepEqual(recovered, ['ngozi']);
  const told = db.rows('Activity').filter(a => a.userId === 'ngozi' && a.heading === 'Account recovered');
  assert.equal(told.length, 1);
  assert.match(told[0].supportingText, /\+234 81• ••• 7788/);
  assert.equal(db.rows('ExceptionCase').filter(c => c.userId === 'ngozi').length, 1);
  // The empty account is closed, so it cannot be used to do it twice.
  await assert.rejects(recover(), /RECOVERY_NEEDS_SUPPORT/);
});

test('recovery leaves the old number with its new holder when they have already taken it over', async () => {
  const { db, client, signIn, recover } = await ngoziOnHerNewNumber();
  // Emeka started fresh on her old number and verified his own ID before she came back.
  signIn.add('emeka', uuid(2), OLD, { confirmed: false, verified: false, code: '482913' });
  await confirmFreshStart({ username: uuid(2), code: '482913' }, signIn, ON);
  db.seed('User', { id: 'emeka', phoneNumber: OLD, isPhoneVerified: true, kycTier: 'NIN', accountStatus: 'ACTIVE' });
  await settleNumberMove(client, 'emeka', signIn, ON);
  await recover();
  assert.equal(db.table('IdentityClaim').get(contactClaimId('PHONE', OLD)!)!.userId, 'emeka');
  assert.equal(await numberHolder(signIn, OLD), 'emeka');
  assert.equal(await numberHolder(signIn, NEW), 'ngozi');
  assert.equal(db.table('User').get('ngozi')!.phoneNumber, NEW);
});

test('recovery is refused without the proof, and nothing changes', async () => {
  const unchanged = (w: { db: FakeDb; signIn: SignIn }) => {
    assert.equal(w.db.table('User').get('ngozi')!.phoneNumber, OLD);
    assert.equal(w.signIn.user('ngozi').phone, OLD);
    assert.equal(w.signIn.user('ngozi-new').enabled, true);
    assert.equal(w.signIn.user('ngozi-new').verified, true);
  };
  // Switched off.
  let w = await ngoziOnHerNewNumber();
  await assert.rejects(w.recover({}), /RECOVERY_NEEDS_SUPPORT/);
  unchanged(w);
  // A face that only went to review proves nothing.
  w = await ngoziOnHerNewNumber(PASS - 0.05);
  await assert.rejects(w.recover(), /RECOVERY_PROOF_REQUIRED\|Verify your ID and selfie first\./);
  unchanged(w);
  // Yesterday's check is too old to act on.
  w = await ngoziOnHerNewNumber();
  await assert.rejects(w.recover(ON, Date.now() + 25 * 3_600_000), /RECOVERY_PROOF_REQUIRED/);
  unchanged(w);
  // An account with money of its own is not an empty shell to throw away.
  w = await ngoziOnHerNewNumber();
  w.db.seed('User', { ...w.db.table('User').get('ngozi-new'), lifetimeVolume: 5_000 });
  await assert.rejects(w.recover(), /RECOVERY_NEEDS_SUPPORT/);
  unchanged(w);
  // A frozen account is for the team to look at, not for self-service.
  w = await ngoziOnHerNewNumber();
  w.db.seed('User', { ...w.db.table('User').get('ngozi'), accountStatus: 'FROZEN' });
  await assert.rejects(w.recover(), /RECOVERY_NEEDS_SUPPORT/);
  unchanged(w);
  // A password the rules refuse is found out before anything moves.
  w = await ngoziOnHerNewNumber();
  await assert.rejects(w.recover(ON, Date.now(), 'short'), /INVALID_PASSWORD/);
  await assert.rejects(w.recover(ON, Date.now(), 'no-digits-here'), /INVALID_PASSWORD\|That password does not meet the rules/);
  await assert.rejects(w.recover(ON, Date.now(), null), /INVALID_PASSWORD/);
  unchanged(w);
  assert.equal(w.signIn.user('ngozi').password, undefined);
  // The caller must be the one the number signs in to.
  w = await ngoziOnHerNewNumber();
  w.signIn.user('ngozi-new').verified = false;
  await assert.rejects(w.recover(), /RECOVERY_PROOF_REQUIRED\|Confirm your phone number first\./);
  assert.equal(w.db.table('User').get('ngozi')!.phoneNumber, OLD);
});

test('if the sign-in service cannot move the account, everything is put back', async () => {
  const w = await ngoziOnHerNewNumber();
  // The first change (giving the number up on the empty account) works; the second (putting it on the older one) fails.
  let updates = 0;
  const flaky = { send: async (command: any) => {
    if (command.constructor.name === 'AdminUpdateUserAttributesCommand' && ++updates === 2) { const e = new Error('down'); e.name = 'InternalErrorException'; throw e; }
    return w.signIn.send(command);
  } };
  await assert.rejects(recoverAccount(w.client, 'ngozi-new', { cognito: flaky, password: NEW_PASSWORD }, ON), /RECOVERY_FAILED\|.*Nothing changed/);
  assert.equal(w.signIn.user('ngozi').password, undefined, 'the older account keeps the password it had');
  assert.equal(await numberHolder(w.signIn, NEW), 'ngozi-new');
  assert.equal(w.signIn.user('ngozi').phone, OLD);
  assert.equal(w.db.table('User').get('ngozi')!.phoneNumber, OLD);
  assert.equal(w.db.table('User').get('ngozi-new')!.accountStatus, 'ACTIVE');
  assert.equal(w.db.table('IdentityClaim').get(contactClaimId('PHONE', NEW)!)!.userId, 'ngozi-new');
});

test('recovery works the same for someone abroad, with no code sent to an old email or an untextable number', async () => {
  // Ngozi now lives in Houston. Her old account has a confirmed email she no longer uses, and Cleer cannot text +1 yet.
  const US = '+17135550142';
  const w = world();
  w.db.seed('User', { ...w.db.table('User').get('ngozi'), email: 'ngozi.old@example.com', isEmailVerified: true });
  w.signIn.add('ngozi-us', uuid(4), US);
  newcomer(w.db, 'ngozi-us', US);
  await claimContact(w.client, 'PHONE', US, 'ngozi-us');
  const shown: any = await check(w.db, 'ngozi-us', NGOZI_NIN, evidence()).run();
  assert.equal(shown.otherAccountPhone, '+234 80• ••• 0519');
  const out = await recoverAccount(w.client, 'ngozi-us', { cognito: w.signIn, password: NEW_PASSWORD }, ON);
  assert.deepEqual(out, { ok: true, phone: US, maskedPhone: '+17 ••• ••• 0142', passwordSet: true });
  assert.equal(await numberHolder(w.signIn, US), 'ngozi');
  assert.equal(w.signIn.user('ngozi').password, NEW_PASSWORD);
  assert.equal(w.db.table('User').get('ngozi')!.phoneNumber, US);
});

test('if only the password step fails after the move, the account is still recovered and the app is told', async () => {
  const w = await ngoziOnHerNewNumber();
  let sets = 0;
  const flaky = { send: async (command: any) => {
    if (command.constructor.name === 'AdminSetUserPasswordCommand' && ++sets === 2) { const e = new Error('down'); e.name = 'InternalErrorException'; throw e; }
    return w.signIn.send(command);
  } };
  const out = await recoverAccount(w.client, 'ngozi-new', { cognito: flaky, password: NEW_PASSWORD }, ON);
  assert.equal(out.passwordSet, false);
  assert.equal(await numberHolder(w.signIn, NEW), 'ngozi');
  assert.equal(w.db.table('User').get('ngozi')!.phoneNumber, NEW);
});

test('an account still in use is never moved by ID recovery', async () => {
  const { signIn, recover, db } = await ngoziOnHerNewNumber();
  // Someone signed in to Ngozi's account on a phone this week.
  signIn.user('ngozi').devices = [{ DeviceKey: 'd1', DeviceLastAuthenticatedDate: new Date(Date.now() - 2 * 86_400_000) }];
  await assert.rejects(recover(), /RECOVERY_NEEDS_SUPPORT\|That account was used recently/);
  assert.equal(await numberHolder(signIn, OLD), 'ngozi', 'nothing moved');
  assert.equal(await numberHolder(signIn, NEW), 'ngozi-new');
  assert.equal(db.table('User').get('ngozi-new')!.accountStatus === 'CLOSED', false);
});

test('a recovery tells the account’s previous number and email, outside the account', async () => {
  const w = await ngoziOnHerNewNumber();
  w.db.seed('User', { ...w.db.table('User').get('ngozi')!, email: 'ngozi@example.com', isEmailVerified: true });
  const told: any[] = [];
  await recoverAccount(w.client, 'ngozi-new', { cognito: w.signIn, password: NEW_PASSWORD, tell: async (phone, email, text) => { told.push({ phone, email, text }); } }, ON);
  assert.equal(told.length, 1);
  assert.equal(told[0].phone, OLD);
  assert.equal(told[0].email, 'ngozi@example.com');
  assert.match(told[0].text, /If this wasn't you, contact Cleer Support now/);
});

/** The same records, with one model call failing the way a dropped connection does, while `when` says so. */
function flaky(client: any, model: string, method: string, when: (input: any) => boolean) {
  return { ...client, models: new Proxy({}, { get: (_t, name: string) => {
    const real = client.models[name];
    if (name !== model) return real;
    return new Proxy(real, { get: (target, key: string) => key !== method ? target[key]
      : async (input: any, ...rest: any[]) => { if (when(input)) throw new Error('Network error'); return target[key](input, ...rest); } });
  } }) };
}

test('a recovery that stops after the sign-in moved is finished by asking again, not left half-moved', async () => {
  const w = await ngoziOnHerNewNumber();
  // The sign-in moves, then saving her new number on the older account's record fails.
  const broken = flaky(w.client, 'User', 'update', input => input.id === 'ngozi');
  await assert.rejects(recoverAccount(broken, 'ngozi-new', { cognito: w.signIn, password: NEW_PASSWORD }, ON), /RECOVERY_INCOMPLETE\|.*Try again/);
  assert.equal(await numberHolder(w.signIn, NEW), 'ngozi', 'the sign-in has moved');
  assert.equal(w.db.table('User').get('ngozi-new')!.accountStatus, 'ACTIVE', 'the empty account stays open so she can try again');
  assert.equal(w.db.rows('Activity').filter(a => a.heading === 'Account recovered').length, 0);

  // Asking again finishes it.
  assert.deepEqual(await w.recover(), { ok: true, phone: NEW, maskedPhone: '+234 81• ••• 7788', passwordSet: true });
  const ngozi = w.db.table('User').get('ngozi')!;
  assert.deepEqual([ngozi.phoneNumber, ngozi.isPhoneVerified], [NEW, true]);
  assert.equal(w.db.table('User').get('ngozi-new')!.accountStatus, 'CLOSED');
  assert.equal(w.db.table('IdentityClaim').get(contactClaimId('PHONE', NEW)!)!.userId, 'ngozi');
  assert.equal(w.db.table('IdentityClaim').has(contactClaimId('PHONE', OLD)!), false);
  assert.equal(w.signIn.user('ngozi').password, NEW_PASSWORD);
  assert.equal(w.signIn.user('ngozi-new').enabled, false);
  assert.deepEqual(w.recovered, ['ngozi']);
  assert.equal(w.db.rows('Activity').filter(a => a.heading === 'Account recovered').length, 1);
  // And once done it can't be done again.
  await assert.rejects(w.recover(), /RECOVERY_NEEDS_SUPPORT/);
});

test('finishing an earlier recovery needs the trace that recovery left: a number the owner already holds is not taken', async () => {
  const w = await ngoziOnHerNewNumber();
  // Ngozi's older account signs in with NEW, but this account never had the number and gave it up.
  w.signIn.user('ngozi-new').phone = '+2348000000001';
  w.signIn.user('ngozi').phone = NEW;
  await assert.rejects(w.recover(), /RECOVERY_PROOF_REQUIRED/);
  assert.equal(w.db.table('User').get('ngozi-new')!.accountStatus, 'ACTIVE');
});

test('once the records are moved, a notice that fails to save does not fail the recovery', async () => {
  const w = await ngoziOnHerNewNumber();
  const broken = flaky(w.client, 'ExceptionCase', 'create', () => true);
  const out = await recoverAccount(broken, 'ngozi-new', { cognito: w.signIn, password: NEW_PASSWORD }, ON);
  assert.equal(out.ok, true);
  assert.equal(w.db.table('User').get('ngozi-new')!.accountStatus, 'CLOSED');
  assert.equal(w.db.table('User').get('ngozi')!.phoneNumber, NEW);
});
