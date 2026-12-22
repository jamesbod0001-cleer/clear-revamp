import assert from 'node:assert/strict';
import test from 'node:test';
import { abroadCodesOn, codeEmail, codeMayGoToEmail, passwordChangedAtMs, recordPasswordChange, securitySettings, setAbroadCodes } from './account-preferences';
import { recordPasswordReset } from './password-reset-guard';
import { requestNameRefresh, NAME_REFRESH } from './name-refresh';
import { activityEvent, eventPreferences, wantsActivity, withPreference } from './notification-preferences';
import { dispatchNotifications } from './notification-dispatch';
import { policiesEmail, policiesEmailText, POLICY_DOCS } from './policies-email';

/** A table that keeps what it is given, like the account security table. */
function table() {
  const rows = new Map<string, any>();
  return { rows, send: async (command: any) => {
    const input = command.input;
    const kind = command.constructor.name;
    if (kind === 'PutCommand') { rows.set(input.Item.id, input.Item); return {}; }
    if (kind === 'DeleteCommand') { rows.delete(input.Key.id); return {}; }
    return { Item: rows.get(input.Key.id) };
  } };
}
const T = 'security-table';
const verified = { email: 'ada@example.com', isEmailVerified: true };

test('codes when abroad: on needs a verified email; off removes it', async () => {
  const store = table();
  await assert.rejects(setAbroadCodes({ email: 'ada@example.com', isEmailVerified: false }, 'u1', true, store, T), /VERIFY_EMAIL/);
  await assert.rejects(setAbroadCodes({ email: null }, 'u1', true, store, T), /VERIFY_EMAIL/);
  await assert.rejects(setAbroadCodes(verified, 'u1', 'yes', store, T), /INVALID_PREFERENCE/);
  assert.equal(await abroadCodesOn('u1', store, T), false);
  assert.deepEqual(await setAbroadCodes(verified, 'u1', true, store, T), { abroadCodes: true });
  assert.equal(await abroadCodesOn('u1', store, T), true);
  assert.equal(await abroadCodesOn('u2', store, T), false, 'one person’s choice is theirs alone');
  await setAbroadCodes({ email: null }, 'u1', false, store, T);
  assert.equal(await abroadCodesOn('u1', store, T), false, 'turning it off never needs an email');
});

test('settings read as off once the email is no longer verified', async () => {
  const store = table();
  await setAbroadCodes(verified, 'u1', true, store, T);
  assert.equal((await securitySettings(verified, 'u1', store, T)).abroadCodes, true);
  const s = await securitySettings({ email: 'ada@example.com', isEmailVerified: false }, 'u1', store, T);
  assert.equal(s.abroadCodes, false);
  assert.equal(s.email, null);
});

test('only codes that prove no number may go to the email', () => {
  const attrs = { sub: 'u1', email: 'ada@example.com', email_verified: 'true', phone_number_verified: 'true' };
  assert.equal(codeMayGoToEmail('CustomSMSSender_ForgotPassword', attrs), true);
  assert.equal(codeMayGoToEmail('CustomSMSSender_Authentication', attrs), true);
  assert.equal(codeMayGoToEmail('CustomSMSSender_VerifyUserAttribute', attrs), true, 'Change password re-confirms the number it already holds');
  assert.equal(codeMayGoToEmail('CustomSMSSender_VerifyUserAttribute', { ...attrs, phone_number_verified: 'false' }), false, 'a new number is proved by text only');
  for (const t of ['CustomSMSSender_SignUp', 'CustomSMSSender_ResendCode', 'CustomSMSSender_UpdateUserAttribute', 'CustomSMSSender_AdminCreateUser']) {
    assert.equal(codeMayGoToEmail(t, attrs), false, t);
  }
  assert.equal(codeMayGoToEmail('CustomSMSSender_ForgotPassword', { ...attrs, email_verified: 'false' }), false, 'never to an unverified address');
  const mail = codeEmail('123456', 'reset your password');
  assert.match(mail.text, /123456/);
  assert.doesNotMatch(mail.text, /https?:/, 'no link in a code email');
});

test('last changed: the app’s change or a forgotten-password reset, whichever is later', async () => {
  const store = table();
  assert.equal(await passwordChangedAtMs('u1', store, T), 0);
  await recordPasswordChange('u1', store, T, 1_000);
  assert.equal(await passwordChangedAtMs('u1', store, T), 1_000);
  await recordPasswordReset('u1', 5_000, store, T);
  assert.equal(await passwordChangedAtMs('u1', store, T), 5_000);
  assert.equal((await securitySettings(verified, 'u1', store, T)).passwordChangedAt, new Date(5_000).toISOString());
});

function client(user: any, cases: any[] = []) {
  const created: any[] = [];
  return { created, models: {
    User: { get: async () => ({ data: user }) },
    ExceptionCase: {
      list: async () => ({ data: cases, nextToken: null }),
      create: async (c: any) => { created.push(c); return { data: c }; },
    },
  } };
}

test('name refresh opens one case for staff, and none twice', async () => {
  const me = { id: 'u1', kycTier: 'NIN', legalFirstName: 'Ada', idType: 'NIN' };
  const c = client(me);
  assert.deepEqual(await requestNameRefresh(c, 'u1'), { ok: true, alreadyRequested: false });
  assert.equal(c.created.length, 1);
  assert.match(c.created[0].summary, /NIN \(NIMC\)/);
  assert.equal(c.created[0].kind, 'NAME_MISMATCH');
  const again = client(me, [{ userId: 'u1', status: 'OPEN', summary: `${NAME_REFRESH}: …` }]);
  assert.deepEqual(await requestNameRefresh(again, 'u1'), { ok: true, alreadyRequested: true });
  assert.equal(again.created.length, 0);
  await assert.rejects(requestNameRefresh(client({ id: 'u1', kycTier: 'PHONE' }), 'u1'), /NOT_VERIFIED/);
});

