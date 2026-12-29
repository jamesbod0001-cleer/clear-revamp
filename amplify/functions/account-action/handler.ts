import { reportChatPerson } from '../shared/chat-report';
import { blockPerson, myBlocks, unblockPerson } from '../shared/blocks';
import { listAll } from '../shared/list-all';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { CognitoIdentityProviderClient, ListUsersCommand, AdminUserGlobalSignOutCommand, AdminDisableUserCommand } from '@aws-sdk/client-cognito-identity-provider';
import { env } from '$amplify/env/account-action';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';
import { resumeAccount } from '../shared/account-resume';
import { recoverAccount } from '../shared/number-recovery';
import { recordPasswordReset } from '../shared/password-reset-guard';
import { PASSWORD_NOT_ACCEPTED, confirmIdentity, requireReleaseAuthentication } from '../shared/release-auth';
import { recordPasswordChange, securitySettings, setAbroadCodes } from '../shared/account-preferences';
import { requestNameRefresh } from '../shared/name-refresh';
import { callerDeviceKey, confirmItWasMe, guardBankChange, lockStatus, refuseWhileLocked, secureAccount, signInAlert } from '../shared/takeover-lock';
import { myDeviceLabels, rememberCallerDevice, saveDeviceLabel } from '../shared/device-labels';
import { approvePhoneChange, maskPhone, sendNoticeEmail, CONTACT_CHANGE_TARGET } from '../shared/contact-change';
import { createActivityRecord } from '../shared/activity.utils';
import { sendCodeSms } from '../shared/otp-sms';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const cognito = new CognitoIdentityProviderClient({});
const DISPUTE_REVIEW = 'Senior review of a dispute requested';
const OPEN = ['AWAITING_RECIPIENT', 'AWAITING_FUNDING', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'DISPUTED'];

/**
 * accountAction(action, payload) — self-service from the exit survey.
 *   survey      {reason}                 → ExitSurvey row
 *   claimOffer  {reason}                 → retired (it waived a fee); older apps are told it has ended
 *   pause       {reason}                 → accountStatus PAUSED (no marketing; log in to resume)
 *   resume      {}                       → ACTIVE
 *   close       {reason, password}       → needs the password; blocked while any agreement is open; CLOSED + signed out + disabled
 *   recoverAccount {}                    → moves the caller's older, ID-matched account onto this number (number-recovery.ts)
 *   securityLock {}                      → whether the account is locked, and by which phone (takeover-lock.ts)
 *   reportChat  {agreementId, reason}     → reports the other person in a deal chat to Cleer (chat-report.ts)
 *   bankChangeGuard {}                   → asked before a payout bank is added or replaced; may lock the account
 *   lockItWasMe {password}               → lifts the lock, from a phone the account has long used
 *   lockSecure {password, newPassword}   → new password, every device signed out, the new phone forgotten
 *   securitySettings {}                  → "Codes when abroad" and when the password last changed (account-preferences.ts)
 *   abroadCodesSet {enabled}             → codes Cleer texts also go to the verified email
 *   passwordChanged {}                   → notes the time the app changed the password, for "Last changed …"
 *   nameRefresh {}                       → "I've updated my NIN · refresh my name": a case for staff (name-refresh.ts)
 *   approvePhoneChange {password, phone} → after the password, Cleer may text a code to this new number for 15 minutes
 *                                          (contact-change.ts); the old number is told
 *   signOutEverywhere {}                 → every sign-in on the account ends, the caller's too; the app then signs in again
 */
