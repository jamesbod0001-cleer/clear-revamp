import { randomInt } from 'node:crypto';
import { RULES } from './rules';

type Row = Record<string, any>;

/** The number a link is locked to. A number that cannot be read is refused: dropping it would leave the link open to anyone. */
export function lockPhone(value: unknown): string | undefined {
  if (value === undefined || value === null || value === '') return undefined;
  const typed = typeof value === 'string' ? value.replace(/[\s().-]/g, '') : '';
  const phone = /^\+2340\d{10}$/.test(typed) ? `+234${typed.slice(5)}` : typed;
  if (!/^\+\d{10,15}$/.test(phone) || (phone.startsWith('+234') && !/^\+234[789]\d{9}$/.test(phone))) {
    const e = new Error('INVALID_INVITED_PHONE|That phone number doesn’t look right. Check it, or remove it to leave the link open.');
    e.name = 'INVALID_INVITED_PHONE';
    throw e;
  }
  return phone;
}

/** Options that may only be set on a draft (shared by setAgreementOptions and the single-step create). */
export function agreementOptionsPatch(p: Row) {
  const feeBearer = ['SENDER', 'SPLIT', 'RECIPIENT'].includes(p?.feeBearer) ? p.feeBearer : 'SENDER';
  const invitedPhone = lockPhone(p?.invitedPhone);
  const goodsDestination = ['deliveredInNigeria', 'familyOrFriendInNigeria', 'shippedAbroad'].includes(p?.goodsDestination) ? p.goodsDestination : undefined;
  const serviceLocation = ['remotely', 'onSiteInNigeria'].includes(p?.serviceLocation) ? p.serviceLocation : undefined;
  let trustedPersonDraft: string | undefined;
  if (p?.trustedPerson && typeof p.trustedPerson.name === 'string' && typeof p.trustedPerson.phone === 'string') {
    const phone = p.trustedPerson.phone;
    const name = p.trustedPerson.name.trim().slice(0, 120);
    const relationship = ['PARENT', 'SIBLING', 'FRIEND', 'OTHER'].includes(p.trustedPerson.relationship) ? p.trustedPerson.relationship : 'OTHER';
    if (name && /^\+\d{10,15}$/.test(phone)) trustedPersonDraft = JSON.stringify({ name, phone, relationship });
  }
  return {
    isPerishable: p?.isPerishable === true,
    feeBearer,
    ...(invitedPhone ? { invitedPhone, linkLocked: true } : {}),
    ...(goodsDestination ? { goodsDestination } : {}),
    ...(serviceLocation ? { serviceLocation } : {}),
    // A trusted person checks a delivery inside Nigeria; a parcel going abroad has its receiver instead.
    ...(trustedPersonDraft && goodsDestination !== 'shippedAbroad' ? { trustedPersonDraft } : {}),
  };
}

const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
export const newShortCode = () => [0, 1, 2].map(() => Array.from({ length: 4 }, () => CODE_ALPHABET[randomInt(CODE_ALPHABET.length)]).join('')).join('-');

/**
 * Builds the draft for the single-step create from an explicit list of fields. The caller, participants, status and
 * timestamps are set here, never taken from the app. Returns a refusal code or the draft plus validated milestones.
 */
/** Pay to a bank account: the seller has this long to accept, after which the buyer is refunded. */
export const BANK_DEAL_ACCEPT_MS = RULES.cancellation.bankDealAcceptMs;

/** Two spellings of one bank account name, ignoring case and spacing. */
export const sameAccountName = (a: unknown, b: unknown) => {
  const clean = (v: unknown) => String(v ?? '').trim().replace(/\s+/g, ' ').toUpperCase().slice(0, 120);
  return !!clean(a) && clean(a) === clean(b);
};

/**
 * Checked when a draft is published: the stages stored for it must be the whole deal, no more and no less, and only
 * people on the deal may be on a stage. A draft left behind by a create that failed part-way can have some of them
 * missing, so the stages are checked as stored, not as the app first sent them.
 */
export function stagesRefusal(a: Row, stages: Row[]): string | null {
  if (a.disbursementType !== 'MILESTONES') return stages.length ? 'INVALID_MILESTONES' : null;
  if (stages.length < 1 || stages.length > 20) return 'INVALID_MILESTONES';
  if (Math.abs(stages.reduce((s, m) => s + Number(m.amount), 0) - Number(a.amount)) > 0.009) return 'MILESTONES_MUST_EQUAL_AMOUNT';
  const onDeal: string[] = a.participants ?? [];
  if (stages.some(m => m.agreementId !== a.id || !Number.isFinite(Number(m.amount)) || Number(m.amount) <= 0 || (m.participants ?? []).some((p: string) => !onDeal.includes(p)))) return 'INVALID_MILESTONES';
  return null;
}

