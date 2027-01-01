import { listAll } from './list-all';
import { mapLimit } from './map-limit';

/**
 * Seller card figures, from funded Cleer deals in the last 12 months only. A figure is null until there is enough
 * history to be fair: a new seller shows "—", never a flattering 0%.
 */
const DAY = 86_400_000;
export const SELLER_CARD = { minDealsForDisputes: 5, minDeliveries: 3, deliveriesSampled: 20 } as const;

export async function sellerCardFigures(client: any, sellerId: string, now = Date.now()): Promise<{ disputedPercent: number | null; avgDeliveryDays: number | null }> {
  const since = new Date(now - 365 * DAY).toISOString();
  const rows = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate({ recipientId: sellerId, createdAt: { ge: since } }, { nextToken }));
  const funded = rows.filter(a => a.recipientId === sellerId && a.fundedAt && a.createdAt >= since && !a.serviceKind);
  const disputed = funded.filter(a => a.activeDisputeId || a.status === 'DISPUTED' || /^DISPUTE:/.test(a.statusReason ?? ''));
  const disputedPercent = funded.length >= SELLER_CARD.minDealsForDisputes ? Math.round(disputed.length / funded.length * 1000) / 10 : null;

  const shipped = funded.filter(a => a.activeShipmentId).sort((a, b) => String(b.fundedAt).localeCompare(String(a.fundedAt))).slice(0, SELLER_CARD.deliveriesSampled);
  const days: number[] = [];
  const shipments = await mapLimit(shipped, 8, async a => (await client.models.Shipment.get({ id: a.activeShipmentId })).data);
  for (const [i, a] of shipped.entries()) {
    const s = shipments[i];
    const delivered = Date.parse(s?.deliveredAt ?? s?.confirmedAt ?? '');
    const paid = Date.parse(a.fundedAt);
    if (Number.isFinite(delivered) && Number.isFinite(paid) && delivered >= paid) days.push((delivered - paid) / DAY);
  }
  const avgDeliveryDays = days.length >= SELLER_CARD.minDeliveries ? Math.round(days.reduce((t, d) => t + d, 0) / days.length * 10) / 10 : null;
  return { disputedPercent, avgDeliveryDays };
}
