import { listAll } from './list-all';

/** A sort-key condition on a date: `{ between: [from, to] }` or `{ ge: from }`. */
export type DateCondition = { between: [string, string] } | { ge: string };

/**
 * A person's successful payouts that settled in a period, or that have no settledAt and were created in it.
 * Read by date from the status indexes, never the whole table: participants is a list, which DynamoDB cannot
 * index per person, so the person and any extra filter are applied to that period's paid payouts only.
 */
export async function paidPayoutsIn(client: any, userId: string, when: DateCondition, extra: Record<string, unknown> = {}) {
  const filter = { participants: { contains: userId }, ...extra };
  const [settled, unsettled] = await Promise.all([
    listAll<any>(nextToken => client.models.Payout.payoutsByStatusAndSettledAt(
      { status: 'SUCCESSFUL', settledAt: when }, { filter, nextToken })),
    listAll<any>(nextToken => client.models.Payout.payoutsByStatus(
      { status: 'SUCCESSFUL', createdAt: when },
      { filter: { ...filter, or: [{ settledAt: { attributeExists: false } }, { settledAt: { attributeType: '_null' } }] }, nextToken })),
  ]);
  const byId = new Map<string, any>();
  for (const p of [...settled, ...unsettled]) byId.set(p.id, p);
  return [...byId.values()];
}
