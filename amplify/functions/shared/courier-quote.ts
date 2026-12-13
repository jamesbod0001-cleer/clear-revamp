import { RULES } from './rules';
import { createHmac, timingSafeEqual, createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import { fail } from './auth.utils';
import type { Addr } from './providers/courier-provider';
import { nigerianState } from './nigerian-states';
import { normalisePostcode, postcodeMessage, postcodeProblem } from './abroad-address';

/** What a seller may book: exactly the quote, price and addresses the server priced. */
/** price is the courier's own price; cover and markup are signed separately so booking charges exactly what was shown. */
/**
 * When the buyer's address is held by the server (deliveryDropoff), the token carries only the area and `dh`, a hash
 * of the full address; booking reads the address from the deal and checks it against `dh`. Tokens are readable.
 */
export interface BoundQuote { a: string; s: string; provider: string; quoteId: string; price: number; cover?: number; markup?: number; pickup: Addr; dropoff: Addr; dh?: string; exp: number;
  /** What is needed to ask the same courier again if the price expires while someone pays: service, weight, value, size. */
  svc?: string; w?: number; v?: number; dm?: { length: number; width: number; height: number };
  /** Set by verifyQuote(…, allowExpired) when the price is past its time and must be asked again before booking. */
  expired?: boolean }
/** How long after a price expires it can still be re-asked at booking (the seller may take a while to pay a difference). */
export const REQUOTE_WINDOW_MS = 24 * 3_600_000;
const QUOTE_TTL_MS = RULES.delivery.quoteHoldMs;
const keyOf = (secret: string) => createHmac('sha256', secret).update('courier-quote:v1').digest();
const mac = (secret: string, body: string) => createHmac('sha256', keyOf(secret)).update(body).digest('base64url');

/** Plain name/address/phone/lat/lng only, bounded, so a token can't smuggle arbitrary provider fields. */
/** A Nigerian mobile number as +234..., or undefined. Couriers here only call local numbers. */
export function nigerianPhone(v: unknown): string | undefined {
  const d = String(v ?? '').replace(/[^\d+]/g, '');
  // Also 803 555 1234 typed after a "+234" prefix shown in the field.
  const local = d.startsWith('+234') ? `0${d.slice(4)}` : d.startsWith('234') ? `0${d.slice(3)}` : /^[789]\d{9}$/.test(d) ? `0${d}` : d;
  return /^0[789]\d{9}$/.test(local) ? `+234${local.slice(1)}` : undefined;
}

export function cleanPlace(p: any): Addr {
  if (!p || typeof p !== 'object') fail('INVALID_ADDRESS', 'Enter pickup and delivery addresses.');
  const str = (v: any, max: number) => typeof v === 'string' && v.trim() ? v.trim().slice(0, max) : undefined;
  const num = (v: any, lim: number) => typeof v === 'number' && Number.isFinite(v) && Math.abs(v) <= lim ? v : undefined;
  const place = { name: str(p.name, 200), address: str(p.address, 300), state: str(p.state, 40), phone: str(p.phone, 20), contactName: str(p.contactName, 80), lat: num(p.lat, 90), lng: num(p.lng, 180),
    country: str(p.country, 2)?.toUpperCase(), city: str(p.city, 80), postcode: str(p.postcode, 12), email: str(p.email, 120), altPhone: str(p.altPhone, 20), landmark: str(p.landmark, 120) };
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

export function verifyQuote(secret: string, token: unknown, agreementId: string, sellerId: string, now = Date.now(), allowExpired = false): BoundQuote {
  if (typeof token !== 'string' || token.length > 8000 || !secret) fail('QUOTE_REQUIRED', 'Get prices again before booking.');
  const [body, sig] = (token as string).split('.');
  const expected = body ? mac(secret, body) : '';
  if (!sig || sig.length !== expected.length || !timingSafeEqual(Buffer.from(sig), Buffer.from(expected))) fail('QUOTE_INVALID', 'Get prices again before booking.');
  let q: BoundQuote;
  try { q = JSON.parse(Buffer.from(body, 'base64url').toString()); } catch { fail('QUOTE_INVALID', 'Get prices again before booking.'); }
  if (q!.a !== agreementId || q!.s !== sellerId) fail('QUOTE_INVALID', 'Get prices again before booking.');
  if (!(q!.exp > now)) {
    if (allowExpired && q!.svc && q!.w && now - q!.exp < REQUOTE_WINDOW_MS) return { ...q!, expired: true };
    fail('QUOTE_EXPIRED', 'These prices have expired. Get prices again.');
  }
  return q!;
}

/**
 * A price shown to a buyer BEFORE they pay. It is tied to what is being bought, who is buying, the seller, the parcel
 * and the drop-off, and to a hash of the pickup address: the address itself never goes in, because the token is readable.
 * A different signing key from booking quotes, so one kind can never be used as the other.
 */
export interface PreQuote {
  v: 2; k: 'listing' | 'agreement' | 'paymentLink' | 'recipient'; id: string; n: number; b: string; s: string;
  /** The item value it was priced for, when the server could not look that up itself (a deal not created yet). */
  val?: number;
  provider: string; service: string; price: number; cover: number; markup: number; eta?: number;
  weightKg: number; dims?: { length: number; width: number; height: number }; dropoff: Addr; ph: string; exp: number;
  /**
   * 'S' when the SELLER was shown this price (they pick the courier on a deal the buyer made). Such a token never
   * carries the buyer's address: `dropoff` holds the area only and `dh` binds it to the address the server holds.
   */
  by?: 'S'; dh?: string;
}
const preKeyOf = (secret: string) => createHmac('sha256', secret).update('courier-prequote:v2').digest();
const preMac = (secret: string, body: string) => createHmac('sha256', preKeyOf(secret)).update(body).digest('base64url');

export const pickupHash = (secret: string, pickup: Addr) =>
  preMac(secret, `pickup:${JSON.stringify([pickup.name, pickup.address ?? null, pickup.state ?? null, pickup.lat ?? null, pickup.lng ?? null, pickup.phone ?? null])}`);

/** Binds a seller's price to the buyer's address without putting the address in the (readable) token. */
export const dropoffHash = (secret: string, d: Addr) =>
  preMac(secret, `dropoff:${JSON.stringify([d.name, d.address ?? null, d.state ?? null, d.country ?? null, d.city ?? null, d.postcode ?? null, d.phone ?? null])}`);

const atRestKey = (secret: string) => createHmac('sha256', secret).update('dropoff-at-rest:v1').digest();
/**
 * The buyer's address as it is stored on the deal: AES-256-GCM with a key only the server holds, so the seller (who
 * can read the deal) never sees it. `openAddress` also reads plain JSON from before this existed.
 */
export function sealAddress(secret: string, d: Addr): string {
  if (!secret) fail('UNAVAILABLE', 'Addresses can’t be saved right now. Try again shortly.');
  const iv = randomBytes(12), c = createCipheriv('aes-256-gcm', atRestKey(secret), iv);
  const body = Buffer.concat([c.update(JSON.stringify(d), 'utf8'), c.final()]);
  return `enc:v1:${Buffer.concat([iv, c.getAuthTag(), body]).toString('base64url')}`;
}
export function openAddress(secret: string, raw: unknown): Addr | null {
  if (!raw) return null;
  try {
    if (typeof raw === 'string' && raw.startsWith('enc:v1:')) {
      const b = Buffer.from(raw.slice(7), 'base64url'), d = createDecipheriv('aes-256-gcm', atRestKey(secret), b.subarray(0, 12));
      d.setAuthTag(b.subarray(12, 28));
      return cleanPlace(JSON.parse(Buffer.concat([d.update(b.subarray(28)), d.final()]).toString('utf8')));
    }
    return cleanPlace(typeof raw === 'string' ? JSON.parse(raw) : raw);
  } catch { return null; }
}

/** The buyer's address as it may travel in a token the seller can read: the area plus a hash of the whole. */
export const sealDropoff = (secret: string, d: Addr) => ({
  dropoff: { name: dropoffArea(d) || 'Buyer', state: d.state, ...(d.country ? { country: d.country, city: d.city } : {}) } as Addr,
  dh: dropoffHash(secret, d),
});

/** What the seller is told about where the item goes: the area, never the street or phone. */
export const dropoffArea = (d: Addr) => d.country && d.country !== 'NG'
  ? [d.city, countryName(d.country)].filter(Boolean).join(', ')
  : (d.state ?? '');

export function signPrequote(secret: string, q: Omit<PreQuote, 'exp' | 'v'>, providerExpiresAt?: string | null, now = Date.now()) {
  if (!secret) fail('QUOTES_UNAVAILABLE');
  const providerExp = providerExpiresAt ? Date.parse(providerExpiresAt) : NaN;
  const exp = Math.min(now + QUOTE_TTL_MS, Number.isFinite(providerExp) ? providerExp : Infinity);
  const body = Buffer.from(JSON.stringify({ ...q, v: 2, exp })).toString('base64url');
  return `${body}.${preMac(secret, body)}`;
}

export function verifyPrequote(secret: string, token: unknown, now = Date.now()): PreQuote {
  const again = 'Check delivery prices again.';
  if (typeof token !== 'string' || token.length > 8000 || !secret) fail('QUOTE_REQUIRED', again);
  const [body, sig] = (token as string).split('.');
  const expected = body ? preMac(secret, body) : '';
  if (!sig || sig.length !== expected.length || !timingSafeEqual(Buffer.from(sig), Buffer.from(expected))) fail('QUOTE_INVALID', again);
  let q: PreQuote;
  try { q = JSON.parse(Buffer.from(body, 'base64url').toString()); } catch { fail('QUOTE_INVALID', again); }
  if (q!.v !== 2 || !(q!.price > 0)) fail('QUOTE_INVALID', again);
  if (!(q!.exp > now)) fail('QUOTE_EXPIRED', 'These delivery prices have expired. Check them again.');
  return q!;
}

/** A pickup address a courier can use: a street, a state and a phone that works. */
/**
 * The one check for an address a courier will use, wherever it is saved or priced: a real street and area, a state
 * couriers recognise, and a Nigerian phone number they can call (couriers here only call local numbers). Every
 * courier's own requirements are met here, so a booking is never refused at the last step for something that could
 * have been fixed when the address was entered. The phone may come from `phoneFallback` (the person's own Cleer number)
 * when none was typed. Errors name the field and keep each place's own code.
 */
export function courierPlace(raw: unknown, opts: { role: 'PICKUP' | 'DROPOFF'; phoneFallback?: unknown; code?: string }): Addr {
  const { country, city: _c, postcode: _p, email: _e, ...place } = cleanPlace(raw);
  const code = opts.code ?? (opts.role === 'PICKUP' ? 'INVALID_PICKUP' : 'INVALID_ADDRESS');
  if (country && country !== 'NG') fail(code, 'This address is outside Nigeria. Choose “Shipped abroad” instead.');
  const where = opts.role === 'PICKUP' ? 'pickup' : 'delivery';
  if (!place.address || place.address.length < 8) fail(code, `Enter the ${where} street and area, for example “12 Allen Avenue, Ikeja”.`);
  const state = nigerianState(place.state);
  if (!state) fail(code, `Choose the ${where} state.`);
  const typed = (place.phone ?? '').trim();
  const phone = typed ? nigerianPhone(typed) : nigerianPhone(opts.phoneFallback);
  if (!phone) {
    fail(opts.role === 'PICKUP' ? code : 'INVALID_PHONE', opts.role === 'PICKUP'
      ? 'Enter a Nigerian phone number the courier can call you on for pickup, like 0803 123 4567.'
      : 'Enter the buyer’s Nigerian phone number for the courier, like 0803 123 4567.');
  }
  return { ...place, state: state!, phone: phone! };
}

/** Countries a parcel can go to from Nigeria through Cleer, with whether the post uses a postcode. */
export const ABROAD_COUNTRIES: Record<string, { name: string; postcode: boolean }> = {
  GB: { name: 'United Kingdom', postcode: true }, US: { name: 'United States', postcode: true }, CA: { name: 'Canada', postcode: true },
  IE: { name: 'Ireland', postcode: true }, DE: { name: 'Germany', postcode: true }, FR: { name: 'France', postcode: true },
  NL: { name: 'Netherlands', postcode: true }, BE: { name: 'Belgium', postcode: true }, IT: { name: 'Italy', postcode: true },
  ES: { name: 'Spain', postcode: true }, SE: { name: 'Sweden', postcode: true }, NO: { name: 'Norway', postcode: true },
  FI: { name: 'Finland', postcode: true }, DK: { name: 'Denmark', postcode: true }, CH: { name: 'Switzerland', postcode: true },
  AU: { name: 'Australia', postcode: true }, NZ: { name: 'New Zealand', postcode: true }, AE: { name: 'United Arab Emirates', postcode: false },
  QA: { name: 'Qatar', postcode: false }, SA: { name: 'Saudi Arabia', postcode: true }, ZA: { name: 'South Africa', postcode: true },
  GH: { name: 'Ghana', postcode: false }, KE: { name: 'Kenya', postcode: true }, CN: { name: 'China', postcode: true },
};
export const countryName = (iso: string) => ABROAD_COUNTRIES[iso]?.name ?? iso;

/** An international phone number as +<country code><number>, or undefined. Not a Nigerian number. */
export function internationalPhone(v: unknown): string | undefined {
  const d = String(v ?? '').replace(/[^\d+]/g, '');
  const e = d.startsWith('00') ? `+${d.slice(2)}` : d;
  return /^\+[1-9]\d{7,14}$/.test(e) && !e.startsWith('+234') ? e : undefined;
}

/**
 * The check for a delivery address outside Nigeria: a supported country, street, city, a postcode where that country
 * uses one, and an international phone the carrier can reach (an email as well where given). Kept apart from the
 * Nigerian check so neither loosens the other.
 */
export function courierPlaceAbroad(raw: unknown): Addr {
  const place = cleanPlace(raw);
  const code = 'INVALID_ADDRESS';
  const c = place.country && ABROAD_COUNTRIES[place.country];
  if (!c) fail(code, 'Choose the country it is going to.');
  if (!place.address || place.address.length < 5) fail(code, 'Enter the street address.');
  if (!place.city) fail(code, 'Enter the town or city.');
  // Countries with their own format (US ZIP against the state, Canadian A1A 1A1, German PLZ, UK) are checked as the
  // carrier would; the rest for sensible characters only (shared/abroad-address.ts).
  if ((c as any).postcode) {
    const problem = postcodeProblem(place.country!, place.postcode, place.state);
    if (problem) fail(code, postcodeMessage(place.country!, problem));
    place.postcode = normalisePostcode(place.country!, place.postcode);
  }
  const phone = internationalPhone(place.phone);
  if (!phone) fail('INVALID_PHONE', 'Enter the receiver’s phone number with the country code, like +44 7700 900123.');
  if (place.email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(place.email)) fail(code, 'Check the email address.');
  return { ...place, state: place.state ?? place.city, phone: phone! };
}

/** The delivery address for a deal, by where it is going. */
export function dropoffPlace(raw: unknown, opts: { abroad: boolean; phoneFallback?: unknown }): Addr {
  if (opts.abroad) return courierPlaceAbroad(raw);
  const place = courierPlace(raw, { role: 'DROPOFF', phoneFallback: opts.phoneFallback });
  // A second number for the courier to try when the first is off is common here; it must be Nigerian too.
  const alt = place.altPhone ? nigerianPhone(place.altPhone) : undefined;
  if (place.altPhone && !alt) fail('INVALID_PHONE', 'Check the second phone number, like 0803 123 4567.');
  const { altPhone: _a, ...rest } = place;
  return alt ? { ...rest, altPhone: alt } : rest;
}

/** A pickup address saved for later bookings (shop, payment link, a seller's default): the same check as at booking. */
export function cleanPickup(raw: unknown): Addr {
  return courierPlace(raw, { role: 'PICKUP' });
}

/** Packed weight (0.1 to 50 kg) and, optionally, length, width and height in centimetres. */
export function cleanParcel(p: any): { weightKg: number; dims?: { length: number; width: number; height: number } } {
  const weightKg = Number(p?.weightKg);
  if (!(weightKg >= 0.1 && weightKg <= 50)) fail('INVALID_PARCEL', 'Enter the packed weight in kilograms, between 0.1 and 50.');
  const d = p?.dimensions ?? p?.dims;
  if (d == null) return { weightKg: Math.round(weightKg * 100) / 100 };
  if ([d.length, d.width, d.height].some((v: unknown) => typeof v !== 'number' || !Number.isFinite(v) || v < 1 || v > 200)) {
    fail('INVALID_PARCEL', 'Enter the parcel length, width and height in centimetres, between 1 and 200.');
  }
  return { weightKg: Math.round(weightKg * 100) / 100, dims: { length: Math.round(d.length), width: Math.round(d.width), height: Math.round(d.height) } };
}
