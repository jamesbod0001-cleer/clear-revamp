import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { searchPlaces, cleanQuery, venuePoint } from '../functions/shared/place-search';

// Meetup venue search: Nigeria only, the key stays on the server, any failure leaves the buyer free to type or pin.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/delivery-action/handler');
const call = (action: string, payload: any = {}, sub = 'buyer') =>
  Promise.resolve(handler({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));
const soon = () => new Date(Date.now() + 2 * 3600_000).toISOString();

beforeEach(() => {
  db.tables.clear();
  delete process.env.STADIA_SECRET_ID;
  db.seed('User', { id: 'buyer', phoneNumber: '+2348000000001', isPhoneVerified: true });
  db.seed('User', { id: 'seller', phoneNumber: '+2348000000002' });
  db.seed('Agreement', { id: 'a', shortCode: 'CLR1', amount: 2500, currency: 'NGN', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], status: 'FUNDED', description: 'Wig' });
});

const feature = (name: string, label: string, lng: number, lat: number) => ({ geometry: { coordinates: [lng, lat] }, properties: { name, label } });

test('search returns up to six Nigerian places, drops points outside Nigeria and duplicates, and sends the country filter', async () => {
  let asked = '';
  const fake = (async (url: string) => {
    asked = url;
    return { ok: true, json: async () => ({ features: [
      feature('Ikeja City Mall', 'Ikeja City Mall, Ikeja, Lagos, Nigeria', 3.3573, 6.6142),
      feature('Ikeja City Mall', 'Ikeja City Mall, Ikeja, Lagos, Nigeria', 3.3573, 6.6142),
      feature('Ikeja', 'Ikeja, London, UK', -0.1, 51.5),
      ...Array.from({ length: 8 }, (_, i) => feature(`Place ${i}`, `Place ${i}, Lagos, Nigeria`, 3.3 + i / 100, 6.5)),
    ] }) };
  }) as any;
  const r = await searchPlaces('Ikeja City', async () => 'k', { lat: 6.6, lng: 3.35 }, fake);
  assert.equal(r.status, 'ready');
  assert.equal(r.places.length, 6);
  assert.deepEqual(r.places[0], { name: 'Ikeja City Mall', address: 'Ikeja City Mall, Ikeja, Lagos, Nigeria', lat: 6.6142, lng: 3.3573 });
  assert.ok(!r.places.some(p => p.address.includes('London')));
  const u = new URL(asked);
  assert.equal(u.searchParams.get('boundary.country'), 'NG');
  assert.equal(u.searchParams.get('focus.point.lat'), '6.6');
});

test('without a key search is off, and a failing service returns no places', async () => {
  assert.deepEqual(await searchPlaces('Ikeja', undefined), { status: 'disabled', places: [] });
  assert.deepEqual(await searchPlaces('Ikeja', async () => 'k', null, (async () => ({ ok: false })) as any), { status: 'unavailable', places: [] });
  assert.deepEqual(await searchPlaces('Ikeja', async () => 'k', null, (async () => { throw new Error('down'); }) as any), { status: 'unavailable', places: [] });
  // The action itself, with no key configured on the function.
  assert.deepEqual(await call('searchPlaces', { q: 'Ikeja City Mall' }), { status: 'disabled', places: [] });
  assert.deepEqual(await call('searchPlaces', { q: 'ab' }), { status: 'ready', places: [] }, 'too short: no search');
});

test('searches are rate limited per person', async () => {
  // Offline the shared limiter has no table, so the handler wiring is checked through a store that counts like DynamoDB.
  const { withinRateLimit } = await import('../functions/shared/rate-limit');
  const counts = new Map<string, number>();
  const store = { send: async (cmd: any) => {
    const id = cmd.input.Key.id, n = counts.get(id) ?? 0;
    if (n >= cmd.input.ExpressionAttributeValues[':limit']) throw Object.assign(new Error('limit'), { name: 'ConditionalCheckFailedException' });
    counts.set(id, n + 1);
  } };
  let allowed = 0;
  for (let i = 0; i < 125; i++) if (await withinRateLimit('place-search', 'buyer', 120, 3600, store, 'T')) allowed++;
  assert.equal(allowed, 120);
  assert.equal(await withinRateLimit('place-search', 'seller', 120, 3600, store, 'T'), true, 'another person is not affected');
  const src = (await import('node:fs')).readFileSync(new URL('../functions/delivery-action/handler.ts', import.meta.url), 'utf8');
  assert.match(src, /withinRateLimit\('place-search', sub, 120, 3600\)/, 'the action uses the limiter');
});

test('a picked or pinned venue keeps its position only when it is a real point in Nigeria', async () => {
  await assert.rejects(call('setMeetup', { place: { name: 'Somewhere', lat: 51.5, lng: -0.1 }, pinnedVenue: true, at: soon() }), /INVALID_PLACE/);
  await call('setMeetup', { place: { name: 'Ikeja City Mall', address: 'Obafemi Awolowo Way, Ikeja', lat: 6.6142, lng: 3.3573 }, pinnedVenue: true, at: soon() });
  const venue = db.rows('Shipment')[0].meetupPlace;
  assert.equal(venue.lat, 6.6142);
  assert.equal(venue.address, 'Obafemi Awolowo Way, Ikeja');
  assert.equal(cleanQuery('  a  '), null);
  assert.equal(venuePoint('6.6', '3.3'), null, 'strings are not positions');
});
