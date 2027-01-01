/**
 * Provider-agnostic courier layer. Enable providers with COURIER_PROVIDERS="gig,kwik,sendbox" etc.
 * Each adapter maps the vendor's API to these 4 calls + webhook parsing. 'mock' simulates a courier for sandbox.
 */
export type ShipStatus = 'BOOKED' | 'PICKED_UP' | 'IN_TRANSIT' | 'OUT_FOR_DELIVERY' | 'DELIVERED' | 'FAILED' | 'CANCELLED';
/** country is ISO-2 and set only for an address outside Nigeria; city and postcode are used abroad. */
export interface Addr { name: string; address?: string; state?: string; lat?: number; lng?: number; phone?: string; contactName?: string; country?: string; city?: string; postcode?: string; email?: string; altPhone?: string }
/**
 * One price. `carrier` is set only by a marketplace adapter (Shipbubble): the courier who actually carries the parcel,
 * which is what people should see. `provider` and `serviceName` stay the internal identity used to re-price and book.
 */
export interface Quote { provider: string; serviceName: string; price: number; etaHours?: number; quoteId: string; expiresAt?: string; carrier?: string }

/**
 * What the buyer or seller reads on a price: the courier who carries it, and a line under it. A marketplace price is
 * named by its own courier and marked "Via <marketplace>", so the same courier priced directly and through Shipbubble
 * shows as two clear choices rather than one name twice.
 */
export function quoteLabel(q: Pick<Quote, 'serviceName' | 'carrier'>, providerName: string): { providerName: string; serviceName: string } {
  return q.carrier ? { providerName: q.carrier, serviceName: `Via ${providerName}` } : { providerName, serviceName: q.serviceName };
}
export interface ParcelDimensions { length: number; width: number; height: number }
export interface Booking { providerRef: string; trackingUrl?: string; eta?: string }
export interface CourierUpdate { providerRef: string; status: ShipStatus; lat?: number; lng?: number; note?: string; occurredAt: string; podPhotoUrl?: string;
  /** The courier says the parcel went back to the sender (reported as FAILED, with this set). */
  returned?: boolean }
/** Minutes between the practice courier's steps on testing: booked → collected → on the way → out for delivery → delivered. */
export const PRACTICE_STEP_MIN = 10;
export const PRACTICE_STEPS: ShipStatus[] = ['BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY', 'DELIVERED'];
/** The practice courier's step after `status`, or null once it is delivered (or was never on this path). */
export const nextPracticeStep = (status: string): ShipStatus | null => {
  const i = PRACTICE_STEPS.indexOf(status as ShipStatus);
  return i < 0 || i >= PRACTICE_STEPS.length - 1 ? null : PRACTICE_STEPS[i + 1];
};
/** Where a practice parcel booked at `bookedAt` is now. A ref ending in "R" is one that fails and comes back. */
export function practiceTrack(ref: string, now = Date.now()): CourierUpdate | null {
  const m = /^MOCK(\d{10,})(R?)$/.exec(ref);
  if (!m) return null;
  const booked = Number(m[1]), step = Math.floor((now - booked) / (PRACTICE_STEP_MIN * 60_000));
  if (step < 1) return null;
  const at = (n: number) => new Date(booked + n * PRACTICE_STEP_MIN * 60_000).toISOString();
  if (m[2] === 'R' && step >= 3) return { providerRef: ref, status: 'FAILED', returned: step >= 5, note: step >= 5 ? 'Returned to sender' : 'Delivery attempt failed', occurredAt: at(Math.min(step, 5)) };
  const i = Math.min(step, PRACTICE_STEPS.length - 1);
  return { providerRef: ref, status: PRACTICE_STEPS[i], occurredAt: at(i) };
}

/**
 * What a courier can promise. Unknown values stay undefined and the router treats them cautiously:
 * an unknown liability cap is never assumed to be high, and unconfirmed handover-code support is never assumed.
 */
export interface CourierCapabilities {
  sameDay?: boolean;
  coldBox?: boolean;
  international?: boolean;
  /** Accepts the buyer's one-time code at the door. Unconfirmed couriers fall back to courier proof plus buyer confirmation. */
  handoverCode?: boolean;
  podPhoto?: boolean;
  maxDistanceKm?: number;
  /** Cover included in the courier's price: the most it pays for a lost or damaged parcel, in naira. */
  liabilityCapNgn?: number;
  /**
   * Extra cover the courier sells, cheapest first wins. Declare this ONLY when the adapter's book() buys it from
   * meta.coverNgn; otherwise Cleer would charge buyers for cover that was never bought.
   */
  coverOptions?: Array<{ maxNgn: number; flatNgn?: number; rate?: number }>;
  /** What the courier returns as proof of delivery; it decides how quickly escrow can release. */
  podType?: 'PHOTO' | 'PHOTO_AND_OTP' | 'SIGNATURE' | 'VARIES';
}
const positive = (v: string | undefined) => { const n = Number(v); return Number.isFinite(n) && n > 0 ? n : undefined; };
/** Operators record a partner's written liability cap in <NAME>_LIABILITY_CAP_NGN; absent means unknown. */
export const envLiabilityCap = (name: string, source: NodeJS.ProcessEnv = process.env) =>
  positive(source[`${name.toUpperCase()}_LIABILITY_CAP_NGN`]);

