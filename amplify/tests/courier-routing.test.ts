import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { routeQuotes, deliveryClassOf, parseSort, unknownCapFrom, deliveryMarkupFrom, DEFAULT_UNKNOWN_CAP_NGN } from '../functions/shared/courier-router';
import { checkAtDoor, distanceMeters } from '../functions/shared/door-check';
import { envLiabilityCap, type CourierCapabilities, type Quote } from '../functions/shared/providers/courier-provider';

const q = (provider: string, price: number, etaHours?: number): Quote => ({ provider, serviceName: provider, price, etaHours, quoteId: `${provider}-${price}` });
const caps: Record<string, CourierCapabilities> = {
  small: { sameDay: true, handoverCode: false, liabilityCapNgn: 200_000 },
  big: { sameDay: false, handoverCode: true, liabilityCapNgn: 1_000_000 },
  unknown: { sameDay: true },
};
const base = { capabilities: (p: string) => caps[p], deliveryClass: 'standard' as const };

test('a ₦650,000 phone is never offered a ₦200,000-cap courier unless that courier sells cover, which is then locked on', () => {
  const quotes = [q('small', 1500, 24), q('big', 4000, 48)];
  const r = routeQuotes({ ...base, quotes, valueNgn: 650_000 });
  assert.deepEqual(r.quotes.map(x => x.provider), ['big']);
  assert.equal(r.hidden.liability, 1);
  // Red Star style: ₦100,000 included, 1.5% of declared value above that.
  const insured: Record<string, CourierCapabilities> = { ...caps, small: { ...caps.small, coverOptions: [{ maxNgn: 5_000_000, rate: 0.015 }] } };
  const covered = routeQuotes({ ...base, capabilities: (p: string) => insured[p], quotes, valueNgn: 650_000 });
  const small = covered.quotes.find(x => x.provider === 'small')!;
  assert.equal(small.coverRequired, true);
  assert.equal(small.coverNgn, 9750);
  assert.equal(small.totalNgn, 11250);
  assert.equal(covered.quotes.find(x => x.provider === 'big')!.coverRequired, false);
});

test('below the included cover, cover is an optional tick-box and only charged when ticked', () => {
  const topship = { tops: { sameDay: false, liabilityCapNgn: 10_000, coverOptions: [{ maxNgn: 300_000, flatNgn: 12_000 }, { maxNgn: 1_000_000, rate: 0.05 }] } };
  const cap = (p: string) => (topship as any)[p];
  // Above ₦10,000 goodwill: the cheapest option that reaches the value is required.
  const a = routeQuotes({ ...base, capabilities: cap, quotes: [q('tops', 20_000, 96)], valueNgn: 250_000 });
  assert.equal(a.quotes[0].coverNgn, 12_000); assert.equal(a.quotes[0].coverRequired, true);
  const b = routeQuotes({ ...base, capabilities: cap, quotes: [q('tops', 20_000, 96)], valueNgn: 900_000 });
  assert.equal(b.quotes[0].coverNgn, 45_000);
  assert.equal(routeQuotes({ ...base, capabilities: cap, quotes: [q('tops', 20_000, 96)], valueNgn: 1_500_000 }).quotes.length, 0);
  // Below the included cover: offered, not charged unless ticked.
  const insured = { x: { liabilityCapNgn: 200_000, coverOptions: [{ maxNgn: 200_000, flatNgn: 500 }] } };
  const c = routeQuotes({ ...base, capabilities: (p: string) => (insured as any)[p], quotes: [q('x', 2000, 24)], valueNgn: 50_000 });
  assert.equal(c.quotes[0].optionalCoverNgn, 500); assert.equal(c.quotes[0].coverNgn, 0); assert.equal(c.quotes[0].totalNgn, 2000);
  const d = routeQuotes({ ...base, capabilities: (p: string) => (insured as any)[p], quotes: [q('x', 2000, 24)], valueNgn: 50_000, optionalCover: true });
  assert.equal(d.quotes[0].coverNgn, 500); assert.equal(d.quotes[0].totalNgn, 2500); assert.equal(d.quotes[0].coverRequired, false);
});

