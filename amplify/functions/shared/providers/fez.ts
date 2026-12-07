import { createHmac, timingSafeEqual } from 'node:crypto';
import type { Addr, Booking, CourierCapabilities, CourierProvider, CourierUpdate, Quote, ShipStatus } from './courier-provider';
import { isWholeKobo } from '../money';
import { NIGERIAN_STATES, nigerianState } from '../nigerian-states';

/**
 * Fez Delivery adapter (domestic, all 36 states + FCT).
 *
 * VERIFIED against the sandbox (24-25 Nov 2026):
 *   - POST /user/authenticate {user_id,password} → authDetails.authToken, authDetails.expireToken ("YYYY-MM-DD HH:mm:ss", Lagos time),
 *     orgDetails["secret-key"]. The API calls accept the login's secret-key; a mistyped portal key returns "Invalid Secret Key".
 *   - POST /order/cost takes ONE OBJECT {state,pickUpState,weight} (an array silently prices the first state, Kano).
 *     Response: totalCost (naira, includes 7.5% VAT and the fuel surcharge). State names use "FCT", not "Abuja".
 *   - POST /order takes an array and answers { status, orderNos: { <uniqueID>: <orderNo | error message> }, duplicateUniqueIds: [] };
 *     an unfunded wallet returns status "Error" with "Insufficient wallet balance".
 *
 * VERIFIED 26 Nov 2026 with a funded sandbox wallet: POST /order success { orderNos: { <uniqueID>: '3VBR26112632' } },
 * GET /order/track/{orderNo} { order.orderStatus, history[] }, POST /order/cancel { status: 'Success' }.
 * NOT YET VERIFIED: webhooks (Fez sent none for a booking and its cancellation; the signing method is unconfirmed), so
 * statuses come from polling track(). Webhook handling stays refused unless FEZ_WEBHOOK_VERIFIED=true.
 * Enable with COURIER_PROVIDERS=fez plus FEZ_BASE_URL, FEZ_USER_ID, FEZ_PASSWORD. Webhooks also need FEZ_WEBHOOK_VERIFIED=true.
 */
const STATES: readonly string[] = NIGERIAN_STATES;
const ALIASES: Record<string, string> = { abuja: 'FCT', 'federal capital territory': 'FCT', 'f.c.t': 'FCT', 'akwaibom': 'Akwa Ibom', 'cross-river': 'Cross River' };

/** Finds the Fez state name in an explicit state field or in free-text address. Returns null when it cannot be told apart. */
export function fezStateOf(place: Addr & { state?: string }): string | null {
  // A state picked from the list wins: a shop or street named after another state must not hide the price.
  const picked = nigerianState(place.state);
  if (picked) return picked;
  const text = [place.state, place.address, place.name].filter(Boolean).join(', ').toLowerCase();
  const found = new Set<string>();
  const pattern = (s: string) => new RegExp(`(^|[^a-z])${s.toLowerCase().replace(/[.\s-]+/g, '[.\\s-]*')}([^a-z]|$)`);
  for (const s of STATES) if (pattern(s).test(text)) found.add(s);
  for (const [alias, state] of Object.entries(ALIASES)) if (pattern(alias).test(text)) found.add(state);
  // "Lagos" never counts when another state is named too (e.g. a street called Kano Road in Lagos): refuse rather than guess.
  return found.size === 1 ? [...found][0] : null;
}

const STATUS: Record<string, ShipStatus> = {
  'pending pick-up': 'BOOKED', 'pending pickup': 'BOOKED', 'picked-up': 'PICKED_UP', 'picked up': 'PICKED_UP', dispatched: 'IN_TRANSIT',
  delivered: 'DELIVERED', returned: 'FAILED', 'failed pick-up': 'FAILED', 'rejected at drop-off': 'FAILED', cancelled: 'CANCELLED', canceled: 'CANCELLED',
};
export const fezStatus = (s: unknown): ShipStatus | null => typeof s === 'string' ? STATUS[s.trim().toLowerCase()] ?? null : null;

const localPhone = (p?: string) => {
  const digits = (p ?? '').replace(/[^\d+]/g, '');
  const local = digits.startsWith('+234') ? `0${digits.slice(4)}` : digits.startsWith('234') ? `0${digits.slice(3)}` : digits;
  return /^0\d{10}$/.test(local) ? local : undefined;
};
const err = (message: string, name = 'COURIER_ERROR') => Object.assign(new Error(message), { name });

type Session = { token: string; secretKey: string; expiresAt: number };

