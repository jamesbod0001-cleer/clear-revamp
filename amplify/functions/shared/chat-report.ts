import { createHash } from 'node:crypto';
import { fail } from './auth.utils';

/**
 * Scam-Fake-Staff and Scam-Off-Platform: the person on the other side of a deal chat is reported to Cleer. It puts a
 * case in front of staff with the deal and the reason; it moves no money and changes nothing on the deal. One case
 * per deal, person reporting and reason: reporting twice does not add a second.
 */
export const REPORT_REASONS = ['FAKE_STAFF', 'PAY_DIRECT', 'ACCOUNT_NUMBER', 'FAKE_ALERT'] as const;
export type ReportReason = typeof REPORT_REASONS[number];

const SUMMARY: Record<ReportReason, string> = {
  FAKE_STAFF: 'Reported in a deal chat: said they were Cleer staff',
  PAY_DIRECT: 'Reported in a deal chat: asked to be paid outside Cleer',
  ACCOUNT_NUMBER: 'Reported in a deal chat: shared bank details to be paid outside Cleer',
  // Scam-Fake-Alert "Report a fake alert": the seller of a deal that isn't paid was shown a bank alert or screenshot.
  FAKE_ALERT: 'Reported by the seller: showed a bank alert or screenshot as payment, but the deal is not paid',
};

export async function reportChatPerson(client: any, sub: string, p: { agreementId?: unknown; reason?: unknown }) {
  const reason = p.reason as ReportReason;
  if (typeof p.agreementId !== 'string' || !REPORT_REASONS.includes(reason)) fail('INVALID_REPORT');
  const { data: a, errors } = await client.models.Agreement.get({ id: p.agreementId });
  if (errors?.length) fail('LOOKUP_FAILED');
  const people: string[] = a?.participants ?? [];
  if (!a || !people.includes(sub)) fail('NOT_FOUND');
  // Only the seller can say they were shown a fake alert, and only while Cleer holds nothing for the deal.
  if (reason === 'FAKE_ALERT' && (a.recipientId !== sub || !['AWAITING_RECIPIENT', 'AWAITING_FUNDING'].includes(a.status))) fail('INVALID_REPORT');
  const reported = [a.senderId, a.recipientId].find((id: string | null) => id && id !== sub);
  if (!reported) fail('NOT_FOUND');
  const id = `REPORT-${a.id}-${sub}-${reason}`;
  const seen = await client.models.ExceptionCase.get({ id });
  if (seen.errors?.length) fail('LOOKUP_FAILED');
  if (!seen.data) {
    const made = await client.models.ExceptionCase.create({ id, kind: 'USER_REPORT', severity: 'HIGH', status: 'OPEN', agreementId: a.id, userId: reported,
      summary: SUMMARY[reason], suggestedAction: 'Read the deal chat. Warn or restrict the reported person; tell the person who reported what happened.', createdAt: new Date().toISOString() });
    if (made.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) fail('REPORT_FAILED', 'We couldn’t send your report. Try again.');
  }
  return { ok: true, reported: true };
}

export const SHOP_REPORT_REASONS = ['NOT_REAL', 'NOT_DELIVERED', 'PAY_OUTSIDE', 'OTHER'] as const;
const SHOP_SUMMARY: Record<typeof SHOP_REPORT_REASONS[number], string> = {
  NOT_REAL: 'Seller page reported: the shop or its items do not seem real',
  NOT_DELIVERED: 'Seller page reported: paid and did not get the item',
  PAY_OUTSIDE: 'Seller page reported: asked to pay outside Cleer',
  OTHER: 'Seller page reported',
};

/**
 * Trust-Public "Report this page": anyone, signed in or not, can report a seller page. One case per page and person
 * (or connection) and reason; reporting again adds nothing. It changes nothing on the shop until staff have looked.
 */
