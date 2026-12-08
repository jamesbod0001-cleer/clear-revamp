import { listAll } from './list-all';
import { payCodeBand, stateAfterDecision, type PayCodeBand } from './pay-code-guard';

/**
 * The staff queue for pay codes (admin console → Pay codes): codes waiting for a person's check, with what to look at.
 * Pure helpers first; `payCodeQueue` and `decidePayCode` do the reads and writes for admin-query / admin-action.
 */

export type PriceVerdict = 'WITHIN' | 'LOW' | 'HIGH' | 'UNKNOWN';

/** Words a title shares with others, for finding similar listings. */
const titleWords = (t: string) => String(t ?? '').toLowerCase().split(/[^a-z0-9]+/).filter(w => w.length >= 3);

/** Other fixed-price links whose titles share a word with this one. */
export function similarPrices(title: string, others: { title?: string | null; amount?: number | null; id?: string }[], selfId?: string): number[] {
  const mine = new Set(titleWords(title));
  return others
    .filter(o => o.id !== selfId && typeof o.amount === 'number' && o.amount > 0 && titleWords(o.title ?? '').some(w => mine.has(w)))
    .map(o => o.amount as number);
}

/** A price far below similar listings is the classic bait. Needs at least 3 comparisons; within half to twice the median. */
export function priceVerdict(amount: number | null | undefined, similar: number[]): PriceVerdict {
  if (amount == null || similar.length < 3) return 'UNKNOWN';
  const s = [...similar].sort((a, b) => a - b);
  const mid = s.length % 2 ? s[(s.length - 1) / 2] : (s[s.length / 2 - 1] + s[s.length / 2]) / 2;
  if (amount < mid * 0.5) return 'LOW';
  if (amount > mid * 2) return 'HIGH';
  return 'WITHIN';
}

/** Oldest first: the queue is worked in the order codes arrived. */
export function queueOrder<T extends { submittedAt?: string | null }>(rows: T[]): T[] {
  return [...rows].sort((a, b) => String(a.submittedAt ?? '').localeCompare(String(b.submittedAt ?? '')));
}

export type PayCodeRow = {
  id: string; title: string; amount: number | null; payCode: string | null; state: string; reasons: string[];
  submittedAt: string | null; seller: { id: string; name: string; trust: number | null; completed: number; band: PayCodeBand };
  proofPhoto: string | null; proofCode: string | null; proofAt: string | null; photos: string[];
  copiedFromLinkId: string | null; reports: { sawName: string; at: string }[]; reportCount: number;
  sellerOpenReports: number; price: PriceVerdict;
};

const parse = (v: any) => (typeof v === 'string' ? JSON.parse(v) : v ?? []);
const shortName = (u: any) => u ? `${u.legalFirstName ?? u.firstName ?? ''} ${String(u.legalLastName ?? u.lastName ?? '').slice(0, 1)}.`.trim() : '';

export async function payCodeQueue(client: any): Promise<{ rows: PayCodeRow[] }> {
  const links = await listAll<any>(nextToken => client.models.PaymentLink.list({ filter: { or: [{ guardState: { eq: 'REVIEW' } }, { guardState: { eq: 'PAUSED' } }] }, limit: 500, nextToken }));
  const waiting = links.filter(l => l.guardState === 'REVIEW' || l.guardState === 'PAUSED');
  // Prices of every fixed-price link, for the "price vs. similar listings" line.
  const all = waiting.length ? await listAll<any>(nextToken => client.models.PaymentLink.list({ filter: { amount: { gt: 0 } }, limit: 1000, nextToken })) : [];
  const rows: PayCodeRow[] = [];
  for (const l of queueOrder(waiting)) {
    const { data: u } = await client.models.User.get({ id: l.ownerId });
    const reports = await listAll<any>(nextToken => client.models.ScamReport.list({ filter: { reportedUserId: { eq: l.ownerId } }, limit: 500, nextToken }));
    rows.push({
      id: l.id, title: l.title, amount: l.amount ?? null, payCode: l.payCode ?? null, state: l.guardState, reasons: l.guardReasons ?? [],
      submittedAt: l.submittedAt ?? null,
      seller: { id: l.ownerId, name: u?.businessName ?? shortName(u), trust: u?.trustScore ?? null, completed: u?.completedCount ?? 0, band: payCodeBand({ trust: u?.trustScore, completed: u?.completedCount }) },
      proofPhoto: l.proofPhoto ?? null, proofCode: l.proofCodeShown ?? null, proofAt: l.proofAt ?? null, photos: l.photos ?? [],
      copiedFromLinkId: l.copiedFromLinkId ?? null, reports: parse(l.reports), reportCount: l.reportCount ?? 0,
      sellerOpenReports: reports.filter(r => r.reportedUserId === l.ownerId && !r.removedAt).length,
      price: priceVerdict(l.amount, similarPrices(l.title, all, l.id)),
    });
  }
  return { rows };
}

export type PayCodeDecision = 'APPROVE' | 'NEW_PHOTO' | 'REJECT';

/** What the seller is told after a decision. */
export const decisionMessage: Record<PayCodeDecision, [string, string]> = {
  APPROVE: ['Your pay code is live', 'Cleer checked it. Buyers can now pay with your code, QR and button.'],
  NEW_PHOTO: ['Take a new live photo', 'Cleer couldn’t check your photo. Take a new one with today’s code beside the item.'],
  REJECT: ['Your pay code was not approved', 'Cleer could not confirm this item is yours to sell. Contact support if this is wrong.'],
};

export async function decidePayCode(client: any, staff: { id: string; name: string }, p: { linkId?: unknown; decision?: unknown; note?: unknown }, notify: (userId: string, heading: string, text: string, linkId: string) => Promise<unknown>) {
  const decision = String(p.decision ?? '') as PayCodeDecision;
  if (!['APPROVE', 'NEW_PHOTO', 'REJECT'].includes(decision)) throw new Error('INVALID|Choose approve, ask for a new photo, or reject.');
  const { data: l } = await client.models.PaymentLink.get({ id: String(p.linkId ?? '') });
  if (!l) throw new Error('NOT_FOUND|This pay code no longer exists.');
  if (l.guardState !== 'REVIEW' && l.guardState !== 'PAUSED') throw new Error('ALREADY_DECIDED|Someone has already checked this code.');
  const state = stateAfterDecision(decision);
  const note = String(p.note ?? '').trim().slice(0, 500) || null;
  const now = new Date().toISOString();
  const { errors } = await client.models.PaymentLink.update({
    id: l.id, guardState: state, reviewedBy: staff.id, reviewedAt: now, reviewNote: note,
    ...(decision === 'APPROVE' ? { reportCount: 0 } : {}), ...(decision === 'NEW_PHOTO' ? { proofPhoto: null } : {}),
    ...(decision === 'REJECT' ? { active: false } : {}), watchers: [],
  });
  if (errors?.length) throw new Error('SAVE_FAILED|The decision could not be saved. Try again.');
  const [heading, text] = decisionMessage[decision];
  await notify(l.ownerId, heading, text, l.id).catch(() => undefined);
  // Buyers who asked to hear about a paused code.
  for (const w of l.watchers ?? []) {
    await notify(w, 'A pay code you reported was checked', decision === 'APPROVE' ? 'Cleer checked the seller and the code is open again.' : 'Cleer closed this code. Don’t pay the seller another way.', l.id).catch(() => undefined);
  }
  return { before: { guardState: l.guardState }, after: { guardState: state }, ownerId: l.ownerId };
}
