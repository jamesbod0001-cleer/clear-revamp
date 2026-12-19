import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// A person-to-person sale of goods: the buyer gives their delivery address when they make the deal (the seller never
// sees it), the seller gives the pickup and picks a courier price (or delivers it themselves) before accepting, and
// the buyer reviews the total before paying.

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const client = db.client();
const { handler: deliveryAction } = await import('../functions/delivery-action/handler');
const { handler: clientWrite } = await import('../functions/client-write/handler');
const { cancelAction, cancelOptions } = await import('../functions/shared/cancel');
const { buyerMayDeclineDelivery } = await import('../functions/shared/delivery-commit');
const { assertPayable } = await import('../functions/shared/payment-eligibility');
const { courierPlaceAbroad, openAddress } = await import('../functions/shared/courier-quote');

const call = async (action: string, payload: any = {}, sub = 'seller', agreementId = 'a') =>
  JSON.parse(await Promise.resolve(deliveryAction({ identity: { sub }, arguments: { agreementId, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})) as string);
const create = async (input: any, sub = 'buyer') => JSON.parse(await clientWrite({ identity: { sub }, arguments: { action: 'createAgreement', input: JSON.stringify(input) } } as any) as string);

const home = { name: 'Tolu Ade', address: '5 Bode Thomas Street, Surulere', state: 'Lagos', phone: '08098765432' };
const shop = { name: 'Ada Stores', address: '12 Allen Avenue, Ikeja', state: 'Lagos', phone: '08012345678' };
const base = { initiatorRole: 'SENDER', amount: 40000, currency: 'NGN', disbursementType: 'ONE_TIME', category: 'physical_goods', description: 'Phone', expectedReleaseDate: '2030-01-01', recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING' };

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Tolu', phoneNumber: '+2348098765432', kycTier: 'NIN' });
  db.seed('User', { id: 'seller', firstName: 'Ada', lastName: 'Okafor', phoneNumber: '+2348012345678', kycTier: 'NIN', identityId: 'seller-storage' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Ada Okafor' });
});

/** The buyer's deal with their address, then the seller joins it (as joinAgreement does). */
async function buyerDeal(extra: any = {}) {
  const out = await create({ agreement: base, options: { goodsDestination: 'deliveredInNigeria', dropoff: home, ...extra } });
  const a = db.table('Agreement').get(out.id)!;
  db.seed('Agreement', { ...a, id: 'a', recipientId: 'seller', participants: ['buyer', 'seller'] });
  db.table('Agreement').delete(out.id);
  return db.table('Agreement').get('a')!;
}

test('the buyer’s address is kept where only the buyer can read it; the seller sees the area', async () => {
  const a = await buyerDeal();
  // Stored encrypted: the seller can read the field and gets nothing usable; the server opens it.
  assert.ok(String(a.deliveryDropoff).startsWith('enc:v1:') && !String(a.deliveryDropoff).includes('Bode'));
  assert.equal(openAddress('key', a.deliveryDropoff)!.address, home.address);
  assert.equal(a.deliveryDropoffArea, 'Lagos');
  // A vague address is refused when the buyer types it, not at the seller's booking.
  await assert.rejects(create({ agreement: base, options: { dropoff: { ...home, address: 'Lagos' } } }), /INVALID_ADDRESS/);
});

test('the seller cannot accept before choosing delivery, and the buyer cannot pay before it is chosen', async () => {
  await buyerDeal();
  await assert.rejects(cancelAction(client, 'seller', 'acceptAsSeller', { agreementId: 'a', payoutAccountNumber: '0123456789', payoutBankCode: '044' }), /CHOOSE_DELIVERY/);
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'AWAITING_FUNDING', acceptedAt: new Date().toISOString(), recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  await assert.rejects(assertPayable(client, db.table('Agreement').get('a'), 'buyer'), /DELIVERY_NOT_CHOSEN/);
});

test('the seller prices from their pickup to the hidden address, picks one, and the fee is added to the deal', async () => {
  await buyerDeal();
  const r = await call('sellerQuotes', { pickup: shop, weightKg: 1 });
  assert.equal(r.area, 'Lagos');
  assert.ok(r.quotes.length > 0);
  for (const q of r.quotes) {
    const body = Buffer.from(String(q.quoteToken).split('.')[0], 'base64url').toString();
    assert.ok(!body.includes('Bode Thomas') && !body.includes('8098765432'), 'the seller’s token never carries the buyer’s street or phone');
  }
  const pick = r.quotes[0];
  const out = await call('sellerChooseDelivery', { quoteToken: pick.quoteToken, pickup: shop, weightKg: 1 });
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.deliveryChoice, 'COURIER');
  assert.equal(a.deliveryFee, pick.price);
  assert.equal(a.amount, 40000 + pick.price);
  assert.equal(out.amount, a.amount);
  assert.ok(!String(a.deliveryQuote).includes('Bode Thomas'), 'the quote both sides read has the area only');
  // Accepting now works, and the buyer is told the delivery and the total.
  await cancelAction(client, 'seller', 'acceptAsSeller', { agreementId: 'a', payoutAccountNumber: '0123456789', payoutBankCode: '044' });
  const told = db.rows('Activity').find((x: any) => x.userId === 'buyer' && /review and pay/.test(x.heading));
  assert.ok(told && /Delivery by/.test(told.supportingText));
  // Only the seller can pick; the buyer can't use the buyer's courier picker on this deal.
  await assert.rejects(call('sellerChooseDelivery', { self: true }, 'buyer'), /NOT_FOUND/);
  await assert.rejects(call('selectQuote', { quoteToken: pick.quoteToken }, 'buyer'), /SELLER_PICKS_DELIVERY/);
});

test('a price for another pickup, parcel or address is refused', async () => {
  await buyerDeal();
  const pick = (await call('sellerQuotes', { pickup: shop, weightKg: 1 })).quotes[0];
  await assert.rejects(call('sellerChooseDelivery', { quoteToken: pick.quoteToken, pickup: { ...shop, address: '1 Other Road, Yaba' }, weightKg: 1 }), /QUOTE_EXPIRED/);
  await assert.rejects(call('sellerChooseDelivery', { quoteToken: pick.quoteToken, pickup: shop, weightKg: 3 }), /QUOTE_EXPIRED/);
  // The buyer changed the address after the price was shown.
  await call('setDropoff', { dropoff: { ...home, address: '20 Adeniran Ogunsanya, Surulere' } }, 'buyer');
  await assert.rejects(call('sellerChooseDelivery', { quoteToken: pick.quoteToken, pickup: shop, weightKg: 1 }), /QUOTE_EXPIRED/);
});

test('delivering it yourself adds nothing, and the address reaches the seller only after payment', async () => {
  await buyerDeal();
  await call('sellerChooseDelivery', { self: true });
  let a = db.table('Agreement').get('a')!;
  assert.equal(a.deliveryChoice, 'SELF');
  assert.equal(a.amount, 40000);
  assert.equal(a.deliveryFee ?? null, null);
  // Before payment the seller's view has the area only.
  db.seed('Agreement', { ...a, status: 'AWAITING_FUNDING', acceptedAt: new Date().toISOString() });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'FUNDED' });
  const paid = await call('get', {});
  assert.equal(paid.buyerAddress.address, home.address);
  assert.equal(paid.deliveryArea, 'Lagos');
  // A courier the seller chose is never shown to them, even after payment: the server books it.
  const pick = { deliveryChoice: 'COURIER', deliveryFeeState: 'QUOTED' };
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, ...pick });
  assert.equal((await call('get', {})).buyerAddress, null);
});

