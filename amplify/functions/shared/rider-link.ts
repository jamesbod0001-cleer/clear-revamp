import { RULES } from './rules';
import { randomBytes } from 'node:crypto';
import { sha256 } from './proof-chain';
import { fail } from './auth.utils';

/** How long a rider link works without being opened. Each use pushes it on again, up to RIDER_LINK_MAX_DAYS (renewRiderLink). */
export const RIDER_LINK_DAYS = RULES.delivery.riderLinkDays;
const DAY = 86_400_000;

/** A fresh bearer link to the rider page for one shipment. Only the hash of the token is stored. */
export async function issueRiderLink(client: any, s: any) {
  const base = process.env.RIDER_GATEWAY_URL;
  if (!base || !base.startsWith('https://')) fail('RIDER_LINK_UNAVAILABLE');
  const token = randomBytes(32).toString('base64url');
  const r = await client.models.RiderAccess.create({ id: sha256(token), shipmentId: s.id, phone: s.riderPhone, expiresAt: new Date(Date.now() + RIDER_LINK_DAYS * DAY).toISOString() });
  if (r.errors?.length || !r.data) fail('LINK_FAILED');
  return `${base}#${token}`;
}

/** However often it is opened, a rider link stops working this long after it was made. */
export const RIDER_LINK_MAX_DAYS = 30;

/** The latest moment a link may be pushed on to (ms), or 0 when its start is unknown and it must not be renewed. */
export function riderLinkEndsMs(link: { createdAt?: string | null }): number {
  const made = Date.parse(link.createdAt ?? '');
  return Number.isFinite(made) ? made + RIDER_LINK_MAX_DAYS * DAY : 0;
}

/**
 * A link in use keeps working: once a day at most, opening it moves its expiry a week on, but never past
 * RIDER_LINK_MAX_DAYS from the day it was made. A forwarded or stolen link therefore dies on its own. Best effort.
 */
export async function renewRiderLink(client: any, link: any, now = Date.now()) {
  const left = Date.parse(link.expiresAt) - now;
  if (!(left < (RIDER_LINK_DAYS - 1) * DAY)) return;
  const next = Math.min(now + RIDER_LINK_DAYS * DAY, riderLinkEndsMs(link));
  if (!(next > Date.parse(link.expiresAt))) return;
  try { await client.models.RiderAccess.update({ id: link.id, expiresAt: new Date(next).toISOString() }); } catch { /* the old expiry still stands */ }
}
