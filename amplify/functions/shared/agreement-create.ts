import { randomInt } from 'node:crypto';

type Row = Record<string, any>;

/** Options that may only be set on a draft (shared by setAgreementOptions and the single-step create). */
export function agreementOptionsPatch(p: Row) {
  const feeBearer = ['SENDER', 'SPLIT', 'RECIPIENT'].includes(p?.feeBearer) ? p.feeBearer : 'SENDER';
  const invitedPhone = typeof p?.invitedPhone === 'string' && /^\+\d{10,15}$/.test(p.invitedPhone) ? p.invitedPhone : undefined;
  return { isPerishable: p?.isPerishable === true, feeBearer, ...(invitedPhone ? { invitedPhone, linkLocked: true } : {}) };
}

const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
export const newShortCode = () => [0, 1, 2].map(() => Array.from({ length: 4 }, () => CODE_ALPHABET[randomInt(CODE_ALPHABET.length)]).join('')).join('-');

/**
 * Builds the draft for the single-step create from an explicit list of fields. The caller, participants, status and
 * timestamps are set here, never taken from the app. Returns a refusal code or the draft plus validated milestones.
 */
export function buildDraft(a: Row, rawMilestones: unknown, sub: string, nowMs: number):
  { refusal: string } | { draft: Row; milestones: Row[]; publishTo: string } {
  const role = a?.initiatorRole;
  if (role !== 'SENDER' && role !== 'RECIPIENT') return { refusal: 'INVALID_ROLE' };
  const senderId = role === 'SENDER' ? sub : (typeof a.senderId === 'string' && a.senderId ? a.senderId : null);
  const recipientId = role === 'RECIPIENT' ? sub : (typeof a.recipientId === 'string' && a.recipientId ? a.recipientId : null);
  if (senderId && recipientId && senderId === recipientId) return { refusal: 'SELF_AGREEMENT' };
  const amount = Number(a.amount);
  if (!Number.isFinite(amount) || amount <= 0 || amount > 1e9) return { refusal: 'INVALID_AMOUNT' };
  if ((a.currency ?? 'NGN') !== 'NGN') return { refusal: 'INVALID_CURRENCY' };
  if (!['ONE_TIME', 'MILESTONES'].includes(a.disbursementType)) return { refusal: 'INVALID_DISBURSEMENT' };
  if (typeof a.category !== 'string' || !a.category) return { refusal: 'INVALID_CATEGORY' };
  const description = typeof a.description === 'string' ? a.description.trim() : '';
  if (!description || description.length > 500) return { refusal: 'INVALID_DESCRIPTION' };
  const account = typeof a.recipientAccountNumber === 'string' ? a.recipientAccountNumber : null;
  const bank = typeof a.recipientBankCode === 'string' ? a.recipientBankCode : null;
  if (!account || !bank) return { refusal: 'PAYOUT_REQUIRED' };

  let milestones: Row[] = [];
  if (a.disbursementType === 'MILESTONES') {
    const list = Array.isArray(rawMilestones) ? rawMilestones : [];
    if (list.length < 1 || list.length > 20) return { refusal: 'INVALID_MILESTONES' };
    milestones = list.map((m: any, order) => ({ name: String(m?.name ?? '').trim().slice(0, 120), amount: Number(m?.amount), order, expectedReleaseDate: typeof m?.expectedReleaseDate === 'string' ? m.expectedReleaseDate.slice(0, 10) : '' }));
    if (milestones.some(m => !m.name || !Number.isFinite(m.amount) || m.amount <= 0 || !/^\d{4}-\d{2}-\d{2}$/.test(m.expectedReleaseDate))) return { refusal: 'INVALID_MILESTONES' };
    // Money integrity: the milestones are the whole agreement, no more and no less.
    if (Math.abs(milestones.reduce((s, m) => s + m.amount, 0) - amount) > 0.009) return { refusal: 'MILESTONES_MUST_EQUAL_AMOUNT' };
  }
  const draft: Row = {
    amount, currency: 'NGN', disbursementType: a.disbursementType, category: a.category, description,
    expectedReleaseDate: a.disbursementType === 'MILESTONES' ? null : (typeof a.expectedReleaseDate === 'string' ? a.expectedReleaseDate : null),
    initiatorRole: role, initiatorId: sub, senderId, recipientId, recipientAccountNumber: account, recipientBankCode: bank,
    participants: [senderId, recipientId].filter(Boolean), status: 'DRAFT', lastUpdatedBy: sub, createdAt: new Date(nowMs).toISOString(),
  };
  // Index keys (senderId, recipientId) must be absent rather than null, or DynamoDB refuses the write.
  for (const k of Object.keys(draft)) if (draft[k] === null || draft[k] === undefined) delete draft[k];
  return { draft, milestones, publishTo: role === 'RECIPIENT' ? 'AWAITING_FUNDING' : 'AWAITING_RECIPIENT' };
}