test('changing the address before paying clears the price, the seller picks again and the buyer has a day to pay', async () => {
  await buyerDeal();
  const pick = (await call('sellerQuotes', { pickup: shop, weightKg: 1 })).quotes[0];
  await call('sellerChooseDelivery', { quoteToken: pick.quoteToken, pickup: shop, weightKg: 1 });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'AWAITING_FUNDING', acceptedAt: new Date().toISOString(), payBy: new Date(Date.now() + 3600_000).toISOString() });
  await call('setDropoff', { dropoff: { ...home, state: 'Ogun', address: '3 Abeokuta Road, Sango' } }, 'buyer');
  let a = db.table('Agreement').get('a')!;
  assert.equal(a.deliveryChoice ?? null, null);
  assert.equal(a.amount, 40000);
  assert.equal(a.deliveryDropoffArea, 'Ogun');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'seller' && x.heading === 'Choose delivery again' && /changed the delivery address/.test(x.supportingText)));
  const again = (await call('sellerQuotes', { pickup: shop, weightKg: 1 })).quotes[0];
  await call('sellerChooseDelivery', { quoteToken: again.quoteToken, pickup: shop, weightKg: 1 });
  a = db.table('Agreement').get('a')!;
  assert.ok(Date.parse(a.payBy) > Date.now() + 23 * 3600_000, 'the buyer gets at least a day to review and pay');
  assert.equal(JSON.parse(a.deliveryQuote).changedBySeller, true, 'a re-priced delivery the buyer may decline');
});

