import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { DellymanCourier, DELLYMAN_TEST_URL, DELLYMAN_LIVE_URL, dellymanErrorKind, dellymanStatus, type DellymanCredentials } from '../functions/shared/providers/dellyman';
import { dellymanBaseUrl } from '../functions/shared/business-env';
import { kindOf, courierName } from '../functions/shared/delivery-rules';
import { courierByName } from '../functions/shared/providers/courier-provider';

// The example responses published at https://dellyman.com/rest-api/ (read 13 Dec 2026). None was captured from a real call.
const QUOTES = { ResponseCode: 100, ResponseMessage: 'Success', Companies: [{ CompanyID: 643, Name: 'Delly Logistics Africa Ltd', TotalPrice: 1584, OriginalPrice: 1584, PayableAmount: 1584,
  SavedPrice: 0, SameDayPrice: 1584, DeductablePrice: 1584, AvgRating: 5, NumberOfOrders: 300, NumberOfRating: 2 }], RejectedCompanies: {}, Products: {}, Distance: 17 };
const BOOKED = { ResponseCode: 100, ResponseMessage: 'Success', OrderID: 5585, OrderCode: 'ORD5189', TrackingID: '483632023805', Reference: 'ORD5189', Packages: [{ PackageID: 5084, PackageTrackingID: '639499415679' }] };
const TRACK = { OrderID: 5117, OrderCode: 'ORD4724', OrderStatus: 'ASSIGNED', OrderedAt: '2023-04-26 12:50:53', AssignedAt: '2023-04-26 12:50:55', PickedUpAt: null, DeliveredAt: null, CancelledAt: null,
  RejectedAt: null, Note: null, RiderName: 'Simon Melody', RiderLatitude: null, RiderLongitude: null, Comments: [{ Comment: 'Receiver is not reachable on his cell', CreatedAt: '2023-08-07 13:38:56' }],
  Packages: [{ PackageDescription: 'Package', IsDelivered: 0, PackageStatus: 'ASSIGNED', PackageRef: null, Distance: 2 }] };
const WEBHOOK = { status: true, message: 'successful', order: { OrderID: '88601', OrderCode: 'ORD81974', CustomerID: '10105', CompanyID: '734', TrackingID: '8955533996', OrderDate: '2022-12-08 09:04:46',
  OrderStatus: 'INTRANSIT', OrderPrice: '1000.00', AssignedAt: '2022-12-08 15:45:18', PickedUpAt: '2022-12-08 14:45:30', DeliveredAt: null, CancelledAt: null, Note: null,
  Packages: [{ PackageID: '8955533996', PackageTrackingID: '8955533996', PackageRef: 'yu784677356', PackageStatus: 'DELIVERED' }] } };

type Call = { url: string; method: string; headers: any; body: any };
const TEST_KEY: DellymanCredentials = { apiKey: 'key-1', webhookSecret: 'hook-secret', environment: 'test' };
// 10:00 in Lagos on Wednesday 9 Dec 2026.
function courier(handler: (c: Call) => unknown, opts: { now?: number; creds?: DellymanCredentials; base?: string } = {}) {
  const calls: Call[] = [];
  const fetchImpl = (async (url: any, init: any) => {
    const c = { url: String(url), method: init.method, headers: init.headers, body: init.body ? JSON.parse(init.body) : undefined };
    calls.push(c);
    const out: any = handler(c);
    return new Response(JSON.stringify(out), { status: out?.__status ?? 200 });
  }) as typeof fetch;
  const now = opts.now ?? Date.parse('2026-12-09T09:00:00Z');
  return { calls, dm: new DellymanCourier(opts.base ?? `${DELLYMAN_TEST_URL}/`, async () => opts.creds ?? TEST_KEY, fetchImpl, () => now) };
}
const ikeja = { name: 'Shop', address: '12 Allen Ave, Ikeja', state: 'Lagos', phone: '08030000001', contactName: 'Ada Seller' };
const lekki = { name: 'Buyer', address: '5 Admiralty Way, Lekki Phase 1', state: 'Lagos', phone: '+2348030000002', contactName: 'Bola Buyer' };
const abuja = { name: 'Buyer', address: '5 Gwarinpa Estate', state: 'FCT', phone: '+2348030000003' };
const meta = { agreementId: 'agr-1', description: 'Wig' };

