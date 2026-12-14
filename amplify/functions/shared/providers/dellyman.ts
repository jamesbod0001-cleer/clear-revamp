import { createHmac, timingSafeEqual } from 'node:crypto';
import { GetSecretValueCommand, SecretsManagerClient } from '@aws-sdk/client-secrets-manager';
import { envLiabilityCap, type Addr, type Booking, type CourierCapabilities, type CourierProvider, type CourierUpdate, type Quote, type ShipStatus } from './courier-provider';
import { fezStateOf } from './fez';
import { fullAddress } from './shipbubble';
import { isWholeKobo } from '../money';

/**
 * Dellyman adapter (same-day bike delivery inside one state).
 *
 * Built from Dellyman's published API page only, https://dellyman.com/rest-api/ (read 13 Dec 2026). NOTHING here has
 * been run against Dellyman: there is no account yet. Check each call in the test account before switching it on.
 *
 * FROM THE DOCS:
 *   - Test https://dev.dellyman.com/api/v3.0/, live https://dellyman.com/api/v3.0/. Every call: Authorization: Bearer <API key>
 *     (the key and a webhook secret are generated on the dashboard settings page; there is no login call in v3).
 *   - POST /GetQuotes {PaymentMode,Vehicle,IsInstantDelivery,PickupRequestedTime,IsProductOrder,ProductAmount,PickupRequestedDate
 *     ("YYYY/MM/DD"),PickupAddress,DeliveryAddress[]} → {ResponseCode:100, Companies:[{CompanyID,Name,TotalPrice,PayableAmount,SameDayPrice,…}]}.
 *   - POST /BookOrder {OrderRef,CompanyID,PaymentMode,Vehicle,PickUp…,DeliveryTimeline,Packages:[…]} → {ResponseCode:100, OrderID, TrackingID,…}.
 *   - POST /TrackOrder {TrackingID} → {OrderStatus, OrderedAt, AssignedAt, PickedUpAt, DeliveredAt, CancelledAt, RiderLatitude,…}.
 *   - Statuses: ONHOLD, PENDING, ASSIGNED, INTRANSIT, COMPLETED, CANCELLED, RETURNED (Fetch Orders). Order.picked → INTRANSIT.
 *   - GET /api/v3.1/GetWalletBalance → {ResponseCode:100, WalletBalance:"25000.00"}.
 *   - Webhook: header X-Dellyman-Signature = HMAC-SHA256 of the payload with the webhook secret; body {status, order:{TrackingID, OrderStatus,…}}.
 *
 * NOT IN THE DOCS (so not built, or guessed and marked ASSUMED below):
 *   - Cancelling an order: no endpoint is published, so cancel() always refuses.
 *   - What a refusal looks like on v3.0 (the only error example is v3.1's {ResponseCode:400, ResponseMessage, Errors}), and the
 *     wording when the wallet is empty.
 *   - Interstate delivery needs Dellyman's own city names (GetInterstateQuote); Cleer has no such list, so only same-state
 *     deliveries are priced.
 *   - A declared value or extra cover, a public tracking page, a handover code Cleer can set, what proof of delivery is kept.
 *
 * Settings: COURIER_PROVIDERS containing "dellyman", DELLYMAN_SECRET_ID (Secrets Manager secret holding
 * {"apiKey","webhookSecret","environment":"test"|"live"}), and DELLYMAN_BASE_URL only when it is not the test address.
 */
export const DELLYMAN_TEST_URL = 'https://dev.dellyman.com/api/v3.0';
export const DELLYMAN_LIVE_URL = 'https://dellyman.com/api/v3.0';

export type DellymanCredentials = { apiKey: string; webhookSecret?: string; environment: 'test' | 'live' };

