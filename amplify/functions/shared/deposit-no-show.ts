// Dep-7 · the customer didn't come. A deposit order (Agreement.orderTerms kind DEPOSIT) paid in full: the deposit is
// the seller's from the start day, the balance is held until collection. If the customer hasn't collected
// collectionLateAfterMs after the collection time, Cleer messages them (noShowNudges times) and tells the seller. The
// order stays open until collectionHoldUntilHour (Lagos) that day; after that the seller may close it, and the sweep
// closes it if the customer never answered. Closing cancels the deal as CUSTOMER_NO_SHOW: the refund sweeper returns
// only what is still held (process-refund caps a milestone deal's refund at the charge less what was paid out), so the
// seller keeps the deposit already paid to them and the customer gets the balance back, less the payment fee.
// Fails closed: a deposit not yet paid out, a dispute, a hold, a pending cancel request or a balance already asked for
// means nothing closes on its own; staff are told once instead.
import { createHash } from 'node:crypto';
import { RULES } from './rules';
import { listAll } from './list-all';
import { listPayouts } from './funding-deps';
import { finalizeCancel } from './cancel';
import { createActivityRecord } from './activity.utils';

const O = RULES.orders;
const LAGOS_OFFSET_MS = 3_600_000; // Nigeria is UTC+1 all year
const OPEN = new Set(['FUNDED', 'IN_PROGRESS']);
const BALANCE_ASKED = new Set(['READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED']);

type Terms = { kind: string; collectionDate: string; collectionTime?: string; deposit: number; order?: string };
function termsOf(a: any): Terms | null {
  let t: any = a?.orderTerms;
  try { if (typeof t === 'string') t = JSON.parse(t); } catch { return null; }
  return t && t.kind === 'DEPOSIT' && /^\d{4}-\d{2}-\d{2}$/.test(String(t.collectionDate)) ? t : null;
}
/** A Lagos wall-clock time on a Lagos day, as epoch ms. */
const lagosAt = (day: string, hour: number, minute = 0) => Date.parse(`${day}T00:00:00Z`) + (hour * 60 + minute) * 60_000 - LAGOS_OFFSET_MS;
const nextDay = (day: string) => new Date(Date.parse(`${day}T00:00:00Z`) + 86_400_000).toISOString().slice(0, 10);

/**
 * When the customer counts as late, and when the order may close. Without a collection time nobody is chased; the order
 * may close at the hold hour the day after collection. A hold hour reached before the customer is even late moves to
 * the next day, so the customer always gets the afternoon the board promises.
 */
export function depositTimes(a: any) {
  const t = termsOf(a);
  if (!t) return null;
  const m = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(t.collectionTime ?? '');
  if (!m) return { terms: t, collectionAt: null, lateAt: null, closeAt: lagosAt(nextDay(t.collectionDate), O.collectionHoldUntilHour) };
  const collectionAt = lagosAt(t.collectionDate, Number(m[1]), Number(m[2]));
  const lateAt = collectionAt + O.collectionLateAfterMs;
  let closeAt = lagosAt(t.collectionDate, O.collectionHoldUntilHour);
  if (closeAt <= lateAt) closeAt = lagosAt(nextDay(t.collectionDate), O.collectionHoldUntilHour);
  return { terms: t, collectionAt, lateAt, closeAt };
}

const nudgeId = (a: any, n: number) => 'deposit-noshow-' + createHash('sha256').update(JSON.stringify([a.id, a.senderId, n])).digest('hex').slice(0, 40);
const lateNoticeId = (a: any) => 'deposit-late-' + createHash('sha256').update(JSON.stringify([a.id, a.recipientId])).digest('hex').slice(0, 40);

async function milestonesOf(client: any, a: any) {
  const rows = await listAll<any>(nextToken => client.models.Milestone.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
  return rows.sort((x, y) => Number(x.order ?? 0) - Number(y.order ?? 0));
}

/** Everything the seller's Dep-7 screen and the sweep need, read fresh. */
export async function noShowState(client: any, a: any, now = Date.now()) {
  const times = depositTimes(a);
  if (!times) return null;
  const [deposit, balance] = await milestonesOf(client, a);
  const nudges: string[] = [];
  for (let n = 1; n <= O.noShowNudges; n++) {
    const { data } = await client.models.Activity.get({ id: nudgeId(a, n) });
    if (data?.createdAt) nudges.push(data.createdAt);
  }
  // An answer from the customer: any chat message of theirs since the first nudge.
  let replied = false;
  if (nudges.length) {
    const msgs = await listAll<any>(nextToken => client.models.AgreementMessage.messagesByAgreement({ agreementId: a.id, createdAt: { ge: nudges[0] } }, { nextToken }));
    replied = msgs.some(m => m.senderId === a.senderId && String(m.createdAt ?? '') >= nudges[0]);
  }
  const paidOut = deposit ? (await listPayouts(client, a.id)).some((p: any) => p.milestoneId === deposit.id && p.status === 'SUCCESSFUL') : false;
  const blocked = !OPEN.has(a.status) ? 'NOT_OPEN'
    : !balance || BALANCE_ASKED.has(balance.status) ? 'BALANCE_ASKED'
    : a.activeDisputeId || a.payoutHold || a.settlementRevision || ['PENDING', 'REVIEW'].includes(a.cancelRequestStatus) ? 'UNDER_REVIEW'
    : !paidOut ? 'DEPOSIT_NOT_PAID'
    : null;
  return {
    collectionAt: times.collectionAt, lateAt: times.lateAt, closeAt: times.closeAt,
    late: times.lateAt != null && now >= times.lateAt && OPEN.has(a.status) && !!balance && !BALANCE_ASKED.has(balance.status),
    nudges, replied, depositPaidOut: paidOut, deposit: times.terms.deposit,
    canClose: !blocked && now >= times.closeAt, closeBlocked: blocked,
  };
}

const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };

/** The seller closes an order the customer never collected (after the hold time). */
export async function closeNoShow(client: any, a: any, sellerId: string, actor = sellerId, now = Date.now()) {
  if (a.recipientId !== sellerId) fail('FORBIDDEN', 'Only the seller can close this order.');
  const s = await noShowState(client, a, now);
  if (!s) fail('NOT_A_DEPOSIT_ORDER', 'This isn’t a deposit order.');
  if (s!.closeBlocked === 'DEPOSIT_NOT_PAID') fail('DEPOSIT_NOT_PAID', 'Your deposit hasn’t reached your bank yet, so the order can’t close. Cleer will sort it out with you.');
  if (s!.closeBlocked) fail('CANT_CLOSE', 'This order can’t be closed right now. Open it again to see where it stands.');
  if (now < s!.closeAt) fail('TOO_EARLY', 'The order stays open for the customer until the time on this page.');
  await finalizeCancel(client, a, 'CUSTOMER_NO_SHOW', actor);
  const keep = `₦${Number(s!.deposit).toLocaleString('en-NG')}`;
  await createActivityRecord(client, a.senderId, 'PAYMENT', 'Order closed · not collected',
    `You didn’t collect order ${a.shortCode}, so it has closed. The seller keeps the ${keep} deposit as agreed. The rest is coming back to you, less the payment fee.`, a.id).catch(() => undefined);
  await createActivityRecord(client, a.recipientId, 'PAYMENT', 'Order closed',
    `Order ${a.shortCode} is closed. You keep the ${keep} deposit and can sell or share the item.`, a.id).catch(() => undefined);
  return { ok: true };
}

/**
 * Every few minutes (evaluate-deadlines): message late customers, tell their sellers once, and close orders past the
 * hold time whose customer never answered. One order failing never stops the others.
 */
export async function sweepDepositNoShows(client: any, now = Date.now()) {
  const failures: unknown[] = [];
  for (const status of OPEN) {
    const rows = await listAll<any>(nextToken => client.models.Agreement.agreementsByStatus({ status }, { nextToken }));
    for (const a of rows) {
      try {
        const times = depositTimes(a);
        if (!times || !a.senderId || !a.recipientId) continue;
        // Only the window that matters: from late (or the day after collection) until a day after closing.
        const from = times.lateAt ?? times.closeAt;
        if (now < from || now > times.closeAt + 86_400_000) continue;
        const s = await noShowState(client, a, now);
        if (!s || !s.late && s.lateAt != null) continue;
        if (s.lateAt != null && now < s.closeAt && !s.replied) {
          const due = Math.min(O.noShowNudges, Math.floor((now - s.lateAt) / O.noShowNudgeEveryMs) + 1);
          for (let n = s.nudges.length + 1; n <= due; n++) {
            await client.models.Activity.create({ id: nudgeId(a, n), userId: a.senderId, type: 'AGREEMENT', entityId: a.id, isRead: false,
              createdAt: new Date(now).toISOString(), heading: 'Your order is waiting',
              supportingText: `Your order ${a.shortCode} was ready to collect. Please come for it, or message the seller in Cleer. If you don’t, the order closes today and the seller keeps the deposit.` }).catch(() => undefined);
          }
          if (s.nudges.length === 0) {
            await client.models.Activity.create({ id: lateNoticeId(a), userId: a.recipientId, type: 'AGREEMENT', entityId: a.id, isRead: false,
              createdAt: new Date(now).toISOString(), heading: 'Your customer hasn’t come',
              supportingText: `Order ${a.shortCode} wasn’t collected. We’re messaging the customer. Open the order to see what you can do.` }).catch(() => undefined);
          }
          continue;
        }
        if (now < s.closeAt || s.replied) continue;
        if (s.canClose) { await closeNoShow(client, a, a.recipientId, 'SYSTEM_NO_SHOW_SWEEPER', now); continue; }
        // Past the hold time but not safe to close on its own: staff are told once.
        if (s.closeBlocked === 'DEPOSIT_NOT_PAID') {
          const id = `NOSHOW-${a.id}`;
          const seen = await client.models.ExceptionCase.get({ id });
          if (!seen.data) await client.models.ExceptionCase.create({ id, kind: 'PAYOUT_FAILED', severity: 'MEDIUM', status: 'OPEN', agreementId: a.id, userId: a.recipientId,
            summary: `Deposit order ${a.shortCode} wasn’t collected, but the seller’s deposit hasn’t been paid out`,
            suggestedAction: 'Check the deposit payout. Once it is paid, the seller can close the order; the balance then goes back to the customer.', createdAt: new Date(now).toISOString() } as any);
        }
      } catch (e) { failures.push(e); }
    }
  }
  if (failures.length) throw new AggregateError(failures, `${failures.length} deposit orders could not be checked`);
}