test('a deal the seller made: the buyer adds the address, then the seller picks, then the buyer can pay', async () => {
  db.seed('Agreement', { id: 'a', amount: 40000, currency: 'NGN', disbursementType: 'ONE_TIME', category: 'physical_goods', status: 'AWAITING_FUNDING', initiatorRole: 'RECIPIENT', initiatorId: 'seller',
    senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], recipientAccountNumber: '0123456789', recipientBankCode: '044', payBy: new Date(Date.now() + 86_400_000 * 3).toISOString(),
    deliveryPickup: JSON.stringify(shop), deliveryParcel: JSON.stringify({ weightKg: 1 }) });
  await assert.rejects(assertPayable(client, db.table('Agreement').get('a'), 'buyer'), /DELIVERY_ADDRESS_NEEDED/);
  await call('setDropoff', { dropoff: home }, 'buyer');
  await assert.rejects(assertPayable(client, db.table('Agreement').get('a'), 'buyer'), /DELIVERY_NOT_CHOSEN/);
  const pick = (await call('sellerQuotes', { useSaved: false, pickup: shop, weightKg: 1 })).quotes[0];
  await call('sellerChooseDelivery', { quoteToken: pick.quoteToken, pickup: shop, weightKg: 1 });
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'buyer' && x.heading === 'Delivery chosen'));
  await assertPayable(client, db.table('Agreement').get('a'), 'buyer');
});

test('once a payment has started, delivery can’t be changed by either side', async () => {
  await buyerDeal();
  db.seed('Transaction', { id: 't', agreementId: 'a', status: 'PENDING', amount: 40000 });
  await assert.rejects(call('sellerChooseDelivery', { self: true }), /PAYMENT_STARTED/);
  await assert.rejects(call('setDropoff', { dropoff: home }, 'buyer'), /PAYMENT_STARTED/);
});

// ---------- abroad ----------

const london = { name: 'Tolu Ade', address: '10 Downing Street', city: 'London', postcode: 'SW1A 2AA', country: 'GB', phone: '+447700900123' };

test('an address abroad needs a supported country, city, postcode and an international phone', () => {
  assert.equal(courierPlaceAbroad(london).country, 'GB');
  assert.throws(() => courierPlaceAbroad({ ...london, postcode: '' }), /postcode/);
  assert.throws(() => courierPlaceAbroad({ ...london, phone: '08012345678' }), /INVALID_PHONE/);
  assert.throws(() => courierPlaceAbroad({ ...london, country: 'XX' }), /country/);
});

test('shipped abroad is for one-off goods, needs the address, and has no “deliver myself”', async () => {
  await assert.rejects(create({ agreement: base, options: { goodsDestination: 'shippedAbroad' } }), /INVALID_ADDRESS/);
  await assert.rejects(create({ agreement: { ...base, category: 'services' }, options: { goodsDestination: 'shippedAbroad', dropoff: london } }), /ABROAD_GOODS_ONLY/);
  await buyerDeal({ goodsDestination: 'shippedAbroad', dropoff: london });
  assert.equal(db.table('Agreement').get('a')!.deliveryDropoffArea, 'London, United Kingdom');
  await assert.rejects(call('sellerChooseDelivery', { self: true }), /SELF_NOT_ABROAD/);
});