export class FezCourier implements CourierProvider {
  name = 'fez';
  /**
   * ₦200,000 included cover, no extra cover offered yet, no perishables (Fez terms). Proof of delivery is a photo plus the
   * recipient's Fez OTP (confirmed 25 Nov). Cleer's own handover code is unconfirmed (CustToken question open).
   */
  readonly capabilities: CourierCapabilities = { sameDay: false, coldBox: false, handoverCode: false, podPhoto: true, liabilityCapNgn: 200_000, podType: 'PHOTO_AND_OTP' };
  private session?: Session;
  private base: string;
  constructor(baseUrl: string, private userId: string, private password: string, private webhookSecret = '', private fetchImpl: typeof fetch = fetch, private now = () => Date.now()) {
    this.base = baseUrl.trim().replace(/\/+$/, '');
  }

  private async login(): Promise<Session> {
    if (!this.userId || !this.password) throw err('Fez credentials are not configured');
    const res = await this.fetchImpl(`${this.base}/user/authenticate`, { method: 'POST', signal: AbortSignal.timeout(10_000), redirect: 'error',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' }, body: JSON.stringify({ user_id: this.userId, password: this.password }) });
    const json: any = await res.json().catch(() => null);
    const token = json?.authDetails?.authToken, key = json?.orgDetails?.['secret-key'], expire = json?.authDetails?.expireToken;
    if (!res.ok || json?.status !== 'Success' || typeof token !== 'string' || !token || typeof key !== 'string' || !key) throw err('Fez sign-in failed');
    // expireToken is Lagos time (UTC+1, no DST). Without a readable expiry, reuse for only 10 minutes.
    const stamped = typeof expire === 'string' && /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(expire) ? Date.parse(`${expire.replace(' ', 'T')}+01:00`) : NaN;
    this.session = { token, secretKey: key, expiresAt: Number.isFinite(stamped) ? stamped : this.now() + 600_000 };
    return this.session;
  }
  private async auth(): Promise<Session> {
    return this.session && this.session.expiresAt - 60_000 > this.now() ? this.session : this.login();
  }
  private async call(method: 'GET' | 'POST', path: string, body?: unknown, retried = false): Promise<any> {
    const s = await this.auth();
    const res = await this.fetchImpl(`${this.base}${path}`, { method, signal: AbortSignal.timeout(12_000), redirect: 'error',
      headers: { Authorization: `Bearer ${s.token}`, 'secret-key': s.secretKey, 'Content-Type': 'application/json', Accept: 'application/json' }, body: body === undefined ? undefined : JSON.stringify(body) });
    const json: any = await res.json().catch(() => null);
    if (!retried && (res.status === 401 || /token/i.test(String(json?.description ?? '')) && json?.status === 'Error')) {
      this.session = undefined; // an expired token: sign in once more
      return this.call(method, path, body, true);
    }
    if (!json || typeof json !== 'object') throw err(`Fez HTTP ${res.status}`);
    return json;
  }

  async quote(pickup: Addr, dropoff: Addr, weightKg: number, valueNgn = 0): Promise<Quote[]> {
    const to = fezStateOf(dropoff), from = fezStateOf(pickup);
    // Cannot tell the states apart: offer no Fez quote rather than a wrong price, and say why (it is otherwise invisible).
    if (!to || !from) { console.warn(JSON.stringify({ level: 'WARN', message: 'fez gave no price', reason: !from ? 'PICKUP_STATE_UNKNOWN' : 'DROPOFF_STATE_UNKNOWN' })); return []; }
    const weight = Math.max(1, Math.ceil(weightKg));
    const r = await this.call('POST', '/order/cost', { state: to, pickUpState: from, weight });
    const total = Number(r?.totalCost);
    if (r?.status !== 'Success' || r?.cost?.state !== to || !Number.isFinite(total) || total <= 0 || !isWholeKobo(total)) {
      throw err(`Fez quote was invalid: ${typeof r?.description === 'string' ? r.description.slice(0, 120) : 'no description'}`);
    }
    // No quote token exists at Fez, so the price is pinned by Cleer's signed quote. The id carries what booking needs.
    // The declared value rides in the id: Fez's cover and claims are judged against it, so it must never be 0.
    const declared = Math.max(0, Math.round(Number.isFinite(valueNgn) ? valueNgn : 0));
    return [{ provider: this.name, serviceName: 'Fez Delivery', price: total, quoteId: `fez|${to}|${from}|${weight}|${this.now()}|${declared}` }];
  }

  async book(quoteId: string, pickup: Addr, dropoff: Addr, meta: { agreementId: string; description: string }): Promise<Booking> {
    const [tag, to, from, weight, stamp, declared] = quoteId.split('|');
    if (tag !== 'fez' || !STATES.includes(to) || !STATES.includes(from) || !/^\d+$/.test(weight) || !/^\d+$/.test(stamp) || !/^\d+$/.test(declared ?? '')) throw err('Fez quote reference is invalid');
    const recipientPhone = localPhone(dropoff.phone), senderPhone = localPhone(pickup.phone) ?? localPhone(process.env.CLEER_SUPPORT_PHONE);
    if (!recipientPhone || !senderPhone) throw err('A valid Nigerian phone number is needed for pickup and delivery', 'COURIER_REJECTED');
    const uniqueID = `cleer-${meta.agreementId}-${stamp}`.slice(0, 60); // same quote retried = same id, so Fez can flag a duplicate
    const r = await this.call('POST', '/order', [{ recipientAddress: (dropoff.address ?? dropoff.name).slice(0, 250), recipientState: to, recipientName: (dropoff.contactName ?? dropoff.name).slice(0, 80), recipientPhone,
      uniqueID, BatchID: uniqueID, valueOfItem: declared, weight: Number(weight), thirdparty: 'true', senderName: (pickup.contactName ?? pickup.name).slice(0, 80), senderAddress: (pickup.address ?? pickup.name).slice(0, 250),
      senderPhone, pickUpAddress: (pickup.address ?? pickup.name).slice(0, 250), pickUpState: from }]);
    const entry = r?.orderNos?.[uniqueID];
    if (r?.status !== 'Success') {
      // A definite refusal (for example an unfunded wallet) means nothing was booked.
      throw err(typeof entry === 'string' ? entry.slice(0, 160) : String(r?.description ?? 'Fez refused the order').slice(0, 160), /wallet/i.test(String(entry)) ? 'COURIER_WALLET_LOW' : 'COURIER_REJECTED');
    }
    if (typeof entry !== 'string' || !/^[A-Za-z0-9-]{4,40}$/.test(entry)) throw err('Fez booking reference was missing or invalid');
    return { providerRef: entry };
  }

  async cancel(providerRef: string): Promise<void> {
    if (!/^[A-Za-z0-9-]{4,40}$/.test(providerRef)) throw err('Invalid Fez order number');
    const r = await this.call('POST', '/order/cancel', { orderNo: providerRef, reason: 'Cancelled by Cleer' });
    if (r?.status !== 'Success') throw err(String(r?.description ?? 'Fez could not cancel').slice(0, 160));
  }

  async track(providerRef: string): Promise<CourierUpdate | null> {
    if (!/^[A-Za-z0-9-]{4,40}$/.test(providerRef)) throw err('Invalid Fez order number');
    const r = await this.call('GET', `/order/track/${encodeURIComponent(providerRef)}`);
    if (r?.status !== 'Success') return null;
    // Verified 26 Nov 2026: { order: { orderStatus, proofOfDelivery }, history: [{ orderStatus, statusCreationDate (Lagos time) }] }.
    const status = fezStatus(r.order?.orderStatus);
    if (!status) return null;
    const last = Array.isArray(r.history) ? [...r.history].reverse().find((h: any) => fezStatus(h?.orderStatus) === status) : null;
    const stamped = typeof last?.statusCreationDate === 'string' && /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(last.statusCreationDate)
      ? Date.parse(`${last.statusCreationDate.replace(' ', 'T')}+01:00`) : NaN;
    const note = typeof last?.statusDescription === 'string' ? last.statusDescription.slice(0, 300) : undefined;
    return { providerRef, status, note, ...(String(r.order?.orderStatus ?? '').trim().toLowerCase() === 'returned' ? { returned: true } : {}), occurredAt: new Date(Number.isFinite(stamped) ? stamped : this.now()).toISOString() };
  }

  /** Needs FEZ_WEBHOOK_VERIFIED=true: Fez has not confirmed its signing algorithm. Until then every webhook is refused. */
  parseWebhook(headers: Record<string, string | undefined>, raw: string): CourierUpdate[] {
    if (process.env.FEZ_WEBHOOK_VERIFIED !== 'true' || !this.webhookSecret) throw new Error('BAD_SIGNATURE');
    const sig = headers['x-signature'] ?? '', stamp = headers['x-timestamp'] ?? '';
    const b = JSON.parse(raw);
    const orderNo = String(b.orderNumber ?? b.orderNo ?? ''), orderStatus = String(b.status ?? b.orderStatus ?? '');
    const at = /^\d+$/.test(stamp) ? Number(stamp) * (stamp.length <= 10 ? 1000 : 1) : Date.parse(stamp);
    if (!Number.isFinite(at) || Math.abs(this.now() - at) > 5 * 60_000) throw new Error('BAD_SIGNATURE');
    const expected = createHmac('sha256', this.webhookSecret).update(`${orderNo}${orderStatus}${stamp}`).digest('hex');
    if (!sig || sig.length !== expected.length || !timingSafeEqual(Buffer.from(sig), Buffer.from(expected))) throw new Error('BAD_SIGNATURE');
    const status = fezStatus(orderStatus);
    return orderNo && status ? [{ providerRef: orderNo, status, ...(orderStatus.trim().toLowerCase() === 'returned' ? { returned: true } : {}), occurredAt: new Date(at).toISOString() }] : [];
  }
}
