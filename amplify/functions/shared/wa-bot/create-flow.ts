import { randomBytes } from 'node:crypto';
import { feeShares } from '../level-perks';
import type { WhatsAppInteractive } from '../termii-whatsapp';
import { naira } from './deals';
import { RULES } from '../rules';
import type { CardSpec } from '../wa-card';

/**
 * Starting a deal in WhatsApp, one question at a time. Nothing here decides what a valid deal is: the finished answers
 * go to the app's own createAgreement (client-write), which applies every rule exactly as for the app.
 *   seller ("I'm selling"): the money goes to one of the seller's saved payout accounts; the buyer is invited by phone.
 *   buyer  ("I'm buying"):  the seller's bank account is named and checked by name, like the app's "pay to a bank account".
 */
export type Draft = {
  role?: 'seller' | 'buyer'; description?: string; category?: 'physical_goods' | 'service_work'; amount?: number;
  feeBearer?: 'SENDER' | 'SPLIT' | 'RECIPIENT'; phone?: string; days?: number;
  payout?: { accountNumber: string; bankCode: string; bankName: string; accountName: string };
  banks?: { code: string; name: string }[]; bank?: { code: string; name: string };
  /** From a voice note (voice-deal.ts): the day it is ready, said by the seller, used instead of [days]. */
  readyDate?: string; customerName?: string;
  /** A text-assisted draft has its own confirmation ID and linked owner. */
  textDraftId?: string; textDraftOwner?: string;
};
export type Payout = { accountNumber: string; bankCode: string; bankName: string; accountName: string };
export interface CreateDeps {
  payouts(userId: string): Promise<Payout[]>;
  banks(): Promise<{ code: string; name: string }[]>;
  lookup(userId: string, accountNumber: string, bankCode: string): Promise<{ ownAccount?: boolean; accountName?: string; alert?: string }>;
  create(userId: string, request: Record<string, any>): Promise<{ id: string; shortCode: string; status: string }>;
  webBase: string; ownNumber: string; now(): number;
}
export type Step = { step: string; draft: Draft; options?: string[] };
export type Reply = { text: string; interactive?: WhatsAppInteractive; image?: string | CardSpec };
type Result = { replies: Reply[]; next: Step | null; created?: { id: string; shortCode: string; amount?: number; phone?: string; customerName?: string; role?: 'seller' | 'buyer' } };

const CANCEL = { id: 'wa_c_cancel', title: 'Cancel' };
const BACK_HINT = '_Reply BACK to change your last answer, or CANCEL to stop._';
/** "Step 3 of 7", so people can see how close they are to finishing. Sellers answer 7 questions, buyers 8. */
const STEPS: Record<string, number> = { c_desc: 1, c_cat: 2, c_amount: 3, c_fee: 4, c_phone: 5, c_days: 6, c_payout: 7, c_bank: 7, c_acct: 8 };
const stepOf = (step: string, d: Draft) => STEPS[step] ? `_Step ${STEPS[step]} of ${d.role === 'buyer' ? 8 : 7}_\n` : '';
const masked = (n: string) => `${n.slice(0, 7)} ••• ${n.slice(-4)}`;

/** "450k", "₦450,000", "1.2m", "450 000" → naira. */
export function parseAmount(text: string): number | null {
  const m = /^₦?\s*(?:ngn|n)?\s*([\d][\d,. ]*)\s*(k|m|thousand|million)?\s*(?:naira)?$/i.exec(text.trim());
  if (!m) return null;
  const unit: Record<string, number> = { k: 1e3, thousand: 1e3, m: 1e6, million: 1e6 };
  const value = Number(m[1].replace(/[, ]/g, '')) * (m[2] ? unit[m[2].toLowerCase()] : 1);
  return Number.isFinite(value) && value >= RULES.minDealAmount && value <= 1e9 ? Math.round(value * 100) / 100 : null;
}

/** Nigerian numbers as typed (0803…, 234803…, +234 803…) or any +country number → E.164. */
export function parsePhone(text: string): string | null {
  const t = text.replace(/[\s()-]/g, '');
  if (/^0[789][01]\d{8}$/.test(t)) return `+234${t.slice(1)}`;
  if (/^234[789][01]\d{8}$/.test(t)) return `+${t}`;
  if (/^\+[1-9]\d{9,14}$/.test(t)) return t;
  return null;
}