let cached: { id: string; value: DellymanCredentials; expires: number } | undefined;
/** Reads the Dellyman key from Secrets Manager (kept for five minutes). The secret's text is never logged. */
export async function dellymanSecret(id: string): Promise<DellymanCredentials> {
  if (cached?.id === id && cached.expires > Date.now()) return cached.value;
  const response = await new SecretsManagerClient({ maxAttempts: 2 })
    .send(new GetSecretValueCommand({ SecretId: id }), { abortSignal: AbortSignal.timeout(3000) });
  let parsed: any = null;
  try { parsed = JSON.parse(response.SecretString ?? ''); } catch { /* reported below, without the text */ }
  const apiKey = typeof parsed?.apiKey === 'string' ? parsed.apiKey.trim() : '';
  const webhookSecret = typeof parsed?.webhookSecret === 'string' ? parsed.webhookSecret.trim() : '';
  if (!apiKey || (parsed.environment !== 'test' && parsed.environment !== 'live')) {
    throw err('The Dellyman secret must be JSON with apiKey and environment ("test" or "live")');
  }
  const value: DellymanCredentials = { apiKey, environment: parsed.environment, ...(webhookSecret ? { webhookSecret } : {}) };
  cached = { id, value, expires: Date.now() + 300_000 };
  return value;
}

const STATUS: Record<string, ShipStatus> = {
  // ONHOLD: Dellyman holds the order until it is released on its side (ReleaseHold); for Cleer it is still only booked.
  onhold: 'BOOKED', pending: 'BOOKED', assigned: 'BOOKED', intransit: 'IN_TRANSIT', completed: 'DELIVERED', cancelled: 'CANCELLED', returned: 'FAILED',
};
export const dellymanStatus = (s: unknown): ShipStatus | null => typeof s === 'string' ? STATUS[s.trim().toLowerCase()] ?? null : null;

const err = (message: string, name = 'COURIER_ERROR') => Object.assign(new Error(message), { name });
const REF = /^[A-Za-z0-9-]{4,40}$/;
const BIKE_MAX_KG = 10; // "Bike (10Kg Max)" in Dellyman's vehicle list
const WINDOW = '08:00 AM to 05:00 PM'; // the time frame used in Dellyman's own examples
const LAST_BOOKING_HOUR = 15; // ASSUMED: after 3pm Lagos time the pickup is asked for the next day

const localPhone = (p?: string) => {
  const digits = (p ?? '').replace(/[^\d+]/g, '');
  const local = digits.startsWith('+234') ? `0${digits.slice(4)}` : digits.startsWith('234') ? `0${digits.slice(3)}` : digits;
  return /^0\d{10}$/.test(local) ? local : undefined;
};
/** Dellyman's times are "YYYY-MM-DD HH:mm:ss". ASSUMED Lagos time (its event list says "GMT 01:00"). */
const lagosTime = (v: unknown) => typeof v === 'string' && /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(v) ? Date.parse(`${v.replace(' ', 'T')}+01:00`) : NaN;
const money = (v: unknown) => { const n = typeof v === 'number' ? v : typeof v === 'string' && v.trim() ? Number(v) : NaN; return Number.isFinite(n) ? n : NaN; };
const coord = (v: unknown, limit: number) => { const n = money(v); return Number.isFinite(n) && Math.abs(n) <= limit && n !== 0 ? n : undefined; };

/**
 * What a refusal to book means. Only an answer that means no order exists frees the deal's delivery slot; anything else
 * (a server error, a timeout, an unreadable reply, an order reference Dellyman has seen before) may have booked.
 * ASSUMED: a reply whose ResponseCode is a number other than 100 is Dellyman saying no, and an empty wallet is named in words.
 */
export function dellymanErrorKind(httpStatus: number, code: unknown, message: string): 'COURIER_WALLET_LOW' | 'COURIER_REJECTED' | 'COURIER_ERROR' {
  if (httpStatus >= 500) return 'COURIER_ERROR';
  if (/duplicate|already|exist/i.test(message)) return 'COURIER_ERROR';
  if (/insufficient|wallet|balance|fund your/i.test(message)) return 'COURIER_WALLET_LOW';
  if ([400, 401, 403, 422].includes(httpStatus)) return 'COURIER_REJECTED';
  if (httpStatus >= 200 && httpStatus < 300 && typeof code === 'number' && code !== 100) return 'COURIER_REJECTED';
  return 'COURIER_ERROR';
}

