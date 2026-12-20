import { createHash } from 'node:crypto';
import type { WaStore } from './store';

/**
 * The secure page (/w/pin/:token) for adding another bank account from WhatsApp (CEO, 20 Dec 2026). A first account is
 * saved in the chat after the name check; a later one changes where money is paid, so it is confirmed with the Cleer
 * PIN on this page, never in the chat, and the account's own phone is texted afterwards.
 *
 * The account on the page is the one the customer chose in the chat, already checked to be in their verified name; it
 * is kept with the one-time link and cannot be changed from the page. The PIN check, its lock and the takeover lock
 * are the app's own (client-write confirmWithPin), run as that customer. An account with no PIN yet sets one here with
 * a code texted to its phone (accounts made in chat) or confirms with its Cleer password (any other account), exactly
 * as the release page does.
 */
type Row = Record<string, any>;
export interface BankPageDeps {
  store: Pick<WaStore, 'pinToken' | 'pinTokenTry' | 'usePinToken' | 'isChatAccount' | 'newPinCode' | 'usePinCode'>;
  pin(userId: string): Promise<{ hasPin: boolean; locked: boolean }>;
  /** The phone number on the Cleer account (E.164). */
  phone(userId: string): Promise<string | null>;
  sms(to: string, text: string): Promise<void>;
  /** Runs a client-write action as the customer. Throws "CODE|message" on refusal, as in the app. */
  asUser(userId: string, action: 'setPin' | 'confirmWithPin' | 'checkPayoutAccount', input: Record<string, unknown>): Promise<unknown>;
  save(userId: string, account: BankAccount): Promise<void>;
  /** Tells the customer in WhatsApp that the account was added. */
  done(number: string, userId: string, account: BankAccount): Promise<void>;
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  /** The Cleer WhatsApp number (digits only) for the "Back to WhatsApp" button. */
  chatNumber?: string;
}
export type BankAccount = { accountNumber: string; bankCode: string; bankName: string; accountName: string };
export type BankView = { action: 'bank'; step: 'enter' | 'create' | 'password' | 'done'; bankName: string; accountNumber: string; accountName: string;
  locked?: boolean; chatLink?: string; codeTo?: string; codeSent?: boolean };

const fail = (code: string, message: string): never => { throw new Error(`${code}|${message}`); };
const EXPIRED = 'This link has expired or was already used.';
const masked = (p: string) => (p.length > 7 ? `${p.slice(0, 7)} ••• ${p.slice(-4)}` : '••••');
/** Texts sent for a first PIN, per account per hour (the same allowance as the release page). */
const CODE_SENDS_PER_HOUR = 3;

function accountOf(data: Row | undefined): BankAccount | null {
  const a = data ?? {};
  if (!/^\d{10}$/.test(String(a.accountNumber ?? '')) || !/^[A-Za-z0-9]{2,12}$/.test(String(a.bankCode ?? ''))) return null;
  const bankName = String(a.bankName ?? '').slice(0, 80), accountName = String(a.accountName ?? '').slice(0, 120);
  return bankName && accountName ? { accountNumber: String(a.accountNumber), bankCode: String(a.bankCode), bankName, accountName } : null;
}