test('a quote asks GetQuotes the documented way and prices in naira', async () => {
  const { dm, calls } = courier(() => QUOTES);
  const [q, ...rest] = await dm.quote(ikeja, lekki, 2);
  assert.equal(rest.length, 0);
  assert.equal(q.provider, 'dellyman');
  assert.equal(q.price, 1584);
  assert.equal(q.serviceName, 'Same-day bike');
  assert.equal(q.etaHours, 7); // 10:00 until that day's 17:00 in Lagos
  assert.equal(q.quoteId, `dm|643|2|${Date.parse('2026-12-09T09:00:00Z')}|1584`);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].url, 'https://dev.dellyman.com/api/v3.0/GetQuotes');
  assert.equal(calls[0].method, 'POST');
  assert.equal(calls[0].headers.Authorization, 'Bearer key-1');
  assert.deepEqual(calls[0].body, { PaymentMode: 'online', Vehicle: 'Bike', IsInstantDelivery: 0, PickupRequestedTime: '08:00 AM to 05:00 PM', IsProductOrder: 0, ProductAmount: [],
    PickupRequestedDate: '2026/12/09', PickupAddress: '12 Allen Ave, Ikeja, Lagos, Nigeria', DeliveryAddress: ['5 Admiralty Way, Lekki Phase 1, Lagos, Nigeria'] });
});

test('the highest published figure is charged, the cheapest company wins, and late in the day the pickup is tomorrow', async () => {
  const two = { ...QUOTES, Companies: [{ CompanyID: 700, TotalPrice: 3000, PayableAmount: 3000 }, { CompanyID: 643, TotalPrice: 1500, PayableAmount: 1700, SameDayPrice: '1600.50' }, { CompanyID: 'x', TotalPrice: 10 }, { CompanyID: 9, TotalPrice: 'free' }] };
  const { dm, calls } = courier(() => two, { now: Date.parse('2026-12-09T15:30:00Z') }); // 16:30 in Lagos
  const [q] = await dm.quote(ikeja, lekki, 1.26);
  assert.equal(q.price, 1700);
  assert.match(q.quoteId, /^dm\|643\|1\.3\|\d+\|1700$/);
  assert.equal(calls[0].body.PickupRequestedDate, '2026/12/10');
  assert.equal(q.etaHours, 25);
});

test('no price is offered for another state, an unknown state, abroad, or more than a bike carries; a bad reply is an error', async () => {
  const { dm, calls } = courier(() => QUOTES);
  assert.deepEqual(await dm.quote(ikeja, abuja, 2), []);
  assert.deepEqual(await dm.quote({ name: 'x', address: '12 Allen Ave, Ikeja' }, lekki, 2), []);
  assert.deepEqual(await dm.quote(ikeja, { ...lekki, country: 'GB' }, 2), []);
  assert.deepEqual(await dm.quote(ikeja, lekki, 10.5), []);
  assert.equal(calls.length, 0);
  assert.deepEqual(await courier(() => ({ ...QUOTES, Companies: [] })).dm.quote(ikeja, lekki, 2), []);
  await assert.rejects(courier(() => ({ ResponseCode: 400, ResponseMessage: 'The PickupAddress field is required.' })).dm.quote(ikeja, lekki, 2), /quote failed: The PickupAddress/);
  await assert.rejects(courier(() => ({ __status: 502 })).dm.quote(ikeja, lekki, 2), /quote failed/);
});

