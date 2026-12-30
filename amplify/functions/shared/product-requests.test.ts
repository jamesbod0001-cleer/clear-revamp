import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { closeRequest, openRequests, productRequestAction, recordAsk, runRequestNudges, updateShop } from './product-requests';

const H = 3_600_000;
const t0 = new Date('2026-12-05T09:00:00.000Z');
const at = (ms: number) => new Date(t0.getTime() + ms);
const shop = (name: string, phone = '+2348030000001') => ({ name, phone, mapUrl: 'https://www.google.com/maps/search/?api=1&query=x' });

const setup = () => {
  const db = new FakeDb();
  return { db, client: db.client() as any };
};
const notices = (db: FakeDb) => db.rows('Activity');

test('asking two shops about one item keeps one request; a second item starts another', async () => {
  const { client } = setup();
  await recordAsk(client, 'buyer', { item: 'iPhone 13 Pro 128GB', area: 'Ikeja', shop: shop('Kemi Phones') }, t0);
  const r = await recordAsk(client, 'buyer', { item: 'iphone 13 pro 128gb', shop: shop('Tunde Gadgets', '+2348030000002') }, t0);
  assert.equal(r.shops.length, 2);
  await recordAsk(client, 'buyer', { item: 'Samsung TV', shop: shop('Kemi Phones') }, t0);
  assert.equal((await openRequests(client, 'buyer')).length, 2);
  assert.equal((await openRequests(client, 'other')).length, 0);
});

test('only the owner can read or change a request', async () => {
  const { client } = setup();
  const r = await recordAsk(client, 'buyer', { item: 'iPhone 13', shop: shop('Kemi Phones') }, t0);
  await assert.rejects(updateShop(client, 'intruder', { id: r.id, shopKey: r.shops[0].key, state: 'HAS_IT' }), /NOT_FOUND/);
  await assert.rejects(closeRequest(client, 'intruder', { id: r.id }), /NOT_FOUND/);
});

test('a shop with no valid phone or a non-Google map link keeps neither', async () => {
  const { client } = setup();
  const r = await recordAsk(client, 'buyer', { item: 'Rice 50kg', shop: { name: 'Market stall', phone: '0803', mapUrl: 'https://evil.example/maps/search/' } }, t0);
  assert.equal(r.shops[0].phone, null);
  assert.equal(r.shops[0].mapUrl, null);
});

test('no reply after 2 hours sends one notice, once', async () => {
  const { db, client } = setup();
  await recordAsk(client, 'buyer', { item: 'iPhone 13', shop: shop('Kemi Phones') }, t0);
  await runRequestNudges(client, at(1.9 * H));
  assert.equal(notices(db).length, 0);
  await runRequestNudges(client, at(2 * H + 1));
  await runRequestNudges(client, at(3 * H));
  assert.equal(notices(db).length, 1);
  assert.match(notices(db)[0].heading, /No reply yet about iPhone 13/);
});

test('no "no reply" notice when a shop already has it', async () => {
  const { db, client } = setup();
  const r = await recordAsk(client, 'buyer', { item: 'iPhone 13', shop: shop('Kemi Phones') }, t0);
  await updateShop(client, 'buyer', { id: r.id, shopKey: r.shops[0].key, state: 'HAS_IT' }, t0);
  await runRequestNudges(client, at(5 * H));
  assert.equal(notices(db).length, 0);
});

test('a deal not accepted in 24 hours gets one notice; accepting closes the request', async () => {
  const { db, client } = setup();
  db.seed('Agreement', { id: 'deal1', initiatorId: 'buyer', senderId: 'buyer', status: 'AWAITING_RECIPIENT' });
  const r = await recordAsk(client, 'buyer', { item: 'iPhone 13', shop: shop('Kemi Phones') }, t0);
  await updateShop(client, 'buyer', { id: r.id, shopKey: r.shops[0].key, agreementId: 'deal1' }, t0);
  await runRequestNudges(client, at(23 * H));
  assert.equal(notices(db).length, 0);
  await runRequestNudges(client, at(24 * H + 1));
  await runRequestNudges(client, at(30 * H));
  assert.equal(notices(db).length, 1);
  assert.equal(notices(db)[0].entityId, 'deal1');
  db.seed('Agreement', { id: 'deal1', initiatorId: 'buyer', senderId: 'buyer', status: 'AWAITING_FUNDING' });
  await runRequestNudges(client, at(31 * H));
  assert.equal((await openRequests(client, 'buyer')).length, 0);
});