export const handler: Schema['accountAction']['functionHandler'] = async (event) => {
  const { sub } = caller(event);
  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  const reason = ['FEES', 'SLOW', 'DISPUTE', 'RARELY_USE', 'OTHER'].includes(p.reason) ? p.reason : 'OTHER';
  const now = new Date().toISOString();
  const survey = (outcome: 'CLAIMED_OFFER' | 'PAUSED' | 'CONTACTED_SUPPORT' | 'CLOSED') => client.models.ExitSurvey.create({ userId: sub, reason, outcome, createdAt: now });

  switch (event.arguments.action) {
    case 'claimOffer':
      // The exit offer waived the next deal's fee, which left Cleer paying it. It has ended; pausing is still offered.
      return fail('OFFER_ENDED', 'This offer has ended. You can pause your account instead, or close it.');
    case 'pause': {
      const { data: current } = await client.models.User.get({ id: sub });
      if (current?.accountStatus === 'FROZEN' || current?.accountStatus === 'CLOSED') fail('NOT_ALLOWED', 'Contact support about your account.');
      const paused = await client.models.User.update({ id: sub, accountStatus: 'PAUSED' });
      if (paused.errors?.length) fail('PAUSE_FAILED', 'We couldn’t pause your account. Try again.');
      await survey('PAUSED');
      return JSON.stringify({ ok: true, message: 'Account paused. Log in any time to resume.' });
    }
    case 'resume': {
      // Called by the app after every sign-in: a sign-in on a new phone tells the owner (Alerts-Map). Never fails it.
      if (p.onSignIn === true) {
        // The phone's own label ("iPhone 15 · iOS 27.2") first, so the alert below can name it (shared/device-labels.ts).
        await saveDeviceLabel(sub, callerDeviceKey(event), p.deviceLabel).catch(() => false);
        await signInAlert(client, sub, callerDeviceKey(event), { cognito });
      }
      return JSON.stringify(await resumeAccount(client, sub, p.onSignIn === true));
    }
    case 'contactSupport':
      await survey('CONTACTED_SUPPORT');
      return JSON.stringify({ ok: true });
    // "I had a bad dispute experience": a real review request staff see. The customer's chat goes to the team queue
    // with their request in it, and a case is opened for a senior case manager. Asking twice doesn't open a second case.
    case 'requestDisputeReview': {
      const { data: me } = await client.models.User.get({ id: sub });
      const threads = (await listAll<any>((nextToken) => client.models.SupportThread.list({ filter: { userId: { eq: sub } }, nextToken })))
        .filter(x => x.userId === sub && x.channel !== 'WHATSAPP' && !x.archivedAt)
        .sort((a, b) => (b.createdAt ?? '').localeCompare(a.createdAt ?? ''));
      let thread = threads.find(x => x.status !== 'RESOLVED') ?? null;
      if (thread) {
        const moved = await client.models.SupportThread.update({ id: thread.id, status: 'WAITING_HUMAN', archivedAt: null });
        if (moved.errors?.length) fail('REQUEST_FAILED', 'We couldn’t send your request. Try again.');
      } else {
        const made = await client.models.SupportThread.create({ userId: sub, status: 'WAITING_HUMAN', subject: 'Dispute review request', channel: 'IN_APP', participants: [sub], createdAt: now });
        if (made.errors?.length || !made.data) fail('REQUEST_FAILED', 'We couldn’t send your request. Try again.');
        thread = made.data;
      }
      const open = await listAll<any>((nextToken) => client.models.ExceptionCase.list({ filter: { userId: { eq: sub } }, nextToken }));
      const already = open.some(c => c.userId === sub && c.status !== 'RESOLVED' && c.summary?.startsWith(DISPUTE_REVIEW));
      if (!already) {
        await client.models.SupportMessage.create({ threadId: thread!.id, sender: 'USER', senderName: me?.firstName ?? undefined, participants: thread!.participants, createdAt: now,
          text: 'I had a bad dispute experience and was about to close my account. Please ask a senior case manager to review it.' });
        await client.models.SupportMessage.create({ threadId: thread!.id, sender: 'SYSTEM', participants: thread!.participants, createdAt: new Date(Date.parse(now) + 1).toISOString(),
          text: 'Your review request is with our team. A senior case manager will reply in this chat within 24 hours.' });
        await client.models.ExceptionCase.create({ kind: 'OTHER', severity: 'MEDIUM', status: 'OPEN', userId: sub, createdAt: now,
          summary: `${DISPUTE_REVIEW}: the customer had a bad dispute experience and nearly closed their account`,
          suggestedAction: 'A senior case manager reviews the customer’s recent dispute and replies in their support chat within 24 hours.' });
      }
      await survey('CONTACTED_SUPPORT');
      return JSON.stringify({ ok: true, threadId: thread!.id, alreadyRequested: already });
    }
    case 'close': {
      // Only support can reopen a closed account, so closing needs the account's password, like the other changes a
      // borrowed or stolen phone must not make. The sign-in service counts wrong tries and stops them after a few.
      try {
        await confirmIdentity(sub, p, cognito);
      } catch (e: any) {
        if (String(e?.message ?? '').endsWith(PASSWORD_NOT_ACCEPTED)) fail('WRONG_PASSWORD', 'That password isn’t right. Check it and try again.');
        throw e;
      }
      const [sent, received, closing] = await Promise.all([
        listAll<any>((nextToken) => client.models.Agreement.list({ filter: { senderId: { eq: sub } }, limit: 1000, nextToken })),
        listAll<any>((nextToken) => client.models.Agreement.list({ filter: { recipientId: { eq: sub } }, limit: 1000, nextToken })),
        client.models.User.get({ id: sub }),
      ]);
      if (closing.errors?.length || !closing.data) fail('CLOSE_FAILED', 'We couldn’t check your account. Try again.');
      if (['FROZEN', 'SUSPENDED'].includes(closing.data.accountStatus ?? '')) fail('ACCOUNT_RESTRICTED', 'Contact Cleer Support about closing your account.');
      const pending = await listAll<any>(nextToken => client.models.ReferralWithdrawal.referralWithdrawalsByUser({ userId: sub },
        { filter: { status: { eq: 'PENDING' } }, nextToken }));
      if (pending.length) fail('WITHDRAWAL_PENDING', 'Wait for your referral withdrawal to finish before closing your account.');
      if ((closing.data?.referralBalance ?? 0) > 0) fail('BALANCE_REMAINING', 'Withdraw your referral balance first.');
      const open = [...sent, ...received].filter(a => OPEN.includes(a.status!));
      if (open.length) fail('OPEN_AGREEMENTS', `Finish or cancel your ${open.length} open agreement${open.length === 1 ? '' : 's'} first.`);
      const closed: any = await client.graphql({
        query: `mutation CloseAccount($input: UpdateUserInput!, $condition: ModelUserConditionInput) {
          updateUser(input: $input, condition: $condition) { id }
        }`,
        variables: { input: { id: sub, accountStatus: 'CLOSED' }, condition: {
          accountStatus: closing.data.accountStatus != null ? { eq: closing.data.accountStatus } : { attributeExists: false },
          referralBalance: closing.data.referralBalance != null ? { eq: closing.data.referralBalance } : { attributeExists: false },
        } },
      });
      if (closed.errors?.length || !(closed.data as any)?.updateUser?.id) fail('CLOSE_FAILED', 'We couldn’t close your account. Try again.');
      await releasePayoutAccounts(sub);
      await survey('CLOSED');
      const r = await cognito.send(new ListUsersCommand({ UserPoolId: process.env.USER_POOL_ID!, Filter: `sub = "${sub}"`, Limit: 1 }));
      const username = r.Users?.[0]?.Username;
      if (username) {
        await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: process.env.USER_POOL_ID!, Username: username }));
        await cognito.send(new AdminDisableUserCommand({ UserPoolId: process.env.USER_POOL_ID!, Username: username }));
      }
      return JSON.stringify({ ok: true, message: 'Your account is closed. Your records are kept as required by law.' });
    }
    case 'recoverAccount': {
      // Called from the "You already have a Cleer account" page by someone who no longer has that account's number.
      const [sent, received] = await Promise.all([
        listAll<any>((nextToken) => client.models.Agreement.list({ filter: { senderId: { eq: sub } }, limit: 1000, nextToken })),
        listAll<any>((nextToken) => client.models.Agreement.list({ filter: { recipientId: { eq: sub } }, limit: 1000, nextToken })),
      ]);
      // The account being given up must have nothing on it that would be stranded.
      if ([...sent, ...received].some(a => OPEN.includes(a.status!))) {
        fail('RECOVERY_NEEDS_SUPPORT', 'This account has open deals of its own. Contact Cleer Support and we’ll help you get your other account back.');
      }
      return JSON.stringify(await recoverAccount(client, sub, { cognito, password: p.password, recordRecovery: id => recordPasswordReset(id) }));
    }
    // Edge-ID-Takeover. The device is read from the caller's sign-in token, never from what the app sends.
    case 'reportChat':
      return JSON.stringify(await reportChatPerson(client, sub, p));
    // Report and block: the report goes to staff as above; the block is the caller's own and takes effect at once.
    case 'blockPerson':
      if (p.reason) await reportChatPerson(client, sub, p);
      return JSON.stringify(await blockPerson(client, sub, p));
    case 'unblockPerson':
      return JSON.stringify(await unblockPerson(client, sub, p));
    case 'myBlocks':
      return JSON.stringify(await myBlocks(client, sub));
    case 'securityLock':
      return JSON.stringify(await lockStatus(sub, callerDeviceKey(event)));
    // The signed-in devices page: each device's label, and "remember this phone" for the device in this sign-in's token.
    case 'deviceLabels':
      return JSON.stringify(await myDeviceLabels(sub, { cognito }));
    case 'rememberThisDevice':
      return JSON.stringify(await rememberCallerDevice(sub, callerDeviceKey(event), { cognito }));
    case 'bankChangeGuard':
      // Only asks: an ID-check pass is used up by the change itself (client-write addPayoutAccount), which asks again.
      return JSON.stringify(await guardBankChange(client, sub, callerDeviceKey(event), { cognito, consume: false }));
    case 'lockItWasMe':
      return JSON.stringify(await confirmItWasMe(client, sub, callerDeviceKey(event), p, { cognito, checkPassword: (id, input) => confirmIdentity(id, input, cognito) }));
    case 'lockSecure':
      return JSON.stringify(await secureAccount(client, sub, callerDeviceKey(event), p, { cognito, checkPassword: (id, input) => confirmIdentity(id, input, cognito) }));
    case 'securitySettings': {
      const { data: me } = await client.models.User.get({ id: sub });
      return JSON.stringify(await securitySettings(me, sub));
    }
    case 'abroadCodesSet': {
      const { data: me } = await client.models.User.get({ id: sub });
      return JSON.stringify(await setAbroadCodes(me, sub, p.enabled));
    }
    case 'approvePhoneChange': {
      // A stolen sign-in can't move the account to another phone, and so take over its password resets, without the
      // password. The SMS sender refuses a code to a new number without this approval (shared/contact-change.ts).
      await refuseWhileLocked(sub);
      await requireReleaseAuthentication(sub, p.password, p.totp, cognito);
      const approved = await approvePhoneChange(sub, p.phone);
      const { data: me } = await client.models.User.get({ id: sub });
      const body = `Someone with your password asked to move your Cleer account to the number ${maskPhone(p.phone)}. If this wasn't you, open Cleer and change your password now.`;
      await createActivityRecord(client, sub, 'PAYMENT', 'A new phone number was requested', body, CONTACT_CHANGE_TARGET).catch(() => undefined);
      if (me?.phoneNumber && me.phoneNumber !== p.phone) await sendCodeSms(me.phoneNumber, `Cleer: ${body}`).catch(() => undefined);
      if (me?.email && me.isEmailVerified) await sendNoticeEmail(me.email, 'A new phone number was requested', body).catch(() => undefined);
      return JSON.stringify({ ok: true, ...approved });
    }
    case 'signOutEverywhere': {
      // "Sign out of all other devices". Forgetting devices one by one missed any sign-in with no device of its own
      // (a browser, or a phone that never kept its device), and those stayed signed in. The sign-in service can only
      // end every sign-in at once, so the caller's ends too and the app has them sign in again.
      const found = await cognito.send(new ListUsersCommand({ UserPoolId: process.env.USER_POOL_ID!, Filter: `sub = "${sub}"`, Limit: 1 }));
      const username = found.Users?.[0]?.Username;
      if (!username) fail('SIGN_OUT_FAILED', 'We couldn’t sign out your devices. Try again.');
      await cognito.send(new AdminUserGlobalSignOutCommand({ UserPoolId: process.env.USER_POOL_ID!, Username: username }));
      return JSON.stringify({ ok: true });
    }
    case 'passwordChanged':
      return JSON.stringify(await recordPasswordChange(sub));
    case 'nameRefresh':
      return JSON.stringify(await requestNameRefresh(client, sub));
    default: fail('UNKNOWN_ACTION');
  }
};