export async function waBankAction(token: string, action: string, payload: Row, d: BankPageDeps): Promise<BankView> {
  if (!(await d.limit('waBankPage', createHash('sha256').update(String(token)).digest('hex').slice(0, 32), 30, 600))) fail('TOO_MANY', 'Too many tries. Please wait a few minutes.');
  const t = await d.store.pinToken(String(token ?? ''));
  const account = t?.action === 'bank' ? accountOf(t.data) : null;
  if (!t || !account) fail('EXPIRED', EXPIRED);
  const chatLink = /^[1-9]\d{9,14}$/.test(d.chatNumber ?? '') ? `https://wa.me/${d.chatNumber}` : undefined;
  const chat: { chatLink?: string } = chatLink ? { chatLink } : {};
  // The full number is shown: it is the customer's own account, and they must be able to check every digit.
  const base = { action: 'bank' as const, bankName: account!.bankName, accountNumber: account!.accountNumber, accountName: account!.accountName, ...chat };

  const pin = await d.pin(t!.userId);
  const step = pin.hasPin ? 'enter' : await d.store.isChatAccount(t!.userId) ? 'create' : 'password';
  const phone = await d.phone(t!.userId);
  const view: BankView = { ...base, step, locked: pin.locked, ...(step === 'create' && phone ? { codeTo: masked(phone) } : {}) };
  if (action === 'bankView') return view;
  if (action === 'sendCode') {
    if (step !== 'create') fail('UNKNOWN_ACTION', 'Refresh the page and try again.');
    if (!phone) fail('NO_PHONE', 'There’s no phone number on your Cleer account. Go back to WhatsApp and reply AGENT.');
    if (!(await d.limit('waPinCode', t!.userId, CODE_SENDS_PER_HOUR, 3600))) fail('TOO_MANY', 'Too many codes. Try again in an hour.');
    const code = await d.store.newPinCode(t!.userId);
    await d.sms(phone!, `Your Cleer code is ${code}. Use it to set your Cleer PIN. It expires in 10 minutes. Never share it, not even with Cleer staff.`);
    return { ...view, codeSent: true };
  }
  if (action !== 'bankSave') fail('UNKNOWN_ACTION', 'Refresh the page and try again.');

  const help = chatLink ? ` message Cleer now: ${chatLink.replace('https://', '')}` : ' contact Cleer support now.';
  const proof: Record<string, unknown> = {};
  if (step === 'password') {
    const password = typeof payload?.password === 'string' ? payload.password : '';
    if (!password || password.length > 256) fail('REAUTH_REQUIRED', 'Enter your Cleer password.');
    proof.password = password;
  } else {
    const entered = typeof payload?.pin === 'string' ? payload.pin : '';
    if (!/^\d{6}$/.test(entered)) fail('PIN_INVALID', 'Enter your 6-digit Cleer PIN.');
    if (step === 'create') {
      if (payload?.confirm !== entered) fail('PIN_MISMATCH', 'The two PINs don’t match. Try again.');
      const code = typeof payload?.code === 'string' ? payload.code : '';
      if (!/^\d{6}$/.test(code)) fail('CODE_REQUIRED', 'Enter the 6-digit code we texted you.');
      if (!(await d.store.usePinCode(t!.userId, code))) {
        await d.store.pinTokenTry(String(token));
        fail('CODE_WRONG', 'That code isn’t right or has expired. Check the text, or send a new code.');
      }
      await d.asUser(t!.userId, 'setPin', { pin: entered });
      if (phone) await d.sms(phone, `Cleer: a PIN was just set on your Cleer account. If this wasn't you,${help}`).catch(() => console.warn('PIN alert text not sent.'));
    }
    proof.pin = entered;
  }
  try {
    await d.asUser(t!.userId, 'confirmWithPin', proof);
  } catch (e: any) {
    const code = String(e?.message ?? '').split('|')[0];
    if (['PIN_WRONG', 'PIN_LOCKED', 'REAUTH_FAILED'].includes(code)) await d.store.pinTokenTry(String(token));
    throw e;
  }
  // Checked again at the moment of saving: the name rule is the app's, and the answer in the chat may be minutes old.
  const again: any = await d.asUser(t!.userId, 'checkPayoutAccount', { accountNumber: account!.accountNumber, bankCode: account!.bankCode });
  const ok = (typeof again === 'string' ? JSON.parse(again) : again)?.ok === true;
  if (!ok) { await d.store.usePinToken(String(token), t!.userId); fail('NOT_YOUR_NAME', 'That account isn’t in your verified name. Go back to WhatsApp and send BANK to try another.'); }
  // The link is spent before the account is saved, so two taps can never save twice.
  if (!(await d.store.usePinToken(String(token), t!.userId))) fail('EXPIRED', EXPIRED);
  await d.save(t!.userId, account!);
  // A text to the account's own phone, so the owner hears of a bank account they didn't add even if their WhatsApp is
  // in someone else's hands.
  if (phone) {
    await d.sms(phone, `Cleer: a bank account (${account!.bankName}, ending ${account!.accountNumber.slice(-4)}) was just added to your Cleer account. If this wasn't you,${help}`)
      .catch(() => console.warn('Bank alert text not sent.'));
  }
  await d.done(t!.number, t!.userId, account!).catch(() => console.warn('WhatsApp bank notice not sent.'));
  return { ...base, step: 'done' };
}
