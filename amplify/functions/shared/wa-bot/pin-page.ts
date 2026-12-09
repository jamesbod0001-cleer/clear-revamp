import { createHash } from 'node:crypto';
import { naira, roleOf } from './deals';
import type { WaStore } from './store';

/**
 * The secure PIN page (/w/pin/:token) for customers who use Cleer only in WhatsApp. The PIN is never typed in chat.
 * The one-time link was sent to the customer's connected WhatsApp number when they tapped "Confirm & release". The
 * page only carries the PIN (or, for an account with no PIN yet, its password) to the app's own action (client-write releaseFunds), run as that customer, so every
 * release rule, the PIN check and its lock are the app's. Nothing here moves money by itself.
 */
type Row = Record<string, any>;
export interface PinPageDeps {
  store: Pick<WaStore, 'pinToken' | 'pinTokenTry' | 'usePinToken' | 'isChatAccount' | 'newPinCode' | 'usePinCode'>;
  deal(id: string): Promise<Row | null>;
  pin(userId: string): Promise<{ hasPin: boolean; locked: boolean }>;
  /** The phone number on the Cleer account (E.164), where the code for a first PIN is texted. */
  phone(userId: string): Promise<string | null>;
  sms(to: string, text: string): Promise<void>;
  /** Runs a client-write action as the customer. Throws "CODE|message" on refusal, as in the app. */
  asUser(userId: string, action: 'setPin' | 'releaseFunds' | 'agreementContext', input: Record<string, unknown>): Promise<unknown>;
  /** Tells the customer in WhatsApp that it went through. */
  done(number: string, userId: string, deal: Row): Promise<void>;
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  webBase: string;
  /** The Cleer WhatsApp number (digits only) for the "Back to WhatsApp" button. */
  chatNumber?: string;
}

const fail = (code: string, message: string): never => { throw new Error(`${code}|${message}`); };
const EXPIRED = 'This link has expired or was already used.';
const DONE = new Set(['PROCESSING_RELEASE', 'RELEASED']);

export type PinView = { action: 'release'; shortCode: string; item: string; amount: string; step: 'enter' | 'create' | 'password' | 'done';
  locked?: boolean; appLink?: string; chatLink?: string; codeTo?: string; codeSent?: boolean;
  /** Who the money goes to, named as the app names them, so the buyer can tell a fake deal from theirs. */
  seller?: string;
  /** A service deal: the buyer confirms the work is done rather than that they have the item. */
  service?: boolean };

/** Texts sent for a first PIN, per account per hour. */
export const PIN_CODE_SENDS_PER_HOUR = 3;
/** The seller's name as the app shows it (client-write agreementContext, run as the buyer). Never blocks the page. */
async function sellerOf(d: PinPageDeps, userId: string, deal: Row): Promise<string | undefined> {
  try {
    const ctx = await d.asUser(userId, 'agreementContext', { ids: [deal.id] }) as Row | null;
    const name = ctx?.[deal.id]?.recipientName ?? deal.expectedRecipientName;
    return typeof name === 'string' && name.trim() ? name.trim().slice(0, 80) : undefined;
  } catch { return typeof deal.expectedRecipientName === 'string' ? deal.expectedRecipientName.slice(0, 80) : undefined; }
}
const masked = (p: string) => (p.length > 7 ? `${p.slice(0, 7)} ••• ${p.slice(-4)}` : '••••');

