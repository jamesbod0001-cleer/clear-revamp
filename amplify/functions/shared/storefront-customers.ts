import { listAll } from './list-all';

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

export async function storefrontCustomers(client: any, sellerId: string, now = Date.now()) {
  const since = new Date(now - 365 * day).toISOString();
  const agreements = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate({ recipientId: sellerId, createdAt: { ge: since } }, {
      filter: { status: { eq: 'RELEASED' }, storefrontListingId: { attributeExists: true } }, nextToken,
    }));
  const customers = new Map<string, { orders: number; latest: number }>();
  for (const order of agreements) {
    if (order.status !== 'RELEASED' || order.recipientId !== sellerId || !order.senderId ||
        order.senderId === sellerId || !order.storefrontListingId || order.cancelledAt ||
        /^(SPLIT:|DISPUTE:)/.test(order.statusReason ?? '')) continue;
    const at = Date.parse(order.fundedAt ?? order.createdAt);
    if (!Number.isFinite(at) || at < now - 365 * day || at > now) continue;
    const prior = customers.get(order.senderId);
    customers.set(order.senderId, { orders: (prior?.orders ?? 0) + 1, latest: Math.max(prior?.latest ?? at, at) });
  }
  const values = [...customers.values()];
  return {
    buyers: values.length,
    repeatBuyers: values.filter(b => b.orders > 1).length,
    quietBuyers: values.filter(b => b.latest < now - 90 * day).length,
  };
}
