import { createHmac, timingSafeEqual } from 'node:crypto';
import { envLiabilityCap, type Addr, type Booking, type CourierCapabilities, type CourierProvider, type CourierUpdate, type ParcelDimensions, type Quote, type ShipStatus } from './courier-provider';
import { countryName } from '../courier-quote';

/**
 * Shipbubble aggregator adapter (https://docs.shipbubble.com) — one integration for GIG, Kwik, Sendbox-network
 * couriers and others on their network. Auth: Authorization: Bearer <API key>.
 *  1. POST /v1/shipping/address/validate {name,email,phone,address,latitude?,longitude?} → data.address_code
 *  2. POST /v1/shipping/fetch_rates[/:service_codes] {sender_address_code, reciever_address_code, pickup_date, category_id,
 *       package_items[{name,description,unit_weight,unit_amount,quantity}], package_dimension{length,width,height}}
 *       → data.request_token, data.couriers[{courier_id,courier_name,service_code,total,delivery_eta}]
 *  3. POST /v1/shipping/labels {request_token, service_code, courier_id} → data.order_id, data.tracking_url
 *  4. POST /v1/shipping/labels/cancel/:order_id (only scheduled shipments)
 *  Webhook: header x-ship-signature = HMAC-SHA512(raw body, API key). Events shipment.status.changed / .cancelled / .label.created.
 * Env: COURIER_PROVIDERS=shipbubble, SHIPBUBBLE_BASE_URL (default https://api.shipbubble.com), secret SHIPBUBBLE_API_KEY
 *      (checked against SHIPBUBBLE_KEY_MODE, see shipbubbleKey),
 *      SHIPBUBBLE_CATEGORY_ID (package category id from GET categories in your dashboard/API), SHIPBUBBLE_SERVICE_CODES (optional "gigl,kwik").
 */
const STATUS: Record<string, ShipStatus> = {
  pending: 'BOOKED', confirmed: 'BOOKED', scheduled: 'BOOKED', picked_up: 'PICKED_UP', in_transit: 'IN_TRANSIT',
  out_for_delivery: 'OUT_FOR_DELIVERY', completed: 'DELIVERED', delivered: 'DELIVERED', cancelled: 'CANCELLED', failed: 'FAILED', returned: 'FAILED',
};

/**
 * The API key, checked against the environment it runs in. Shipbubble's test and live accounts share one address and
 * only the key tells them apart, so a test key on production would book pretend deliveries for real deals (no rider
 * comes), and a live key on testing would spend real wallet money. SHIPBUBBLE_KEY_MODE is written at build time
 * (business-env.ts courierKeyMode): 'live' only for production, 'sandbox' everywhere else.
 */
export function shipbubbleKey(source: NodeJS.ProcessEnv = process.env): string {
  const key = (source.SHIPBUBBLE_API_KEY ?? '').trim();
  const mode = source.SHIPBUBBLE_KEY_MODE;
  if (mode === 'live' && /^sb_sandbox/i.test(key)) throw new Error('Shipbubble test key on production: put the live key in SHIPBUBBLE_API_KEY');
  if (mode !== 'live' && /^sb_prod/i.test(key)) throw new Error('Shipbubble live key outside production: put the test key in SHIPBUBBLE_API_KEY');
  return key;
}

/** Hours until delivery from Shipbubble's estimate: its delivery time (Lagos, no zone) first, else "Within 23 hrs" or "2 - 3 days" wording. */
export function etaHoursFrom(c: { delivery_eta?: unknown; delivery_eta_time?: unknown }, now = Date.now()): number | undefined {
  const at = typeof c.delivery_eta_time === 'string' && /^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}(:\d{2})?$/.test(c.delivery_eta_time.trim())
    ? Date.parse(`${c.delivery_eta_time.trim().replace(' ', 'T')}+01:00`) : NaN;
  if (Number.isFinite(at) && at > now) return Math.max(1, Math.ceil((at - now) / 3_600_000));
  const text = typeof c.delivery_eta === 'string' ? c.delivery_eta.toLowerCase() : '';
  if (/same day/.test(text)) return 8;
  if (/next day/.test(text)) return 24;
  const n = /(\d+(?:\.\d+)?)\s*(?:-|to)?\s*(\d+(?:\.\d+)?)?\s*(hrs?|hours?|days?|working days?|business days?)/.exec(text);
  if (n) {
    const most = Number(n[2] ?? n[1]);
    if (Number.isFinite(most) && most > 0) return Math.ceil(/^h/.test(n[3]) ? most : most * 24);
  }
  return undefined;
}