test('no markup by default; a configured markup is added to every quote; quote cards carry proof type and included cover', () => {
  assert.equal(deliveryMarkupFrom({} as any), 0);
  assert.equal(deliveryMarkupFrom({ DELIVERY_FEE_MARKUP_NGN: '150' } as any), 150);
  assert.equal(deliveryMarkupFrom({ DELIVERY_FEE_MARKUP_NGN: '-5' } as any), 0);
  const fezCaps = { fez: { liabilityCapNgn: 200_000, podType: 'PHOTO_AND_OTP' as const } };
  const r = routeQuotes({ ...base, capabilities: (p: string) => (fezCaps as any)[p], quotes: [q('fez', 1997.5)], valueNgn: 80_000, markupNgn: 150 });
  assert.equal(r.quotes[0].totalNgn, 2147.5);
  assert.equal(r.quotes[0].proofOfDelivery, 'PHOTO_AND_OTP');
  assert.equal(r.quotes[0].includedCoverNgn, 200_000);
  assert.equal(routeQuotes({ ...base, quotes: [q('unknown', 100)], valueNgn: 10 }).quotes[0].proofOfDelivery, 'UNKNOWN');
});

test('an unknown liability cap is treated cautiously, and operators can raise it', () => {
  const quotes = [q('unknown', 1000, 4)];
  assert.equal(routeQuotes({ ...base, quotes, valueNgn: DEFAULT_UNKNOWN_CAP_NGN + 1 }).quotes.length, 0);
  assert.equal(routeQuotes({ ...base, quotes, valueNgn: DEFAULT_UNKNOWN_CAP_NGN }).quotes.length, 1);
  assert.equal(routeQuotes({ ...base, quotes, valueNgn: 300_000, unknownCapNgn: 500_000 }).quotes.length, 1);
  assert.equal(unknownCapFrom({ COURIER_UNKNOWN_CAP_NGN: '250000' } as any), 250_000);
  assert.equal(unknownCapFrom({ COURIER_UNKNOWN_CAP_NGN: 'abc' } as any), DEFAULT_UNKNOWN_CAP_NGN);
  assert.equal(routeQuotes({ ...base, quotes: [q('nobody', 10, 4)], valueNgn: 50, capabilities: () => undefined }).quotes.length, 1);
});

test('perishable deals only see couriers that can deliver in hours', () => {
  assert.equal(deliveryClassOf({ isPerishable: true }), 'same_day');
  assert.equal(deliveryClassOf({ isPerishable: false }), 'standard');
  const quotes = [q('small', 1500, 4), q('small', 900, 24), q('big', 700, 4), q('unknown', 800)];
  const r = routeQuotes({ ...base, quotes, valueNgn: 6000, deliveryClass: 'same_day' });
  assert.deepEqual(r.quotes.map(x => `${x.provider}:${x.price}`), ['small:1500']);
  assert.equal(r.hidden.sameDay, 3);
});

test('quotes are tagged and sorted so a user can pick cheapest, fastest or best fit', () => {
  const quotes = [q('small', 3000, 4), q('big', 1200, 48), q('unknown', 2000, 24)];
  const price = routeQuotes({ ...base, quotes, valueNgn: 50_000 });
  assert.deepEqual(price.quotes.map(x => x.provider), ['big', 'unknown', 'small']);
  const tag = (name: string) => price.quotes.find(x => x.provider === name)!.tags;
  assert.deepEqual(tag('big'), ['cheapest', 'recommended']);
  assert.deepEqual(tag('small'), ['fastest']);
  assert.deepEqual(routeQuotes({ ...base, quotes, valueNgn: 50_000, sort: 'speed' }).quotes.map(x => x.provider), ['small', 'unknown', 'big']);
  const best = routeQuotes({ ...base, quotes, valueNgn: 50_000, sort: 'best' });
  assert.equal(best.quotes[0].provider, 'big');
  assert.equal(best.quotes[0].proofMode, 'HANDOVER_CODE');
  assert.equal(best.quotes.find(x => x.provider === 'small')!.proofMode, 'COURIER_POD_AND_BUYER');
  assert.equal(parseSort('speed'), 'speed'); assert.equal(parseSort('nonsense'), 'price'); assert.equal(parseSort(undefined), 'price');
});