export function buildDraft(a: Row, rawMilestones: unknown, sub: string, nowMs: number):
  { refusal: string } | { draft: Row; milestones: Row[]; publishTo: string } {
  const role = a?.initiatorRole;
  if (role !== 'SENDER' && role !== 'RECIPIENT') return { refusal: 'INVALID_ROLE' };
  // The creator is the only person on a new deal. The other side joins by accepting (join-agreement or
  // acceptBuyerInvitation). An id sent by the app would put the deal in a stranger's account without their say, and
  // hand the creator that person's verified legal name (clientWrite agreementContext).
  const senderId = role === 'SENDER' ? sub : null;
  const recipientId = role === 'RECIPIENT' ? sub : null;
  const amount = Number(a.amount);
  if (!Number.isFinite(amount) || amount <= 0 || amount > 1e9) return { refusal: 'INVALID_AMOUNT' };
  // The smallest deal one person can start with another. Shop orders and payment links are created by the server
  // with their own floor and never pass through here.
  if (amount < RULES.minDealAmount) return { refusal: 'AMOUNT_BELOW_MINIMUM' };
  if ((a.currency ?? 'NGN') !== 'NGN') return { refusal: 'INVALID_CURRENCY' };
  if (!['ONE_TIME', 'MILESTONES'].includes(a.disbursementType)) return { refusal: 'INVALID_DISBURSEMENT' };
  if (typeof a.category !== 'string' || !a.category) return { refusal: 'INVALID_CATEGORY' };
  const description = typeof a.description === 'string' ? a.description.trim() : '';
  if (!description || description.length > 500) return { refusal: 'INVALID_DESCRIPTION' };
  const account = typeof a.recipientAccountNumber === 'string' ? a.recipientAccountNumber : null;
  const bank = typeof a.recipientBankCode === 'string' ? a.recipientBankCode : null;
  if (!account || !bank) return { refusal: 'PAYOUT_REQUIRED' };
  // Pay to a bank account: a buyer names the account, the name the lookup returned, and no recipient yet.
  const payoutLocked = a.payoutLocked === true;
  const expectedName = typeof a.expectedRecipientName === 'string' ? a.expectedRecipientName.trim().slice(0, 120) : '';
  if (payoutLocked && (role !== 'SENDER' || recipientId || expectedName.length < 3)) return { refusal: 'INVALID_BANK_DEAL' };

  // Dates are Lagos calendar days. A date that has already ended in Lagos (often "today" picked on a phone abroad)
  // would make every deadline overdue from the start: instant non-delivery refunds, or services auto-released unworked.
  const lagosToday = new Date(nowMs + 3_600_000).toISOString().slice(0, 10);
  const releaseDate = typeof a.expectedReleaseDate === 'string' ? a.expectedReleaseDate : null;
  if (releaseDate !== null && a.disbursementType !== 'MILESTONES') {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(releaseDate)) return { refusal: 'INVALID_DATE' };
    if (releaseDate < lagosToday) return { refusal: 'DATE_IN_PAST' };
  }
  let milestones: Row[] = [];
  if (a.disbursementType === 'MILESTONES') {
    const list = Array.isArray(rawMilestones) ? rawMilestones : [];
    if (list.length < 1 || list.length > 20) return { refusal: 'INVALID_MILESTONES' };
    milestones = list.map((m: any, order) => ({ name: String(m?.name ?? '').trim().slice(0, 120), amount: Number(m?.amount), order, expectedReleaseDate: typeof m?.expectedReleaseDate === 'string' ? m.expectedReleaseDate.slice(0, 10) : '' }));
    if (milestones.some(m => !m.name || !Number.isFinite(m.amount) || m.amount <= 0 || !/^\d{4}-\d{2}-\d{2}$/.test(m.expectedReleaseDate))) return { refusal: 'INVALID_MILESTONES' };
    if (milestones.some(m => m.expectedReleaseDate < lagosToday)) return { refusal: 'DATE_IN_PAST' };
    // Money integrity: the milestones are the whole agreement, no more and no less.
    if (Math.abs(milestones.reduce((s, m) => s + m.amount, 0) - amount) > 0.009) return { refusal: 'MILESTONES_MUST_EQUAL_AMOUNT' };
  }
  const draft: Row = {
    amount, currency: 'NGN', disbursementType: a.disbursementType, category: a.category, description,
    expectedReleaseDate: a.disbursementType === 'MILESTONES' ? null : (typeof a.expectedReleaseDate === 'string' ? a.expectedReleaseDate : null),
    initiatorRole: role, initiatorId: sub, senderId, recipientId, recipientAccountNumber: account, recipientBankCode: bank,
    participants: [senderId, recipientId].filter(Boolean), status: 'DRAFT', lastUpdatedBy: sub, createdAt: new Date(nowMs).toISOString(),
    ...(payoutLocked ? { payoutLocked: true, expectedRecipientName: expectedName } : {}),
    // A seller's payment request is open to pay straight away. Without a pay-by time it never expired, and a payment
    // months later would meet long-passed dates. The buyer gets the same time a seller gets to accept an offer.
    ...(role === 'RECIPIENT' ? { payBy: new Date(nowMs + RULES.cancellation.acceptMs).toISOString() } : {}),
  };
  // Index keys (senderId, recipientId) must be absent rather than null, or DynamoDB refuses the write.
  for (const k of Object.keys(draft)) if (draft[k] === null || draft[k] === undefined) delete draft[k];
  return { draft, milestones, publishTo: role === 'RECIPIENT' ? 'AWAITING_FUNDING' : 'AWAITING_RECIPIENT' };
}
