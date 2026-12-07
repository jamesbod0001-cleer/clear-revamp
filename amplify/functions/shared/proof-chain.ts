import { createHash, createHmac, randomBytes, randomInt, timingSafeEqual } from 'node:crypto';

export const sha256 = (s: string) => createHash('sha256').update(s).digest('hex');

/**
 * Only the rider or the courier says where the parcel is. A seller's or buyer's own position on their proof events
 * is kept on the event as evidence, and never becomes the shipment's "last location".
 */
export const fromCarrier = (source: string) => source === 'COURIER_API' || source.startsWith('RIDER_');

/** Appends a DeliveryEvent whose hash covers the previous event → tamper-evident proof chain. */
export async function appendDeliveryEvent(client: any, shipment: any, ev: {
  type: string; source: string; actorId?: string; note?: string; mediaKeys?: string[];
  lat?: number; lng?: number; accuracyM?: number; occurredAt?: string;
}) {
  const occurredAt = ev.occurredAt ?? new Date().toISOString();
  const prevHash = shipment.lastEventHash ?? '';
  const body = JSON.stringify({ s: shipment.id, t: ev.type, src: ev.source, a: ev.actorId ?? null, n: ev.note ?? null, m: ev.mediaKeys ?? [], lat: ev.lat ?? null, lng: ev.lng ?? null, at: occurredAt });
  const hash = sha256(prevHash + body);
  const { data, errors } = await client.models.DeliveryEvent.create({
    shipmentId: shipment.id, agreementId: shipment.agreementId, ...ev, occurredAt, prevHash, hash,
    participants: shipment.participants, createdAt: new Date().toISOString(),
  });
  if (errors?.length) throw new Error(`DeliveryEvent create failed: ${errors[0].message}`);
  const patch: any = { id: shipment.id, lastEventHash: hash };
  if (ev.lat != null && ev.lng != null && fromCarrier(ev.source)) Object.assign(patch, { lastLat: ev.lat, lastLng: ev.lng, lastLocationAt: occurredAt });
  await client.models.Shipment.update(patch);
  shipment.lastEventHash = hash;
  return data;
}

/** Re-computes the chain; used by admin "Verify proof chain". */
export function verifyChain(events: any[]) {
  let prev = '';
  for (const e of [...events].sort((a, b) => a.occurredAt.localeCompare(b.occurredAt))) {
    const body = JSON.stringify({ s: e.shipmentId, t: e.type, src: e.source, a: e.actorId ?? null, n: e.note ?? null, m: e.mediaKeys ?? [], lat: e.lat ?? null, lng: e.lng ?? null, at: e.occurredAt });
    if (e.prevHash !== prev || sha256(prev + body) !== e.hash) return { ok: false, brokenAt: e.id };
    prev = e.hash;
  }
  return { ok: true };
}

export const sixDigitCode = () => String(randomInt(0, 1_000_000)).padStart(6, '0');
const REF_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
export const riderRef = () => Array.from({ length: 6 }, () => REF_ALPHABET[randomInt(0, REF_ALPHABET.length)]).join('');

/** Keyed so a stored hash can't be brute-forced: a six-digit code has only a million values. */
const saltedCodeHash = (code: string, key: string, salt: string) =>
  `h2:${salt}:${createHmac('sha256', key).update(`${salt}:${code}`).digest('hex')}`;

export const hashHandoverCode = (code: string, key: string) =>
  saltedCodeHash(code, key, randomBytes(16).toString('hex'));

export function handoverCodeMatches(input: string, stored: string | null | undefined, key: string) {
  if (!stored) return false;
  const code = input.trim();
  const expected = stored.startsWith('h2:')
    ? saltedCodeHash(code, key, stored.split(':')[1])
    : stored.startsWith('h1:') ? `h1:${createHmac('sha256', key).update(code).digest('hex')}` : sha256(code);
  const a = Buffer.from(expected), b = Buffer.from(stored);
  return a.length === b.length && timingSafeEqual(a, b);
}

export function codeMatches(input: string, hash?: string | null) {
  if (!hash) return false;
  const a = Buffer.from(sha256(input.trim())), b = Buffer.from(hash);
  return a.length === b.length && timingSafeEqual(a, b);
}
