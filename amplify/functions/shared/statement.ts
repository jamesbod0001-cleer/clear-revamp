/** v6 · one statement builder for the app (growthAction 'statement') and the monthly email job. */
import { listAll } from './list-all';
import { feeShares } from './level-perks';
export type StatementRow = { at: string; title: string; note: string; amount: number; fee: number };
export type Statement = { month: string; rows: StatementRow[]; moneyIn: number; moneyOut: number; fees: number };

const LAGOS_OFFSET = 3_600_000;

/** A calendar month in Lagos time (UTC+1), the same cut My books uses. */
export function monthRange(month: string) {
  const m = /^(\d{4})-(\d{2})$/.exec(month);
  if (!m) throw new Error('INVALID_MONTH|Use YYYY-MM.');
  const from = new Date(Date.UTC(+m[1], +m[2] - 1, 1) - LAGOS_OFFSET), to = new Date(Date.UTC(+m[1], +m[2], 1) - LAGOS_OFFSET);
  return { from, to, range: { between: [from.toISOString(), to.toISOString()] as [string, string] } };
}

/** Previous calendar month in Lagos time (UTC+1), as YYYY-MM. */
export function previousMonthLagos(now = new Date()) {
  const lagos = new Date(now.getTime() + 3_600_000);
  const d = new Date(Date.UTC(lagos.getUTCFullYear(), lagos.getUTCMonth() - 1, 1));
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
}

const within = (at: unknown, from: string, to: string) => typeof at === 'string' && at >= from && at < to;

export async function buildStatement(client: any, userId: string, month: string): Promise<Statement> {
  const { from: fromDate, to: toDate, range } = monthRange(month);
  const from = fromDate.toISOString(), to = toDate.toISOString();
  const [tx, payouts, refunds, refs] = await Promise.all([
    listAll<any>(nextToken => client.models.Transaction.list({ filter: { owner: { eq: userId }, status: { eq: 'SUCCESSFUL' }, createdAt: range }, nextToken })),
    listAll<any>(nextToken => client.models.Payout.list({ filter: { participants: { contains: userId }, status: { eq: 'SUCCESSFUL' },
      or: [
        { settledAt: range },
        { and: [{ or: [{ settledAt: { attributeExists: false } }, { settledAt: { attributeType: '_null' } }] }, { createdAt: range }] },
      ] }, nextToken })),
    listAll<any>(nextToken => client.models.Refund.list({ filter: { participants: { contains: userId }, status: { eq: 'SUCCESSFUL' }, createdAt: range }, nextToken })),
    listAll<any>(nextToken => client.models.ReferralWithdrawal.list({ filter: { userId: { eq: userId }, createdAt: range }, nextToken })),
  ]);
  const charges = tx.filter(t => t.owner === userId && t.status === 'SUCCESSFUL' && (t.type ?? 'CHARGE') === 'CHARGE' && within(t.createdAt, from, to));
  const paid = payouts.filter(x => x.status === 'SUCCESSFUL' && (x.participants ?? []).includes(userId) && within(x.settledAt ?? x.createdAt, from, to));
  const returned = refunds.filter(x => x.status === 'SUCCESSFUL' && (x.participants ?? []).includes(userId) && within(x.createdAt, from, to));

  const agreements = new Map<string, any>();
  const ids = [...new Set<string>([...charges, ...paid, ...returned].map(x => x.agreementId).filter(Boolean))];
  for (let i = 0; i < ids.length; i += 10) {
    await Promise.all(ids.slice(i, i + 10).map(async id => {
      const r = await client.models.Agreement.get({ id });
      if (r.errors?.length) throw new Error(`Agreement lookup failed: ${JSON.stringify(r.errors)}`);
      if (r.data) agreements.set(id, r.data);
    }));
  }
  const label = (id: string) => { const a = agreements.get(id); return a?.description || a?.shortCode || ''; };

  const rows: StatementRow[] = [
    ...charges.map(t => {
      const a = agreements.get(t.agreementId);
      return { at: t.createdAt, title: 'Paid through Cleer', note: label(t.agreementId), amount: -t.amount, fee: a ? feeShares(a.amount, a.feeBearer, a.feeWaived).buyer : 0 };
    }),
    // A payout row is in both parties' participants; only the person it was paid to sees it as money in.
    ...paid.filter(x => { const a = agreements.get(x.agreementId); return !!a && (x.payeeId ?? a.recipientId) === userId; })
      .map(x => ({ at: x.settledAt ?? x.createdAt, title: 'Released to you', note: [label(x.agreementId), `to your bank ••${String(x.recipientAccountNumber ?? '').slice(-4)}`].filter(Boolean).join(' · '), amount: x.amount, fee: 0 })),
    ...returned.filter(x => agreements.get(x.agreementId)?.senderId === userId)
      .map(x => ({ at: x.createdAt, title: 'Refund', note: label(x.agreementId) || (x.reason ?? ''), amount: x.amount, fee: 0 })),
    ...refs.filter(x => x.userId === userId && x.status === 'SUCCESSFUL' && within(x.createdAt, from, to)).map(x => ({ at: x.createdAt, title: 'Referral reward', note: 'to your payout bank', amount: x.amount, fee: 0 })),
  ].sort((a, b) => b.at.localeCompare(a.at));
  return {
    month, rows,
    moneyIn: rows.filter(r => r.amount > 0).reduce((s, r) => s + r.amount, 0),
    moneyOut: rows.filter(r => r.amount < 0).reduce((s, r) => s - r.amount, 0),
    fees: rows.reduce((s, r) => s + (r.fee || 0), 0),
  };
}