const lagosDate = (ms: number) => new Date(ms + 3600_000).toISOString().slice(0, 10);
const prettyDate = (iso: string) => new Date(`${iso}T12:00:00Z`).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' });

function ask(step: string, draft: Draft, reply: Reply, options?: string[]): Result {
  return { replies: [reply], next: { step, draft, options } };
}
const buttons = (body: string, options: { id: string; title: string }[], footer?: string): Reply => {
  const interactive: WhatsAppInteractive = options.length <= 3 ? { kind: 'buttons', body, footer, options }
    : { kind: 'list', body, button: 'Choose', footer, sections: [{ title: 'Options', options }] };
  return { text: body, interactive };
};

export function startCreate(): Result {
  return ask('c_role', {}, buttons('*Start a new deal*\nCleer holds the payment until the buyer confirms delivery, so both sides are protected.\n\nAre you selling or buying?',
    [{ id: 'wa_c_role:seller', title: 'I’m selling' }, { id: 'wa_c_role:buyer', title: 'I’m buying' }, CANCEL]));
}

const ORDER = ['c_role', 'c_desc', 'c_cat', 'c_amount', 'c_fee', 'c_phone', 'c_days', 'c_payout', 'c_bank', 'c_bank_pick', 'c_acct', 'c_name_ok', 'c_confirm'];

/** The question for a step, so BACK can re-ask it. */
export function prompt(step: string, d: Draft, deps: CreateDeps, payouts?: Payout[]): Result {
  const other = d.role === 'seller' ? 'buyer' : 'seller';
  const n = stepOf(step, d);
  switch (step) {
    case 'c_role': return startCreate();
    case 'c_desc': return ask(step, d, { text: `${n}*What is the deal for?*\nDescribe the item or work, for example “iPhone 13, 128GB, black”.\n\n${BACK_HINT}` });
    case 'c_cat': return ask(step, d, buttons(`${n}*Is it goods or a service?*`, [{ id: 'wa_c_cat:physical_goods', title: 'Goods' }, { id: 'wa_c_cat:service_work', title: 'Service / work' }, CANCEL]));
    case 'c_amount': return ask(step, d, { text: `${n}*How much is it?*\nType the price in naira, for example *450000* or *450k*.\n\n${BACK_HINT}` });
    case 'c_fee': {
      const fee = feeShares(d.amount ?? 0, 'SENDER').buyer;
      return ask(step, d, buttons(`${n}*Who pays the Cleer fee?*\nThe fee on ${naira(d.amount)} is *${naira(fee)}*.`,
        [{ id: 'wa_c_fee:SENDER', title: 'Buyer pays' }, { id: 'wa_c_fee:SPLIT', title: 'Split 50/50' }, { id: 'wa_c_fee:RECIPIENT', title: 'Seller pays' }]));
    }
    case 'c_phone': return ask(step, d, { text: `${n}*What is the ${other}’s phone number?*\nWe’ll send them the deal. For example 0803 123 4567.\n\n${BACK_HINT}` });
    case 'c_days': return ask(step, d, buttons(`${n}${d.category === 'service_work' ? '*When should the work be finished?*' : '*When should it be delivered?*'}`,
      [{ id: 'wa_c_days:3', title: 'Within 3 days' }, { id: 'wa_c_days:7', title: 'Within 1 week' }, { id: 'wa_c_days:14', title: 'Within 2 weeks' }, { id: 'wa_c_days:30', title: 'Within 1 month' }]));
    case 'c_payout': {
      const list = payouts ?? [];
      if (!list.length) {
        return { replies: [{ text: `*Add your bank account first*\nTo get paid, save your bank account in Cleer (we check it’s in your name), then send *hi* here to continue.\n\n*Add bank account:*\n${new URL('/profile', deps.webBase).href}` }], next: null };
      }
      return ask(step, d, { text: 'Which account should the money be paid into?', interactive: { kind: 'list', body: `${n}*Where should we pay you?*\nChoose the account for this deal.`, button: 'Choose account',
        sections: [{ title: 'Your accounts', options: list.slice(0, 9).map((p, i) => ({ id: `wa_c_payout:${i}`, title: `${p.bankName}`.slice(0, 24), description: `•••• ${p.accountNumber.slice(-4)} · ${p.accountName}`.slice(0, 72) })) }] } });
    }
    case 'c_bank': return ask(step, d, { text: `${n}*Which bank is the seller’s account with?*\nType the bank name, for example GTBank, Opay or Access.\n\n${BACK_HINT}` });
    case 'c_acct': return ask(step, d, { text: `${n}*What is the seller’s 10-digit ${d.bank?.name ?? ''} account number?*\nWe’ll check the name on the account.\n\n${BACK_HINT}` });
    default: return startCreate();
  }
}

