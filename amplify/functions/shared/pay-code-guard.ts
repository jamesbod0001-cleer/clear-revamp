import { RULES } from './rules';

/**
 * Keeping pay codes honest. A pay code is a payment link's short code (HEAD45), its QR and its Pay via Cleer button.
 * Before one opens, Cleer checks it is really the seller's to sell: verified ID, a bank account in their own name, and,
 * by trust score and price, a live photo of the item and a person's look. Pure functions only; the handlers store the
 * result. Mirror: packages/cleer_core/lib/config/pay_code_guard.dart.
 */

export type PayCodeBand = 'AT_RISK' | 'NEW' | 'BUILDING' | 'GOOD' | 'EXCELLENT';
/** SETUP: a check still fails · PROOF: waiting for the live photo · REVIEW: a person is looking · LIVE · PAUSED: after reports or a copy · REJECTED. */
export type PayCodeState = 'SETUP' | 'PROOF' | 'REVIEW' | 'LIVE' | 'PAUSED' | 'REJECTED';
export type PayCodeBlocker = 'ID_NOT_VERIFIED' | 'NO_PAYOUT_ACCOUNT' | 'PAYOUT_NOT_IN_NAME' | 'SCORE_TOO_LOW' | 'OVER_LIMIT';

const bandRule = (band: PayCodeBand) => RULES.payCodes.bands.find(b => b.band === band)!;

/** A seller with no completed deal is "new" whatever their score; otherwise the score decides. */
export function payCodeBand(p: { trust?: number | null; completed?: number | null }): PayCodeBand {
  // No score worked out yet is not a low score: such a seller is treated as new (or building, with sales).
  const known = p.trust != null && Number.isFinite(Number(p.trust));
  const trust = Math.max(0, Math.min(100, Math.round(Number(p.trust ?? 0) || 0)));
  if (known && trust <= bandRule('AT_RISK').maxTrust) return 'AT_RISK';
  if ((Number(p.completed ?? 0) || 0) < 1) return 'NEW';
  if (!known) return 'BUILDING';
  for (const b of ['EXCELLENT', 'GOOD', 'BUILDING'] as const) if (trust >= bandRule(b).minTrust) return b;
  return 'BUILDING';
}

/** The most one buyer can pay into a code at this band: null means only the account limit applies; 0 means no codes. */
export const payCodeMaxPerBuyer = (band: PayCodeBand): number | null => bandRule(band).maxPerBuyer;

/** Electronics, cars and other items scammers copy most: a person always checks them. */
export function needsSecondCheck(title: string | null | undefined): boolean {
  const words = String(title ?? '').toLowerCase().split(/[^a-z0-9]+/).filter(Boolean);
  return words.some(w => (RULES.payCodes.secondCheckWords as readonly string[]).includes(w));
}

export type PayCodeGuard = {
  band: PayCodeBand; maxPerBuyer: number | null; blockers: PayCodeBlocker[];
  needsPhoto: boolean; needsReview: boolean; secondCheck: boolean;
};

/**
 * What a code needs before it opens. `amount` null is an open-amount link (the buyer types it): its price is not
 * known, so only the band's "photo always" asks for a photo, and the band's limit caps what a buyer can type.
 */
export function payCodeGuard(p: {
  trust?: number | null; completed?: number | null; idVerified: boolean; hasPayoutAccount: boolean; payoutInOwnName: boolean;
  amount: number | null; title?: string | null;
}): PayCodeGuard {
  const band = payCodeBand(p);
  const rule = bandRule(band);
  const maxPerBuyer = rule.maxPerBuyer;
  const blockers: PayCodeBlocker[] = [];
  if (!p.idVerified) blockers.push('ID_NOT_VERIFIED');
  if (!p.hasPayoutAccount) blockers.push('NO_PAYOUT_ACCOUNT');
  else if (!p.payoutInOwnName) blockers.push('PAYOUT_NOT_IN_NAME');
  if (maxPerBuyer === 0) blockers.push('SCORE_TOO_LOW');
  else if (p.amount != null && maxPerBuyer != null && p.amount > maxPerBuyer) blockers.push('OVER_LIMIT');
  const needsPhoto = rule.photoAlways || (p.amount != null && p.amount > RULES.payCodes.photoAbove);
  const secondCheck = needsSecondCheck(p.title);
  return { band, maxPerBuyer, blockers, needsPhoto, needsReview: rule.reviewAlways || needsPhoto || secondCheck, secondCheck };
}

/** Where a code goes after the seller asks to turn it on. A photo already taken for this code counts. */
export function stateAfterTurnOn(g: PayCodeGuard, hasProof: boolean): PayCodeState {
  if (g.blockers.length) return 'SETUP';
  if (g.needsPhoto && !hasProof) return 'PROOF';
  return g.needsReview ? 'REVIEW' : 'LIVE';
}

/** A link made before pay codes had no state: it stays open as it always was. */
export const payCodeOpen = (state: string | null | undefined) => state == null || state === 'LIVE';