/** The courier's own name, as people should read it. Shipbubble's names are short; anything odd falls back. */
const carrierName = (c: any) => {
  const n = typeof c.courier_name === 'string' ? c.courier_name.replace(/\s+/g, ' ').trim() : '';
  return n && n.length <= 60 ? n : 'Courier';
};

export class ShipbubbleCourier implements CourierProvider {
  name = 'shipbubble';
  /** Handover-code support is unconfirmed with Shipbubble (ticket open), so it is not assumed. The cap is the written figure, if recorded. */
  get capabilities(): CourierCapabilities {
    return { sameDay: true, handoverCode: false, podPhoto: false, liabilityCapNgn: envLiabilityCap('shipbubble'), podType: 'VARIES' };
  }
  private baseUrl: string;
  /** Accepts the base with or without a trailing /v1: every path below already starts with /v1, so a doubled prefix would break all calls. */
  constructor(baseUrl: string, private apiKey: string) {
    this.baseUrl = baseUrl.trim().replace(/\/+$/, '').replace(/\/v1$/i, '');
  }

  private async call(method: 'GET' | 'POST', path: string, body?: unknown) {
    const res = await fetch(`${this.baseUrl}${path}`, { method, signal: AbortSignal.timeout(12_000), headers: { Authorization: `Bearer ${this.apiKey}`, 'Content-Type': 'application/json', Accept: 'application/json' }, body: body ? JSON.stringify(body) : undefined });
    const json: any = await res.json().catch(() => ({}));
    if (!res.ok || json.status === 'failed') {
      const message = Array.isArray(json.errors) ? json.errors.join('; ') : json.message ?? `Shipbubble HTTP ${res.status}`;
      const e = new Error(message);
      e.name = shipbubbleErrorKind(res.status, message);
      throw e;
    }
    return json.data;
  }

  private category: number | undefined;
  /**
   * The package category Shipbubble prices against. Uses SHIPBUBBLE_CATEGORY_ID when it is set; otherwise asks
   * Shipbubble for its list once and takes its general category, so a missing setting does not stop every quote.
   */
  private async categoryId(): Promise<number> {
    const set = Number(process.env.SHIPBUBBLE_CATEGORY_ID ?? 0);
    if (Number.isInteger(set) && set > 0) return set;
    if (this.category) return this.category;
    const list: any[] = await this.call('GET', '/v1/shipping/labels/categories');
    const usable = (Array.isArray(list) ? list : []).filter(c => Number.isInteger(Number(c?.category_id)) && Number(c.category_id) > 0);
    const pick = usable.find(c => /other|general|misc/i.test(String(c.category ?? ''))) ?? usable[0];
    if (!pick) throw new Error('Shipbubble returned no package categories');
    return (this.category = Number(pick.category_id));
  }

  private async addressCode(a: Addr, fallbackName: string) {
    const d = await this.call('POST', '/v1/shipping/address/validate', {
      name: personName(a.contactName ?? a.name, fallbackName),
      email: `deliveries+${Date.now()}@${process.env.SHIPBUBBLE_CONTACT_DOMAIN || 'cleerpayments.com'}`, // Shipbubble requires an email; Cleer is the shipper of record
      phone: a.phone || process.env.CLEER_SUPPORT_PHONE || '+2340000000000',
      address: fullAddress(a),
      ...(a.lat != null && a.lng != null ? { latitude: a.lat, longitude: a.lng } : {}),
    });
    return d.address_code as number;
  }

