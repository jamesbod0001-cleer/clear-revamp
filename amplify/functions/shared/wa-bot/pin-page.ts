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
  store: Pick<WaStore, 'pinToken' | 'pinTokenTry' | 'usePinToken' | 'isChatAccount'>;
  deal(id: string): Promise<Row | null>;
  pin(userId: string): Promise<{ hasPin: boolean; locked: boolean }>;
  /** Runs a client-write action as the customer. Throws "CODE|message" on refusal, as in the app. */
  asUser(userId: string, action: 'setPin' | 'releaseFunds', input: Record<string, unknown>): Promise<unknown>;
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
  locked?: boolean; appLink?: string; chatLink?: string };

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

  const pin = await d.pin(t!.userId);
  // Accounts made in chat have no password, so their first PIN is set here. Any other account without a PIN confirms
  // with its Cleer password, exactly as the app's release does (a WhatsApp link alone never gives it a first PIN).
  const step = pin.hasPin ? 'enter' : await d.store.isChatAccount(t!.userId) ? 'create' : 'password';
  const view: PinView = { ...base, step, locked: pin.locked,
    ...(step === 'password' ? { appLink: new URL(`/agreements/details/${deal!.id}?action=release`, d.webBase).href } : {}) };
  if (action === 'view') return view;
  if (action !== 'release') fail('UNKNOWN_ACTION', 'Refresh the page and try again.');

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
      await d.asUser(t!.userId, 'setPin', { pin: entered });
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