function summary(d: Draft, deps: CreateDeps): Reply {
  const shares = feeShares(d.amount ?? 0, d.feeBearer);
  const date = d.readyDate ?? lagosDate(deps.now() + (d.days ?? 7) * 86400_000);
  const who = d.role === 'seller' ? 'Buyer' : 'Seller';
  const body = [
    '*Review your deal*', '',
    `${d.role === 'seller' ? 'Selling' : 'Buying'}: ${d.description} (${d.category === 'service_work' ? 'Service' : 'Goods'})`,
    `Price: ${naira(d.amount)}`,
    `Cleer fee: ${naira(shares.buyer + shares.seller)} (${d.feeBearer === 'SPLIT' ? 'split 50/50' : d.feeBearer === 'RECIPIENT' ? 'seller pays' : 'buyer pays'})`,
    `Buyer pays: *${naira((d.amount ?? 0) + shares.buyer)}*`,
    `Seller receives: *${naira((d.amount ?? 0) - shares.seller)}*`,
    `${who}’s phone: ${masked(d.phone ?? '')}`,
    `${d.category === 'service_work' ? 'Finish' : 'Deliver'} by: ${prettyDate(date)}`,
    `Paid into: ${d.payout?.bankName} •••• ${d.payout?.accountNumber.slice(-4)} (${d.payout?.accountName})`,
    '', 'Tap *Create deal* to send it.',
  ].join('\n');
  // Create deal / Cancel, as in the design. BACK still changes an answer; an old "Start again" button keeps working.
  return buttons(body, [{ id: d.textDraftId ? `wa_c_create:${d.textDraftId}` : 'wa_c_create', title: 'Create deal' }, CANCEL]);
}