test('a declined deal puts the shop back to "doesn\'t have it" and keeps the request open', async () => {
  const { db, client } = setup();
  db.seed('Agreement', { id: 'deal2', initiatorId: 'buyer', senderId: 'buyer', status: 'AWAITING_RECIPIENT' });
  const r = await recordAsk(client, 'buyer', { item: 'iPhone 13', shop: shop('Kemi Phones') }, t0);
  await updateShop(client, 'buyer', { id: r.id, shopKey: r.shops[0].key, agreementId: 'deal2' }, t0);
  db.seed('Agreement', { id: 'deal2', initiatorId: 'buyer', senderId: 'buyer', status: 'REJECTED' });
  await runRequestNudges(client, at(H));
  const [open] = await openRequests(client, 'buyer');
  assert.equal(open.shops[0].state, 'NO');
  assert.equal(open.shops[0].agreementId, null);
});

test('only the buyer\'s own deal can be linked', async () => {
  const { db, client } = setup();
  db.seed('Agreement', { id: 'theirs', initiatorId: 'someone', senderId: 'someone', status: 'AWAITING_RECIPIENT' });
  const r = await recordAsk(client, 'buyer', { item: 'iPhone 13', shop: shop('Kemi Phones') }, t0);
  await assert.rejects(updateShop(client, 'buyer', { id: r.id, shopKey: r.shops[0].key, agreementId: 'theirs' }), /NOT_FOUND/);
});

test('closed requests send nothing; requests close after 7 days and are deleted after 30', async () => {
  const { db, client } = setup();
  const r = await recordAsk(client, 'buyer', { item: 'iPhone 13', shop: shop('Kemi Phones') }, t0);
  await closeRequest(client, 'buyer', { id: r.id, reason: 'FOUND' }, t0);
  await runRequestNudges(client, at(5 * H));
  assert.equal(notices(db).length, 0);
  await recordAsk(client, 'buyer', { item: 'Samsung TV', shop: shop('Kemi Phones') }, t0);
  await runRequestNudges(client, at(7 * 24 * H + 1));
  assert.equal((await openRequests(client, 'buyer')).length, 0);
  await runRequestNudges(client, at(31 * 24 * H));
  assert.equal(db.rows('ProductRequest').length, 0);
});

test('asking again is a reminder: the first time asked is kept', async () => {
  const { client } = setup();
  const r = await recordAsk(client, 'buyer', { item: 'iPhone 13', shop: shop('Kemi Phones') }, t0);
  const again = await productRequestAction(client, 'buyer', 'productRequestAsk', { item: 'iPhone 13', shop: shop('Kemi Phones') }) as any;
  assert.equal(again.shops.length, 1);
  assert.equal(again.shops[0].askedAt, r.shops[0].askedAt);
  assert.ok(again.shops[0].remindedAt);
});

// ---- "Wanted": verified Cleer shops near the buyer answer with offers ----
import { acceptOffer, cleanUserText, declineOffer, makeOffer, postWanted, wantedNearMe } from './product-requests';

const wantedSetup = () => {
  const { db, client } = setup();
  const user = (id: string, extra: any = {}) => db.seed('User', { id, firstName: id[0].toUpperCase() + id.slice(1), kycTier: 'NIN', accountStatus: 'ACTIVE', ...extra });
  user('buyer');
  user('kemi'); user('ola'); user('unverified', { kycTier: 'PHONE' }); user('hidden', { privacyStorefrontSearch: false });
  for (const [id, owner, city, status] of [['s1', 'kemi', 'Ikeja', 'LIVE'], ['s2', 'ola', 'ikeja', 'LIVE'], ['s3', 'unverified', 'Ikeja', 'LIVE'], ['s4', 'hidden', 'Ikeja', 'LIVE'], ['s5', 'buyer', 'Ikeja', 'LIVE']] as const) {
    db.seed('Storefront', { id, ownerId: owner, city, status, handle: `${owner}-shop`, name: `${owner} gadgets` });
  }
  for (const owner of ['kemi', 'ola']) db.seed('PayoutDestination', { accountNumber: `00${owner.length}0000000`, bankCode: '044', userId: owner });
  return { db, client };
};