test('abroad with no courier partner: the seller enters a DHL price with proof; it is paid to them with the item', async () => {
  await buyerDeal({ goodsDestination: 'shippedAbroad', dropoff: london });
  const r = await call('sellerQuotes', { pickup: shop, weightKg: 1 });
  assert.equal(r.quotes.length, 0);
  assert.equal(r.manualAllowed, true);
  const manual = { carrier: 'DHL', priceNgn: 85000, etaDays: 6, evidenceKey: 'deliveries/seller-storage/quote.png', exportAllowed: true, contents: { description: 'Ankara fabric, 6 yards', category: 'clothing', quantity: 2 } };
  await assert.rejects(call('sellerChooseDelivery', { manual: { ...manual, exportAllowed: false }, pickup: shop, weightKg: 1 }), /EXPORT_CONFIRM/);
  await assert.rejects(call('sellerChooseDelivery', { manual: { ...manual, contents: { ...manual.contents, category: 'batteries' } }, pickup: shop, weightKg: 1 }), /NOT_ALLOWED_ABROAD/);
  await assert.rejects(call('sellerChooseDelivery', { manual: { ...manual, priceNgn: 500_000 }, pickup: shop, weightKg: 1 }), /PRICE_TOO_HIGH/);
  // Shipping can cost more than a cheap item: ₦85,000 for a ₦40,000 item is allowed (checked below).
  await assert.rejects(call('sellerChooseDelivery', { manual: { ...manual, evidenceKey: 'deliveries/someone-else/quote.png' }, pickup: shop, weightKg: 1 }), /INVALID_MEDIA_KEY/);
  await call('sellerChooseDelivery', { manual, pickup: shop, weightKg: 1 });
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.deliveryFeeState, 'SELLER_SHIPS');
  assert.equal(a.amount, 125000);
  assert.equal(JSON.parse(a.deliveryQuote).enteredBySeller, true);
});

test('a parcel sent abroad to someone else: they get a link without the price, once, when it ships', async () => {
  process.env.PUBLIC_WEB_BASE = 'https://testing.example';
  await buyerDeal({ goodsDestination: 'shippedAbroad', dropoff: london });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'FUNDED', deliveryChoice: 'COURIER', deliveryFeeState: 'SELLER_SHIPS', deliveryFee: 85000, amount: 125000 });
  // The seller ships by DHL with the buyer's address (shown to them after payment on this path) and adds tracking.
  assert.equal((await call('get', {})).buyerAddress.postcode, 'SW1A 2AA');
  await assert.rejects(call('attachInternationalTracking', { carrier: 'DHL', trackingNumber: '1234567890', destinationCountry: 'US' }), /INVALID_DESTINATION/);
  await call('attachInternationalTracking', { carrier: 'DHL', trackingNumber: '1234567890', destinationCountry: 'GB' });
  const links = db.rows('TrustedPerson').filter((t: any) => t.agreementId === 'a');
  assert.equal(links.length, 1);
  assert.equal(links[0].role, 'ABROAD_RECIPIENT');
  assert.equal(links[0].canRelease, false);
  assert.deepEqual(links[0].participants, ['buyer']);
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'buyer' && /We sent Tolu a link/.test(x.heading)));
  delete process.env.PUBLIC_WEB_BASE;
});

test('a seller who tapped Accept and then chose delivery is accepted: the buyer can pay, and is told once', async () => {
  await buyerDeal();
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, initiatorRole: 'SENDER', acceptedAt: new Date().toISOString(), recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  const out = await call('sellerChooseDelivery', { self: true });
  assert.equal(out.accepted, true);
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'AWAITING_FUNDING');
  assert.ok(Date.parse(a.payBy) > Date.now());
  const told = db.rows('Activity').filter((x: any) => x.userId === 'buyer');
  assert.equal(told.length, 1);
  assert.match(told[0].heading, /check the total/);
  await assertPayable(client, a, 'buyer');
});

test('the buyer can decline the delivery price the seller picked, at no cost, twice; it goes back to the seller each time', async () => {
  await buyerDeal();
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, initiatorRole: 'SENDER', acceptedAt: new Date().toISOString(), recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  const pick = (await call('sellerQuotes', { pickup: shop, weightKg: 1 })).quotes[0];
  await call('sellerChooseDelivery', { quoteToken: pick.quoteToken, pickup: shop, weightKg: 1 });
  const priced = db.table('Agreement').get('a')!;
  assert.equal(priced.status, 'AWAITING_FUNDING');
  // The buyer is told the whole sum, payment fee included, before paying.
  const told: any = db.rows('Activity').filter((x: any) => x.userId === 'buyer').at(-1);
  assert.match(told.heading, /check the total/);
  assert.match(told.supportingText, /Item ₦ ?40,000\.00 \+ delivery ₦ ?2,000\.00 \+ payment fee ₦ ?1,200\.00 = ₦ ?43,200\.00/);
  // The seller set this price, so the buyer may say no. Walking away now costs the buyer no trust points.
  assert.equal((await cancelOptions(client, priced, 'buyer')).cancelTrustPenalty ?? 0, 0);
  await call('selectQuote', { clear: true }, 'buyer');
  let a = db.table('Agreement').get('a')!;
  assert.deepEqual([a.deliveryChoice ?? null, a.amount, a.deliveryFee ?? null], [null, 40000, null]);
  assert.ok(Date.parse(a.payBy) >= Date.now() + 23 * 3_600_000, 'the buyer gets another day');
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'seller' && x.heading === 'Buyer declined the delivery price'));
  // Second price, second decline; a third is refused: pay or cancel.
  (globalThis as any).__rateCounts = new Map([[`delivery-decline:a#buyer`, 1]]);
  for (const n of [2, 3]) {
    const again = (await call('sellerQuotes', { pickup: shop, weightKg: 1 })).quotes[0];
    await call('sellerChooseDelivery', { quoteToken: again.quoteToken, pickup: shop, weightKg: 1 });
    if (n === 2) await call('selectQuote', { clear: true }, 'buyer');
    else await assert.rejects(call('selectQuote', { clear: true }, 'buyer'), /DECLINE_LIMIT/);
  }
  delete (globalThis as any).__rateCounts;
  a = db.table('Agreement').get('a')!;
  assert.ok(a.deliveryFee > 0, 'the third price stays on the deal');
});

