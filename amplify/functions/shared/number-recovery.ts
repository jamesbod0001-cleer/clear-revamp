import {
  AdminDisableUserCommand, AdminGetUserCommand, AdminSetUserPasswordCommand, AdminUpdateUserAttributesCommand, AdminUserGlobalSignOutCommand,
  ConfirmSignUpCommand, ListUsersCommand,
} from '@aws-sdk/client-cognito-identity-provider';
import { fail } from './auth.utils';
import { createActivityRecord } from './activity.utils';
import { canonicalPhone, contactClaimId } from './contact-claims';
import { identityOwner, isOwnDuplicate, maskPhone } from './identity-verification-flow';
import { listAll } from './list-all';
import { NUMBER_MOVE_TEXT, accountInUse, numberMoveRefusal } from './number-guard';
import { sendCodeSms } from './otp-sms';
import { sendNoticeEmail } from './contact-change';

/**
 * Phone numbers change hands, and people lose theirs.
 *
 * Networks give a number that has gone quiet to a new person. On Cleer that number may still be the sign-in of its
 * last owner's account, with their deals and money behind it. The new person must be able to use Cleer, must never
 * get into that account, and its real owner must be able to get it back. Two moves do this:
 *
 * Start fresh (the new holder of a number). They prove they hold the number with the code texted to it, and that
 * moves the sign-in to their new account (Cognito's own alias move). The old account keeps everything else. Its
 * place on the number in Cleer's records passes on only once the new person has verified their own ID.
 *
 * Recover (the owner of an account whose number they no longer have). They sign up on the number they have now and
 * verify their ID. A selfie that clearly matches the ID the old account was verified with shows they own it, so the
 * old account moves onto their number and the empty new one is closed. They then set a new password with a code
 * texted to that number.
 *
 * Off unless NUMBER_RECOVERY_ENABLED is 'true', so it can be rehearsed on the testing deploy before production.
 */
export const numberRecoveryEnabled = (source: Record<string, string | undefined> = process.env) => source.NUMBER_RECOVERY_ENABLED === 'true';

type Cognito = { send(command: any): Promise<any> };
const pool = () => process.env.USER_POOL_ID!;
const attribute = (user: any, name: string): string | undefined =>
  (user?.UserAttributes ?? user?.Attributes ?? []).find((a: any) => a.Name === name)?.Value;
const isVerified = (user: any) => user?.kycTier === 'NIN' || user?.kycTier === 'BUSINESS';
const restricted = (user: any) => ['FROZEN', 'CLOSED'].includes(user?.accountStatus);

async function row(client: any, model: string, id: string) {
  const r = await client.models[model].get({ id });
  if (r.errors?.length) throw new Error(`${model} lookup failed`);
  return r.data;
}

/**
 * Confirms a sign-up on a number that another account signs in with. Cognito checks the code texted to the number
 * and, because the caller holds it, moves the sign-in to the new account. Public, like Cognito's own confirm call.
 * Only the hidden sign-up name is accepted, never a phone number or email, so it can confirm nothing but a pending
 * sign-up the caller started.
 */
