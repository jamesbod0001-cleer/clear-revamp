import type { WhatsAppInteractive } from '../termii-whatsapp';
import { RULES } from '../rules';

/**
 * First contact and account creation inside WhatsApp (prototype v2, "Everything in WhatsApp", 19 Dec 2026):
 * "Hi" gets one welcome with three choices; choosing to sell or pay explains the ID check, confirms the number with a
 * texted code and opens the account. No name is asked: the legal name comes from the NIN or BVN check (CEO, 19 Dec
 * 2026), so the account starts with the same placeholder the app uses. The phone number is never asked: it is the
 * WhatsApp number writing to us, and Cognito still proves it with a texted code (shared/wa-signup.ts).
 * Passwords, PINs and ID numbers are never asked in chat.
 */
export type SignupDraft = { want?: 'sell' | 'pay'; firstName?: string; lastName?: string; email?: string; username?: string; tries?: number; sent?: number };
/** The name an account carries until the ID check supplies the legal one (the app's sign-up uses the same). */
export const PLACEHOLDER_NAME = { firstName: 'Pending', lastName: 'Verification' } as const;
export interface SignupDeps {
  /** True when this number is already on a Cleer account. */
  taken(phone: string): Promise<boolean>;
  start(input: { phone: string; firstName: string; lastName: string; email?: string }): Promise<string>;
  resend(username: string, phone: string): Promise<void>;
  finish(username: string, phone: string, code: string): Promise<string>;
  discard(username: string, phone: string): Promise<void>;
  webBase: string; phone: string;
}
export type SignupReply = { text: string; interactive?: WhatsAppInteractive; image?: string; /** A picture that leads a two-message reply. */ lead?: boolean };
export type SignupResult = { replies: SignupReply[]; next: { step: string; draft: SignupDraft } | null;
  /** The account is ready (connect this number to it). */ userId?: string;
  /** What the person came to do, so the next message can lead there. */ want?: 'sell' | 'pay';
  /** The customer has (or says they have) an account: send the connect link. */ connect?: boolean };

const HEADER = RULES.whatsapp.brand;
const FOOTER = RULES.whatsapp.footer;
const CANCEL = { id: 'wa_s_cancel', title: 'Cancel' };
const masked = (n: string) => `${n.slice(0, n.startsWith('+234') ? 7 : 5)} ••• ${n.slice(-2)}`;
const MAX_TRIES = 5, MAX_SENDS = 3;

const buttons = (body: string, options: { id: string; title: string }[], header?: string): SignupReply =>
  ({ text: body, interactive: { kind: 'buttons', header, body, footer: FOOTER, options } });
const ask = (step: string, draft: SignupDraft, reply: SignupReply): SignupResult => ({ replies: [reply], next: { step, draft } });

/** Kept for buttons already sitting in people's chats from before 19 Dec 2026 (Sell something / Pay a seller / My deals). */
const JOIN_OR_LOGIN = [{ id: 'wa_s_new', title: 'Join Cleer' }, { id: 'wa_s_have', title: 'Log in' }];

/**
 * First contact ("Hi Cleer"), as the CEO asked on 19 Dec 2026: first the Cleer logo with a welcome, then a second
 * message asking whether the person wants to join or log in. The picture goes first on purpose; the two are sent one
 * after the other, in order.
 */
export function signupWelcome(): SignupResult {
  return { replies: [
    { image: RULES.whatsapp.cards.welcome, lead: true, text: [`*Welcome to ${HEADER}* 👋`,
      'Pay and get paid safely. The buyer’s money is held until the item arrives, then the seller is paid.'].join('\n') },
    buttons('Are you new to Cleer, or do you already have an account?', JOIN_OR_LOGIN, HEADER),
  ], next: { step: 's_intro', draft: {} } };
}

/** Why the ID check, and the one thing asked before the account opens: confirm this number. */
function explain(d: SignupDraft, deps: SignupDeps): SignupResult {
  const to = d.want === 'sell' ? 'To sell' : d.want === 'pay' ? 'To pay a seller' : 'To use Cleer';
  return ask('s_review', d, buttons([`*${to}, I need to confirm who you are.*`,
    'Once only, about 2 minutes. Have your NIN ready. No NIN? Use your BVN.', '',
    `First I’ll text a 6-digit code to ${masked(deps.phone)}, to confirm this number is yours.`, '',
    'By continuing you agree to Cleer’s Terms and Privacy Policy:', new URL('/policy/tos', deps.webBase).href].join('\n'),
  [{ id: 'wa_s_create', title: 'Continue' }, CANCEL], HEADER));
}