  async quote(pickup: Addr, dropoff: Addr, weightKg: number, valueNgn: number, size?: ParcelDimensions | null): Promise<Quote[]> {
    // Shipbubble refuses a price without a parcel size, so a typical carton stands in when none was given.
    const dimensions = size ?? { length: 30, width: 20, height: 15 };
    const [from, to] = await Promise.all([this.addressCode(pickup, 'Cleer seller'), this.addressCode(dropoff, 'Cleer buyer')]);
    const lagos = new Date(Date.now() + 3_600_000);
    if (lagos.getUTCHours() >= 18) lagos.setUTCDate(lagos.getUTCDate() + 1);
    const codes = process.env.SHIPBUBBLE_SERVICE_CODES ? `/${process.env.SHIPBUBBLE_SERVICE_CODES}` : '';
    const d = await this.call('POST', `/v1/shipping/fetch_rates${codes}`, {
      sender_address_code: from, reciever_address_code: to, pickup_date: lagos.toISOString().slice(0, 10),
      category_id: await this.categoryId(),
      package_items: [{ name: 'Cleer order', description: 'Escrow-protected order', unit_weight: String(Math.max(0.1, weightKg)), unit_amount: String(Math.round(valueNgn)), quantity: '1' }],
      package_dimension: dimensions,
    });
    const expiresAt = new Date(Date.now() + 6 * 86_400_000).toISOString();
    if (typeof d?.request_token !== 'string' || !d.request_token || !Array.isArray(d.couriers)) {
      throw new Error('Shipbubble quote response was invalid');
    }
    // Only couriers that collect from the seller: a "dropoff" service would send the seller to a courier office,
    // which Cleer's booking and the seller's instructions don't cover.
    return d.couriers.filter((c: any) => c.currency === 'NGN' && Number(c.total) > 0 && c.service_type !== 'dropoff' &&
      typeof c.service_code === 'string' && c.service_code && (typeof c.courier_id === 'string' || Number.isInteger(c.courier_id)))
      .map((c: any) => ({
        provider: this.name, serviceName: c.courier_name, carrier: carrierName(c), price: Number(c.total), quoteId: `${d.request_token}|${c.service_code}|${c.courier_id}`,
        etaHours: etaHoursFrom(c), expiresAt,
      }));
  }

  async book(quoteId: string): Promise<Booking> {
    const [request_token, service_code, courier_id] = quoteId.split('|');
    const d = await this.call('POST', '/v1/shipping/labels', { request_token, service_code, courier_id });
    if (typeof d?.order_id !== 'string' || !/^[A-Za-z0-9-]{1,64}$/.test(d.order_id)) {
      throw new Error('Shipbubble booking reference was missing or invalid');
    }
    const tracking = typeof d.tracking_url === 'string' ? URL.parse(d.tracking_url) : null;
    const at = typeof d.delivery_eta_time === 'string' ? Date.parse(d.delivery_eta_time) : NaN;
    return { providerRef: d.order_id, trackingUrl: tracking?.protocol === 'https:' ? tracking.toString() : undefined,
      eta: Number.isFinite(at) ? new Date(at).toISOString() : undefined };
  }

  async cancel(providerRef: string) { await this.call('POST', `/v1/shipping/labels/cancel/${encodeURIComponent(providerRef)}`); }

  async track(providerRef: string): Promise<CourierUpdate | null> {
    return (await this.trackMany([providerRef]))[0] ?? null;
  }

  async trackMany(refs: string[]): Promise<CourierUpdate[]> {
    if (!refs.length) return [];
    if (refs.length > 50 || refs.some(ref => !/^[A-Za-z0-9-]{1,64}$/.test(ref))) {
      throw new Error('Invalid Shipbubble tracking references');
    }
    const requested = new Set(refs);
    const data = await this.call('GET', `/v1/shipping/labels/list/${refs.map(encodeURIComponent).join(',')}`);
    if (!Array.isArray(data?.results)) throw new Error('Shipbubble tracking response was invalid');
    return data.results.flatMap((item: any) => {
      if (!requested.has(item?.order_id)) return [];
      const update = this.toUpdate(item);
      return update ? [update] : [];
    });
  }