export async function confirmFreshStart(input: { username?: unknown; code?: unknown }, cognito: Cognito,
  source: Record<string, string | undefined> = process.env, deps: { client?: any; now?: number } = {}) {
  if (!numberRecoveryEnabled(source)) fail('NOT_AVAILABLE', 'This number is already on a Cleer account. Log in to that account instead.');
  const username = String(input?.username ?? ''), code = String(input?.code ?? '').trim();
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(username)) fail('INVALID_REQUEST', 'Start again from the sign-up page.');
  if (!/^\d{6}$/.test(code)) fail('CODE_MISMATCH', 'Enter the 6-digit code we sent you.');
  const clientId = source.USER_POOL_CLIENT_ID ?? source.EMAIL_SIGNUP_CLIENT_ID;
  const poolId = source.USER_POOL_ID ?? source.EMAIL_SIGNUP_POOL_ID ?? process.env.USER_POOL_ID;
  if (!clientId || !poolId) throw new Error('Sign-in configuration is unavailable');
  // The number may move only off an account nobody is using (shared/number-guard.ts). The sign-up's own details come
  // from the sign-in service, never from the caller.
  let pending: any;
  try { pending = await cognito.send(new AdminGetUserCommand({ UserPoolId: poolId, Username: username })); } catch (e: any) {
    if (e?.name === 'UserNotFoundException') fail('INVALID_REQUEST', 'Start again from the sign-up page.');
    throw e;
  }
  const phone = attribute(pending, 'phone_number') ?? '';
  const refusal = await numberMoveRefusal(cognito, poolId, phone, { sub: attribute(pending, 'sub'), email: attribute(pending, 'email') }, deps.now);
  if (refusal) fail(`NUMBER_${refusal}`, NUMBER_MOVE_TEXT[refusal]);
  const previous = await holderOf(cognito, poolId, phone);
  try {
    await cognito.send(new ConfirmSignUpCommand({ ClientId: clientId, Username: username, ConfirmationCode: code, ForceAliasCreation: true }));
  } catch (e: any) {
    if (e?.name === 'CodeMismatchException') fail('CODE_MISMATCH', 'That code is not right. Check it and try again.');
    if (e?.name === 'ExpiredCodeException') fail('CODE_EXPIRED', 'That code has expired. Ask for a new one.');
    if (['TooManyFailedAttemptsException', 'TooManyRequestsException', 'LimitExceededException'].includes(e?.name)) {
      fail('AUTH_RATE_LIMITED', 'Too many tries. Wait a few minutes, then try again.');
    }
    fail('FRESH_START_FAILED', 'We couldn’t confirm this number. Ask for a new code and try again.');
  }
  // The account the number came off is told now, on every phone still signed in to it, not only once the new holder
  // has verified an ID. Staff see it too. A failed message never undoes the move.
  if (previous && deps.client) await tellPreviousHolder(deps.client, previous, phone).catch(e => console.warn('FRESH_START_NOTICE_FAILED', e?.name));
  return { ok: true };
}

async function holderOf(cognito: Cognito, poolId: string, phone: string): Promise<string | null> {
  if (!phone) return null;
  try { return attribute(await cognito.send(new AdminGetUserCommand({ UserPoolId: poolId, Username: phone })), 'sub') ?? null; }
  catch { return null; }
}

async function tellPreviousHolder(client: any, sub: string, phone: string) {
  await createActivityRecord(client, sub, 'AGREEMENT', 'Your phone number was moved to a new account',
    `${maskPhone(phone)} was just used to open a new Cleer account, so it no longer signs in to this one. Your deals and money are untouched. If this wasn’t you, contact Cleer Support now.`, sub);
  await client.models.ExceptionCase.create({ kind: 'OTHER', severity: 'MEDIUM', status: 'OPEN', userId: sub, createdAt: new Date().toISOString(),
    summary: 'This account’s phone number was moved to a new account by "start fresh". The account had not been used for months.',
    suggestedAction: 'If the customer says it was not them, freeze the new account on this number and help them recover with their ID.' });
}

/** The account that signs in with this phone number now: Cognito resolves the number to whoever holds it. */
export async function numberHolder(cognito: Cognito, phone: string): Promise<string | null> {
  try {
    const user = await cognito.send(new AdminGetUserCommand({ UserPoolId: pool(), Username: phone }));
    return attribute(user, 'sub') ?? null;
  } catch (e: any) {
    if (e?.name === 'UserNotFoundException') return null;
    throw e;
  }
}

/**
 * For a new profile whose number another live account holds in Cleer's records: true when Cognito now signs that
 * number in to the caller, so it has changed hands. The profile is then created without taking the number over;
 * see settleNumberMove for when it does.
 */
export async function numberMovedTo(sub: string, phone: unknown, cognito: Cognito, source: Record<string, string | undefined> = process.env) {
  const number = canonicalPhone(phone);
  if (!numberRecoveryEnabled(source) || !number) return false;
  try { return await numberHolder(cognito, number) === sub; } catch { return false; }
}

/**
 * Once the new holder of a number has verified their own ID, the number passes to their account in Cleer's records
 * and the old account stops using it: no texts go to it and nobody finds that account by it. The old account keeps
 * its deals, money and verified identity, and its owner can recover it with their ID.
 */
