/**
 * What one payment link has brought in, from the seller's own deals: orders paid, money received, money held now, and
 * where the buyers came from. Pure: growth-action reads the deals and passes them in.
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

export function linkSales(linkId: string, deals: { paymentLinkId?: string | null; status?: string | null; amount?: number | null; paymentLinkChannel?: string | null }[]) {
  let orders = 0, received = 0, held = 0;
  const byChannel: Record<string, { orders: number; amount: number }> = {};
  for (const d of deals) {
    if (d.paymentLinkId !== linkId) continue;
    const status = String(d.status ?? '');
    const amount = Number(d.amount ?? 0) || 0;
    if (status !== 'RELEASED' && !HELD.has(status)) continue;
    orders++;
    if (status === 'RELEASED') received = kobo(received + amount); else held = kobo(held + amount);
    const ch = linkChannel(d.paymentLinkChannel);
    byChannel[ch] = { orders: (byChannel[ch]?.orders ?? 0) + 1, amount: kobo((byChannel[ch]?.amount ?? 0) + amount) };
  }
  return { orders, received, held, byChannel: Object.entries(byChannel).map(([channel, v]) => ({ channel, ...v })).sort((a, b) => b.amount - a.amount) };
}
