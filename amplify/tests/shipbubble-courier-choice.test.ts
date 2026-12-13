import test from 'node:test';
import assert from 'node:assert/strict';
import { ShipbubbleCourier, etaHoursFrom, shipbubbleKey } from '../functions/shared/providers/shipbubble';
import { enabledCouriers, quoteLabel } from '../functions/shared/providers/courier-provider';
import { courierKeyMode } from '../functions/shared/business-env';

function withEnv(t: { after(fn: () => void): void }, values: Record<string, string | undefined>) {
  const saved = Object.fromEntries(Object.keys(values).map(k => [k, process.env[k]]));
  t.after(() => { for (const [k, v] of Object.entries(saved)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; } });
  for (const [k, v] of Object.entries(values)) { if (v === undefined) delete process.env[k]; else process.env[k] = v; }
}

test('each Shipbubble price is named by the courier that carries it, and couriers that need a drop-off are left out', async t => {
  const realFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = realFetch; });
  withEnv(t, { SHIPBUBBLE_CATEGORY_ID: '42' });
  globalThis.fetch = (async (url: string) => {
    if (url.endsWith('/address/validate')) return Response.json({ data: { address_code: 123 } });
    return Response.json({ data: { request_token: 'req', couriers: [
      { currency: 'NGN', total: 2400, courier_id: 'gigl', courier_name: 'GIG Logistics', service_code: 'gigl', service_type: 'pickup', delivery_eta: 'Within 2 - 3 working days' },
      { currency: 'NGN', total: 1900, courier_id: 'fez', courier_name: '  Fez   delivery ', service_code: 'fez', service_type: 'pickup', delivery_eta: 'Within 23 hrs' },
      { currency: 'NGN', total: 900, courier_id: 'hub', courier_name: 'Hub Station', service_code: 'hub', service_type: 'dropoff', delivery_eta: 'Within 2 days' },
    ] } });
  }) as typeof fetch;
  const rates = await new ShipbubbleCourier('https://api.shipbubble.com', 'sb_sandbox_x').quote({ name: 'Ikeja' }, { name: 'Yaba' }, 1, 15000);
  assert.deepEqual(rates.map(r => [r.carrier, r.serviceName, r.price, r.etaHours, r.quoteId]), [
    ['GIG Logistics', 'GIG Logistics', 2400, 72, 'req|gigl|gigl'],
    // The name people read is tidied; the internal service name stays exactly as Shipbubble sent it, for re-pricing.
    ['Fez delivery', '  Fez   delivery ', 1900, 23, 'req|fez|fez'],
  ]);
});

test('a Shipbubble price reads as its courier "via Shipbubble", so the same courier priced directly is a separate choice', () => {
  assert.deepEqual(quoteLabel({ serviceName: 'Fez delivery', carrier: 'Fez delivery' }, 'Shipbubble'), { providerName: 'Fez delivery', serviceName: 'Via Shipbubble' });
  assert.deepEqual(quoteLabel({ serviceName: 'Next day' }, 'Fez Delivery'), { providerName: 'Fez Delivery', serviceName: 'Next day' });
});

test('delivery times come from Shipbubble\'s delivery time first, then its wording', () => {
  const now = Date.parse('2026-12-11T09:00:00+01:00');
  assert.equal(etaHoursFrom({ delivery_eta_time: '2026-12-11 21:30:00', delivery_eta: 'Within 2 days' }, now), 13);
  // A time already past, or one in an unknown shape, falls back to the wording.
  assert.equal(etaHoursFrom({ delivery_eta_time: '2026-12-10 21:30:00', delivery_eta: 'Within 9 hrs' }, now), 9);
  assert.equal(etaHoursFrom({ delivery_eta_time: 'soon', delivery_eta: '1 to 2 business days' }, now), 48);
  assert.equal(etaHoursFrom({ delivery_eta: 'Same day delivery' }, now), 8);
  assert.equal(etaHoursFrom({ delivery_eta: 'Next day' }, now), 24);
  assert.equal(etaHoursFrom({ delivery_eta: 'Ask the courier' }, now), undefined);
  assert.equal(etaHoursFrom({}, now), undefined);
});

test('a Shipbubble test key is refused on production, and a live key everywhere else', () => {
  assert.throws(() => shipbubbleKey({ SHIPBUBBLE_KEY_MODE: 'live', SHIPBUBBLE_API_KEY: 'sb_sandbox_abc' }), /test key on production/);
  assert.equal(shipbubbleKey({ SHIPBUBBLE_KEY_MODE: 'live', SHIPBUBBLE_API_KEY: ' sb_prod_abc ' }), 'sb_prod_abc');
  assert.throws(() => shipbubbleKey({ SHIPBUBBLE_KEY_MODE: 'sandbox', SHIPBUBBLE_API_KEY: 'sb_prod_abc' }), /live key outside production/);
  // No mode written (a local sandbox) counts as testing.
  assert.throws(() => shipbubbleKey({ SHIPBUBBLE_API_KEY: 'sb_prod_abc' }), /live key outside production/);
  assert.equal(shipbubbleKey({ SHIPBUBBLE_KEY_MODE: 'sandbox', SHIPBUBBLE_API_KEY: 'sb_sandbox_abc' }), 'sb_sandbox_abc');
  // The placeholder kept while Shipbubble is off is not refused here; Shipbubble itself rejects it if it is ever used.
  assert.equal(shipbubbleKey({ SHIPBUBBLE_KEY_MODE: 'live', SHIPBUBBLE_API_KEY: 'not-used-in-testing' }), 'not-used-in-testing');
});

test('with the wrong Shipbubble key the other couriers still give prices', t => {
  withEnv(t, { COURIER_PROVIDERS: 'mock,shipbubble', AMPLIFY_DATA_BUSINESS_ENV: 'sandbox', SHIPBUBBLE_KEY_MODE: 'sandbox', SHIPBUBBLE_API_KEY: 'sb_prod_abc' });
  const logged: string[] = [];
  const realError = console.error;
  console.error = (line: string) => { logged.push(line); };
  t.after(() => { console.error = realError; });
  assert.deepEqual(enabledCouriers().map(c => c.name), ['mock']);
  assert.match(logged.join('\n'), /courier left out.*shipbubble/);
  assert.doesNotMatch(logged.join('\n'), /sb_prod_abc/);
  process.env.SHIPBUBBLE_API_KEY = 'sb_sandbox_abc';
  assert.deepEqual(enabledCouriers().map(c => c.name), ['mock', 'shipbubble']);
});

test('only production must hold a live courier key; testing never does, even on live payment rails', () => {
  assert.equal(courierKeyMode({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', AWS_BRANCH: 'main' }), 'live');
  assert.equal(courierKeyMode({ AMPLIFY_DATA_BUSINESS_ENV: 'prod', AWS_BRANCH: 'testing' }), 'sandbox');
  assert.equal(courierKeyMode({ AMPLIFY_DATA_BUSINESS_ENV: 'sandbox', AWS_BRANCH: 'main' }), 'sandbox');
  assert.equal(courierKeyMode({}), 'sandbox');
});
