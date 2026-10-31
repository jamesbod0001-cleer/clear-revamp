import { createHmac, timingSafeEqual } from 'node:crypto';
import type { Addr, Booking, CourierProvider, CourierUpdate, Quote, ShipStatus } from './courier-provider';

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
 * Env: COURIER_PROVIDERS=shipbubble, SHIPBUBBLE_BASE_URL (default https://api.shipbubble.com), secret SHIPBUBBLE_API_KEY,
 *      SHIPBUBBLE_CATEGORY_ID (package category id from GET categories in your dashboard/API), SHIPBUBBLE_SERVICE_CODES (optional "gigl,kwik").
 */
const STATUS: Record<string, ShipStatus> = {
  pending: 'BOOKED', confirmed: 'BOOKED', scheduled: 'BOOKED', picked_up: 'PICKED_UP', in_transit: 'IN_TRANSIT',
  out_for_delivery: 'OUT_FOR_DELIVERY', completed: 'DELIVERED', delivered: 'DELIVERED', cancelled: 'CANCELLED', failed: 'FAILED', returned: 'FAILED',
};

export class ShipbubbleCourier implements CourierProvider {
  name = 'shipbubble';
  constructor(private baseUrl: string, private apiKey: string) {}

  private async call(method: 'GET' | 'POST', path: string, body?: unknown) {
    const res = await fetch(`${this.baseUrl}${path}`, { method, headers: { Authorization: `Bearer ${this.apiKey}`, 'Content-Type': 'application/json', Accept: 'application/json' }, body: body ? JSON.stringify(body) : undefined });
    const json: any = await res.json().catch(() => ({}));
    if (!res.ok || json.status === 'failed') {
      const e = new Error(Array.isArray(json.errors) ? json.errors.join('; ') : json.message ?? `Shipbubble HTTP ${res.status}`);
      e.name = 'COURIER_ERROR';
      throw e;
    }
    return json.data;
  }

  private async addressCode(a: Addr, fallbackName: string) {
    const d = await this.call('POST', '/v1/shipping/address/validate', {
      name: a.contactName ?? a.name ?? fallbackName,
      email: `deliveries+${Date.now()}@${process.env.SHIPBUBBLE_CONTACT_DOMAIN}`, // Shipbubble requires an email; Cleer is the shipper of record
      phone: a.phone ?? process.env.CLEER_SUPPORT_PHONE ?? '+2340000000000',
      address: a.address ?? a.name,
      ...(a.lat != null && a.lng != null ? { latitude: a.lat, longitude: a.lng } : {}),
    });
    return d.address_code as number;
  }

  async quote(pickup: Addr, dropoff: Addr, weightKg: number, valueNgn: number): Promise<Quote[]> {
    const [from, to] = await Promise.all([this.addressCode(pickup, 'Cleer seller'), this.addressCode(dropoff, 'Cleer buyer')]);
    const now = new Date(); if (now.getUTCHours() + 1 >= 18) now.setUTCDate(now.getUTCDate() + 1); // after 6pm WAT → tomorrow
    const codes = process.env.SHIPBUBBLE_SERVICE_CODES ? `/${process.env.SHIPBUBBLE_SERVICE_CODES}` : '';
    const d = await this.call('POST', `/v1/shipping/fetch_rates${codes}`, {
      sender_address_code: from, reciever_address_code: to, pickup_date: now.toISOString().slice(0, 10),
      category_id: Number(process.env.SHIPBUBBLE_CATEGORY_ID ?? 0),
      package_items: [{ name: 'Cleer order', description: 'Escrow-protected order', unit_weight: String(Math.max(0.1, weightKg)), unit_amount: String(Math.round(valueNgn)), quantity: '1' }],
      package_dimension: { length: 30, width: 20, height: 15 },
    });
    const expiresAt = new Date(Date.now() + 6 * 86_400_000).toISOString();
    return (d.couriers ?? []).map((c: any) => ({
      provider: this.name, serviceName: c.courier_name, price: Number(c.total), quoteId: `${d.request_token}|${c.service_code}|${c.courier_id}`,
      etaHours: /same day/i.test(c.delivery_eta ?? '') ? 8 : /next day|24/i.test(c.delivery_eta ?? '') ? 24 : undefined, expiresAt,
    }));
  }

  async book(quoteId: string): Promise<Booking> {
    const [request_token, service_code, courier_id] = quoteId.split('|');
    const d = await this.call('POST', '/v1/shipping/labels', { request_token, service_code, courier_id });
    return { providerRef: d.order_id, trackingUrl: d.tracking_url, eta: d.delivery_eta_time ?? undefined };
  }

  async cancel(providerRef: string) { await this.call('POST', `/v1/shipping/labels/cancel/${encodeURIComponent(providerRef)}`); }

  async track(): Promise<CourierUpdate | null> { return null; } // status arrives by webhook

  parseWebhook(headers: Record<string, string | undefined>, raw: string): CourierUpdate[] {
    const sig = headers['x-ship-signature'] ?? '';
    const expected = createHmac('sha512', this.apiKey).update(raw).digest('hex');
    if (!sig || sig.length !== expected.length || !timingSafeEqual(Buffer.from(sig), Buffer.from(expected))) throw new Error('BAD_SIGNATURE');
    const b = JSON.parse(raw);
    if (!String(b.event ?? '').startsWith('shipment.') || !b.order_id) return [];
    const status = b.event === 'shipment.cancelled' ? 'CANCELLED' : STATUS[String(b.status ?? '').toLowerCase()];
    if (!status) return [];
    const last = Array.isArray(b.package_status) ? b.package_status.at(-1) : null;
    return [{ providerRef: b.order_id, status, note: b.courier?.tracking_message ?? last?.status, occurredAt: last?.datetime ?? b.date ?? new Date().toISOString() }];
  }
}