test('a seller delivering themselves at no charge leaves the buyer nothing to decline', async () => {
  await buyerDeal();
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, initiatorRole: 'SENDER', acceptedAt: new Date().toISOString(), recipientAccountNumber: '0123456789', recipientBankCode: '044' });
  await call('sellerChooseDelivery', { self: true });
  const a = db.table('Agreement').get('a')!;
  assert.equal(buyerMayDeclineDelivery(a), false);
  assert.equal((await call('get', {}, 'buyer')).courierRemovable ?? false, false);
});

test('a seller who sends their own rider after paid courier delivery is cancelled sees the address; a buyer’s rider does not reveal it', async () => {
  await buyerDeal();
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'IN_PROGRESS', deliveryChoice: 'COURIER', deliveryFeeState: 'QUOTED', deliveryFee: 2000, activeShipmentId: 's1' });
  db.seed('Shipment', { id: 's1', agreementId: 'a', method: 'RIDER', kind: 'RIDER', status: 'BOOKED', orderedById: 'buyer', riderName: 'Fola', participants: ['buyer', 'seller'] });
  assert.equal((await call('get', {})).buyerAddress, null);
  db.seed('Shipment', { ...db.table('Shipment').get('s1')!, orderedById: 'seller' });
  assert.equal((await call('get', {})).buyerAddress.address, home.address);
  // The buyer pressing "not arrived" twice is kept twice, and the seller is told once (only once it is on its way).
  db.seed('Shipment', { ...db.table('Shipment').get('s1')!, status: 'PICKED_UP' });
  await call('notArrived', {}, 'buyer');
  await call('notArrived', {}, 'buyer');
  const pressed = db.rows('DeliveryEvent').filter((e: any) => e.type === 'NOT_ARRIVED');
  const told = db.rows('Activity').filter((x: any) => x.userId === 'seller' && x.heading === 'Buyer says it has not arrived');
  assert.equal(pressed.length, 2);
  assert.equal(told.length, 1);
});

test('the delivery deadline is never before the chosen courier can arrive', async () => {
  const { deliverByFor } = await import('../functions/shared/cancel');
  const paid = Date.parse('2026-12-03T19:27:00Z');
  const sameDay = { expectedReleaseDate: '2026-12-03', deliveryQuote: JSON.stringify({ eta: 24 }) };
  assert.equal(deliverByFor(sameDay, paid), '2026-12-04T22:59:59.000Z');
  // Without a courier time the agreed day stands.
  assert.equal(deliverByFor({ expectedReleaseDate: '2026-12-03' }, paid), '2026-12-03T22:59:59.000Z');
});

test('the buyer sees what delivery usually costs before anyone accepts, from typical prices then real ones', async () => {
  const { deliveryEstimate, recordDeliveryPrice } = await import('../functions/shared/delivery-estimate');
  // No history yet: a typical same-state range, flagged as heavy for a ₦2,500 wig.
  const typical = await deliveryEstimate({ toState: 'Lagos', itemNgn: 2500 });
  assert.equal(typical!.basis, 'typical');
  assert.deepEqual([typical!.low, typical!.high], [1500, 3000]);
  assert.equal(typical!.heavy, true);
  // Real prices for the route replace it once there are enough.
  const rows = new Map<string, any>();
  const store = { send: async (cmd: any) => {
    const i = cmd.input;
    if (i.Item) { rows.set(i.Item.id, i.Item); return {}; }
    return { Item: rows.get(i.Key.id) };
  } };
  for (const price of [1800, 1900, 2000, 2100, 2200, 2400]) await recordDeliveryPrice('Lagos', 'Ogun State', price, store, 'table');
  const recent = await deliveryEstimate({ fromState: 'lagos', toState: 'Ogun', itemNgn: 20000 }, store, 'table');
  assert.equal(recent!.basis, 'recent');
  assert.ok(recent!.low >= 1800 && recent!.high <= 2400 && recent!.low <= recent!.high);
  assert.equal(recent!.heavy, false);
});