export class DellymanCourier implements CourierProvider {
  name = 'dellyman';
  /**
   * Same-day bikes. The liability cap is the written figure once recorded (DELLYMAN_LIABILITY_CAP_NGN), otherwise unknown.
   * Proof of delivery and a handover code are not described in the docs, so neither is assumed.
   */
  get capabilities(): CourierCapabilities {
    return { sameDay: true, coldBox: false, international: false, handoverCode: false, podPhoto: false, liabilityCapNgn: envLiabilityCap('dellyman'), podType: 'VARIES' };
  }
  private base: string;
  private test: boolean;
  private creds?: DellymanCredentials;
  constructor(baseUrl: string, private credentials: () => Promise<DellymanCredentials>, private fetchImpl: typeof fetch = fetch, private now = () => Date.now()) {
    this.base = baseUrl.trim().replace(/\/+$/, '');
    // The key is only ever sent to Dellyman itself.
    const url = URL.parse(this.base);
    if (url?.protocol !== 'https:' || !['dev.dellyman.com', 'dellyman.com'].includes(url.hostname) || !/^\/api\/v3\.\d+$/.test(url.pathname)) throw err('DELLYMAN_BASE_URL is not a Dellyman API address');
    this.test = url.hostname === 'dev.dellyman.com';
  }

  /**
   * The key, checked against the address it is used on. Dellyman's test and live keys look alike, so the secret says
   * which it holds: a test key on the live address books deliveries no rider comes for, and a live key on the test
   * address is a live key where it should never be.
   */
  private async auth(): Promise<DellymanCredentials> {
    if (this.creds) return this.creds;
    const c = await this.credentials();
    if (!c?.apiKey) throw err('Dellyman credentials are not configured');
    if ((c.environment === 'test') !== this.test) throw err(`The Dellyman secret holds a ${c.environment} key but the address is the ${this.test ? 'test' : 'live'} one`);
    return (this.creds = c);
  }

  /** Loads the webhook secret before parseWebhook (which cannot wait). */
  async prepare(): Promise<void> { await this.auth(); }

  private async call(method: 'GET' | 'POST', url: string, body?: unknown): Promise<{ status: number; json: any }> {
    const { apiKey } = await this.auth();
    const res = await this.fetchImpl(url, { method, signal: AbortSignal.timeout(12_000), redirect: 'error',
      headers: { Authorization: `Bearer ${apiKey}`, 'Content-Type': 'application/json', Accept: 'application/json' }, body: body === undefined ? undefined : JSON.stringify(body) });
    const json: any = await res.json().catch(() => null);
    return { status: res.status, json: json && typeof json === 'object' ? json : null };
  }

  /** The pickup day Dellyman is asked for, in Lagos time, and how many hours until that day's 5pm. */
  private pickupDay() {
    const lagos = new Date(this.now() + 3_600_000);
    if (lagos.getUTCHours() >= LAST_BOOKING_HOUR) lagos.setUTCDate(lagos.getUTCDate() + 1);
    const day = lagos.toISOString().slice(0, 10);
    return { date: day.replace(/-/g, '/'), etaHours: Math.max(1, Math.ceil((Date.parse(`${day}T17:00:00+01:00`) - this.now()) / 3_600_000)) };
  }

  async quote(pickup: Addr, dropoff: Addr, weightKg: number): Promise<Quote[]> {
    const from = fezStateOf(pickup), to = fezStateOf(dropoff);
    const abroad = [pickup, dropoff].some(a => a.country && a.country !== 'NG');
    // GetQuotes prices a ride between two addresses in one city. Another state, abroad, or more than a bike carries: no price.
    const reason = abroad ? 'ABROAD' : !from || !to ? 'STATE_UNKNOWN' : from !== to ? 'OTHER_STATE' : !(weightKg <= BIKE_MAX_KG) ? 'TOO_HEAVY' : null;
    if (reason) { console.warn(JSON.stringify({ level: 'WARN', message: 'dellyman gave no price', reason })); return []; }
    const { date, etaHours } = this.pickupDay();
    const { status, json } = await this.call('POST', `${this.base}/GetQuotes`, { PaymentMode: 'online', Vehicle: 'Bike', IsInstantDelivery: 0, PickupRequestedTime: WINDOW,
      IsProductOrder: 0, ProductAmount: [], PickupRequestedDate: date, PickupAddress: fullAddress(pickup), DeliveryAddress: [fullAddress(dropoff)] });
    if (status < 200 || status >= 300 || json?.ResponseCode !== 100 || !Array.isArray(json.Companies)) {
      throw err(`Dellyman quote failed: ${typeof json?.ResponseMessage === 'string' ? json.ResponseMessage.slice(0, 120) : `HTTP ${status}`}`);
    }
    // ASSUMED: the docs do not say which figure is charged, so the highest of the three is used (never undercharge), and
    // when several delivery companies answer, the cheapest is taken.
    const priced = json.Companies.flatMap((c: any) => {
      const figures = [money(c?.TotalPrice), money(c?.PayableAmount), money(c?.SameDayPrice)].filter(Number.isFinite);
      const price = Number.isFinite(money(c?.TotalPrice)) ? Math.max(...figures) : NaN;
      return Number.isInteger(c?.CompanyID) && c.CompanyID > 0 && price > 0 && isWholeKobo(price) ? [{ company: c.CompanyID as number, price }] : [];
    }).sort((a: { price: number }, b: { price: number }) => a.price - b.price);
    if (!priced.length) return [];
    const weight = Math.max(0.1, Math.round(weightKg * 10) / 10);
    // No quote token exists at Dellyman, so the price is pinned by Cleer's signed quote. The id carries what booking needs.
    return [{ provider: this.name, serviceName: 'Same-day bike', price: priced[0].price, etaHours, quoteId: `dm|${priced[0].company}|${weight}|${this.now()}|${priced[0].price}` }];
  }

