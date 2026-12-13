import { isThrowawayEmail } from '../contact-claims';
import type { WhatsAppInteractive } from '../termii-whatsapp';
import { RULES } from '../rules';

/**
 * Creating a Cleer account inside WhatsApp, one question at a time. The phone number is never asked: it is the
 * WhatsApp number writing to us, and Cognito still proves it with a texted code (shared/wa-signup.ts).
 * Passwords and PINs are never asked in chat; a PIN is set on a Cleer page the first time money moves.
 */
export type SignupDraft = { firstName?: string; lastName?: string; email?: string; username?: string; tries?: number; sent?: number };
export interface SignupDeps {
  /** True when this number is already on a Cleer account. */
  taken(phone: string): Promise<boolean>;
  start(input: { phone: string; firstName: string; lastName: string; email?: string }): Promise<string>;
  resend(username: string, phone: string): Promise<void>;
  finish(username: string, phone: string, code: string): Promise<string>;
  discard(username: string, phone: string): Promise<void>;
  webBase: string; phone: string;
}
export type SignupReply = { text: string; interactive?: WhatsAppInteractive; image?: string };
export type SignupResult = { replies: SignupReply[]; next: { step: string; draft: SignupDraft } | null;
  /** The account is ready (connect this number to it). */ userId?: string;
  /** The customer has (or says they have) an account: send the connect link. */ connect?: boolean };

