/** Retainers use calendar months in Nigeria (UTC+1 year-round). */
export function retainerPeriod(now: string) {
  const local = new Date(Date.parse(now) + 3_600_000);
  const endsAt = new Date(Date.UTC(local.getUTCFullYear(), local.getUTCMonth() + 1, 1) - 3_600_000);
  return {
    month: local.toISOString().slice(0, 7),
    endsAt: endsAt.toISOString(),
    dueAt: new Date(endsAt.getTime() - 1000).toISOString(),
  };
}