/** The answer to the current question. `choice` is a tapped option id (or the option a typed number picked). */
export async function createStep(state: Step, text: string, choice: string | undefined, userId: string, deps: CreateDeps): Promise<Result> {
  const d: Draft = { ...state.draft };
  const t = text.trim();
  const [kind, arg] = (choice ?? '').split(':');
  if (kind === 'wa_c_cancel' || /^cancel$/i.test(t)) return { replies: [{ text: '*Cancelled*\nNothing was created. Send *menu* any time to start again.' }], next: null };
  if (kind === 'wa_c_restart') return startCreate();
  if (/^back$/i.test(t)) {
    const i = ORDER.indexOf(state.step);
    let prev = ORDER[Math.max(0, i - 1)];
    if (prev === 'c_bank_pick') prev = 'c_bank';
    if (prev === 'c_name_ok') prev = 'c_acct';
    if (state.step === 'c_confirm') prev = d.role === 'seller' ? 'c_payout' : 'c_acct';
    if (prev === 'c_payout' && d.role === 'buyer') prev = 'c_days';
    if ((prev === 'c_bank' || prev === 'c_acct') && d.role === 'seller') prev = 'c_payout';
    return prompt(prev, d, deps, prev === 'c_payout' ? await deps.payouts(userId) : undefined);
  }
  const again = (msg: string) => { const r = prompt(state.step, d, deps); r.replies.unshift({ text: msg }); return r; };

  switch (state.step) {
    case 'c_role':
      if (kind !== 'wa_c_role' || !['seller', 'buyer'].includes(arg)) return prompt('c_role', d, deps);
      d.role = arg as 'seller' | 'buyer';
      return prompt('c_desc', d, deps);
    case 'c_desc':
      if (t.length < 3 || t.length > 500) return again('Please describe it in 3 to 500 characters.');
      if (d.textDraftId && d.description && d.description !== t) delete d.amount;
      d.description = t;
      return prompt('c_cat', d, deps);
    case 'c_cat':
      if (kind !== 'wa_c_cat' || !['physical_goods', 'service_work'].includes(arg)) return prompt('c_cat', d, deps);
      d.category = arg as Draft['category'];
      return prompt(d.textDraftId && d.amount != null ? 'c_fee' : 'c_amount', d, deps);
    case 'c_amount': {
      const amount = parseAmount(t);
      if (amount == null) return again(`Please send the price as a number, at least ₦${RULES.minDealAmount.toLocaleString('en-NG')} (e.g. 450000 or 450k).`);
      d.amount = amount;
      return prompt('c_fee', d, deps);
    }
    case 'c_fee':
      if (kind !== 'wa_c_fee' || !['SENDER', 'SPLIT', 'RECIPIENT'].includes(arg)) return prompt('c_fee', d, deps);
      d.feeBearer = arg as Draft['feeBearer'];
      return prompt(d.textDraftId && d.phone && d.phone !== deps.ownNumber ? 'c_days' : 'c_phone', d, deps);
    case 'c_phone': {
      const phone = parsePhone(t);
      if (!phone) return again('That doesn’t look like a phone number. Send it like 0803 123 4567 or +234 803 123 4567.');
      if (phone === deps.ownNumber) return again('That’s your own number. Please send the other person’s number.');
      d.phone = phone;
      return prompt('c_days', d, deps);
    }
    case 'c_days': {
      const days = Number(arg);
      if (kind !== 'wa_c_days' || ![3, 7, 14, 30].includes(days)) return prompt('c_days', d, deps);
      d.days = days;
      if (d.role === 'seller') return prompt('c_payout', d, deps, await deps.payouts(userId));
      return prompt('c_bank', d, deps);
    }
    case 'c_payout': {
      const list = await deps.payouts(userId);
      const chosen = kind === 'wa_c_payout' ? list[Number(arg)] : undefined;
      if (!chosen) return prompt('c_payout', d, deps, list);
      d.payout = { accountNumber: chosen.accountNumber, bankCode: chosen.bankCode, bankName: chosen.bankName, accountName: chosen.accountName };
      if (d.textDraftId) d.textDraftId = randomBytes(12).toString('hex'); // every revised review gets a fresh confirmation
      return { replies: [summary(d, deps)], next: { step: 'c_confirm', draft: d } };
    }
    case 'c_bank': {
      const words = t.toLowerCase().replace(/\b(bank|plc|limited|ltd|nigeria)\b/g, '').trim();
      if (words.length < 2) return again('Please type at least part of the bank name.');
      const matches = (await deps.banks()).filter(b => b.name.toLowerCase().includes(words)).slice(0, 10);
      if (!matches.length) return again(`I couldn’t find a bank called “${t.slice(0, 40)}”. Try another spelling (e.g. GTBank → Guaranty).`);
      const norm = (x: string) => x.toLowerCase().replace(/\b(bank|plc|limited|ltd|nigeria)\b/g, '').replace(/[^a-z0-9]/g, '');
      const exact = matches.filter(b => norm(b.name) === norm(words));
      if (matches.length === 1 || exact.length === 1) {
        const b = exact.length === 1 ? exact[0] : matches[0];
        d.bank = { code: b.code, name: b.name }; delete d.banks;
        return prompt('c_acct', d, deps);
      }
      d.banks = matches.map(b => ({ code: b.code, name: b.name }));
      return { replies: [{ text: 'Which bank?', interactive: { kind: 'list', body: '*Which bank is it?*\nChoose from the list.', button: 'Choose bank',
        sections: [{ title: 'Banks', options: d.banks.map((b, i) => ({ id: `wa_c_bank:${i}`, title: b.name.slice(0, 24), description: b.name.length > 24 ? b.name.slice(0, 72) : undefined })) }] } }],
        next: { step: 'c_bank_pick', draft: d } };
    }
    case 'c_bank_pick': {
      const bank = kind === 'wa_c_bank' ? d.banks?.[Number(arg)] : undefined;
      if (!bank) return prompt('c_bank', d, deps);
      d.bank = bank; delete d.banks;
      return prompt('c_acct', d, deps);
    }
    case 'c_acct': {
      const account = t.replace(/\D/g, '');
      if (account.length !== 10) return again('Account numbers have 10 digits. Please check and send it again.');
      let found: Awaited<ReturnType<CreateDeps['lookup']>>;
      try { found = await deps.lookup(userId, account, d.bank!.code); }
      catch (e: any) {
        const [, message] = String(e?.message ?? '').split('|');
        return again(message && message.length < 160 ? message : 'We couldn’t check that account right now. Please check the number and try again.');
      }
      if (found.ownAccount) return again('That’s your own account. Please send the seller’s account.');
      if (!found.accountName) return again('We couldn’t find that account. Please check the bank and number.');
      d.payout = { accountNumber: account, bankCode: d.bank!.code, bankName: d.bank!.name, accountName: found.accountName };
      const warning = found.alert === 'LOW_TRUST' ? '\n\n⚠️ This account belongs to someone on Cleer with a low trust score. Only continue if you know them.'
        : found.alert === 'NEW_USER' ? '\n\nℹ️ This account belongs to someone new on Cleer with no completed deals yet.' : '';
      return { replies: [buttons(`*Account name: ${found.accountName}*\nIs this the seller?${warning}`,
        [{ id: 'wa_c_name:yes', title: 'Yes, that’s them' }, { id: 'wa_c_name:no', title: 'No' }, CANCEL])], next: { step: 'c_name_ok', draft: d } };
    }
    case 'c_name_ok':
      if (kind === 'wa_c_name' && arg === 'yes') return { replies: [summary(d, deps)], next: { step: 'c_confirm', draft: d } };
      if (kind === 'wa_c_name' && arg === 'no') { delete d.payout; return again('OK. Please send the correct account number, or reply BACK to choose another bank.'); }
      return { replies: [buttons(`Is *${d.payout?.accountName}* the seller?`, [{ id: 'wa_c_name:yes', title: 'Yes, that’s them' }, { id: 'wa_c_name:no', title: 'No' }, CANCEL])], next: state };
    case 'c_confirm': {
      if (kind !== 'wa_c_create' || (d.textDraftId && arg !== d.textDraftId) || (!d.textDraftId && arg)) return { replies: [summary(d, deps)], next: state };
      if (d.textDraftId && (d.textDraftOwner !== userId || d.role !== 'seller' || !d.description || !d.category || !d.amount || !d.feeBearer || !d.phone || d.phone === deps.ownNumber || !d.days || !d.payout)) {
        return { replies: [{ text: 'This draft is incomplete or no longer belongs to this account. Start a new deal from MENU.' }], next: null };
      }
      const request = {
        agreement: {
          initiatorRole: d.role === 'seller' ? 'RECIPIENT' : 'SENDER', amount: d.amount, disbursementType: 'ONE_TIME', category: d.category,
          description: d.description, expectedReleaseDate: d.readyDate ?? lagosDate(deps.now() + (d.days ?? 7) * 86400_000),
          recipientAccountNumber: d.payout!.accountNumber, recipientBankCode: d.payout!.bankCode,
          ...(d.role === 'buyer' ? { payoutLocked: true, expectedRecipientName: d.payout!.accountName } : {}),
        },
        options: { feeBearer: d.feeBearer, invitedPhone: d.phone },
        milestones: [],
      };
      let created: { id: string; shortCode: string; status: string };
      try { created = await deps.create(userId, request); }
      catch (e: any) {
        const [, message] = String(e?.message ?? '').split('|');
        if (d.textDraftId) return { replies: [{ text: 'We couldn’t confirm the deal was created. Check My deals before trying again, so you don’t create a duplicate. No payment is initiated here.' }], next: null };
        return { replies: [{ text: `The deal wasn’t created: ${message && message.length < 200 ? message : 'something went wrong.'}\nYou can try again in Cleer: ${new URL('/agreements/create_agreement/send', deps.webBase).href}` }], next: null };
      }
      const link = new URL(`/a/${created.shortCode}`, deps.webBase).href;
      // The card says "Share the deal link" until the assistant has sent the deal to the other person (then "We’ve sent it").
      return { created: { id: created.id, shortCode: created.shortCode, amount: d.amount, phone: d.phone, customerName: d.customerName, role: d.role }, next: null, replies: [{ image: { stage: 'shared', amount: d.amount }, text: d.role === 'seller'
        ? `*Deal ${created.shortCode} created*\nThe buyer (${masked(d.phone!)}) pays *${naira((d.amount ?? 0) + feeShares(d.amount ?? 0, d.feeBearer).buyer)}* into Cleer, and we hold it until they confirm delivery.\n\n*Deal link:*\n${link}\n\nDon’t hand over the item until we confirm the buyer has paid.`
        : `*Deal ${created.shortCode} created*\nThe seller (${masked(d.phone!)}) has 48 hours to accept it, using the account in the name *${d.payout!.accountName}*.\n\nWe’ll message you here when it’s time to pay.\n\n*Deal link:*\n${link}` }] };
    }
  }
  return startCreate();
}