  async book(quoteId: string, pickup: Addr, dropoff: Addr, meta: { agreementId: string; description: string }): Promise<Booking> {
    const [tag, company, weight, stamp, price] = quoteId.split('|');
    if (tag !== 'dm' || !/^\d+$/.test(company ?? '') || !/^\d+(\.\d)?$/.test(weight ?? '') || !/^\d+$/.test(stamp ?? '') || !/^\d+(\.\d{1,2})?$/.test(price ?? '')) throw err('Dellyman quote reference is invalid');
    const recipientPhone = localPhone(dropoff.phone), senderPhone = localPhone(pickup.phone) ?? localPhone(process.env.CLEER_SUPPORT_PHONE);
    if (!recipientPhone || !senderPhone) throw err('A valid Nigerian phone number is needed for pickup and delivery', 'COURIER_REJECTED');
    const { date } = this.pickupDay();
    // The same quote booked twice sends the same reference, which Dellyman uses to refuse a duplicate order.
    const OrderRef = `cleer-${meta.agreementId}-${stamp}`.slice(0, 60);
    // IsProductOrder 0 and ProductAmount 0: Dellyman collects no money at the door; the buyer has already paid Cleer.
    const { status, json } = await this.call('POST', `${this.base}/BookOrder`, { OrderRef, CompanyID: Number(company), PaymentMode: 'online', Vehicle: 'Bike',
      PickUpContactName: (pickup.contactName ?? pickup.name).slice(0, 80), PickUpContactNumber: senderPhone, PickUpGooglePlaceAddress: fullAddress(pickup).slice(0, 250), PickUpLandmark: 'N/A',
      IsProductOrder: 0, IsInstantDelivery: 0, PickUpRequestedDate: date, PickUpRequestedTime: WINDOW, DeliveryRequestedTime: WINDOW, DeliveryTimeline: 'sameDay',
      Packages: [{ PackageDescription: (meta.description || 'Cleer order').slice(0, 120), DeliveryContactName: (dropoff.contactName ?? dropoff.name).slice(0, 80), DeliveryContactNumber: recipientPhone,
        PackageWeight: Number(weight), DeliveryGooglePlaceAddress: fullAddress(dropoff).slice(0, 250), DeliveryLandmark: 'N/A', ProductAmount: 0 }] });
    const ok = status >= 200 && status < 300 && json?.ResponseCode === 100;
    if (!ok) {
      const message = typeof json?.ResponseMessage === 'string' ? json.ResponseMessage.slice(0, 160) : `Dellyman HTTP ${status}`;
      let kind = dellymanErrorKind(status, json?.ResponseCode, message);
      // A refusal that does not say why: Dellyman's wallet figure tells an empty account from any other refusal.
      if (kind === 'COURIER_REJECTED' && await this.walletBelow(Number(price))) kind = 'COURIER_WALLET_LOW';
      throw err(message, kind);
    }
    const ref = typeof json.TrackingID === 'string' || typeof json.TrackingID === 'number' ? String(json.TrackingID) : '';
    // Booked, but without a reference Cleer can follow: left for staff (never booked a second time).
    if (!REF.test(ref)) throw err('Dellyman booking reference was missing or invalid');
    return { providerRef: ref };
  }

