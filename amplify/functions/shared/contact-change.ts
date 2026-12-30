import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';
import { AdminGetUserCommand } from '@aws-sdk/client-cognito-identity-provider';
import { SESv2Client, SendEmailCommand } from '@aws-sdk/client-sesv2';
import { cleerFromAddress } from './message-branding';
import { fail } from './auth.utils';
import { createActivityRecord } from './activity.utils';
import { holdForNewBank } from './new-bank-hold';

/**
 * A stolen sign-in must not be able to swap the account's phone or email quietly: the phone is how a forgotten
 * password is reset, and the email is the fallback.
 *
 *  - A new phone needs the password first. The app asks the server (account-action approvePhoneChange), which checks
 *    the password and notes an approval for that one number for 15 minutes. Cleer's SMS sender (cognito-custom-sms)
 *    refuses to text a code to a number the account doesn't already have unless that approval is there, so the
 *    change can't be confirmed without it.
 *  - Once a changed phone or email reaches the profile (client-write syncProfile), the old number and the old email
 *    are told, the owner's phones get the activity, and payouts wait 24 hours.
 */

type Store = { send: (command: any) => Promise<any> };
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const ticketKey = (sub: string) => ({ id: `CONTACTOK#${sub}` });
const E164 = /^\+[1-9]\d{7,14}$/;

export const PHONE_CHANGE_APPROVAL_MS = 15 * 60_000;
export const CONTACT_CHANGE_HOLD_MS = 24 * 60 * 60_000;
export const CONTACT_CHANGE_TARGET = 'security-settings';

/** The last four digits only, for messages that may be read by someone else. */
export const maskPhone = (phone: string) => `•••${String(phone).slice(-4)}`;
/** First letter and domain only: "j•••@gmail.com". */
export const maskEmail = (email: string) => { const [name, domain] = String(email).split('@'); return domain ? `${name.slice(0, 1)}•••@${domain}` : '•••'; };

/** Notes that the account's owner, having just given their password, may move the account to this number. */
export async function approvePhoneChange(sub: string, phone: unknown, store: Store = db, table = process.env.ACCOUNT_SECURITY_TABLE, nowMs = Date.now()) {
  if (typeof phone !== 'string' || !E164.test(phone)) fail('INVALID_PHONE', 'Enter the new number with its country code.');
  if (!table) fail('UNAVAILABLE', 'This is not available right now. Try again later.');
  const until = nowMs + PHONE_CHANGE_APPROVAL_MS;
  await store.send(new PutCommand({ TableName: table, Item: { ...ticketKey(sub), phone, until, expiresAt: Math.ceil(until / 1000) } }));
  return { approvedUntil: new Date(until).toISOString() };
}

/** Whether the owner approved moving the account to this number in the last 15 minutes. False when it can't be read. */
export async function phoneChangeApproved(sub: string, phone: string, store: Store = db, table = process.env.ACCOUNT_SECURITY_TABLE, nowMs = Date.now()) {
  if (!table || !sub || !phone) return false;
  const { Item } = await store.send(new GetCommand({ TableName: table, Key: ticketKey(sub) }));
  return Item?.phone === phone && typeof Item?.until === 'number' && Item.until > nowMs;
}

/**
 * Called by the SMS sender before it texts a code. A code to a number the account doesn't already have (Cognito's
 * UpdateUserAttribute, or a resend of it) needs the owner's approval for that number. A code to the account's own
 * number (verifying it, a password change) needs none. Throws PHONE_CHANGE_NEEDS_PASSWORD.
 */
export async function requirePhoneChangeApproval(event: any, destination: string, deps: { cognito: Store; store?: Store; table?: string; nowMs?: number }) {
  const trigger = event?.triggerSource;
  if (trigger !== 'CustomSMSSender_UpdateUserAttribute' && trigger !== 'CustomSMSSender_VerifyUserAttribute') return;
  const sub = event?.request?.userAttributes?.sub ?? '';
  let change = trigger === 'CustomSMSSender_UpdateUserAttribute';
  if (!change) {
    // While a new number waits to be confirmed, Cognito keeps the old one on the account and texts the new one.
    const user = await deps.cognito.send(new AdminGetUserCommand({ UserPoolId: event.userPoolId, Username: event.userName }));
    const current = (user?.UserAttributes ?? []).find((a: any) => a.Name === 'phone_number')?.Value ?? '';
    change = current !== destination;
  }
  if (!change) return;
  if (!(await phoneChangeApproved(sub, destination, deps.store, deps.table, deps.nowMs))) throw new Error('PHONE_CHANGE_NEEDS_PASSWORD');
}