export async function settleNumberMove(client: any, sub: string, cognito: Cognito, source: Record<string, string | undefined> = process.env) {
  if (!numberRecoveryEnabled(source)) return null;
  const user = await row(client, 'User', sub);
  const number = canonicalPhone(user?.phoneNumber);
  if (!user || !isVerified(user) || user.isPhoneVerified !== true || !number) return null;
  const id = contactClaimId('PHONE', number)!;
  const claim = await row(client, 'IdentityClaim', id);
  if (!claim || claim.userId === sub) return null;
  const old = await row(client, 'User', claim.userId);
  // Cognito must agree the number signs in to this account now; otherwise nothing has changed hands.
  if (old && old.accountStatus !== 'CLOSED' && await numberHolder(cognito, number) !== sub) return null;
  const now = new Date().toISOString();
  const moved = await client.models.IdentityClaim.update({ id, userId: sub, createdAt: now });
  if (moved.errors?.length || !moved.data) throw new Error('NUMBER_MOVE_FAILED');
  if (!old || old.accountStatus === 'CLOSED') return { movedFrom: null };
  await client.models.User.update({ id: old.id, isPhoneVerified: false });
  await createActivityRecord(client, old.id, 'AGREEMENT', 'Your phone number has a new owner',
    `This account no longer uses ${maskPhone(number)}, because that number now belongs to someone else. Your deals and money are untouched. To get back in, sign up with the number you use now and verify your ID.`, old.id);
  await client.models.ExceptionCase.create({ kind: 'OTHER', severity: 'LOW', status: 'OPEN', userId: old.id, createdAt: now,
    summary: 'This account was moved off its phone number: the number’s new holder verified their own ID on a new account.',
    suggestedAction: 'No action unless the customer reports it. They recover the account by verifying their ID on their new number.' });
  return { movedFrom: old.id as string };
}

type RecoveryDeps = { cognito: Cognito; password?: unknown; now?: () => number; recordRecovery?: (sub: string) => Promise<unknown>;
  /** Tells the recovered account's previous number and email. Tests pass their own. */
  tell?: (phone: string | null, email: string | null, text: string) => Promise<unknown> };
const tellOldContacts = async (phone: string | null, email: string | null, text: string) => {
  if (phone) await sendCodeSms(phone, `Cleer: ${text}`).catch(() => undefined);
  if (email) await sendNoticeEmail(email, 'Your Cleer account was recovered', text).catch(() => undefined);
};
const DAY = 86_400_000;

/** A write to Cleer's records that came back with errors is a failed step, not a quiet one. */
function saved(result: any) {
  if (result?.errors?.length) throw new Error('RECORD_NOT_SAVED');
  return result;
}

/** Whether this account has the number, unconfirmed: what giving it up in a recovery leaves behind. */
async function gaveNumberUp(cognito: Cognito, username: string, number: string) {
  const user = await cognito.send(new AdminGetUserCommand({ UserPoolId: pool(), Username: username }));
  return canonicalPhone(attribute(user, 'phone_number')) === number && attribute(user, 'phone_number_verified') !== 'true';
}

/**
 * Moves the caller's own older account onto the number they have now. The caller is signed in on a new, empty
 * account on that number and has just been shown, by a selfie that clearly matched the ID, to be the holder of the
 * ID the older account is verified with. The empty account is closed; the older one signs in with this number from
 * now on. Nothing is merged, because the new account must be empty.
 *
 * The caller chooses the older account's new password in the same step. A reset code would go to whatever contact
 * that account last confirmed, which may be an email they have lost too, or a number in a country Cleer cannot
 * text yet; they have just proven who they are and which number they hold, so no code is asked for.
 *
 * The sign-in moves first and Cleer's records follow. If a record cannot be written the caller is told to try again,
 * and the next try, with the same proof, skips the move that is already done and finishes the rest. The empty account
 * is closed last, because closing it is what ends the chance to try again.
 */
