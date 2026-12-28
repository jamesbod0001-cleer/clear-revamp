import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DeleteCommand, DynamoDBDocumentClient, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';
import { fail } from './auth.utils';
import { passwordResetAtMs } from './password-reset-guard';

/**
 * Profile → Security settings that the sign-in service has to read, so they live beside it in the account security
 * table (ACCOUNT_SECURITY_TABLE, the one that also holds the OTP counters), not on the User record: the code sender
 * runs in the sign-in stack and cannot read the data stack.
 *
 *  - "Codes when abroad": codes Cleer texts the person also go to their verified email. Off unless they turn it on.
 *    Only codes that do not prove a phone number are copied: a password reset, a sign-in code, and re-confirming the
 *    number the account already holds (the code step of Change password). A code that verifies a new or unverified
 *    number never goes to email, or an email would be enough to claim a number.
 *  - When the password was last changed, for "Last changed …" on Change password.
 */
type Store = { send: (command: any) => Promise<any> };
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const abroadKey = (sub: string) => ({ id: `CODESEMAIL#${sub}` });
const changedKey = (sub: string) => ({ id: `PWCHANGED#${sub}` });
const tableOf = (table?: string) => table ?? process.env.ACCOUNT_SECURITY_TABLE;

/**
 * Whether this person asked for their codes to go to their email too. False when it can't be read. Given `email`,
 * also false unless it is the email that was verified when the setting was turned on: a changed email gets no copies
 * until the owner turns the setting on again. Settings saved before the email was kept fail closed the same way.
 */
export async function abroadCodesOn(sub: string, store: Store = db, table?: string, email?: string): Promise<boolean> {
  const t = tableOf(table);
  if (!t || !sub) return false;
  const { Item } = await store.send(new GetCommand({ TableName: t, Key: abroadKey(sub) }));
  if (Item?.on !== true) return false;
  return email === undefined || (typeof Item.email === 'string' && Item.email.toLowerCase() === email.toLowerCase());
}

/** Turns "Codes when abroad" on or off. On needs an email the person has proved they own. */
export async function setAbroadCodes(user: { email?: string | null; isEmailVerified?: boolean | null } | null | undefined, sub: string, enabled: unknown,
  store: Store = db, table?: string, nowMs = Date.now()) {
  const t = tableOf(table);
  if (typeof enabled !== 'boolean') fail('INVALID_PREFERENCE');
  if (!t) fail('UNAVAILABLE', 'This setting is not available right now.');
  if (enabled && (!user?.email || user.isEmailVerified !== true)) fail('VERIFY_EMAIL', 'Verify your email first, then turn this on.');
  if (enabled) await store.send(new PutCommand({ TableName: t, Item: { ...abroadKey(sub), on: true, at: nowMs, email: user!.email } }));
  else await store.send(new DeleteCommand({ TableName: t, Key: abroadKey(sub) }));
  return { abroadCodes: enabled };
}

/**
 * "Codes when abroad" turned on before the setting kept its email: ties it to `email`, the address the profile
 * already had. Only called when that address is not changing, so it can never pick up one a stolen sign-in added.
 */
export async function bindAbroadCodesEmail(sub: string, email: string, store: Store = db, table?: string) {
  const t = tableOf(table);
  if (!t || !sub || !email) return false;
  const { Item } = await store.send(new GetCommand({ TableName: t, Key: abroadKey(sub) }));
  if (Item?.on !== true || typeof Item.email === 'string') return false;
  await store.send(new PutCommand({ TableName: t, Item: { ...Item, email } }));
  return true;
}

/** Notes that the password was just changed in the app (Change password), for "Last changed …". */
export async function recordPasswordChange(sub: string, store: Store = db, table?: string, nowMs = Date.now()) {
  const t = tableOf(table);
  if (!t || !sub) return { ok: false };
  await store.send(new PutCommand({ TableName: t, Item: { ...changedKey(sub), at: nowMs } }));
  return { ok: true, passwordChangedAt: new Date(nowMs).toISOString() };
}

/** The last time the password was changed or reset, in ms, or 0 when not known. */
export async function passwordChangedAtMs(sub: string, store: Store = db, table?: string): Promise<number> {
  const t = tableOf(table);
  if (!t || !sub) return 0;
  const { Item } = await store.send(new GetCommand({ TableName: t, Key: changedKey(sub) }));
  const changed = Number(Item?.at);
  const reset = await passwordResetAtMs(sub, store, t);
  return Math.max(Number.isFinite(changed) ? changed : 0, reset);
}

/** What Profile → Security shows: the abroad switch, whether it can be turned on, and when the password changed. */
export async function securitySettings(user: { email?: string | null; isEmailVerified?: boolean | null } | null | undefined, sub: string, store: Store = db, table?: string) {
  const [on, changed] = await Promise.all([abroadCodesOn(sub, store, table, user?.email ?? ''), passwordChangedAtMs(sub, store, table)]);
  const emailVerified = !!user?.email && user.isEmailVerified === true;
  return {
    // An address that is no longer verified gets nothing, so the switch reads as off.
    abroadCodes: on && emailVerified,
    email: emailVerified ? user!.email : null,
    emailVerified,
    passwordChangedAt: changed > 0 ? new Date(changed).toISOString() : null,
  };
}

/** Whether a code the sign-in service is sending may also go to the account's email (see the note at the top). */
export function codeMayGoToEmail(triggerSource: unknown, attrs: Record<string, string | undefined>): boolean {
  if (attrs.email_verified !== 'true' || !attrs.email || !attrs.sub) return false;
  if (triggerSource === 'CustomSMSSender_ForgotPassword' || triggerSource === 'CustomSMSSender_Authentication') return true;
  return triggerSource === 'CustomSMSSender_VerifyUserAttribute' && attrs.phone_number_verified === 'true';
}

/** The email that carries a copy of a code. Plain text: no link to click. */
export function codeEmail(code: string, purpose: string) {
  return {
    subject: 'Your Cleer code',
    text: `Your Cleer code is ${code}. Use it to ${purpose}.\n\nWe sent it here as well as by text because you turned on "Codes when abroad" in Cleer. Never share it, not even with Cleer staff.\n\nIf you didn't ask for a code, open Cleer and change your password.`,
  };
}