test('the most the buyer will pay for delivery stops a dearer courier being chosen', async () => {
  await buyerDeal({ maxDeliveryFee: 500 });
  assert.equal(db.table('Agreement').get('a')!.maxDeliveryFee, 500);
  const out = await call('sellerQuotes', { pickup: shop, weightKg: 1 });
  assert.equal(out.buyerMaxFee, 500);
  const dear = out.quotes.find((q: any) => q.overBuyerMax);
  assert.ok(dear, 'prices above the maximum are marked');
  await assert.rejects(call('sellerChooseDelivery', { quoteToken: dear.quoteToken, pickup: shop, weightKg: 1 }), /OVER_BUYER_MAX/);
  // The seller's own rider can't cost more than the buyer's maximum either.
  assert.ok(out.riderFeeCap <= 500);
});

test('the seller may charge for their own rider, up to the cheapest courier, and the buyer pays it', async () => {
  await buyerDeal();
  const out = await call('sellerQuotes', { pickup: shop, weightKg: 1 });
  const cheapest = Math.min(...out.quotes.map((q: any) => q.price));
  assert.equal(out.riderFeeCap, cheapest);
  await assert.rejects(call('sellerChooseDelivery', { self: true, riderFee: 1000 }), /PRICES_NEEDED/);
  await assert.rejects(call('sellerChooseDelivery', { self: true, riderFee: cheapest + 1, riderCapToken: out.riderCapToken }), /PRICE_TOO_HIGH/);
  // A token for another deal or seller is refused.
  const forged = out.riderCapToken.replace(/^[^.]+/, Buffer.from(JSON.stringify({ id: 'a', s: 'seller', cap: 999999, exp: Date.now() + 60_000 })).toString('base64url'));
  await assert.rejects(call('sellerChooseDelivery', { self: true, riderFee: 5000, riderCapToken: forged }), /PRICES_NEEDED/);
  await call('sellerChooseDelivery', { self: true, riderFee: 800, riderCapToken: out.riderCapToken });
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.deliveryChoice, 'SELF');
  assert.equal(a.deliveryFee, 800);
  assert.equal(a.amount, 40800);
  assert.equal(a.deliveryFeeState, 'SELLER_SHIPS');
  assert.equal(JSON.parse(a.deliveryQuote).provider, 'own_rider');
});

test('address changes: free self-delivery survives a move in the same state only, each change is counted and limited', async () => {
  await buyerDeal();
  await call('sellerChooseDelivery', { self: true });
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'AWAITING_FUNDING', acceptedAt: new Date().toISOString(), payBy: new Date(Date.now() + 3600_000).toISOString() });
  await call('setDropoff', { dropoff: { ...home, address: '9 Adeniran Ogunsanya Street, Surulere' } }, 'buyer');
  let a = db.table('Agreement').get('a')!;
  assert.equal(a.deliveryChoice, 'SELF', 'still Lagos: the seller’s promise stands');
  assert.equal(a.addressChanges, 1);
  assert.ok(Date.parse(a.payBy) > Date.now() + 23 * 3600_000);
  assert.ok(db.rows('Activity').some((x: any) => x.userId === 'seller' && x.heading === 'Delivery address changed'));
  await call('setDropoff', { dropoff: { ...home, state: 'Ogun', address: '3 Abeokuta Road, Sango' } }, 'buyer');
  a = db.table('Agreement').get('a')!;
  assert.equal(a.deliveryChoice ?? null, null, 'another state: the seller chooses again');
  await call('setDropoff', { dropoff: { ...home, state: 'Ogun', address: '5 Idiroko Road, Ota' } }, 'buyer');
  await assert.rejects(call('setDropoff', { dropoff: home }, 'buyer'), /ADDRESS_CHANGE_LIMIT/);
});
