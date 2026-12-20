import { createHash } from 'node:crypto';
import type { WaStore } from './store';
import { RULES } from '../rules';

/**
 * The ID page for people who use Cleer only in WhatsApp (prototype v2, "Seller · say hi and prove who you are").
 * The chat sends a one-time link; the NIN or BVN and the selfie are entered on Cleer's own page and never in the chat.
 * The page calls the same public operation as the PIN page (whatsAppPinAction) with actions that start with "id".
 *
 * What keeps it safe:
 * - The link is random (144 bits), stored only as a hash, bound to the WhatsApp number and the account, valid for
 *   ID_TOKEN_TTL_SEC, used up on success, and dead after ID_TOKEN_TRIES refused checks.
 * - The check itself is the app's own (verify-identity): same attempt limits, duplicate checks, liveness and face match.
 * - Nothing about the person is shown before the selfie matches: the legal name appears only on the verified result.
 * - The ID number and the selfie are never logged and never echoed back.
 */
type Row = Record<string, any>;
// AppSync carries at most 1 MB per request, and Base64 adds a third.
export const ID_SELFIE_MAX_BYTES = 600 * 1024;

export interface IdPageDeps {
  store: Pick<WaStore, 'pinToken' | 'pinTokenTry' | 'usePinToken'>;
  /** The account's verified legal name, or null while it is not verified. */
  verifiedName(userId: string): Promise<{ first: string; last: string } | null>;
  /** Saves the selfie where the identity check reads it, and returns its key. */
  saveSelfie(userId: string, jpeg: Buffer): Promise<string>;
  /** The app's identity check, run as this customer. Throws "CODE|message" on refusal, as in the app. */
  verify(userId: string, input: { nin: string; idType: 'NIN' | 'BVN'; selfieKey: string }): Promise<Row>;
  /** Tells the customer in WhatsApp that they are verified. */
  done(number: string, userId: string, firstName: string): Promise<void>;
  limit(name: string, subject: string, max: number, windowSec: number): Promise<boolean>;
  /** The Cleer WhatsApp number (digits only) for the "Back to WhatsApp" button. */
  chatNumber?: string;
}

export type IdView = { action: 'identity';
  /** enter: type the number and take the selfie. review: a person at Cleer is looking at it. done: verified. */
  step: 'enter' | 'review' | 'done'; chatLink?: string;
  /** Verified: the legal name the account now carries, and what it may move in a day. */
  firstName?: string; lastName?: string; dailyLimit?: number; nextLimit?: number;
  /** Not verified this time: what to tell the person, and how many tries the account has left today. */
  problem?: string; attemptsLeft?: number };

const fail = (code: string, message: string): never => { throw new Error(`${code}|${message}`); };
const EXPIRED = 'This link has expired or was already used. Send ID in the WhatsApp chat for a new one.';
const JPEG = (b: Buffer) => b.length > 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff;

/** What the person is told when the check does not pass; never the provider's own words. */
const PROBLEMS: Record<string, string> = {
  FACE_MISMATCH: 'The selfie didn’t match the photo on your ID record. Try again in good light, with nothing covering your face.',
  LIVENESS_FAILED: 'We couldn’t confirm a live face. Hold the phone at eye level, look straight at it and try again.',
  NIN_NOT_FOUND: 'We couldn’t find that number. Check all 11 digits and try again.',
  NAME_MISMATCH: 'We couldn’t confirm these details. A person at Cleer will review it; reply AGENT in WhatsApp if you need help.',
  UNDERAGE: 'You need to be 18 or older to use Cleer.',
  FACE_CHECK_UNAVAILABLE: 'The face check isn’t available right now. Nothing was counted against you. Try again in a few minutes.',
};

export async function waIdAction(token: string, action: string, payload: Row, d: IdPageDeps): Promise<IdView> {
  const tokenKey = createHash('sha256').update(String(token)).digest('hex').slice(0, 32);
  if (!(await d.limit('waIdPage', tokenKey, 20, 600))) fail('TOO_MANY', 'Too many tries. Please wait a few minutes.');
  const t = await d.store.pinToken(String(token ?? ''));
  if (!t || t.action !== 'identity') fail('EXPIRED', EXPIRED);
  const chat = /^[1-9]\d{9,14}$/.test(d.chatNumber ?? '') ? { chatLink: `https://wa.me/${d.chatNumber}` } : {};
  const limits = { dailyLimit: RULES.limits.NIN, nextLimit: RULES.limits.BOTH };
  const verified = async (): Promise<IdView | null> => {
    const name = await d.verifiedName(t!.userId);
    return name ? { action: 'identity', step: 'done', firstName: name.first, lastName: name.last, ...limits, ...chat } : null;
  };

  if (action === 'idView') return (await verified()) ?? { action: 'identity', step: 'enter', ...chat };
  if (action !== 'idVerify') fail('NOT_ALLOWED', 'Not available.');

  const already = await verified();
  if (already) return already;
  const idType = payload?.idType === 'BVN' ? 'BVN' as const : 'NIN' as const;
  const number = String(payload?.number ?? '').replace(/\s/g, '');
  if (!/^\d{11}$/.test(number)) fail('INVALID_NUMBER', `Your ${idType} is 11 digits. Check it and try again.`);
  if (payload?.consent !== true) fail('CONSENT_NEEDED', `Tick the box to let Cleer check your ${idType}.`);
  const raw = typeof payload?.selfie === 'string' ? payload.selfie.replace(/^data:image\/jpeg;base64,/, '') : '';
  if (!raw || raw.length > Math.ceil(ID_SELFIE_MAX_BYTES / 3) * 4 + 8 || !/^[A-Za-z0-9+/]+={0,2}$/.test(raw)) fail('SELFIE_NEEDED', 'Take your selfie again.');
  const jpeg = Buffer.from(raw, 'base64');
  if (!JPEG(jpeg) || jpeg.length > ID_SELFIE_MAX_BYTES) fail('SELFIE_NEEDED', 'Take your selfie again.');
  // Checks cost money and count against the account's own daily attempts: a few per link, per account and per number.
  if (!(await d.limit('waIdVerify', t!.userId, 6, 86400)) || !(await d.limit('waIdVerifyNumber', t!.number, 6, 86400))) {
    fail('TOO_MANY', 'You’ve reached today’s limit for ID checks. Try again tomorrow, or reply AGENT in WhatsApp.');
  }

  const selfieKey = await d.saveSelfie(t!.userId, jpeg);
  const result = await d.verify(t!.userId, { nin: number, idType, selfieKey });
  if (result?.status === 'VERIFIED') {
    await d.store.usePinToken(token, t!.userId);
    const first = String(result.legalFirstName ?? '').trim(), last = String(result.legalLastName ?? '').trim();
    await d.done(t!.number, t!.userId, first).catch(() => undefined);
    return { action: 'identity', step: 'done', firstName: first, lastName: last, ...limits, ...chat };
  }
  // A person at Cleer has to look (a possible duplicate, or details that need a second pair of eyes): no more tries here.
  if (result?.status === 'MANUAL_REVIEW' || result?.failureReason === 'POSSIBLE_DUPLICATE') {
    await d.store.usePinToken(token, t!.userId);
    return { action: 'identity', step: 'review', ...chat };
  }
  await d.store.pinTokenTry(token);
  const reason = String(result?.failureReason ?? result?.status ?? '');
  return { action: 'identity', step: 'enter', ...chat,
    problem: PROBLEMS[reason] ?? 'We couldn’t verify you this time. Check the number, retake the selfie in good light and try again.',
    attemptsLeft: typeof result?.attemptsLeft === 'number' ? result.attemptsLeft : undefined };
}