test('an empty result is safe, and a courier with no known speed is never tagged fastest', () => {
  assert.deepEqual(routeQuotes({ ...base, quotes: [], valueNgn: 100 }).quotes, []);
  const r = routeQuotes({ ...base, quotes: [q('unknown', 500)], valueNgn: 100 });
  assert.deepEqual(r.quotes[0].tags, ['cheapest', 'recommended']);
});

test('a courier cap is read from its own environment variable only when it is a positive number', () => {
  assert.equal(envLiabilityCap('shipbubble', { SHIPBUBBLE_LIABILITY_CAP_NGN: '200000' } as any), 200_000);
  assert.equal(envLiabilityCap('shipbubble', { SHIPBUBBLE_LIABILITY_CAP_NGN: '-5' } as any), undefined);
  assert.equal(envLiabilityCap('shipbubble', {} as any), undefined);
});

const door = { lat: 6.4281, lng: 3.4219 };
const fresh = new Date().toISOString();
test('the door check blocks a clearly distant rider and never blocks a rider with no usable location', () => {
  const near = { lat: door.lat + 0.0003, lng: door.lng, at: fresh };
  const far = { lat: door.lat + 0.01, lng: door.lng, at: fresh };
  assert.ok(distanceMeters(door, near) < 100 && distanceMeters(door, far) > 1000);
  assert.equal(checkAtDoor(door, near), 'AT_DOOR');
  assert.equal(checkAtDoor(door, far), 'TOO_FAR');
  assert.equal(checkAtDoor(door, { ...far, at: new Date(Date.now() - 10 * 60_000).toISOString() }), 'UNKNOWN');
  assert.equal(checkAtDoor(door, { ...far, accuracyM: 500 }), 'UNKNOWN');
  assert.equal(checkAtDoor(door, { lat: null, lng: null, at: fresh }), 'UNKNOWN');
  assert.equal(checkAtDoor({ lat: null, lng: null }, far), 'UNKNOWN');
  assert.equal(checkAtDoor(undefined, far), 'UNKNOWN');
  assert.equal(checkAtDoor(door, { ...far, at: new Date(Date.now() + 3_600_000).toISOString() }), 'UNKNOWN');
});

process.env.RIDER_GATEWAY_URL = 'https://rider.example/';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/delivery-action/handler');
const call = (action: string, payload: any = {}, sub = 'seller') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const pickup = { name: 'Shop', address: '12 Allen Ave, Ikeja', state: 'Lagos' }, dropoff = { name: 'Buyer', address: '4 Admiralty Way, Lekki', state: 'Lagos' };

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', identityId: 'b', phoneNumber: '+2348000000001' });
  db.seed('User', { id: 'seller', identityId: 's', phoneNumber: '+2348000000002' });
});
const agreement = (extra: any) => db.seed('Agreement', { id: 'a', shortCode: 'C', currency: 'NGN', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], status: 'FUNDED', description: 'Item', ...extra });

test('the quotes action returns ranked, tagged quotes and explains what was hidden', async () => {
  agreement({ amount: 50_000 });
  const r = await call('quotes', { pickup, dropoff, sort: 'speed' });
  assert.ok(r.quotes.length >= 2);
  assert.equal(r.deliveryClass, 'standard');
  assert.ok(r.quotes.every((x: any) => x.quoteToken && Array.isArray(x.tags) && typeof x.proofMode === 'string'));
  assert.ok(r.quotes[0].etaHours <= r.quotes[1].etaHours);
});

test('a high-value item has no courier quotes when the only courier cap is below its value', async () => {
  agreement({ amount: 650_000 });
  const r = await call('quotes', { pickup, dropoff });
  assert.equal(r.quotes.length, 0);
  assert.ok(r.hidden.liability > 0);
});

test('a perishable order is offered only same-day options', async () => {
  agreement({ amount: 6_000, isPerishable: true });
  const r = await call('quotes', { pickup, dropoff });
  assert.equal(r.deliveryClass, 'same_day');
  assert.ok(r.quotes.length >= 1 && r.quotes.every((x: any) => x.etaHours <= 8));
  assert.ok(r.hidden.sameDay >= 1);
});