const HEADER = RULES.whatsapp.brand;
const FOOTER = RULES.whatsapp.footer;
const CANCEL = { id: 'wa_s_cancel', title: 'Cancel' };
const BACK_HINT = '_Reply BACK to change your last answer, or CANCEL to stop._';
const STEPS: Record<string, number> = { s_first: 1, s_last: 2, s_email: 3, s_review: 4, s_code: 5 };
const stepOf = (step: string) => STEPS[step] ? `_Step ${STEPS[step]} of 5_\n` : '';
const NAME = /^[\p{L}][\p{L}' .-]{0,39}$/u;
const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,190}\.[a-z]{2,24}$/i;
const masked = (n: string) => `${n.slice(0, n.startsWith('+234') ? 7 : 5)} ••• ${n.slice(-2)}`;
const tidy = (s: string) => s.trim().replace(/\s+/g, ' ').replace(/(^|[\s'-])(\p{Ll})/gu, (_, a, b) => a + b.toUpperCase());
const MAX_TRIES = 5, MAX_SENDS = 3;

const buttons = (body: string, options: { id: string; title: string }[], header?: string): SignupReply =>
  ({ text: body, interactive: { kind: 'buttons', header, body, footer: FOOTER, options } });
const ask = (step: string, draft: SignupDraft, reply: SignupReply): SignupResult => ({ replies: [reply], next: { step, draft } });

/** The in-chat sign-up start ("What is Cleer?" and BACK land here; JOIN goes straight to the first question). */
export function signupWelcome(): SignupResult {
  // A button message: the Cleer header sits inside it. No separate picture, which could arrive after the buttons.
  return ask('s_intro', {}, buttons([`*Welcome to ${HEADER}*`,
    'Buy and sell with anyone, safely. Cleer holds the payment until the buyer confirms delivery.', '',
    'Create your free account right here in WhatsApp. It takes about a minute.'].join('\n'),
  [{ id: 'wa_s_new', title: 'Create my account' }, { id: 'wa_s_have', title: 'I have an account' }, { id: 'wa_s_what', title: 'What is Cleer?' }], HEADER));
}

function prompt(step: string, d: SignupDraft, deps: SignupDeps): SignupResult {
  const n = stepOf(step);
  switch (step) {
    case 's_first': return ask(step, d, { text: `${n}*What’s your first name?*\n\n${BACK_HINT}` });
    case 's_last': return ask(step, d, { text: `${n}*And your last name?*\nUse the name on your bank account or ID, so payments to you aren’t held for a name check.\n\n${BACK_HINT}` });
    case 's_email': return ask(step, d, buttons(`${n}*Your email address?*\nWe send receipts and statements there. You can skip this and add it later.`, [{ id: 'wa_s_skip', title: 'Skip' }, CANCEL]));
    case 's_review': return ask(step, d, buttons([`${n}*Check your details*`, '',
      `Name: ${d.firstName} ${d.lastName}`, `Phone: ${masked(deps.phone)} (this WhatsApp number)`, `Email: ${d.email ?? 'not added'}`, '',
      'By creating an account you agree to Cleer’s Terms and Privacy Policy:', new URL('/policy/tos', deps.webBase).href].join('\n'),
    [{ id: 'wa_s_create', title: 'Create account' }, { id: 'wa_s_restart', title: 'Change details' }, CANCEL], HEADER));
    default: return signupWelcome();
  }
}
const ORDER = ['s_intro', 's_first', 's_last', 's_email', 's_review', 's_code'];

/** One answer in the sign-up conversation. */
export async function signupStep(step: string, draft: SignupDraft, text: string, choice: string | undefined, deps: SignupDeps): Promise<SignupResult> {
  const t = text.trim();
  const cancel = choice === 'wa_s_cancel' || /^cancel[.! ]*$/i.test(t);
  if (cancel) {
    if (draft.username) await deps.discard(draft.username, deps.phone).catch(() => undefined);
    return { replies: [{ text: '*Cancelled*\nNo account was created. Send *hi* whenever you’re ready.' }], next: null };
  }
  if (/^back[.! ]*$/i.test(t) && step !== 's_code') {
    const i = ORDER.indexOf(step);
    return prompt(ORDER[Math.max(1, i - 1)], draft, deps);
  }
  switch (step) {
    case 's_intro':
      if (choice === 'wa_s_have') return { replies: [], next: null, connect: true };
      if (choice === 'wa_s_what') return ask('s_intro', draft, buttons(['*How Cleer works*',
        '1. Buyer and seller agree a deal on Cleer.', '2. The buyer pays into Cleer. The seller can see it’s paid.',
        '3. The seller delivers.', '4. The buyer confirms, and Cleer pays the seller.', '',
        'If something goes wrong, the money stays safe while we help sort it out.'].join('\n'),
      [{ id: 'wa_s_new', title: 'Create my account' }, { id: 'wa_s_have', title: 'I have an account' }], HEADER));
      if (choice === 'wa_s_new') {
        if (await deps.taken(deps.phone)) return { replies: [{ text: '*You already have a Cleer account*\nThis number is already on a Cleer account. Connect it instead:' }], next: null, connect: true };
        return prompt('s_first', {}, deps);
      }
      return signupWelcome();
    case 's_first': case 's_last': {
      if (!NAME.test(t)) return ask(step, draft, { text: 'Please type just your name, using letters only.' });
      const next = { ...draft, [step === 's_first' ? 'firstName' : 'lastName']: tidy(t) };
      return prompt(step === 's_first' ? 's_last' : 's_email', next, deps);
    }
    case 's_email': {
      if (choice === 'wa_s_skip' || /^skip[.! ]*$/i.test(t)) return prompt('s_review', { ...draft, email: undefined }, deps);
      const email = t.toLowerCase();
      if (!EMAIL.test(email)) return ask(step, draft, { text: 'That doesn’t look like an email address. Try again, or reply *SKIP*.' });
      if (isThrowawayEmail(email)) return ask(step, draft, { text: 'Please use an email address you keep, not a temporary one. Or reply *SKIP*.' });
      return prompt('s_review', { ...draft, email }, deps);
    }
    case 's_review': {
      if (choice === 'wa_s_restart') return prompt('s_first', {}, deps);
      if (choice !== 'wa_s_create') return prompt('s_review', draft, deps);
      if (await deps.taken(deps.phone)) return { replies: [{ text: '*You already have a Cleer account*\nThis number is already on a Cleer account. Connect it instead:' }], next: null, connect: true };
      if (draft.username) await deps.discard(draft.username, deps.phone).catch(() => undefined);
      const username = await deps.start({ phone: deps.phone, firstName: draft.firstName!, lastName: draft.lastName!, email: draft.email });
      return ask('s_code', { ...draft, username, tries: 0, sent: 1 }, codeAsk(deps.phone));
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
        return { replies: [], next: null, userId };
      } catch (e: any) {
        const reason = String(e?.message ?? '');
        const tries = (draft.tries ?? 0) + 1;
        if (reason === 'SIGNUP_CODE_WRONG' && tries < MAX_TRIES) return ask(step, { ...draft, tries }, { text: `That code isn’t right. Please check the text message and try again (${MAX_TRIES - tries} ${MAX_TRIES - tries === 1 ? 'try' : 'tries'} left).` });
        if (reason === 'SIGNUP_CODE_EXPIRED') return ask(step, draft, buttons('That code has expired. Tap below for a new one.', [{ id: 'wa_s_resend', title: 'Send a new code' }, CANCEL]));
        if (reason === 'SIGNUP_PHONE_IN_USE') return { replies: [{ text: '*You already have a Cleer account*\nThis number is already on a Cleer account. Connect it instead:' }], next: null, connect: true };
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
  return buttons([`${stepOf('s_code')}*Confirm your number*`,
    `We’ve ${again ? 'sent a new' : 'texted a'} 6-digit code to ${masked(phone)}. Type it here to finish.`, '',
    '_This proves the number is yours. We’ll never ask for your PIN or password in chat._'].join('\n'),
  [{ id: 'wa_s_resend', title: 'Send a new code' }, CANCEL]);
}