test('booking sends the documented order, collects no money at the door, and returns the tracking id', async () => {
  const { dm, calls } = courier(c => c.url.endsWith('/GetQuotes') ? QUOTES : BOOKED);
  const [q] = await dm.quote(ikeja, lekki, 2);
  const booking = await dm.book(q.quoteId, ikeja, lekki, meta);
  assert.deepEqual(booking, { providerRef: '483632023805' });
  const order = calls.find(c => c.url.endsWith('/BookOrder'))!;
  assert.equal(order.url, 'https://dev.dellyman.com/api/v3.0/BookOrder');
  assert.deepEqual(order.body, { OrderRef: `cleer-agr-1-${Date.parse('2026-12-09T09:00:00Z')}`, CompanyID: 643, PaymentMode: 'online', Vehicle: 'Bike', PickUpContactName: 'Ada Seller',
    PickUpContactNumber: '08030000001', PickUpGooglePlaceAddress: '12 Allen Ave, Ikeja, Lagos, Nigeria', PickUpLandmark: 'N/A', IsProductOrder: 0, IsInstantDelivery: 0,
    PickUpRequestedDate: '2026/12/09', PickUpRequestedTime: '08:00 AM to 05:00 PM', DeliveryRequestedTime: '08:00 AM to 05:00 PM', DeliveryTimeline: 'sameDay',
    Packages: [{ PackageDescription: 'Wig', DeliveryContactName: 'Bola Buyer', DeliveryContactNumber: '08030000002', PackageWeight: 2,
      DeliveryGooglePlaceAddress: '5 Admiralty Way, Lekki Phase 1, Lagos, Nigeria', DeliveryLandmark: 'N/A', ProductAmount: 0 }] });
});

test('a booking without a usable phone, or with a tampered quote, never reaches Dellyman', async () => {
  const { dm, calls } = courier(() => BOOKED);
  await assert.rejects(dm.book('dm|643|2|1|1584', ikeja, { ...lekki, phone: '12345' }, meta), (e: Error) => e.name === 'COURIER_REJECTED');
  await assert.rejects(dm.book('fez|Lagos|Lagos|2|1|0', ikeja, lekki, meta), /quote reference is invalid/);
  await assert.rejects(dm.book('dm|643|2|1|abc', ikeja, lekki, meta), /quote reference is invalid/);
  assert.equal(calls.length, 0);
});

test('an empty wallet is COURIER_WALLET_LOW: named in words, or shown by the wallet figure after an unexplained refusal', async () => {
  const worded = courier(() => ({ ResponseCode: 101, ResponseMessage: 'Insufficient wallet balance' }));
  await assert.rejects(worded.dm.book('dm|643|2|1|1584', ikeja, lekki, meta), (e: Error) => e.name === 'COURIER_WALLET_LOW');
  assert.equal(worded.calls.length, 1);

  const silent = courier(c => c.url.endsWith('/GetWalletBalance') ? { ResponseCode: 100, ResponseMessage: 'Success', WalletBalance: '250.00' } : { ResponseCode: 101, ResponseMessage: 'Order could not be created' });
  await assert.rejects(silent.dm.book('dm|643|2|1|1584', ikeja, lekki, meta), (e: Error) => e.name === 'COURIER_WALLET_LOW');
  assert.deepEqual(silent.calls.map(c => `${c.method} ${c.url}`), ['POST https://dev.dellyman.com/api/v3.0/BookOrder', 'GET https://dev.dellyman.com/api/v3.1/GetWalletBalance']);

  const funded = courier(c => c.url.endsWith('/GetWalletBalance') ? { ResponseCode: 100, WalletBalance: '25000.00' } : { __status: 400, ResponseCode: 400, ResponseMessage: 'The Vehicle field is invalid.' });
  await assert.rejects(funded.dm.book('dm|643|2|1|1584', ikeja, lekki, meta), (e: Error) => e.name === 'COURIER_REJECTED');
});

test('an unclear booking answer is never treated as a refusal, so the deal is not booked twice', async () => {
  for (const reply of [{ __status: 500, ResponseMessage: 'Server Error' }, { __status: 200 }, { ResponseCode: 101, ResponseMessage: 'OrderRef already exists' }, { ...BOOKED, TrackingID: null }]) {
    await assert.rejects(courier(() => reply).dm.book('dm|643|2|1|1584', ikeja, lekki, meta), (e: Error) => e.name === 'COURIER_ERROR');
  }
  assert.equal(dellymanErrorKind(401, undefined, 'Unauthenticated.'), 'COURIER_REJECTED');
  assert.equal(dellymanErrorKind(200, '101', 'No'), 'COURIER_ERROR');
  assert.equal(dellymanErrorKind(503, 400, 'Insufficient wallet balance'), 'COURIER_ERROR');
});

