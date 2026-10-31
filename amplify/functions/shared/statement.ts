/** v6 · one statement builder for the app (growthAction 'statement') and the monthly email job. */
export type StatementRow = { at: string; title: string; note: string; amount: number; fee: number };
export type Statement = { month: string; rows: StatementRow[]; moneyIn: number; moneyOut: number; fees: number };

export function monthRange(month: string) {
  const m = /^(\d{4})-(\d{2})$/.exec(month);
  if (!m) throw new Error('INVALID_MONTH|Use YYYY-MM.');
  const from = new Date(Date.UTC(+m[1], +m[2] - 1, 1)), to = new Date(Date.UTC(+m[1], +m[2], 1));
  return { from, to, range: { between: [from.toISOString(), to.toISOString()] as [string, string] } };
}

/** Previous calendar month in Lagos time (UTC+1), as YYYY-MM. */
export function previousMonthLagos(now = new Date()) {
  const lagos = new Date(now.getTime() + 3_600_000);
  const d = new Date(Date.UTC(lagos.getUTCFullYear(), lagos.getUTCMonth() - 1, 1));
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
}

async function listAll(model: any, filter: any): Promise<any[]> {
  const out: any[] = []; let nextToken: string | null | undefined;
  do {
    const r = await model.list({ filter, limit: 1000, nextToken });
    out.push(...(r.data ?? [])); nextToken = r.nextToken;
  } while (nextToken);
  return out;
}

export async function buildStatement(client: any, userId: string, month: string): Promise<Statement> {
  const { range } = monthRange(month);
  const [tx, payouts, refunds, refs] = await Promise.all([
    listAll(client.models.Transaction, { userId: { eq: userId }, createdAt: range, status: { eq: 'SUCCESSFUL' } }),
    listAll(client.models.Payout, { userId: { eq: userId }, createdAt: range, status: { eq: 'SUCCESSFUL' } }),
    listAll(client.models.Refund, { userId: { eq: userId }, createdAt: range, status: { eq: 'SUCCESSFUL' } }),
    listAll(client.models.ReferralWithdrawal, { userId: { eq: userId }, createdAt: range }),
  ]);
  const rows: StatementRow[] = [
    ...tx.filter(t => t.type === 'CHARGE').map(t => ({ at: t.createdAt, title: 'Paid into escrow', note: t.description ?? t.agreementId ?? '', amount: -t.amount, fee: t.fee ?? 0 })),
    ...payouts.map(x => ({ at: x.createdAt, title: 'Released to you', note: `to ${x.bankName ?? 'your bank'} ••${String(x.accountNumber ?? '').slice(-4)}`, amount: x.amount, fee: 0 })),
    ...refunds.map(x => ({ at: x.createdAt, title: 'Refund', note: x.reason ?? '', amount: x.amount, fee: 0 })),
    ...refs.filter(x => x.status === 'SUCCESSFUL').map(x => ({ at: x.createdAt, title: 'Referral reward', note: 'to your payout bank', amount: x.amount, fee: 0 })),
  ].sort((a, b) => b.at.localeCompare(a.at));
  return {
    month, rows,
    moneyIn: rows.filter(r => r.amount > 0).reduce((s, r) => s + r.amount, 0),
    moneyOut: rows.filter(r => r.amount < 0).reduce((s, r) => s - r.amount, 0),
    fees: rows.reduce((s, r) => s + (r.fee || 0), 0),
  };
}