export interface CourierProvider {
  name: string;
  capabilities?: CourierCapabilities;
  quote(pickup: Addr, dropoff: Addr, weightKg: number, valueNgn: number, dimensions?: ParcelDimensions): Promise<Quote[]>;
  book(quoteId: string, pickup: Addr, dropoff: Addr, meta: { agreementId: string; description: string; coverNgn?: number }): Promise<Booking>;
  cancel(providerRef: string): Promise<void>;
  track(providerRef: string): Promise<CourierUpdate | null>;
  /** Optional: pass the buyer's one-time code to couriers that can accept it. Providers without it are treated as NOT_SUPPORTED. */
  submitHandoverCode?(providerRef: string, code: string): Promise<{ accepted: boolean }>;
  /** Optional: load what parseWebhook needs (a secret read at run time). The webhook handler awaits it first. */
  prepare?(): Promise<void>;
  /** Verify signature and normalise. Return [] if the payload is not for us. Throw on bad signature. */
  parseWebhook(headers: Record<string, string | undefined>, rawBody: string): CourierUpdate[];
}

/** The practice courier asks for what real couriers ask for, so tests and testing meet the same refusals. */
const practiceRefusal = (p: Addr, d: Addr) => {
  const phone = (v?: string) => /^0[789]\d{9}$/.test(String(v ?? '').replace(/[^\d+]/g, '').replace(/^\+?234/, '0'));
  if (!phone(p.phone) || !phone(d.phone)) return 'A valid Nigerian phone number is needed for pickup and delivery';
  return null;
};

class MockCourier implements CourierProvider {
  name = 'mock';
  capabilities: CourierCapabilities = { sameDay: true, handoverCode: true, podPhoto: true, liabilityCapNgn: 500_000, podType: 'PHOTO' };
  async quote(_p: Addr, _d: Addr, w: number): Promise<Quote[]> {
    return [{ provider: this.name, serviceName: 'Same-day bike', price: 2500 + Math.round(w * 300), etaHours: 4, quoteId: `mq_${Date.now()}` },
            { provider: this.name, serviceName: 'Next-day van', price: 1800 + Math.round(w * 200), etaHours: 24, quoteId: `mq_${Date.now() + 1}` }];
  }
  async book(_q: string, p: Addr, d: Addr): Promise<Booking> {
    const refused = practiceRefusal(p, d);
    if (refused) throw Object.assign(new Error(refused), { name: 'COURIER_REJECTED' });
    // A practice drop-off named "return test" fails and comes back, to try the return path on testing.
    const back = /return test/i.test(`${d.name ?? ''} ${d.contactName ?? ''}`);
    const ref = `MOCK${Date.now()}${back ? 'R' : ''}`; return { providerRef: ref, trackingUrl: `https://example.invalid/track/${ref}` };
  }
  async cancel() {}
  // Steps on by itself (every PRACTICE_STEP_MIN minutes), so practice deals on testing don't stall at "booked".
  async track(ref: string) { return practiceTrack(ref); }
  parseWebhook(h: Record<string, string | undefined>, raw: string): CourierUpdate[] {
    if (!process.env.COURIER_MOCK_SECRET || h['x-mock-signature'] !== process.env.COURIER_MOCK_SECRET) throw new Error('BAD_SIGNATURE');
    const b = JSON.parse(raw); return [{ providerRef: b.ref, status: b.status, lat: b.lat, lng: b.lng, occurredAt: b.at ?? new Date().toISOString() }];
  }
}

/**
 * Adapter template. Copy per vendor (gig.ts, kwik.ts, sendbox.ts, shipbubble.ts) and fill in from their docs:
 *   - auth header, base URL, quote/book/cancel/track endpoints
 *   - status mapping table → ShipStatus
 *   - webhook signature check (HMAC header) → parseWebhook
 */
