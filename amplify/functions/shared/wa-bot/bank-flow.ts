import type { WhatsAppInteractive } from '../termii-whatsapp';
import { RULES } from '../rules';

/**
 * Adding the bank account a seller is paid into, inside the chat (prototype v2, "Seller · add a bank account and PIN"):
 * one message with the account number and bank, the name on the account checked against the verified ID, one tap to
 * confirm. The account must be the person's own: the name rule is the app's own (client-write checkPayoutAccount), and
 * a stranger's name is never shown. The Cleer PIN is still set on the secure page the first time money moves.
 */
export type BankDraft = { accountNumber?: string; bankCode?: string; bankName?: string; accountName?: string };
export type BankReply = { text: string; interactive?: WhatsAppInteractive };
export type BankResult = { replies: BankReply[]; next: { step: string; draft: BankDraft } | null; /** The account was saved. */ saved?: boolean };
export interface BankDeps {
  banks(): Promise<{ code: string; name: string }[]>;
  /** The app's name rule. `name` is the name on the account, given only when it is the customer's own. */
  check(userId: string, accountNumber: string, bankCode: string): Promise<{ ok: boolean; name: string | null }>;
  save(userId: string, account: Required<BankDraft>): Promise<void>;
  /**
   * For a customer who already has a bank account on Cleer: a one-time link to the secure page where this one is
   * confirmed with the Cleer PIN (bank-page.ts). Null for a first account, which is saved straight away.
   */
  secure?(userId: string, account: Required<BankDraft>, number: string): Promise<string | null>;
}

const FOOTER = RULES.whatsapp.footer;
export const BANK_EXAMPLE = 'Example: 0123456789 GTBank';
/** What people call their bank, against the names the bank list carries. */
const ALIASES: Record<string, string> = { gtb: 'guaranty', gtbank: 'guaranty', gt: 'guaranty', uba: 'united bank for africa', fcmb: 'first city monument',
  firstbank: 'first bank', fbn: 'first bank', zenithbank: 'zenith', accessbank: 'access', stanbic: 'stanbic', stanbicibtc: 'stanbic', monie: 'moniepoint', moniepoint: 'moniepoint' };
const tidy = (x: string) => x.toLowerCase().replace(/\b(bank|plc|limited|ltd|nigeria|mfb|microfinance)\b/g, ' ').replace(/[^a-z0-9 ]/g, ' ').replace(/\s+/g, ' ').trim();

/** The banks a person's words could mean: an exact name first, then names that start with or contain the words. */
export function findBanks(words: string, banks: { code: string; name: string }[]) {
  const said = tidy(words);
  const q = tidy(ALIASES[said.replace(/ /g, '')] ?? said);
  if (q.length < 2) return [];
  const exact = banks.filter(b => tidy(b.name) === q);
  if (exact.length) return exact;
  const starts = banks.filter(b => tidy(b.name).startsWith(q));
  return (starts.length ? starts : banks.filter(b => tidy(b.name).includes(q))).slice(0, 5);
}

const ask = (step: string, draft: BankDraft, reply: BankReply): BankResult => ({ replies: [reply], next: { step, draft } });

/** "Where should I pay you?" */
export function bankStart(lead = '*Where should I pay you?*'): BankResult {
  return ask('b_ask', {}, { text: [lead, `Type your account number and bank. ${BANK_EXAMPLE}`, '', '_It must be an account in your own name. Reply CANCEL to stop._'].join('\n') });
}

export async function bankStep(step: string, draft: BankDraft, text: string, choice: string | undefined, userId: string, d: BankDeps, number = ''): Promise<BankResult> {
  const t = text.trim();
  if (choice === 'wa_b_cancel' || /^cancel[.! ]*$/i.test(t)) return { replies: [{ text: 'No bank account was added. Send *BANK* whenever you’re ready.' }], next: null };
  if (step === 'b_confirm' && choice === 'wa_b_yes' && draft.accountNumber && draft.bankCode && draft.bankName && draft.accountName) {
    const link = d.secure && number ? await d.secure(userId, draft as Required<BankDraft>, number) : null;
    if (link) {
      return { replies: [{ text: ['*One more step, to keep your money safe*', `You already have a bank account on Cleer, so confirm *${draft.bankName}* · ${draft.accountNumber} with your Cleer PIN on our secure page. The link works once, for 10 minutes:`,
        link, '', '_Never type your PIN in this chat. Cleer staff never ask for it._'].join('\n') }], next: null };
    }
    await d.save(userId, draft as Required<BankDraft>);
    return { replies: [{ text: '✅ *All set. You can sell now.*\nSend *MENU* at any time.' }], next: null, saved: true };
  }
  if (step === 'b_confirm' && (choice === 'wa_b_other' || !t)) return bankStart('*Use another account*');

  // One message: ten digits and the bank, in either order ("0123456789 GTBank", "GTBank 0123456789").
  const digits = /(?<!\d)(\d[\d ]{8,12}\d)(?!\d)/.exec(t)?.[1]?.replace(/ /g, '') ?? '';
  const words = t.replace(/\d[\d ]*/g, ' ').trim();
  if (!/^\d{10}$/.test(digits)) return ask('b_ask', {}, { text: `I need the 10-digit account number and the bank. ${BANK_EXAMPLE}` });
  if (!words) return ask('b_ask', {}, { text: `Which bank is ${digits} with? Send both together. ${BANK_EXAMPLE}` });
  const found = findBanks(words, await d.banks());
  if (!found.length) return ask('b_ask', {}, { text: `I couldn’t find a bank called “${words.slice(0, 40)}”. Try its full name. ${BANK_EXAMPLE}` });
  if (found.length > 1) return ask('b_ask', {}, { text: [`Which one did you mean?`, ...found.map(b => `• ${b.name}`), '', `Send the account number with the bank’s full name.`].join('\n') });
  const bank = found[0];
  const checked = await d.check(userId, digits, bank.code);
  if (!checked.ok || !checked.name) {
    return ask('b_ask', {}, { text: ['*That account isn’t in your verified name*', 'Payouts go only to a bank account in your own name, as on your ID.', '', `Send another account. ${BANK_EXAMPLE}`].join('\n') });
  }
  const next: BankDraft = { accountNumber: digits, bankCode: bank.code, bankName: bank.name, accountName: checked.name };
  const body = [`*${bank.name}* · ${digits}`, checked.name, '', 'The name matches your ID. Pay you here?'].join('\n');
  return ask('b_confirm', next, { text: body, interactive: { kind: 'buttons', body, footer: FOOTER,
    options: [{ id: 'wa_b_yes', title: 'Yes, pay me here' }, { id: 'wa_b_other', title: 'Use another account' }, { id: 'wa_b_cancel', title: 'Cancel' }] } });
}