  /** True only when Dellyman's own wallet figure is below the price. Any doubt (no answer, another API version) is false. */
  private async walletBelow(price: number): Promise<boolean> {
    if (!/\/v3\.0$/.test(this.base)) return false;
    try {
      const { status, json } = await this.call('GET', `${this.base.replace(/\/v3\.0$/, '/v3.1')}/GetWalletBalance`);
      const balance = money(json?.WalletBalance);
      return status === 200 && json?.ResponseCode === 100 && Number.isFinite(balance) && balance < price;
    } catch { return false; }
  }

  /** Dellyman publishes no way to cancel an order, so nothing is sent: staff cancel with Dellyman directly. */
  async cancel(): Promise<void> {
    throw err('Dellyman orders cannot be cancelled through its API', 'NOT_SUPPORTED');
  }

  async track(providerRef: string): Promise<CourierUpdate | null> {
    if (!REF.test(providerRef)) throw err('Invalid Dellyman tracking number');
    const { status, json } = await this.call('POST', `${this.base}/TrackOrder`, { TrackingID: providerRef });
    if (status < 200 || status >= 300 || !json) throw err(`Dellyman tracking failed: HTTP ${status}`);
    const update = this.toUpdate(providerRef, json);
    const lat = coord(json.RiderLatitude, 90), lng = coord(json.RiderLongitude, 180);
    return update && lat !== undefined && lng !== undefined ? { ...update, lat, lng } : update;
  }

  private toUpdate(providerRef: string, o: any): CourierUpdate | null {
    const status = dellymanStatus(o?.OrderStatus);
    if (!status) return null;
    // "Completed" while a package is still marked undelivered is not proof of delivery: wait for the next check.
    if (status === 'DELIVERED' && Array.isArray(o.Packages) && o.Packages.some((p: any) => p?.IsDelivered === 0 || p?.IsDelivered === '0')) {
      console.warn(JSON.stringify({ level: 'WARN', message: 'dellyman completed order has an undelivered package' }));
      return null;
    }
    const stamped = lagosTime(status === 'DELIVERED' ? o.DeliveredAt : status === 'IN_TRANSIT' ? o.PickedUpAt : status === 'CANCELLED' ? o.CancelledAt : status === 'BOOKED' ? o.AssignedAt ?? o.OrderedAt ?? o.OrderDate : null);
    return { providerRef, status, ...(String(o.OrderStatus).trim().toLowerCase() === 'returned' ? { returned: true } : {}),
      ...(typeof o.Note === 'string' && o.Note.trim() ? { note: o.Note.trim().slice(0, 300) } : {}), occurredAt: new Date(Number.isFinite(stamped) ? stamped : this.now()).toISOString() };
  }

  /**
   * X-Dellyman-Signature must be the HMAC-SHA256 of the body with the webhook secret; anything else is refused, and
   * polling track() carries the status instead. ASSUMED: the hash is lower-case hex of the exact bytes sent (the docs
   * show PHP's hash_hmac over json_encode). If Dellyman signs a different rendering, every webhook is refused: safe, only slower.
   * The handler calls prepare() first; without the secret loaded, or without a webhook secret in it, this refuses.
   */
  parseWebhook(headers: Record<string, string | undefined>, raw: string): CourierUpdate[] {
    const secret = this.creds?.webhookSecret;
    if (!secret) throw new Error('BAD_SIGNATURE');
    const sig = (headers['x-dellyman-signature'] ?? headers['X-Dellyman-Signature'] ?? '').trim().toLowerCase();
    const expected = createHmac('sha256', secret).update(raw).digest('hex');
    if (!sig || sig.length !== expected.length || !timingSafeEqual(Buffer.from(sig), Buffer.from(expected))) throw new Error('BAD_SIGNATURE');
    const b = JSON.parse(raw);
    const ref = typeof b?.order?.TrackingID === 'string' || typeof b?.order?.TrackingID === 'number' ? String(b.order.TrackingID) : '';
    if (b?.status !== true || !REF.test(ref)) return [];
    const update = this.toUpdate(ref, b.order);
    return update ? [update] : [];
  }
}