test('text other people read loses phone numbers however spaced, links, emails and handles', () => {
  assert.equal(cleanUserText('Brand new, call 0803 123 4567 or wa.me/2348031234567 kemi@mail.com @kemishop', 200), 'Brand new, call or');
  assert.equal(cleanUserText('iPhone 13 Pro 128GB', 100), 'iPhone 13 Pro 128GB');
});

test('a Wanted post tells verified, findable shops in the area once, never the buyer’s own shop', async () => {
  const { db, client } = wantedSetup();
  const r: any = await postWanted(client, 'buyer', { item: 'iPhone 13 Pro', area: 'Ikeja', state: 'Lagos', budget: 450000 });
  assert.equal(r.sellersTold, 2);
  const told = db.rows('Activity').filter((a: any) => /wants iPhone 13 Pro/.test(a.heading)).map((a: any) => a.userId).sort();
  assert.deepEqual(told, ['kemi', 'ola']);
  await postWanted(client, 'buyer', { item: 'iPhone 13 Pro', area: 'Ikeja', state: 'Lagos' });
  assert.equal(db.rows('Activity').filter((a: any) => /wants iPhone 13 Pro/.test(a.heading)).length, 2, 'posting again tells nobody twice');
});

test('a nearby shop sees the post and answers; the buyer sees the offer, but no phone number either way', async () => {
  const { db, client } = wantedSetup();
  const r: any = await postWanted(client, 'buyer', { item: 'iPhone 13 Pro', area: 'Ikeja', state: 'Lagos' });
  const feed: any = await wantedNearMe(client, 'kemi');
  assert.equal(feed.posts.length, 1);
  assert.equal(feed.posts[0].item, 'iPhone 13 Pro');
  assert.ok(!JSON.stringify(feed).includes('+234'));
  await makeOffer(client, 'kemi', { id: r.id, price: 430000, note: 'Clean, with charger. 08031234567' });
  const [mine] = await openRequests(client, 'buyer') as any[];
  assert.equal(mine.offers.length, 1);
  assert.equal(mine.offers[0].price, 430000);
  assert.equal(mine.offers[0].note, 'Clean, with charger.');
  assert.match(db.rows('Activity').find((a: any) => a.userId === 'buyer')!.heading, /kemi gadgets has iPhone 13 Pro for ₦430,000/);
  // A shop elsewhere cannot answer.
  db.seed('Storefront', { id: 's9', ownerId: 'ola', city: 'Abuja', status: 'LIVE', handle: 'ola-shop', name: 'ola' });
  db.table('Storefront').delete('s2');
  await assert.rejects(makeOffer(client, 'ola', { id: r.id, price: 400000 }), /NOT_FOUND/);
});

test('an offer with a parcel size from a shop couriers collect from makes a deal ready for a courier price', async () => {
  const { db, client } = wantedSetup();
  const place = JSON.stringify({ address: '1 Allen Avenue', city: 'Ikeja', state: 'Lagos', phone: '+2348030000001', name: 'Kemi' });
  db.seed('Storefront', { ...db.table('Storefront').get('s1'), courierReady: true, pickupPlace: place });
  const r: any = await postWanted(client, 'buyer', { item: 'iPhone 13 Pro', area: 'Ikeja' });
  await makeOffer(client, 'kemi', { id: r.id, price: 430000, parcel: 'M' });
  await makeOffer(client, 'ola', { id: r.id, price: 425000, parcel: 'M' });
  const [req] = await openRequests(client, 'buyer') as any[];
  const kemi = req.offers.find((o: any) => o.price === 430000), ola = req.offers.find((o: any) => o.price === 425000);
  const taken: any = await acceptOffer(client, 'buyer', { id: r.id, offerId: kemi.id });
  assert.equal(taken.courier, true);
  const a: any = db.table('Agreement').get(taken.agreementId);
  assert.equal(a.deliveryPickup, place);
  assert.equal(JSON.parse(a.deliveryParcel).weightKg, 3.5);
  assert.equal(a.amount, 430000, 'the courier price is added only when the buyer picks one');
  // A shop couriers can't collect from: its parcel size is ignored and delivery is agreed in the deal as before.
  const r2: any = await postWanted(client, 'buyer', { item: 'Samsung A15', area: 'Ikeja' });
  await makeOffer(client, 'ola', { id: r2.id, price: 150000, parcel: 'S' });
  const req2 = (await openRequests(client, 'buyer') as any[]).find(x => x.id === r2.id);
  const plain: any = await acceptOffer(client, 'buyer', { id: r2.id, offerId: req2.offers[0].id });
  assert.equal(plain.courier, false);
  assert.equal((db.table('Agreement').get(plain.agreementId) as any)?.deliveryPickup ?? null, null);
  assert.ok(ola);
});