export async function reportShopPage(client: any, who: string, p: { handle?: unknown; slug?: unknown; reason?: unknown; note?: unknown }) {
  const handle = typeof p.handle === 'string' ? p.handle.toLowerCase() : '';
  const reason = (SHOP_REPORT_REASONS as readonly string[]).includes(String(p.reason)) ? p.reason as typeof SHOP_REPORT_REASONS[number] : 'OTHER';
  if (!/^[a-z0-9-]{3,24}$/.test(handle)) fail('NOT_FOUND', 'We could not find that seller page.');
  // A payment link's checkout (/p/<handle>/<slug>) is reported the same way, against the link's seller: a seller with
  // payment links need not have a shop.
  const slug = typeof p.slug === 'string' && /^[a-z0-9-]{1,80}$/i.test(p.slug) ? p.slug : null;
  let shop: { id: string; ownerId: string } | null = null;
  let page = `/s/${handle}`;
  if (slug) {
    const links = await client.models.PaymentLink.paymentLinkBySlug({ handle, slug: { eq: slug } });
    if (links.errors?.length) fail('LOOKUP_FAILED');
    const link = links.data?.[0];
    if (link) { shop = { id: `LINK-${link.id}`, ownerId: link.ownerId }; page = `/p/${handle}/${slug}`; }
  } else {
    const store = await client.models.Storefront.storefrontByHandle({ handle });
    if (store.errors?.length) fail('LOOKUP_FAILED');
    shop = store.data?.length === 1 ? store.data[0] : null;
  }
  if (!shop) fail('NOT_FOUND', 'We could not find that seller page.');
  const note = String(p.note ?? '').replace(/\s+/g, ' ').trim().slice(0, 280);
  const id = `SHOP-REPORT-${shop!.id}-${who}-${reason}`.replace(/[^A-Za-z0-9_-]/g, '').slice(0, 160);
  const seen = await client.models.ExceptionCase.get({ id });
  if (seen.errors?.length) fail('LOOKUP_FAILED');
  if (!seen.data) {
    const made = await client.models.ExceptionCase.create({ id, kind: 'USER_REPORT', severity: reason === 'OTHER' ? 'MEDIUM' : 'HIGH', status: 'OPEN', userId: shop!.ownerId,
      summary: `${SHOP_SUMMARY[reason]} (${page})${note ? `: ${note}` : ''}`,
      suggestedAction: 'Look at the seller page, its listings and recent deals. Pause the shop if it is not genuine.', createdAt: new Date().toISOString() });
    if (made.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) fail('REPORT_FAILED', 'We couldn’t send your report. Try again.');
  }
  return { ok: true, reported: true };
}

/**
 * Verify a link → "Report this link": anyone can send Cleer a link that pretends to be Cleer's (a look-alike domain, a
 * shortened link). One case per link and person; staff look and ask for the domain to be taken down. Only the link
 * itself is kept, cut to a sensible length, never anything about who sent it beyond the hashed caller.
 */
export async function reportSuspiciousLink(client: any, who: string, p: { url?: unknown; note?: unknown }) {
  const url = String(p.url ?? '').replace(/[\x00-\x1f\x7f]/g, '').trim().slice(0, 300);
  if (url.length < 4 || !/[a-z0-9-]\.[a-z]{2,}/i.test(url)) fail('INVALID_LINK', 'Paste the link you were sent.');
  const note = String(p.note ?? '').replace(/\s+/g, ' ').trim().slice(0, 280);
  const id = `LINK-REPORT-${createHash('sha256').update(url.toLowerCase()).digest('hex').slice(0, 24)}-${who}`.slice(0, 160);
  const seen = await client.models.ExceptionCase.get({ id });
  if (seen.errors?.length) fail('LOOKUP_FAILED');
  if (!seen.data) {
    const made = await client.models.ExceptionCase.create({ id, kind: 'SUSPICIOUS_LINK', severity: 'HIGH', status: 'OPEN',
      summary: `Link reported from Verify a link: ${url}${note ? ` (${note})` : ''}`,
      suggestedAction: 'Open the link only in a safe browser. If it copies Cleer, report the domain for takedown and warn customers.', createdAt: new Date().toISOString() });
    if (made.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) fail('REPORT_FAILED', 'We couldn’t send your report. Try again.');
  }
  return { ok: true, reported: true };
}