export async function waPinAction(token: string, action: string, payload: Row, d: PinPageDeps): Promise<PinView> {
  if (!(await d.limit('waPinPage', createHash('sha256').update(String(token)).digest('hex').slice(0, 32), 30, 600))) fail('TOO_MANY', 'Too many tries. Please wait a few minutes.');
  const t = await d.store.pinToken(String(token ?? ''));
  if (!t || t.action !== 'release') fail('EXPIRED', EXPIRED);
  const deal = await d.deal(t!.dealId);
  if (!deal || roleOf(deal, t!.userId) !== 'buyer') fail('EXPIRED', EXPIRED);
  const chat = /^[1-9]\d{9,14}$/.test(d.chatNumber ?? '') ? { chatLink: `https://wa.me/${d.chatNumber}` } : {};
  const base = { action: 'release' as const, shortCode: String(deal!.shortCode), item: String(deal!.description ?? '').slice(0, 120), amount: naira(deal!.amount), ...chat };
  if (DONE.has(deal!.status)) return { ...base, step: 'done' };
  if (deal!.status !== 'READY_FOR_RELEASE') fail('NOT_AVAILABLE', 'This payment can’t be released right now. Go back to WhatsApp to see the deal.');
  const seller = await sellerOf(d, t!.userId, deal!);

  const pin = await d.pin(t!.userId);
  // Accounts made in chat have no password, so their first PIN is set here, with a code texted to the account's phone:
  // someone who has only the WhatsApp chat (say a WhatsApp Web session left open) can't set it. Any other account
  // without a PIN confirms with its Cleer password, exactly as the app's release does (a WhatsApp link alone never
  // gives it a first PIN).
  const step = pin.hasPin ? 'enter' : await d.store.isChatAccount(t!.userId) ? 'create' : 'password';
  const phone = step === 'create' ? await d.phone(t!.userId) : null;
  const view: PinView = { ...base, step, locked: pin.locked, ...(seller ? { seller } : {}), ...(deal!.serviceKind ? { service: true } : {}),
    // "Use the Cleer app instead" is always offered: the same release, signed in to Cleer, for anyone who'd rather.
    appLink: new URL(`/agreements/details/${deal!.id}?action=release`, d.webBase).href,
    ...(phone ? { codeTo: masked(phone) } : {}) };
  if (action === 'view') return view;
  if (action === 'sendCode') {
    if (step !== 'create') fail('UNKNOWN_ACTION', 'Refresh the page and try again.');
    if (!phone) fail('NO_PHONE', 'There’s no phone number on your Cleer account. Go back to WhatsApp and reply AGENT.');
    if (!(await d.limit('waPinCode', t!.userId, PIN_CODE_SENDS_PER_HOUR, 3600))) fail('TOO_MANY', 'Too many codes. Try again in an hour.');
    const code = await d.store.newPinCode(t!.userId);
    await d.sms(phone!, `Your Cleer code is ${code}. Use it to set your Cleer PIN. It expires in 10 minutes. Never share it, not even with Cleer staff.`);
    return { ...view, codeSent: true };
  }
  if (action !== 'release') fail('UNKNOWN_ACTION', 'Refresh the page and try again.');

  // Scammers talk buyers into releasing before delivery ("Cleer staff need you to confirm"). The buyer says, in their
  // own tap, that they have the item (or the work is done) and checked it; the page can't release without it.
  if (payload?.haveItem !== true) fail('CONFIRM_ITEM', deal!.serviceKind ? 'Tick the box to confirm the work is done.' : 'Tick the box to confirm you have the item and checked it.');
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
      // A text to the account's own phone, so the owner hears of a PIN they didn't set even if their WhatsApp is in
      // someone else's hands.
      if (phone) {
        const help = view.chatLink ? ` message Cleer now: ${view.chatLink.replace('https://', '')}` : ' contact Cleer support now.';
        await d.sms(phone, `Cleer: a PIN was just set on your Cleer account. If this wasn't you,${help} Cleer staff never ask for your PIN or ask you to release a payment.`)
          .catch(() => console.warn('PIN alert text not sent.'));
      }
    }
    proof.pin = entered;
  }
  // A deal paid in stages releases its current stage, as in the app.
  const milestone = deal!.disbursementType === 'MILESTONES' && deal!.activeMilestoneId ? { milestoneId: deal!.activeMilestoneId } : {};
  try {
    await d.asUser(t!.userId, 'releaseFunds', { agreementId: deal!.id, ...milestone, ...proof });
  } catch (e: any) {
    const code = String(e?.message ?? '').split('|')[0];
    if (['PIN_WRONG', 'PIN_LOCKED', 'REAUTH_FAILED'].includes(code)) await d.store.pinTokenTry(String(token));
    throw e;
  }
  await d.store.usePinToken(String(token), t!.userId);
  await d.done(t!.number, t!.userId, deal!).catch(() => console.warn('WhatsApp release notice not sent.'));
  return { ...base, step: 'done' };
}