test('taking an offer makes a deal at the shop’s price, accepted by the shop, for the buyer to pay', async () => {
  const { db, client } = wantedSetup();
  const r: any = await postWanted(client, 'buyer', { item: 'iPhone 13 Pro', area: 'Ikeja' });
  await makeOffer(client, 'kemi', { id: r.id, price: 430000 });
  const [req] = await openRequests(client, 'buyer') as any[];
  const { agreementId } = await acceptOffer(client, 'buyer', { id: r.id, offerId: req.offers[0].id }) as any;
  const a: any = db.table('Agreement').get(agreementId);
  assert.equal(a.amount, 430000);
  assert.equal(a.status, 'AWAITING_FUNDING');
  assert.equal(a.senderId, 'buyer');
  assert.equal(a.recipientId, 'kemi');
  assert.ok(a.acceptedAt && a.payBy);
  assert.equal((await acceptOffer(client, 'buyer', { id: r.id, offerId: req.offers[0].id }) as any).agreementId, agreementId, 'tapping twice makes one deal');
  await assert.rejects(acceptOffer(client, 'kemi', { id: r.id, offerId: req.offers[0].id }), /NOT_FOUND/);
  // Paid: the request closes as found.
  db.seed('Agreement', { ...a, status: 'FUNDED' });
  await runRequestNudges(client, new Date());
  assert.equal((await openRequests(client, 'buyer')).length, 0);
});

test('the buyer can say no thanks; the shop then cannot change that offer', async () => {
  const { client } = wantedSetup();
  const r: any = await postWanted(client, 'buyer', { item: 'iPhone 13 Pro', area: 'Ikeja' });
  await makeOffer(client, 'kemi', { id: r.id, price: 430000 });
  const [req] = await openRequests(client, 'buyer') as any[];
  await declineOffer(client, 'buyer', { id: r.id, offerId: req.offers[0].id });
  await assert.rejects(makeOffer(client, 'kemi', { id: r.id, price: 420000 }), /OFFER_CLOSED/);
});

test('an unverified seller or one without a payout bank cannot answer', async () => {
  const { db, client } = wantedSetup();
  const r: any = await postWanted(client, 'buyer', { item: 'iPhone 13 Pro', area: 'Ikeja' });
  await assert.rejects(makeOffer(client, 'unverified', { id: r.id, price: 400000 }), /NOT_VERIFIED/);
  db.table('PayoutDestination').clear();
  await assert.rejects(makeOffer(client, 'kemi', { id: r.id, price: 400000 }), /SELLER_NO_PAYOUT/);
});