export abstract class HttpCourier implements CourierProvider {
  abstract name: string;
  protected abstract statusMap: Record<string, ShipStatus>;
  constructor(protected baseUrl: string, protected apiKey: string, protected webhookSecret: string) {}
  protected async call(method: string, path: string, body?: unknown) {
    let res: Response;
    try {
      // 12 s, as Shipbubble: couriers are called from 20-30 s Lambdas. A timed-out booking may still exist at the
      // courier, so callers must check before booking again (as for any other COURIER_ERROR that isn't a refusal).
      res = await fetch(`${this.baseUrl}${path}`, { method, signal: AbortSignal.timeout(12_000), headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${this.apiKey}` }, body: body ? JSON.stringify(body) : undefined });
    } catch (error) {
      const e = new Error(isTimeout(error) ? 'Courier did not answer in time' : 'Courier unreachable'); e.name = 'COURIER_ERROR'; throw e;
    }
    const json: any = await res.json().catch(() => ({}));
    if (!res.ok) { const e = new Error(json?.message ?? `HTTP ${res.status}`); e.name = 'COURIER_ERROR'; throw e; }
    return json;
  }
  abstract quote(p: Addr, d: Addr, w: number, v: number): Promise<Quote[]>;
  abstract book(q: string, p: Addr, d: Addr, m: { agreementId: string; description: string }): Promise<Booking>;
  abstract cancel(ref: string): Promise<void>;
  abstract track(ref: string): Promise<CourierUpdate | null>;
  abstract parseWebhook(h: Record<string, string | undefined>, raw: string): CourierUpdate[];
}

import { ShipbubbleCourier, shipbubbleKey } from './shipbubble';
import { isTimeout } from '../fetch-timeout';
import { FezCourier } from './fez';
import { DellymanCourier, DELLYMAN_TEST_URL, dellymanSecret } from './dellyman';

const registry: Record<string, () => CourierProvider> = {
  mock: () => new MockCourier(),
  shipbubble: () => new ShipbubbleCourier(process.env.SHIPBUBBLE_BASE_URL || 'https://api.shipbubble.com', shipbubbleKey()),
  fez: () => new FezCourier(process.env.FEZ_BASE_URL || 'https://apisandbox.fezdelivery.co/v1', process.env.FEZ_USER_ID ?? '', process.env.FEZ_PASSWORD ?? '', process.env.FEZ_SECRET_KEY ?? ''),
  // The key is read from Secrets Manager when first used; without DELLYMAN_SECRET_ID every call fails and is logged.
  dellyman: () => new DellymanCourier(process.env.DELLYMAN_BASE_URL || DELLYMAN_TEST_URL, () => {
    const id = process.env.DELLYMAN_SECRET_ID;
    return id ? dellymanSecret(id) : Promise.reject(Object.assign(new Error('DELLYMAN_SECRET_ID is not set'), { name: 'COURIER_ERROR' }));
  }),
  // gig: () => new GigCourier(process.env.GIG_BASE_URL!, process.env.GIG_API_KEY!, process.env.GIG_WEBHOOK_SECRET!),
  // kwik: () => new KwikCourier(...), sendbox: () => new SendboxCourier(...), shipbubble: () => new ShipbubbleCourier(...),
};

/**
 * Couriers to ask for prices. One that can't start safely (a Shipbubble key for the wrong environment) is left out and
 * logged, so the other couriers still price the deal.
 */
/** The practice courier is off wherever real payments are on, unless this testing deploy asked to keep it (business-env.ts). */
export const practiceCourierOff = (env: NodeJS.ProcessEnv = process.env) => env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' && env.PRACTICE_COURIER_ON_LIVE !== 'true';
export function enabledCouriers(): CourierProvider[] {
  const names = (process.env.COURIER_PROVIDERS ?? 'mock').split(',').map(s => s.trim()).filter(Boolean);
  return names.filter(n => Object.hasOwn(registry, n) && !(n === 'mock' && practiceCourierOff())).flatMap(n => {
    try { return [registry[n]()]; } catch (e) { console.error(JSON.stringify({ level: 'ERROR', message: 'courier left out', courier: n, reason: (e as Error).message })); return []; }
  });
}
export const courierByName = (n: string) => {
  if (!Object.hasOwn(registry, n)) throw new Error(`Unknown courier ${n}`);
  if (n === 'mock' && practiceCourierOff()) throw new Error('Mock courier is not allowed in prod');
  return registry[n]();
};

/** Whether a courier can take the buyer's code; false means courier proof of delivery plus buyer confirmation applies. */
export const supportsHandoverCode = (p: CourierProvider) => p.capabilities?.handoverCode === true && typeof p.submitHandoverCode === 'function';
export const NOT_SUPPORTED = 'NOT_SUPPORTED' as const;