  private toUpdate(b: any): CourierUpdate | null {
    const status = b.event === 'shipment.cancelled' ? 'CANCELLED' : STATUS[String(b.status ?? '').toLowerCase()];
    if (!b.order_id || !status || !Object.values(STATUS).includes(status)) return null;
    const last = Array.isArray(b.package_status) ? b.package_status.at(-1) : null;
    const stamped = typeof last?.datetime === 'string' ? last.datetime : '';
    const normalized = /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(stamped)
      ? `${stamped.replace(' ', 'T')}+01:00` : stamped;
    const at = Date.parse(normalized);
    const note = b.courier?.tracking_message ?? last?.status;
    return { providerRef: b.order_id, status, ...(String(b.status ?? '').toLowerCase() === 'returned' ? { returned: true } : {}), note: typeof note === 'string' ? note.slice(0, 300) : undefined,
      occurredAt: Number.isFinite(at) ? new Date(at).toISOString() : new Date().toISOString() };
  }

  parseWebhook(headers: Record<string, string | undefined>, raw: string): CourierUpdate[] {
    const sig = headers['x-ship-signature'] ?? '';
    const expected = createHmac('sha512', this.apiKey).update(raw).digest('hex');
    if (!sig || sig.length !== expected.length || !timingSafeEqual(Buffer.from(sig), Buffer.from(expected))) throw new Error('BAD_SIGNATURE');
    const b = JSON.parse(raw);
    if (!String(b.event ?? '').startsWith('shipment.') || !b.order_id) return [];
    const update = this.toUpdate(b);
    return update ? [update] : [];
  }
}

/** Shipbubble only accepts an address that names the state and the country, which people rarely type. */
export function fullAddress(a: Addr): string {
  const parts = [(a.address ?? a.name).trim().replace(/[,\s]+$/, '')];
  const has = (word: string) => new RegExp(`(^|[^a-z])${word.toLowerCase().replace(/[.\s-]+/g, '[.\\s-]*')}([^a-z]|$)`).test(parts[0].toLowerCase());
  // An address abroad names its own town, postcode and country.
  if (a.country && a.country !== 'NG') {
    for (const p of [a.city, a.state !== a.city ? a.state : undefined, a.postcode, countryName(a.country)]) if (p && !has(p)) parts.push(p);
    return parts.join(', ');
  }
  if (a.state && !has(a.state)) parts.push(a.state);
  if (!has('nigeria')) parts.push('Nigeria');
  return parts.join(', ');
}

/** Shipbubble wants a person's full name in letters only ("John Doe"). A shop name or an address typed as the name is refused. */
export function personName(raw: string | undefined, fallback: string): string {
  const words = (raw ?? '').replace(/[^\p{L}\s'-]/gu, ' ').split(/\s+/).filter(w => w.length > 1);
  return words.length >= 2 ? words.slice(0, 4).join(' ') : fallback;
}

/**
 * What a Shipbubble refusal means for a booking. Only answers that mean no label can exist free the deal's delivery
 * slot; anything else (a server error, a timeout, an unknown reply) may have booked, so staff check before rebooking.
 *  - WALLET_LOW: Cleer's Shipbubble wallet is empty ("Insufficient wallet balance", seen in the sandbox, 26 Nov 2026).
 *  - REJECTED: the request itself was refused (bad key, or invalid, missing or expired details).
 */
export function shipbubbleErrorKind(httpStatus: number, message: string): 'COURIER_WALLET_LOW' | 'COURIER_REJECTED' | 'COURIER_ERROR' {
  if (httpStatus >= 500) return 'COURIER_ERROR';
  if (/insufficient|wallet balance|fund your wallet/i.test(message)) return 'COURIER_WALLET_LOW';
  if (httpStatus === 401 || httpStatus === 403) return 'COURIER_REJECTED';
  if ((httpStatus === 400 || httpStatus === 422) && /invalid|required|expired|not found|must be|not valid/i.test(message)) return 'COURIER_REJECTED';
  return 'COURIER_ERROR';
}