test('a job (Find-Quotes) goes only to shops that offer a service, carries its details, and a quote says when', async () => {
  const { db, client } = wantedSetup();
  db.seed('User', { id: 'kemi', firstName: 'Kemi', kycTier: 'NIN', accountStatus: 'ACTIVE', trustScore: 81 });
  db.seed('Storefront', { id: 's1', ownerId: 'kemi', city: 'Ikeja', status: 'LIVE', handle: 'kemi-shop', name: 'Tayo Plumbing', offerPickup: false, courierReady: false });
  db.seed('Listing', { id: 'l1', storefrontId: 's1', ownerId: 'kemi', title: 'Sink repair', price: 18000, category: 'service_work', active: true });
  db.seed('Listing', { id: 'l2', storefrontId: 's2', ownerId: 'ola', title: 'iPhone', price: 300000, category: 'physical_goods', active: true });
  const r: any = await postWanted(client, 'buyer', { item: 'Fix a leaking kitchen sink', area: 'Ikeja', state: 'Lagos', budget: 25000, kind: 'SERVICE',
    spec: { includes: 'PARTS_AND_LABOUR', when: 'SOON', type: 'call me 0803 123 4567' } });
  assert.equal(r.sellersTold, 1, 'only the shop with a service listing is told');
  assert.equal(r.kind, 'SERVICE');
  assert.deepEqual(r.spec, { type: 'call me', includes: 'PARTS_AND_LABOUR', when: 'SOON' });
  const notice = db.rows('Activity').find((a: any) => a.userId === 'kemi')!;
  assert.match(notice.heading, /needs: Fix a leaking kitchen sink/);
  assert.match(notice.supportingText, /parts and labour · needed today or tomorrow/);
  const feed: any = await wantedNearMe(client, 'kemi');
  assert.equal(feed.posts[0].kind, 'SERVICE');
  await makeOffer(client, 'kemi', { id: r.id, price: 18000, when: 'Today, 4:00 PM' });
  const [req] = await openRequests(client, 'buyer') as any[];
  assert.equal(req.offers[0].when, 'Today, 4:00 PM');
  assert.equal(req.offers[0].sellerTrust, 81);
  assert.equal(req.offers[0].shopCity, 'Ikeja');
  const { agreementId } = await acceptOffer(client, 'buyer', { id: r.id, offerId: req.offers[0].id }) as any;
  assert.equal((db.table('Agreement').get(agreementId) as any).category, 'service_work');
});

test('a product request keeps its type; a seller\'s "when" is ignored on a product offer', async () => {
  const { client } = wantedSetup();
  const r: any = await postWanted(client, 'buyer', { item: 'Rice, 50kg bag', area: 'Ikeja', spec: { type: 'Long grain · any brand' } });
  assert.equal(r.kind, 'PRODUCT');
  assert.equal(r.spec.type, 'Long grain · any brand');
  await makeOffer(client, 'kemi', { id: r.id, price: 86500, when: 'today' });
  const [req] = await openRequests(client, 'buyer') as any[];
  assert.equal(req.offers[0].when, null);
});

test('Store-Wanted "within 10 km": a seller sees a distance band from their shop, never the buyer’s point', async () => {
  const { db, client } = wantedSetup();
  // Kemi's shop is on Allen Avenue, Ikeja; Ola's shop has no map point.
  db.seed('Storefront', { ...db.table('Storefront').get('s1')!, nearbyLatitude: 6.601, nearbyLongitude: 3.351 });
  // The buyer posts from Ogba, about 4 km away: sent to two decimals only.
  await postWanted(client, 'buyer', { item: 'Generator, 3.5kVA', area: 'Ikeja', state: 'Lagos', latitude: 6.6334, longitude: 3.3389 });
  const kemi: any = await wantedNearMe(client, 'kemi');
  assert.equal(kemi.posts[0].withinKm, 5);
  assert.ok(!JSON.stringify(kemi).includes('6.63'), 'no point is sent to the seller');
  const ola: any = await wantedNearMe(client, 'ola');
  assert.equal(ola.posts[0].withinKm, null, 'no band without the shop’s own point');
  const stored = JSON.parse(db.rows('ProductRequest')[0].spec);
  assert.deepEqual(stored.near, { lat: 6.63, lng: 3.34 });
});

test('an offer from a shop either side has blocked cannot be taken: no new deal between them', async () => {
  const { db, client } = wantedSetup();
  const r: any = await postWanted(client, 'buyer', { item: 'iPhone 13 Pro', area: 'Ikeja' });
  await makeOffer(client, 'kemi', { id: r.id, price: 430000 });
  const [req] = await openRequests(client, 'buyer') as any[];
  for (const id of ['buyer_kemi', 'kemi_buyer']) {
    db.table('UserBlock').clear();
    db.seed('UserBlock', { id, blockerId: id.split('_')[0], blockedId: id.split('_')[1] });
    await assert.rejects(acceptOffer(client, 'buyer', { id: r.id, offerId: req.offers[0].id }), /BLOCKED/);
    assert.equal(db.rows('Agreement').length, 0);
  }
});