export async function recoverAccount(client: any, sub: string, deps: RecoveryDeps, source: Record<string, string | undefined> = process.env) {
  const needsSupport: () => never = () => fail('RECOVERY_NEEDS_SUPPORT', 'We can’t do this here. Contact Cleer Support and we’ll help you get your account back.');
  if (!numberRecoveryEnabled(source)) needsSupport();
  const me = await row(client, 'User', sub);
  if (!me) fail('USER_NOT_FOUND');
  // The account being given up must be an empty shell: no identity, no money, nothing to merge or lose.
  if (isVerified(me) || restricted(me)) needsSupport();
  if ((me.lifetimeVolume ?? 0) > 0 || (me.reservedVolume ?? 0) > 0 || (me.referralBalance ?? 0) > 0) needsSupport();
  const number = canonicalPhone(me.phoneNumber);
  if (!number || me.isPhoneVerified !== true) fail('RECOVERY_PROOF_REQUIRED', 'Confirm your phone number first.');

  const now = (deps.now ?? Date.now)();
  const attempts = await listAll<any>(nextToken => client.models.IdentityVerification.identityVerificationsByUser(
    { userId: sub, createdAt: { ge: new Date(now - DAY).toISOString() } }, { nextToken }));
  const proof = attempts.filter(a => a.userId === sub && Date.parse(a.createdAt) >= now - DAY)
    .sort((a, b) => String(b.createdAt).localeCompare(String(a.createdAt)))[0];
  // The latest check, made today, must be the one that showed them to be the ID's holder.
  if (!proof || !isOwnDuplicate(proof)) fail('RECOVERY_PROOF_REQUIRED', 'Verify your ID and selfie first.');
  const ownerId = await identityOwner(client, sub, [proof.canonicalHash, proof.ninHash]);
  const owner = ownerId ? await row(client, 'User', ownerId) : null;
  if (!owner || restricted(owner) || !isVerified(owner)) needsSupport();

  const username = async (id: string) => {
    const found = await deps.cognito.send(new ListUsersCommand({ UserPoolId: pool(), Filter: `sub = "${id}"`, Limit: 1 }));
    return found.Users?.[0]?.Username as string | undefined;
  };
  const [mine, theirs] = [await username(sub), await username(owner.id)];
  if (!mine || !theirs) needsSupport();

  // The caller must be the one who signs in with this number, and no third account may hold it. The one exception is
  // a recovery of this same pair that moved the sign-in and then stopped before Cleer's records were done: the number
  // already signs in to the older account, and this empty account still has it, unconfirmed, from giving it up.
  // Asking again, with the same proof, finishes that move rather than leaving the records half-moved.
  const holder = await numberHolder(deps.cognito, number);
  const resuming = holder === owner.id && await gaveNumberUp(deps.cognito, mine!, number);
  if (holder !== sub && !resuming) fail('RECOVERY_PROOF_REQUIRED', 'Confirm your phone number first.');
  const claimId = contactClaimId('PHONE', number)!;
  const claim = await row(client, 'IdentityClaim', claimId);
  if (claim && claim.userId !== sub && claim.userId !== owner.id) {
    const third = await row(client, 'User', claim.userId);
    if (third && third.accountStatus !== 'CLOSED') needsSupport();
  }

  // An account still in use is not moved here: its owner may be signing in with it today. The same test as start
  // fresh (number-guard.ts). Support can still help after checking. When finishing an earlier move the test is not
  // asked again: that move itself has just changed the account, so it would always look in use.
  const held = await deps.cognito.send(new AdminGetUserCommand({ UserPoolId: pool(), Username: theirs! }));
  if (held?.Enabled === false || (!resuming && await accountInUse(deps.cognito, pool(), { ...held, Username: theirs }, now))) {
    fail('RECOVERY_NEEDS_SUPPORT', 'That account was used recently, so we can’t move it here. Contact Cleer Support with your ID and we’ll help you get it back.');
  }
  const password = deps.password;
  if (typeof password !== 'string' || password.length < 8 || password.length > 256) fail('INVALID_PASSWORD', 'Choose a password of at least 8 characters.');
  const setPassword = (name: string) => deps.cognito.send(new AdminSetUserPasswordCommand({ UserPoolId: pool(), Username: name, Password: password, Permanent: true }));
  // Tried on the empty account first: a password the rules refuse is found out before anything has moved.
  try { await setPassword(mine!); } catch (e: any) {
    if (e?.name === 'InvalidPasswordException') fail('INVALID_PASSWORD', 'That password does not meet the rules. Choose another.');
    fail('RECOVERY_FAILED', 'We couldn’t move your account. Nothing changed. Try again, or contact Cleer Support.');
  }
  if (!resuming) {
    const setVerified = (name: string, verified: boolean) => deps.cognito.send(new AdminUpdateUserAttributesCommand({
      UserPoolId: pool(), Username: name, UserAttributes: [{ Name: 'phone_number_verified', Value: String(verified) }] }));
    // Give the number up on the empty account, then put it on the older one. If that fails, take it back: nothing changed.
    await setVerified(mine!, false);
    try {
      await deps.cognito.send(new AdminUpdateUserAttributesCommand({ UserPoolId: pool(), Username: theirs!,
        UserAttributes: [{ Name: 'phone_number', Value: number }, { Name: 'phone_number_verified', Value: 'true' }] }));
    } catch {
      await setVerified(mine!, true).catch(() => undefined);
      fail('RECOVERY_FAILED', 'We couldn’t move your account. Nothing changed. Try again, or contact Cleer Support.');
    }
  }
  // From here the sign-in has moved. What follows tidies up and must not undo it.
  // If the password cannot be set now, the account is still theirs: the app sends them to reset it with a code.
  const passwordSet = await setPassword(theirs!).then(() => true, (e: any) => { console.warn('RECOVERY_PASSWORD_NOT_SET', e?.name); return false; });
  const stamp = new Date(now).toISOString();
  const previous = canonicalPhone(owner.phoneNumber);
  // Cleer's records follow the sign-in. Each step can be done again safely, and the empty account is closed only once
  // they are all done: closing it is what stops a second try, so until then asking again finishes the move.
  try {
    if (previous && previous !== number) {
      const oldClaimId = contactClaimId('PHONE', previous)!;
      const oldClaim = await row(client, 'IdentityClaim', oldClaimId);
      if (oldClaim?.userId === owner.id) saved(await client.models.IdentityClaim.delete({ id: oldClaimId }));
    }
    saved(claim
      ? await client.models.IdentityClaim.update({ id: claimId, userId: owner.id, createdAt: stamp })
      : await client.models.IdentityClaim.create({ id: claimId, userId: owner.id, createdAt: stamp }));
    saved(await client.models.User.update({ id: owner.id, phoneNumber: number, isPhoneVerified: true }));
    // The same wait as after a forgotten password: money released today is sent tomorrow, so a wrongly recovered
    // account can be reported before anything leaves it.
    await deps.recordRecovery?.(owner.id);
    saved(await client.models.User.update({ id: sub, accountStatus: 'CLOSED', isPhoneVerified: false }));
  } catch (e: any) {
    console.error('RECOVERY_INCOMPLETE', { owner: owner.id, error: e?.name ?? e?.message });
    fail('RECOVERY_INCOMPLETE', 'Your account now signs in with this number, but we couldn’t finish moving it. Try again in a minute.');
  }
  // Done. Nothing below may fail the recovery: each is logged and left.
  const soft = (what: string) => (e: any) => console.warn(what, e?.name ?? e?.message);
  // Anyone still signed in to the older account on a lost phone is signed out, and the empty account cannot be used.
  for (const command of [
    new AdminUserGlobalSignOutCommand({ UserPoolId: pool(), Username: theirs! }),
    new AdminUserGlobalSignOutCommand({ UserPoolId: pool(), Username: mine! }),
    new AdminDisableUserCommand({ UserPoolId: pool(), Username: mine! }),
  ]) await deps.cognito.send(command).catch(soft('RECOVERY_SIGN_OUT_FAILED'));
  // Outside the account too: its previous number and email hear of it, in case someone else did this.
  const notice = `Your Cleer account was recovered with your ID and now signs in with ${maskPhone(number)}. If this wasn't you, contact Cleer Support now.`;
  await (deps.tell ?? tellOldContacts)(previous && previous !== number ? previous : null, owner.email && owner.isEmailVerified ? owner.email : null, notice).catch(() => undefined);
  await createActivityRecord(client, owner.id, 'AGREEMENT', 'Account recovered',
    `You recovered this account with your ID. It now signs in with ${maskPhone(number)}. Money you release today is sent tomorrow.`, owner.id).catch(soft('RECOVERY_NOTICE_FAILED'));
  await Promise.resolve(client.models.ExceptionCase.create({ kind: 'OTHER', severity: 'LOW', status: 'OPEN', userId: owner.id, createdAt: stamp,
    summary: 'Account recovered by ID onto a new phone number. The empty account opened on that number was closed.',
    suggestedAction: 'No action unless the customer reports it was not them. If so, freeze the account and review the ID check.' })).catch(soft('RECOVERY_CASE_FAILED'));
  return { ok: true, phone: number, maskedPhone: maskPhone(number), passwordSet };
}