/** A report pauses a code once enough buyers have reported it; a code under review or paused stays where it is. */
export function stateAfterReport(state: string | null | undefined, reports: number): PayCodeState | null {
  if (reports < RULES.payCodes.reportsToPause) return null;
  return state === 'REJECTED' || state === 'PAUSED' ? null : 'PAUSED';
}

/** What a staff decision does to a code. */
export function stateAfterDecision(decision: 'APPROVE' | 'NEW_PHOTO' | 'REJECT'): PayCodeState {
  return decision === 'APPROVE' ? 'LIVE' : decision === 'NEW_PHOTO' ? 'PROOF' : 'REJECTED';
}

/** Whether a buyer's amount fits the code (the band's cap, when the band has one). */
export const payCodeAmountAllowed = (amount: number, maxPerBuyer: number | null) => maxPerBuyer == null || (maxPerBuyer > 0 && amount <= maxPerBuyer);

const PROOF_ALPHA = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
/** The code a seller writes beside the item for the live photo (K7P2): never reused, so an old picture can't pass. */
export const newProofCode = (randomIndex: (n: number) => number) => Array.from({ length: 4 }, () => PROOF_ALPHA[randomIndex(PROOF_ALPHA.length)]).join('');

/** Whether the proof code issued at `issuedAt` can still be used at `now`. */
export const proofCodeFresh = (issuedAt: string | null | undefined, now: number) => {
  const t = Date.parse(String(issuedAt ?? ''));
  return Number.isFinite(t) && now >= t && now - t <= RULES.payCodes.proofCodeMs;
};

/** What buyers type: letters and digits only, in capitals ("head 45" → HEAD45). */
export const normalizePayCode = (raw: unknown) => String(raw ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '');
export const validPayCode = (code: string) => /^[A-Z]{2,6}[0-9]{2,3}$/.test(code);

/** A code to say aloud: up to four letters from the title and two digits (Wireless headphones → HEAD45 style). */
export function payCodeFor(title: string, digits: number, digitCount = 2): string {
  const words = String(title).toUpperCase().replace(/[^A-Z ]/g, ' ').split(/\s+/).filter(w => w.length >= 2);
  // The longest word usually names the thing ("Wireless headphones" → HEAD), so its first letters lead.
  const longest = words.reduce((a, w) => (w.length > a.length ? w : a), '');
  const letters = (longest + words.filter(w => w !== longest).join('')).slice(0, 4).padEnd(2, 'X');
  return `${letters}${String(Math.abs(Math.trunc(digits)) % 10 ** digitCount).padStart(digitCount, '0')}`;
}

/** A photo whose mark another seller already registered is a copy. Returns the other sellers' links, once each. */
export function copiedFrom(ownerId: string, found: { ownerId: string; linkId: string }[]): string[] {
  return [...new Set(found.filter(f => f.ownerId && f.ownerId !== ownerId).map(f => f.linkId))];
}

/** A photo mark is a 64-bit difference hash, sent as 16 hex characters. */
export const validPhotoMark = (mark: unknown) => typeof mark === 'string' && /^[0-9a-f]{16}$/.test(mark) && !/^(0{16}|f{16})$/.test(mark);

// ---------------- Early payout ----------------
export type EarlyPayoutBlocker = 'SCORE' | 'RECENT_LOST_DISPUTE' | 'NOT_BOOKED_IN_CLEER' | 'OVER_CAP';

/** The most a seller can have paid early and not yet confirmed by buyers, by level. */
export const earlyPayoutCap = (level: string | null | undefined) =>
  (RULES.earlyPayout.maxOutstanding as Record<string, number>)[String(level ?? '')] ?? RULES.earlyPayout.maxOutstanding.DEFAULT;

/** Whether a deal can pay part early at courier pickup, and the split. */
export function earlyPayoutPlan(p: {
  trust?: number | null; level?: string | null; lastLostDisputeAt?: string | null; now: number;
  bookedInCleer: boolean; amount: number; outstanding: number;
}) {
  const blockers: EarlyPayoutBlocker[] = [];
  if ((Number(p.trust ?? 0) || 0) < RULES.earlyPayout.minTrust) blockers.push('SCORE');
  const lost = Date.parse(String(p.lastLostDisputeAt ?? ''));
  if (Number.isFinite(lost) && p.now - lost < RULES.earlyPayout.cleanDisputeDays * 24 * 3_600_000) blockers.push('RECENT_LOST_DISPUTE');
  if (!p.bookedInCleer) blockers.push('NOT_BOOKED_IN_CLEER');
  const early = Math.round(p.amount * RULES.earlyPayout.share * 100) / 100;
  const cap = earlyPayoutCap(p.level);
  if (p.outstanding + early > cap) blockers.push('OVER_CAP');
  return { eligible: blockers.length === 0, blockers, early, rest: Math.round((p.amount - early) * 100) / 100, cap };
}