test('tracking maps every published status and reads times as Lagos time', async () => {
  const table: Array<[string, string | null]> = [['ONHOLD', 'BOOKED'], ['PENDING', 'BOOKED'], ['ASSIGNED', 'BOOKED'], ['INTRANSIT', 'IN_TRANSIT'], ['COMPLETED', 'DELIVERED'],
    ['CANCELLED', 'CANCELLED'], ['RETURNED', 'FAILED'], ['REJECTED', null], ['', null]];
  for (const [theirs, ours] of table) assert.equal(dellymanStatus(theirs), ours);
  assert.equal(dellymanStatus(null), null);

  const assigned = courier(() => TRACK);
  assert.deepEqual(await assigned.dm.track('599266951910'), { providerRef: '599266951910', status: 'BOOKED', occurredAt: '2023-04-26T11:50:55.000Z' });
  assert.deepEqual(assigned.calls[0].body, { TrackingID: '599266951910' });
  assert.equal(assigned.calls[0].url, 'https://dev.dellyman.com/api/v3.0/TrackOrder');

  const moving = { ...TRACK, OrderStatus: 'INTRANSIT', PickedUpAt: '2023-04-26 13:10:00', RiderLatitude: '6.6018', RiderLongitude: 3.3514, Note: ' Left the shop ' };
  assert.deepEqual(await courier(() => moving).dm.track('599266951910'), { providerRef: '599266951910', status: 'IN_TRANSIT', note: 'Left the shop', occurredAt: '2023-04-26T12:10:00.000Z', lat: 6.6018, lng: 3.3514 });

  const done = { ...TRACK, OrderStatus: 'COMPLETED', DeliveredAt: '2023-04-26 15:00:00', Packages: [{ IsDelivered: 1 }] };
  assert.equal((await courier(() => done).dm.track('599266951910'))?.status, 'DELIVERED');
  assert.equal((await courier(() => done).dm.track('599266951910'))?.occurredAt, '2023-04-26T14:00:00.000Z');
  const back = await courier(() => ({ ...TRACK, OrderStatus: 'RETURNED' })).dm.track('599266951910');
  assert.equal(back?.status, 'FAILED');
  assert.equal(back?.returned, true);
});

test('tracking never reports delivery on doubt, and a failed check is an error rather than silence', async () => {
  // "Completed" with a package still marked undelivered is not proof.
  assert.equal(await courier(() => ({ ...TRACK, OrderStatus: 'COMPLETED' })).dm.track('599266951910'), null);
  assert.equal(await courier(() => ({ ...TRACK, OrderStatus: 'SOMETHING_NEW' })).dm.track('599266951910'), null);
  await assert.rejects(courier(() => ({ __status: 500 })).dm.track('599266951910'), /tracking failed/);
  const { dm, calls } = courier(() => TRACK);
  await assert.rejects(dm.track('../etc'), /Invalid Dellyman tracking number/);
  assert.equal(calls.length, 0);
});

test('cancelling is refused without calling Dellyman: no cancel endpoint is published', async () => {
  const { dm, calls } = courier(() => ({}));
  await assert.rejects(dm.cancel(), (e: Error) => e.name === 'NOT_SUPPORTED');
  assert.equal(calls.length, 0);
});

test('a webhook is taken only with the right X-Dellyman-Signature', async () => {
  const raw = JSON.stringify(WEBHOOK), sig = createHmac('sha256', 'hook-secret').update(raw).digest('hex');
  const { dm } = courier(() => ({}));
  // Before the secret is loaded, even a correct signature is refused.
  assert.throws(() => dm.parseWebhook({ 'x-dellyman-signature': sig }, raw), /BAD_SIGNATURE/);
  await dm.prepare();
  assert.deepEqual(dm.parseWebhook({ 'x-dellyman-signature': sig }, raw), [{ providerRef: '8955533996', status: 'IN_TRANSIT', occurredAt: '2022-12-08T13:45:30.000Z' }]);
  assert.deepEqual(dm.parseWebhook({ 'x-dellyman-signature': sig.toUpperCase() }, raw), dm.parseWebhook({ 'x-dellyman-signature': sig }, raw));
  assert.throws(() => dm.parseWebhook({}, raw), /BAD_SIGNATURE/);
  assert.throws(() => dm.parseWebhook({ 'x-dellyman-signature': sig.replace(/.$/, sig.endsWith('0') ? '1' : '0') }, raw), /BAD_SIGNATURE/);
  assert.throws(() => dm.parseWebhook({ 'x-dellyman-signature': createHmac('sha256', 'other').update(raw).digest('hex') }, raw), /BAD_SIGNATURE/);
  // A body changed after signing (a status moved to delivered) fails.
  assert.throws(() => dm.parseWebhook({ 'x-dellyman-signature': sig }, raw.replace('INTRANSIT', 'COMPLETED')), /BAD_SIGNATURE/);
  // A signed payload that is not an order update is ignored.
  const other = JSON.stringify({ status: true, message: 'ping' });
  assert.deepEqual(dm.parseWebhook({ 'x-dellyman-signature': createHmac('sha256', 'hook-secret').update(other).digest('hex') }, other), []);
});

