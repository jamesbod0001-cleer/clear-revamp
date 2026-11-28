import { createHmac, timingSafeEqual } from 'node:crypto';
import { fail } from './auth.utils';
import type { Addr } from './providers/courier-provider';

/** What a seller may book: exactly the quote, price and addresses the server priced. */
/** price is the courier's own price; cover and markup are signed separately so booking charges exactly what was shown. */
export interface BoundQuote { a: string; s: string; provider: string; quoteId: string; price: number; cover?: number; markup?: number; pickup: Addr; dropoff: Addr; exp: number }
const QUOTE_TTL_MS = 30 * 60_000;
const keyOf = (secret: string) => createHmac('sha256', secret).update('courier-quote:v1').digest();
const mac = (secret: string, body: string) => createHmac('sha256', keyOf(secret)).update(body).digest('base64url');

/** Plain name/address/phone/lat/lng only, bounded, so a token can't smuggle arbitrary provider fields. */
export function cleanPlace(p: any): Addr {
  if (!p || typeof p !== 'object') fail('INVALID_ADDRESS', 'Enter pickup and delivery addresses.');
  const str = (v: any, max: number) => typeof v === 'string' && v.trim() ? v.trim().slice(0, max) : undefined;
  const num = (v: any, lim: number) => typeof v === 'number' && Number.isFinite(v) && Math.abs(v) <= lim ? v : undefined;
  const place = { name: str(p.name, 200), address: str(p.address, 300), state: str(p.state, 40), phone: str(p.phone, 20), lat: num(p.lat, 90), lng: num(p.lng, 180) };
  if (!place.name && !place.address) fail('INVALID_ADDRESS', 'Enter pickup and delivery addresses.');
  const clean = Object.fromEntries(Object.entries(place).filter(([, v]) => v !== undefined));
  return { ...clean, name: place.name ?? place.address! } as Addr;
}

export function signQuote(secret: string, q: Omit<BoundQuote, 'exp'>, providerExpiresAt?: string | null, now = Date.now()) {
  if (!secret) fail('QUOTES_UNAVAILABLE');
  const providerExp = providerExpiresAt ? Date.parse(providerExpiresAt) : NaN;
  const exp = Math.min(now + QUOTE_TTL_MS, Number.isFinite(providerExp) ? providerExp : Infinity);
  const body = Buffer.from(JSON.stringify({ ...q, exp })).toString('base64url');
  return `${body}.${mac(secret, body)}`;
}

export function verifyQuote(secret: string, token: unknown, agreementId: string, sellerId: string, now = Date.now()): BoundQuote {
  if (typeof token !== 'string' || token.length > 8000 || !secret) fail('QUOTE_REQUIRED', 'Get prices again before booking.');
  const [body, sig] = (token as string).split('.');
  const expected = body ? mac(secret, body) : '';
  if (!sig || sig.length !== expected.length || !timingSafeEqual(Buffer.from(sig), Buffer.from(expected))) fail('QUOTE_INVALID', 'Get prices again before booking.');
  let q: BoundQuote;
  try { q = JSON.parse(Buffer.from(body, 'base64url').toString()); } catch { fail('QUOTE_INVALID', 'Get prices again before booking.'); }
  if (q!.a !== agreementId || q!.s !== sellerId) fail('QUOTE_INVALID', 'Get prices again before booking.');
  if (!(q!.exp > now)) fail('QUOTE_EXPIRED', 'These prices have expired. Get prices again.');
  return q!;
}