export type ContactChange = { kind: 'PHONE' | 'EMAIL'; from: string; to: string | null };

/** What a profile refresh changes about contacts the account already had. Adding a first email is not a change. */
export function contactChanges(before: { phoneNumber?: string | null; email?: string | null } | null | undefined, patch: Record<string, any>): ContactChange[] {
  const out: ContactChange[] = [];
  if (before?.phoneNumber && 'phoneNumber' in patch && patch.phoneNumber !== before.phoneNumber) out.push({ kind: 'PHONE', from: before.phoneNumber, to: patch.phoneNumber ?? null });
  if (before?.email && 'email' in patch && patch.email !== before.email) out.push({ kind: 'EMAIL', from: before.email, to: patch.email ?? null });
  return out;
}

/** What followed a phone change (followPhoneChange): the WhatsApp number now connected, and whether the shop's moved. */
export type PhoneFollow = { whatsapp: 'moved' | 'kept' | null; shop: boolean };

/** The words the owner gets, by push, by text to the old number and by email to the old address. */
export function contactChangeText(changes: ContactChange[], follow?: PhoneFollow | null) {
  const what = changes.map(c => c.kind === 'PHONE'
    ? (c.to ? `phone number changed to ${maskPhone(c.to)}` : 'phone number was removed')
    : (c.to ? `email changed to ${maskEmail(c.to)}` : 'email was removed')).join(' and ');
  const to = changes.find(c => c.kind === 'PHONE')?.to;
  const moved = to && follow ? [follow.whatsapp === 'moved' ? 'Cleer on WhatsApp' : '', follow.shop ? 'your shop’s order number' : ''].filter(Boolean) : [];
  const followed = moved.length ? ` ${moved.join(' and ').replace(/^./, s => s.toUpperCase())} now ${moved.length > 1 ? 'use' : 'uses'} ${maskPhone(to!)} too.` : '';
  return {
    heading: 'Your contact details changed',
    body: `Your Cleer account's ${what}.${followed} Payouts wait 24 hours to keep your money safe. If this wasn't you, open Cleer and change your password now, or contact support. Cleer will never ask for your PIN or a code.`,
  };
}

type FollowDeps = {
  wa: {
    linkedNumber(userId: string): Promise<string | null>;
    linkNumber(number: string, userId: string, opts?: { phone?: string }): Promise<string>;
    setLinkPhone(number: string, userId: string, phone: string): Promise<void>;
  } | null;
  audit?: (entry: Record<string, any>) => Promise<unknown>;
};

const sameNumber = (a: unknown, b: unknown) => {
  const digits = (v: unknown) => typeof v === 'string' ? v.replace(/\D/g, '').replace(/^0(?=\d{10}$)/, '234') : '';
  return !!digits(a) && digits(a) === digits(b);
};

/**
 * A confirmed phone change carries the customer's other Cleer numbers with it, so one change is all they make.
 * The new number was proven by the code texted to it after the password (approvePhoneChange), so nothing more is asked.
 *  - WhatsApp: a connection on the old number moves to the new one; a connection on another number (a separate WhatsApp
 *    line) stays, re-tied to the new phone. Without this, store.ts linkHolds ends either one at the change.
 *    An account that never connected WhatsApp, or whose connection had already lapsed, gets none.
 *  - Shop: the "WhatsApp number for orders" moves when it was the old number. One the owner set to something else stays.
 * Each part is best effort: the phone change has already happened and stands whatever fails here.
 */
export async function followPhoneChange(client: any, sub: string, from: string, to: string, deps: FollowDeps): Promise<PhoneFollow> {
  const out: PhoneFollow = { whatsapp: null, shop: false };
  if (!E164.test(to ?? '') || sameNumber(from, to)) return out;
  if (deps.wa) {
    try {
      const linked = await deps.wa.linkedNumber(sub);
      if (linked && sameNumber(linked, from)) { await deps.wa.linkNumber(to, sub, { phone: to }); out.whatsapp = 'moved'; }
      else if (linked) { await deps.wa.setLinkPhone(linked, sub, to); out.whatsapp = 'kept'; }
    } catch (e: any) { console.warn('PHONE_FOLLOW_WHATSAPP_FAILED', String(e?.name ?? e).slice(0, 60)); }
  }
  try {
    const { data: [shop] = [] } = await client.models.Storefront.storefrontByOwner({ ownerId: sub });
    if (shop?.id && sameNumber(shop.whatsapp, from)) {
      const r = await client.models.Storefront.update({ id: shop.id, whatsapp: to });
      out.shop = !r?.errors?.length;
      if (!out.shop) console.warn('PHONE_FOLLOW_SHOP_FAILED', r.errors?.[0]?.message?.slice(0, 60));
    }
  } catch (e: any) { console.warn('PHONE_FOLLOW_SHOP_FAILED', String(e?.name ?? e).slice(0, 60)); }
  if (out.whatsapp || out.shop) {
    await deps.audit?.({ actorId: sub, action: 'contact.phoneFollow', targetType: 'User', targetId: sub,
      after: JSON.stringify({ to: maskPhone(to), whatsapp: out.whatsapp, shop: out.shop }), reason: 'phone change', createdAt: new Date().toISOString() })
      .catch(() => undefined);
  }
  return out;
}