test('notices by event: money always goes, delivery and chat follow their switches, offers follow privacyOffers', () => {
  assert.equal(activityEvent({ type: 'PAYMENT', heading: 'Funds secured' }), 'required');
  assert.equal(activityEvent({ type: 'PAYMENT', heading: 'Refund on its way' }), 'required');
  assert.equal(activityEvent({ type: 'DISPUTE', heading: 'New message about your dispute' }), 'required');
  assert.equal(activityEvent({ type: 'DELIVERY', heading: 'Your parcel is at the park' }), 'delivery');
  assert.equal(activityEvent({ type: 'AGREEMENT', heading: 'New message from Tunde' }), 'chat');
  assert.equal(activityEvent({ type: 'PAYMENT', heading: 'Welcome bonus earned' }), 'required', 'money earned is never a promotion');
  assert.equal(activityEvent({ type: 'PAYMENT', heading: 'Fee-free week: special offer' }), 'offers');
  assert.equal(activityEvent({ type: 'AGREEMENT', heading: 'Your offer was taken: iPhone' }), 'required', 'a deal, not a promo');
  const off = { notificationPreferences: JSON.stringify({ push: true, events: { delivery: false, chat: false } }), privacyOffers: false };
  assert.equal(wantsActivity({ type: 'PAYMENT', heading: 'Funds released' }, off), true);
  assert.equal(wantsActivity({ type: 'DELIVERY', heading: 'Shipped' }, off), false);
  assert.equal(wantsActivity({ type: 'AGREEMENT', heading: 'New message from Tunde' }, off), false);
  assert.equal(wantsActivity({ type: 'PAYMENT', heading: 'Cashback earned' }, off), true, 'cashback earned still reaches someone with Offers off');
  assert.equal(wantsActivity({ type: 'PAYMENT', heading: 'Special offer ends Friday' }, off), false);
  assert.equal(wantsActivity({ type: 'PAYMENT', heading: 'Special offer ends Friday' }, { privacyOffers: true }), true);
  assert.deepEqual(eventPreferences(null), { delivery: true, chat: true }, 'on unless turned off');
});

test('changing a channel keeps the event switches as they were', () => {
  const raw = JSON.stringify({ push: true, email: false, sms: false, events: { delivery: false, chat: true } });
  const next = withPreference(raw, { sms: true });
  assert.deepEqual(next.events, { delivery: false, chat: true });
  assert.equal(next.sms, true);
});

test('the dispatcher sends nothing for an event the person turned off, and still sends money notices', async () => {
  const user = { deviceToken: 'tok', notificationPreferences: JSON.stringify({ push: true, events: { delivery: false } }) };
  const sent: string[] = [];
  const deps = { available: { push: true }, claim: async () => true, sent: async () => undefined, send: async (ch: any) => { sent.push(ch); } };
  await dispatchNotifications({ id: 'a1', type: 'DELIVERY', heading: 'Shipped' }, user, deps);
  assert.deepEqual(sent, []);
  await dispatchNotifications({ id: 'a2', type: 'PAYMENT', heading: 'Funds secured' }, user, deps);
  assert.deepEqual(sent, ['push']);
});

test('email me a copy: verified email only, a few a day, links on this environment’s site', async () => {
  const source = { NOTIFICATION_FROM_EMAIL: 'notify@cleer.test', PUBLIC_WEB_BASE: 'https://cleer.test' };
  const mails: any[] = [];
  const send = async (to: string, subject: string, text: string) => { mails.push({ to, subject, text }); };
  let calls = 0;
  const limit = async () => ++calls <= 3;
  await assert.rejects(policiesEmail({ email: 'a@x.test', isEmailVerified: false }, 'u1', {}, { send, limit, source }), /EMAIL_NOT_VERIFIED/);
  await assert.rejects(policiesEmail(verified, 'u1', {}, { send, limit, source: {} }), /EMAIL_UNAVAILABLE/);
  assert.deepEqual(await policiesEmail(verified, 'u1', {}, { send, limit, source }), { ok: true, email: 'ada@example.com' });
  assert.equal(mails[0].to, 'ada@example.com');
  assert.match(mails[0].text, /https:\/\/cleer\.test\/policy\/tos/);
  assert.equal(policiesEmailText('https://x.test').split('\n').filter(l => l.startsWith('•')).length, POLICY_DOCS.length);
  await policiesEmail(verified, 'u1', {}, { send, limit, source });
  await policiesEmail(verified, 'u1', {}, { send, limit, source });
  await assert.rejects(policiesEmail(verified, 'u1', {}, { send, limit, source }), /TOO_MANY/);
});

import { cleanTin } from './tin';
test('KYB TIN is optional, and must look like one when given', () => {
  assert.equal(cleanTin(undefined), null);
  assert.equal(cleanTin('  '), null);
  assert.equal(cleanTin('12345678-0001'), '12345678-0001');
  assert.equal(cleanTin('123456780001'), '12345678-0001');
  assert.equal(cleanTin('1234 567890'), '1234567890');
  assert.throws(() => cleanTin('12-34'), /INVALID_TIN/);
  assert.throws(() => cleanTin('abcdefgh-0001'), /INVALID_TIN/);
});