/**
 * A closed account gives up its saved bank accounts, so each one's owner can add it to another Cleer account. The
 * account has no open deals by now, so no deal still pays into them. One with a payout still on its way is kept so
 * that payout can land. Done after the close itself, so a close that fails keeps them. Any bank account left behind
 * can still be taken back by its owner once nothing is on its way to it (shared/payout-reclaim.ts treats a closed
 * holder as holding nothing).
 */
async function releasePayoutAccounts(sub: string) {
  try {
    const banks = (await listAll<any>(nextToken => client.models.PayoutDestination.payoutDestinationsByUser({ userId: sub }, { nextToken }))).filter(b => b.userId === sub);
    if (!banks.length) return;
    const pending = await listAll<any>(nextToken => client.models.Payout.payoutsByStatus({ status: 'PENDING' }, { nextToken }));
    for (const b of banks) {
      if (pending.some(p => p.recipientAccountNumber === b.accountNumber && p.recipientBankCode === b.bankCode)) continue;
      await client.models.PayoutDestination.delete({ accountNumber: b.accountNumber, bankCode: b.bankCode });
    }
    await client.models.MainPayout.delete({ id: sub }).catch(() => undefined);
  } catch (e) {
    console.warn('CLOSE_RELEASE_BANKS_FAILED', String((e as Error)?.message ?? e).slice(0, 120));
  }
}