/** One answer in the first-contact conversation. */
export async function signupStep(step: string, draft: SignupDraft, text: string, choice: string | undefined, deps: SignupDeps): Promise<SignupResult> {
  const t = text.trim();
  const cancel = choice === 'wa_s_cancel' || /^cancel[.! ]*$/i.test(t);
  if (cancel) {
    if (draft.username) await deps.discard(draft.username, deps.phone).catch(() => undefined);
    return { replies: [{ text: '*Cancelled*\nNo account was created. Send *hi* whenever you’re ready.' }], next: null };
  }
  if (/^back[.! ]*$/i.test(t) && step !== 's_code') return signupWelcome();
  const already = (): SignupResult => ({ replies: [{ text: '*You already have a Cleer account*\nThis number is already on a Cleer account. Connect it instead:' }], next: null, connect: true });
  switch (step) {
    case 's_intro': {
      if (choice === 'wa_s_have') return { replies: [], next: null, connect: true };
      if (choice === 'wa_s_what') return ask('s_intro', draft, buttons(['*How Cleer works*',
        '1. Buyer and seller agree a deal on Cleer.', '2. The buyer pays through Cleer. The seller can see it’s paid.',
        '3. The seller delivers.', '4. The buyer confirms, and the seller is paid.', '',
        'If something goes wrong, the money stays locked while we help sort it out.'].join('\n'), JOIN_OR_LOGIN, HEADER));
      // Join Cleer (and the JOIN word). The older Sell something / Pay a seller buttons lead the same way.
      const want = choice === 'wa_s_sell' || /^sell\b/i.test(t) ? 'sell' as const : choice === 'wa_s_pay' || /^pay\b/i.test(t) ? 'pay' as const : undefined;
      const join = choice === 'wa_s_new' || /^(join|new|1)\b/i.test(t);
      if (/^(log ?in|sign ?in|login)\b/i.test(t)) return { replies: [], next: null, connect: true };
      if (!want && !join) return signupWelcome();
      if (await deps.taken(deps.phone)) return already();
      return explain({ want }, deps);
    }
    case 's_review': {
      if (choice !== 'wa_s_create' && !/^(continue|yes|ok(ay)?)[.! ]*$/i.test(t)) return explain(draft, deps);
      if (await deps.taken(deps.phone)) return already();
      if (draft.username) await deps.discard(draft.username, deps.phone).catch(() => undefined);
      const username = await deps.start({ phone: deps.phone, ...PLACEHOLDER_NAME });
      return ask('s_code', { want: draft.want, username, tries: 0, sent: 1 }, codeAsk(deps.phone));
    }
    case 's_code': {
      if (choice === 'wa_s_resend' || /^resend[.! ]*$/i.test(t)) {
        if ((draft.sent ?? 1) >= MAX_SENDS) return ask(step, draft, { text: 'We’ve sent the most codes we can for now. Please use the latest one, or reply *CANCEL* and try again later.' });
        await deps.resend(draft.username!, deps.phone);
        return ask(step, { ...draft, sent: (draft.sent ?? 1) + 1 }, codeAsk(deps.phone, true));
      }
      const code = t.replace(/\s/g, '');
      if (!/^\d{6}$/.test(code)) return ask(step, draft, { text: 'Please type the 6-digit code from the text message.' });
      try {
        const userId = await deps.finish(draft.username!, deps.phone, code);
        return { replies: [], next: null, userId, want: draft.want };
      } catch (e: any) {
        const reason = String(e?.message ?? '');
        const tries = (draft.tries ?? 0) + 1;
        if (reason === 'SIGNUP_CODE_WRONG' && tries < MAX_TRIES) return ask(step, { ...draft, tries }, { text: `That code isn’t right. Please check the text message and try again (${MAX_TRIES - tries} ${MAX_TRIES - tries === 1 ? 'try' : 'tries'} left).` });
        if (reason === 'SIGNUP_CODE_EXPIRED') return ask(step, draft, buttons('That code has expired. Tap below for a new one.', [{ id: 'wa_s_resend', title: 'Send a new code' }, CANCEL]));
        if (reason === 'SIGNUP_PHONE_IN_USE') return already();
        if (reason === 'SIGNUP_CODE_WRONG') {
          await deps.discard(draft.username!, deps.phone).catch(() => undefined);
          return { replies: [{ text: '*Too many wrong codes*\nFor your safety we’ve stopped this sign-up. Send *hi* to start again later.' }], next: null };
        }
        throw e;
      }
    }
    default: return signupWelcome();
  }
}

function codeAsk(phone: string, again = false) {
  return buttons(['*Confirm your number*',
    `We’ve ${again ? 'sent a new' : 'texted a'} 6-digit code to ${masked(phone)}. Type it here to finish.`, '',
    '_This proves the number is yours. We’ll never ask for your PIN or password in chat._'].join('\n'),
  [{ id: 'wa_s_resend', title: 'Send a new code' }, CANCEL]);
}