test('with no webhook secret in the secret, every webhook is refused and polling carries the status', async () => {
  const raw = JSON.stringify(WEBHOOK);
  const { dm } = courier(() => ({}), { creds: { apiKey: 'key-1', environment: 'test' } });
  await dm.prepare();
  assert.throws(() => dm.parseWebhook({ 'x-dellyman-signature': createHmac('sha256', '').update(raw).digest('hex') }, raw), /BAD_SIGNATURE/);
});

test('a key for the other environment is refused before any call, and only Dellyman addresses are accepted', async () => {
  const liveKeyOnTest = courier(() => QUOTES, { creds: { apiKey: 'k', environment: 'live' } });
  await assert.rejects(liveKeyOnTest.dm.quote(ikeja, lekki, 2), /holds a live key but the address is the test one/);
  const testKeyOnLive = courier(() => QUOTES, { base: DELLYMAN_LIVE_URL });
  await assert.rejects(testKeyOnLive.dm.quote(ikeja, lekki, 2), /holds a test key but the address is the live one/);
  assert.equal(liveKeyOnTest.calls.length + testKeyOnLive.calls.length, 0);
  for (const bad of ['http://dev.dellyman.com/api/v3.0', 'https://dev.dellyman.com.evil.example/api/v3.0', 'https://example.com/api/v3.0', 'https://dellyman.com/', 'nonsense']) {
    assert.throws(() => courier(() => ({}), { base: bad }), /not a Dellyman API address/);
  }
});

test('the build picks the address by deploy: testing never gets the live one, production never the test one', () => {
  const testing = { AMPLIFY_DATA_BUSINESS_ENV: 'prod', AWS_BRANCH: 'testing' }, production = { AMPLIFY_DATA_BUSINESS_ENV: 'prod', AWS_BRANCH: 'main' };
  assert.equal(dellymanBaseUrl({}), DELLYMAN_TEST_URL);
  assert.equal(dellymanBaseUrl(testing), DELLYMAN_TEST_URL);
  assert.equal(dellymanBaseUrl({ ...testing, DELLYMAN_BASE_URL: `${DELLYMAN_TEST_URL}/` }), DELLYMAN_TEST_URL);
  assert.throws(() => dellymanBaseUrl({ ...testing, DELLYMAN_BASE_URL: DELLYMAN_LIVE_URL }), /must be https:\/\/dev\.dellyman\.com/);
  assert.equal(dellymanBaseUrl(production), DELLYMAN_LIVE_URL);
  assert.throws(() => dellymanBaseUrl({ ...production, DELLYMAN_BASE_URL: DELLYMAN_TEST_URL }), /must be https:\/\/dellyman\.com/);
});

test('Dellyman is registered, counts as a courier booked through Cleer, and without its secret id every call fails', async () => {
  assert.equal(kindOf({ method: 'COURIER', provider: 'dellyman', providerRef: '483632023805' }), 'COURIER_BOOKED');
  assert.equal(courierName({ method: 'COURIER', provider: 'dellyman', providerRef: '483632023805' }), 'Dellyman');
  const before = process.env.DELLYMAN_SECRET_ID;
  delete process.env.DELLYMAN_SECRET_ID;
  try {
    const dm = courierByName('dellyman');
    assert.equal(dm.name, 'dellyman');
    await assert.rejects(dm.quote(ikeja, lekki, 2, 1000), /DELLYMAN_SECRET_ID is not set/);
    await assert.rejects(dm.prepare!(), /DELLYMAN_SECRET_ID is not set/);
  } finally { if (before !== undefined) process.env.DELLYMAN_SECRET_ID = before; }
});
