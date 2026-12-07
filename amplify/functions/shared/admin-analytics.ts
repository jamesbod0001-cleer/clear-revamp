const DAY = 86_400_000;
const money = (value: number) => Math.round(value * 100) / 100;
const lagosDay = (value: string | number) => new Date(new Date(value).getTime() + 3_600_000).toISOString().slice(0, 10);

/** Real rows only: principal agreement value and processor fees are not Cleer revenue. */
export function adminAnalytics(agreements: any[], transactions: any[], users: any[], histories: any[], days: number, now = new Date()) {
  if (![0, 1, 7, 30, 90].includes(days)) throw new Error('INVALID_PERIOD');
  const allTime = days === 0;
  const trendDays = allTime ? 90 : days;
  const end = now.getTime();
  const today = Date.parse(`${lagosDay(end)}T00:00:00+01:00`);
  const start = today - (trendDays - 1) * DAY;
  const within = (value: unknown) => allTime || (typeof value === 'string' && Number.isFinite(Date.parse(value)) && Date.parse(value) >= start && Date.parse(value) <= end);
  const cohort = agreements.filter(a => within(a.createdAt));
  const paid = transactions.filter(t => t.status === 'SUCCESSFUL' && (t.type ?? 'CHARGE') === 'CHARGE' && within(t.createdAt));
  const daily = Array.from({ length: trendDays }, (_, i) => ({ day: lagosDay(start + i * DAY), value: 0, count: 0 }));
  const categories: Record<string, { count: number; value: number }> = {};
  for (const a of cohort) {
    const created = Date.parse(a.createdAt ?? '');
    const row = Number.isFinite(created) ? daily.find(d => d.day === lagosDay(created)) : undefined;
    if (row) { row.value = money(row.value + Number(a.amount ?? 0)); row.count++; }
    const key = a.category ?? 'OTHER';
    const category = categories[key] ??= { count: 0, value: 0 }; category.count++; category.value = money(category.value + Number(a.amount ?? 0));
  }
  const paymentMethods: Record<string, { count: number; value: number }> = {};
  for (const t of paid) { const row = paymentMethods[t.paymentMethodType ?? 'UNKNOWN'] ??= { count: 0, value: 0 }; row.count++; row.value = money(row.value + Number(t.amount ?? 0)); }
  const history = new Map<string, Set<string>>();
  for (const h of histories) if (h.entityType === 'AGREEMENT') {
    const set = history.get(h.entityId) ?? new Set();
    if (h.oldStatus) set.add(h.oldStatus); if (h.newStatus) set.add(h.newStatus); history.set(h.entityId, set);
  }
  const reached = (a: any, states: string[]) => states.includes(a.status) || states.some(s => history.get(a.id)?.has(s));
  const funded = ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED', 'PROCESSING_RELEASE', 'RELEASED'];
  const funnel = [
    { stage: 'created', count: cohort.length },
    { stage: 'accepted', count: cohort.filter(a => a.acceptedAt || reached(a, funded)).length },
    { stage: 'funded', count: cohort.filter(a => a.fundedAt || reached(a, funded)).length },
    { stage: 'ready', count: cohort.filter(a => reached(a, ['READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED'])).length },
    { stage: 'released', count: cohort.filter(a => reached(a, ['RELEASED'])).length },
  ];
  return { days, trendDays, from: allTime ? null : new Date(start).toISOString(), to: now.toISOString(), daily, categories, paymentMethods, funnel,
    agreementValue: money(cohort.reduce((sum, a) => sum + Number(a.amount ?? 0), 0)), agreementCount: cohort.length,
    paymentCount: paid.length, paidVolume: money(paid.reduce((sum, t) => sum + Number(t.amount ?? 0), 0)),
    cleerRevenue: money(paid.reduce((sum, t) => sum + Number(t.cleerFee ?? 0), 0)),
    gatewayFees: money(paid.reduce((sum, t) => sum + Number(t.gatewayFee ?? 0), 0)),
    newUsers: users.filter(u => within(u.createdAt)).length };
}
