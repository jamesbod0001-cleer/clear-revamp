import { listAll } from './list-all';
import { mapLimit } from './map-limit';

const day = 86_400_000;

export async function storefrontSalesFunnel(client: any, sellerId: string, now = Date.now()) {
  const since = new Date(now - 30 * day).toISOString();
  const rows = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate(
    { recipientId: sellerId, createdAt: { ge: since } },
    { filter: { storefrontListingId: { attributeExists: true } }, nextToken },
  ));
  const orders = rows.filter(row => row.recipientId === sellerId && row.storefrontListingId &&
    row.senderId && row.senderId !== sellerId && Date.parse(row.createdAt) <= now &&
    Date.parse(row.createdAt) >= now - 30 * day);
  return {
    checkouts: orders.length,
    funded: orders.filter(row => Number.isFinite(Date.parse(row.fundedAt))).length,
    awaitingPayment: orders.filter(row => row.status === 'AWAITING_FUNDING').length,
  };
}

const shortName = (u: any) => {
  const first = String(u?.legalFirstName ?? u?.firstName ?? '').trim().split(' ')[0];
  const last = String(u?.legalLastName ?? u?.lastName ?? '').trim();
  return first ? `${first}${last ? ` ${last[0].toUpperCase()}.` : ''}` : 'A buyer';
};

/** Shop buyers in the last year: counts, and the people behind "came back" and "quiet 90+ days" (short names only). */
export async function storefrontCustomers(client: any, sellerId: string, now = Date.now(), shown = 20) {
  const since = new Date(now - 365 * day).toISOString();
  const agreements = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate({ recipientId: sellerId, createdAt: { ge: since } }, {
      filter: { status: { eq: 'RELEASED' }, storefrontListingId: { attributeExists: true } }, nextToken,
    }));
  const customers = new Map<string, { orders: number; latest: number; spent: number }>();
  for (const order of agreements) {
    if (order.status !== 'RELEASED' || order.recipientId !== sellerId || !order.senderId ||
        order.senderId === sellerId || !order.storefrontListingId || order.cancelledAt ||
        /^(SPLIT:|DISPUTE:)/.test(order.statusReason ?? '')) continue;
    const at = Date.parse(order.fundedAt ?? order.createdAt);
    if (!Number.isFinite(at) || at < now - 365 * day || at > now) continue;
    const prior = customers.get(order.senderId);
    customers.set(order.senderId, { orders: (prior?.orders ?? 0) + 1, latest: Math.max(prior?.latest ?? at, at), spent: (prior?.spent ?? 0) + (Number(order.amount) || 0) });
  }
  const values = [...customers.values()];
  const rows = async (pick: (b: { orders: number; latest: number }) => boolean, order: (a: [string, any], b: [string, any]) => number) => {
    return mapLimit([...customers.entries()].filter(([, b]) => pick(b)).sort(order).slice(0, shown), 8, async ([id, b]) => {
      const { data: u } = await client.models.User.get({ id });
      return { name: shortName(u), orders: b.orders, lastAt: new Date(b.latest).toISOString(), spent: b.spent };
    });
  };
  return {
    buyers: values.length,
    repeatBuyers: values.filter(b => b.orders > 1).length,
    quietBuyers: values.filter(b => b.latest < now - 90 * day).length,
    ...await Promise.all([
      rows(b => b.orders > 1, ([, a], [, b]) => b.orders - a.orders || b.latest - a.latest),
      rows(b => b.latest < now - 90 * day, ([, a], [, b]) => b.latest - a.latest),
    ]).then(([repeat, quiet]) => ({ repeat, quiet })),
  };
}
