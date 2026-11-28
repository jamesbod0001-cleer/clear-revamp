import { createHash } from 'node:crypto';
import { fail } from './auth.utils';
import { listAll } from './list-all';

const LAGOS_OFFSET = 3_600_000;

function lagosMonth(month: unknown) {
  if (typeof month !== 'string' || !/^\d{4}-(0[1-9]|1[0-2])$/.test(month) || month < '2000-01' || month > new Date(Date.now() + LAGOS_OFFSET).toISOString().slice(0, 7)) {
    fail('INVALID_MONTH', 'Choose a valid month.');
  }
  const [y, m] = (month as string).split('-').map(Number);
  const from = new Date(Date.UTC(y, m - 1, 1) - LAGOS_OFFSET).toISOString();
  const to = new Date(Date.UTC(y, m, 1) - LAGOS_OFFSET).toISOString();
  const last = new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10);
  return { from, to, days: [`${month}-01`, last] as [string, string] };
}

export async function businessBooks(client: any, ownerId: string, month: unknown) {
  const { from, to, days } = lagosMonth(month);
  const payouts = await listAll<any>(nextToken => client.models.Payout.list({ filter: {
    participants: { contains: ownerId }, status: { eq: 'SUCCESSFUL' }, currency: { eq: 'NGN' },
    or: [
      { settledAt: { between: [from, to] } },
      { and: [{ or: [{ settledAt: { attributeExists: false } }, { settledAt: { attributeType: '_null' } }] },
        { createdAt: { between: [from, to] } }] },
    ],
  }, nextToken }));
  const expenses = await listAll<any>(nextToken => client.models.BusinessExpense.businessExpensesByOwner(
    { ownerId, spentOn: { between: days } }, { nextToken },
  ));

  const agreementIds = [...new Set<string>(payouts.map(p => p.agreementId))];
  const agreements = new Map<string, any>();
  for (let i = 0; i < agreementIds.length; i += 10) {
    await Promise.all(agreementIds.slice(i, i + 10).map(async id => {
      const result = await client.models.Agreement.get({ id });
      if (result.errors?.length || !result.data) fail('RECORDS_UNAVAILABLE', 'We could not check all sales records. Try again.');
      agreements.set(id, result.data);
    }));
  }
  const sales = payouts.flatMap(p => {
    const agreement = agreements.get(p.agreementId);
    const at = p.settledAt ?? p.createdAt;
    const amountKobo = Math.round(Number(p.amount) * 100);
    if (!agreement || (p.payeeId ?? agreement.recipientId) !== ownerId || agreement.serviceKind === 'RIDER_DELIVERY' ||
      typeof at !== 'string' || at < from || at >= to || !Number.isSafeInteger(amountKobo) || amountKobo <= 0) return [];
    return [{ at, title: p.payeeId && p.payeeId !== agreement.recipientId ? 'Split payout' : agreement.description || agreement.shortCode, note: agreement.shortCode,
      amount: amountKobo / 100, fee: 0, dateEstimated: !p.settledAt }];
  }).sort((a, b) => b.at.localeCompare(a.at));
  const expenseRows = expenses.filter(e => e.ownerId === ownerId && e.spentOn >= days[0] && e.spentOn <= days[1])
    .map(e => ({ id: e.id, spentOn: e.spentOn, description: e.description, amount: e.amountKobo / 100 }))
    .sort((a, b) => b.spentOn.localeCompare(a.spentOn));
  return {
    rows: sales, expenses: expenseRows,
    moneyIn: sales.reduce((sum, r) => sum + Math.round(r.amount * 100), 0) / 100,
    expenseTotal: expenseRows.reduce((sum, r) => sum + Math.round(r.amount * 100), 0) / 100,
    hasEstimatedDates: sales.some(r => r.dateEstimated),
  };
}

export async function saveBusinessExpense(client: any, ownerId: string, input: any, now: Date) {
  const description = typeof input.description === 'string' ? input.description.trim() : '';
  const spentOn = typeof input.spentOn === 'string' ? input.spentOn : '';
  const date = /^\d{4}-\d{2}-\d{2}$/.test(spentOn) ? new Date(spentOn) : null;
  if (!date || !Number.isFinite(date.valueOf()) || date.toISOString().slice(0, 10) !== spentOn ||
    spentOn < '2000-01-01' || spentOn > new Date(now.valueOf() + LAGOS_OFFSET).toISOString().slice(0, 10) ||
    !description || description.length > 160 || !Number.isInteger(input.amountKobo) ||
    input.amountKobo < 1 || input.amountKobo > 2_147_483_647 ||
    typeof input.requestId !== 'string' || !/^[a-f0-9-]{36}$/.test(input.requestId)) {
    fail('INVALID_EXPENSE', 'Enter the amount, what you paid for and the date you paid.');
  }
  const id = createHash('sha256').update(`${ownerId}:${input.requestId}`).digest('hex');
  const expense = { id, ownerId, spentOn, description, amountKobo: input.amountKobo };
  const result = await client.models.BusinessExpense.create(expense);
  if (result.data && !result.errors?.length) return { ok: true };
  const existing = await client.models.BusinessExpense.get({ id });
  if (!existing.errors?.length && existing.data && Object.entries(expense).every(([key, value]) => existing.data[key] === value)) return { ok: true };
  fail('EXPENSE_NOT_SAVED', 'We could not save this expense. Try again.');
}
