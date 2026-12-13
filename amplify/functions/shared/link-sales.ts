/**
 * What one payment link has brought in, from the seller's own deals: orders paid, money received, money held now, and
 * where this month's buyers came from (PayBtn-8). Pure: pay-code-actions reads the deals and passes them in.
 */
const HELD = new Set(['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'DISPUTED']);
const kobo = (n: number) => Math.round(n * 100) / 100;

export const LINK_CHANNELS = ['VIDEO', 'PICTURE', 'WEBSITE', 'STATUS', 'CODE', 'QR', 'LINK'] as const;
export type LinkChannel = typeof LINK_CHANNELS[number];

/** The channel a checkout says it came from, or LINK when it doesn't say (a plain shared link). */
export const linkChannel = (raw: unknown): LinkChannel => {
  const c = String(raw ?? '').toUpperCase();
  return (LINK_CHANNELS as readonly string[]).includes(c) ? c as LinkChannel : 'LINK';
};

type LinkDeal = {
  id?: string | null; paymentLinkId?: string | null; status?: string | null; amount?: number | null; paymentLinkChannel?: string | null;
  createdAt?: string | null; activeShipmentId?: string | null; deliveryDropoffArea?: string | null; deliveryChoice?: string | null;
  deliveryMethod?: string | null; deliveryFee?: number | null; senderId?: string | null; fundedAt?: string | null;
};

/** When the buyer paid. Older deals carry no paid time, so those fall back to when the deal was made. */
const paidTime = (d: LinkDeal) => d.fundedAt ?? d.createdAt ?? null;

/** Nigeria has no daylight saving: Lagos is always UTC+1. "This month" is the seller's month, not the server's. */
const LAGOS_MS = 60 * 60 * 1000;
export const lagosMonth = (iso: string | number | Date) => new Date(new Date(iso).getTime() + LAGOS_MS).toISOString().slice(0, 7);

/** `now` sets "this month" for the channel split; without it every paid order counts (older callers, tests). */
export function linkSales(linkId: string, deals: LinkDeal[], now?: string) {
  const month = now ? lagosMonth(now) : null;
  let orders = 0, received = 0, held = 0;
  const byChannel: Record<string, { orders: number; amount: number }> = {};
  for (const d of deals) {
    if (d.paymentLinkId !== linkId) continue;
    const status = String(d.status ?? '');
    const amount = Number(d.amount ?? 0) || 0;
    if (status !== 'RELEASED' && !HELD.has(status)) continue;
    orders++;
    if (status === 'RELEASED') received = kobo(received + amount); else held = kobo(held + amount);
    const paid = paidTime(d);
    if (month && (!paid || lagosMonth(paid) !== month)) continue;
    const ch = linkChannel(d.paymentLinkChannel);
    byChannel[ch] = { orders: (byChannel[ch]?.orders ?? 0) + 1, amount: kobo((byChannel[ch]?.amount ?? 0) + amount) };
  }
  return { orders, received, held, byChannel: Object.entries(byChannel).map(([channel, v]) => ({ channel, ...v })).sort((a, b) => b.amount - a.amount) };
}

/**
 * PayBtn-8: orders from this link that are paid and held but not sent yet, newest first. The seller sees the buyer's
 * area (never the full address: the server keeps that sealed for the rider) and how the buyer chose delivery.
 */
export function waitingOrders(linkId: string, deals: LinkDeal[], max = 3) {
  return deals
    .filter(d => d.paymentLinkId === linkId && d.status === 'FUNDED' && !d.activeShipmentId && d.id)
    .sort((a, b) => String(paidTime(b) ?? '').localeCompare(String(paidTime(a) ?? '')))
    .slice(0, max)
    .map(d => ({
      id: String(d.id), amount: Number(d.amount ?? 0) || 0, channel: linkChannel(d.paymentLinkChannel), area: d.deliveryDropoffArea ?? null,
      deliveryMethod: d.deliveryMethod ?? null, deliveryChoice: d.deliveryChoice ?? null, deliveryFee: Number(d.deliveryFee ?? 0) || 0,
      paidAt: paidTime(d), buyerId: d.senderId ?? null,
    }));
}