type AlertDeps = {
  sms?: (phone: string, text: string) => Promise<unknown>;
  email?: (to: string, subject: string, text: string) => Promise<unknown>;
  nowMs?: number;
  /** What moved with a phone change, so the message says so. */
  follow?: PhoneFollow | null;
};

/**
 * Tells the owner about a phone or email change: the app's activity (every signed-in phone gets the push), a text to
 * the old number and an email to the old address, and holds payouts for a day. A failed message never stops the
 * profile refresh; a failed hold is logged.
 */
export async function alertContactChange(client: any, sub: string, before: { phoneNumber?: string | null; email?: string | null; firstPayoutHoldUntil?: string | null }, changes: ContactChange[], deps: AlertDeps = {}) {
  if (!changes.length) return;
  const { heading, body } = contactChangeText(changes, deps.follow);
  await createActivityRecord(client, sub, 'PAYMENT', heading, body, CONTACT_CHANGE_TARGET).catch(() => undefined);
  await holdForNewBank(client, sub, (deps.nowMs ?? Date.now()) + CONTACT_CHANGE_HOLD_MS, before).catch(e => console.warn('CONTACT_CHANGE_HOLD_FAILED', String(e?.message ?? e).slice(0, 60)));
  const oldPhone = before.phoneNumber && E164.test(before.phoneNumber) ? before.phoneNumber : null;
  if (oldPhone && deps.sms) await deps.sms(oldPhone, `Cleer: ${body}`).catch(() => undefined);
  if (before.email && deps.email) await deps.email(before.email, heading, `${body}\n\nThis message went to the email your account used before the change.`).catch(() => undefined);
}

/** A plain-text notice from Cleer's notification address. Does nothing when this deployment sends no email. */
export async function sendNoticeEmail(to: string, subject: string, text: string, source: Record<string, string | undefined> = process.env) {
  const from = source.NOTIFICATION_FROM_EMAIL;
  if (!from || !to) return;
  await new SESv2Client({}).send(new SendEmailCommand({ FromEmailAddress: cleerFromAddress(from), Destination: { ToAddresses: [to] },
    Content: { Simple: { Subject: { Data: subject, Charset: 'UTF-8' }, Body: { Text: { Data: text, Charset: 'UTF-8' } } } } }));
}

/**
 * Cognito's message trigger, when someone asks to change the account's email (CustomMessage_UpdateUserAttribute). The
 * event carries the address the code is going to; Cognito keeps the old one on the account until the new one is
 * confirmed. Returns the old contacts to tell, or null when this is not an email change.
 */
export async function emailChangeRequest(event: any, cognito: Store): Promise<{ oldEmail: string | null; oldPhone: string | null; newEmail: string } | null> {
  if (event?.triggerSource !== 'CustomMessage_UpdateUserAttribute') return null;
  const requested = String(event?.request?.userAttributes?.email ?? '');
  if (!requested) return null;
  const user = await cognito.send(new AdminGetUserCommand({ UserPoolId: event.userPoolId, Username: event.userName }));
  const attr = (name: string) => (user?.UserAttributes ?? []).find((a: any) => a.Name === name)?.Value ?? '';
  const current = attr('email');
  if (current.toLowerCase() === requested.toLowerCase()) return null;
  const phone = attr('phone_number');
  return {
    oldEmail: current && attr('email_verified') === 'true' ? current : null,
    oldPhone: E164.test(phone) && attr('phone_number_verified') === 'true' ? phone : null,
    newEmail: requested,
  };
}

/** The words for an email change someone has just asked for: sent at once, before the new address is confirmed. */
export function emailChangeRequestText(newEmail: string) {
  return {
    heading: 'Someone asked to change your email',
    body: `Someone signed in to your Cleer account asked to change its email to ${maskEmail(newEmail)}. If this wasn't you, open Cleer and change your password now, or contact support. Cleer will never ask for your PIN or a code.`,
  };
}
