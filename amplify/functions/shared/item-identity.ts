import { fail, isBuyer, isParticipant, isSeller } from './auth.utils';

/**
 * A phone's IMEI or a car's VIN on a deal (data/models/item-identity.ts). The seller records it before the deal is
 * paid; once paid it is locked and only staff can change it. The buyer checks it at handover ("Matches" /
 * "Doesn't match"). No lookup or blacklist check is made: that needs a partner.
 * The app's own copy of the format rules is apps/cleer_user/lib/ui/agreements/item_identity/item_identity.dart.
 */

export type IdentityKind = 'IMEI' | 'VIN';

export const IMEI_ERROR = 'An IMEI is 15 digits. Dial *#06# on the phone to see it.';
export const VIN_ERROR = 'A VIN is 17 letters and numbers. It\u2019s on the dashboard by the windscreen and on the car papers.';

/** Before payment the seller may set, change or clear it. */
export const IDENTITY_EDITABLE_STATUSES = ['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING'];
/** Paid and not yet finished: the buyer can say whether the number matches. */
export const IDENTITY_ANSWER_STATUSES = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED', 'PROCESSING_RELEASE'];

/** The Luhn check every IMEI's last digit carries. */
export function luhnValid(digits: string): boolean {
  if (!/^\d+$/.test(digits)) return false;
  let sum = 0;
  for (let i = 0; i < digits.length; i++) {
    let d = Number(digits[digits.length - 1 - i]);
    if (i % 2 === 1) { d *= 2; if (d > 9) d -= 9; }
    sum += d;
  }
  return sum % 10 === 0;
}

/** 15 digits with a good check digit, spaces and dashes ignored. Null when it can't be an IMEI. */
export function cleanImei(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const s = raw.replace(/[\s-]/g, '');
  return /^\d{15}$/.test(s) && luhnValid(s) ? s : null;
}

/** 17 letters and digits, never I, O or Q, in capitals; spaces and dashes ignored. Null when it can't be a VIN. */
export function cleanVin(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const s = raw.replace(/[\s-]/g, '').toUpperCase();
  return /^[A-HJ-NPR-Z0-9]{17}$/.test(s) ? s : null;
}

export function cleanIdentity(kind: IdentityKind, raw: unknown): string | null {
  return kind === 'IMEI' ? cleanImei(raw) : cleanVin(raw);
}

/** What one side of the deal sees. Null identity: nothing was recorded. */
function view(a: any, row: any, sub: string) {
  const status = String(a.status ?? '');
  return {
    identity: row ? {
      kind: row.kind, value: row.value, value2: row.value2 ?? null, enteredAt: row.enteredAt,
      buyerCheck: row.buyerCheck ?? null, buyerCheckedAt: row.buyerCheckedAt ?? null,
    } : null,
    canEdit: isSeller(a, sub) && IDENTITY_EDITABLE_STATUSES.includes(status),
    canAnswer: !!row && isBuyer(a, sub) && IDENTITY_ANSWER_STATUSES.includes(status),
  };
}

async function loadDeal(client: any, sub: string, agreementId: unknown) {
  if (typeof agreementId !== 'string' || !agreementId) fail('INVALID_INPUT');
  const { data: a } = await client.models.Agreement.get({ id: agreementId });
  // Only the buyer and the seller of this deal: anyone else is told it doesn't exist.
  if (!a || !isParticipant(a, sub)) fail('NOT_FOUND');
  const got = await client.models.ItemIdentity.get({ id: agreementId });
  if (got.errors?.length) fail('LOOKUP_FAILED');
  return { a, row: got.data ?? null };
}

/** clientWrite itemIdentity {agreementId}: the recorded number, for the deal's buyer or seller. */
export async function readItemIdentity(client: any, sub: string, p: any) {
  const { a, row } = await loadDeal(client, sub, p?.agreementId);
  return view(a, row, sub);
}

/**
 * clientWrite setItemIdentity {agreementId, kind, value, value2?}: the seller records (or with an empty value, clears)
 * the number. Refused once the deal is paid, and for anyone but the seller.
 */
export async function setItemIdentity(client: any, sub: string, p: any, now: string) {
  const { a, row } = await loadDeal(client, sub, p?.agreementId);
  if (!isSeller(a, sub)) fail('ONLY_SELLER', 'Only the seller can add the IMEI or VIN.');
  if (!IDENTITY_EDITABLE_STATUSES.includes(String(a.status))) fail('IDENTITY_LOCKED', 'The deal is paid, so this can\u2019t be changed now. Contact Cleer Support if it is wrong.');
  const kind = p.kind;
  if (kind !== 'IMEI' && kind !== 'VIN') fail('INVALID_KIND');
  const raw = typeof p.value === 'string' ? p.value.trim() : '';
  if (!raw) {
    if (row) {
      const gone = await client.models.ItemIdentity.delete({ id: a.id });
      if (gone.errors?.length) fail('SAVE_FAILED', 'We couldn\u2019t save that. Try again.');
    }
    return view(a, null, sub);
  }
  const value = cleanIdentity(kind, raw);
  if (!value) fail('INVALID_IDENTITY', kind === 'IMEI' ? IMEI_ERROR : VIN_ERROR);
  let value2: string | null = null;
  if (kind === 'IMEI' && typeof p.value2 === 'string' && p.value2.trim()) {
    value2 = cleanImei(p.value2);
    if (!value2) fail('INVALID_IDENTITY', IMEI_ERROR);
    if (value2 === value) value2 = null;
  }
  const input = { id: a.id, kind, value, value2, enteredById: sub, enteredAt: now, buyerCheck: null, buyerCheckedAt: null };
  const saved = row ? await client.models.ItemIdentity.update(input) : await client.models.ItemIdentity.create(input);
  if (saved.errors?.length) fail('SAVE_FAILED', 'We couldn\u2019t save that. Try again.');
  return view(a, input, sub);
}

/** clientWrite answerItemIdentity {agreementId, matches}: the buyer's check at handover, once the deal is paid. */
export async function answerItemIdentity(client: any, sub: string, p: any, now: string) {
  const { a, row } = await loadDeal(client, sub, p?.agreementId);
  if (!isBuyer(a, sub)) fail('ONLY_BUYER', 'Only the buyer checks the IMEI or VIN.');
  if (!row) fail('NOT_FOUND', 'No IMEI or VIN was added to this deal.');
  if (!IDENTITY_ANSWER_STATUSES.includes(String(a.status))) fail('NOT_ALLOWED', 'You can check it once you have paid, before the deal is finished.');
  if (typeof p.matches !== 'boolean') fail('INVALID_INPUT');
  const patch = { id: a.id, buyerCheck: p.matches ? 'MATCHES' : 'MISMATCH', buyerCheckedAt: now };
  const saved = await client.models.ItemIdentity.update(patch);
  if (saved.errors?.length) fail('SAVE_FAILED', 'We couldn\u2019t save that. Try again.');
  return view(a, { ...row, ...patch }, sub);
}

/** For staff pages: the stored row as it is, or null. */
export async function itemIdentityForStaff(client: any, agreementId: string | null | undefined) {
  if (!agreementId) return null;
  const got = await client.models.ItemIdentity.get({ id: agreementId }).catch(() => ({ data: null }));
  const row = got?.data;
  return row ? { kind: row.kind, value: row.value, value2: row.value2 ?? null, enteredAt: row.enteredAt, enteredById: row.enteredById,
    buyerCheck: row.buyerCheck ?? null, buyerCheckedAt: row.buyerCheckedAt ?? null } : null;
}
