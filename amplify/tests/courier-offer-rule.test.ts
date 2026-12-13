import test from 'node:test';
import assert from 'node:assert/strict';
import { courierOfferRefusal } from '../functions/shared/delivery-rules';
import { dropoffPlace } from '../functions/shared/courier-quote';

// A seller-made request for physical goods, not paid yet: the deal from the testing report.
const deal = (extra: Record<string, unknown> = {}) => ({
  id: 'a', status: 'AWAITING_FUNDING', initiatorRole: 'RECIPIENT', initiatorId: 'seller', senderId: 'buyer',
  category: 'PHYSICAL_GOODS', disbursementType: 'ONE_TIME', currency: 'NGN', amount: 1700, ...extra,
});

test('a seller may offer courier on a one-off sale of goods inside Nigeria before it is paid', () => {
  assert.equal(courierOfferRefusal(deal()), null);
  assert.equal(courierOfferRefusal(deal({ status: 'AWAITING_RECIPIENT', goodsDestination: 'deliveredInNigeria' })), null);
  assert.equal(courierOfferRefusal(deal({ goodsDestination: 'familyOrFriendInNigeria' })), null);
});

test('a parcel going abroad is not offered a Nigerian courier: the seller prices it after the buyer’s address', () => {
  const r = courierOfferRefusal(deal({ goodsDestination: 'shippedAbroad' }));
  assert.equal(r?.code, 'ABROAD_PRICED_AFTER_ADDRESS');
  assert.match(r!.message, /going abroad/);
});

test('the other refusals keep their own reasons', () => {
  assert.equal(courierOfferRefusal(deal({ status: 'IN_ESCROW' }))?.code, 'TOO_LATE');
  assert.equal(courierOfferRefusal(deal({ storefrontListingId: 'l1' }))?.code, 'USE_SHOP_PICKUP');
  assert.equal(courierOfferRefusal(deal({ category: 'SERVICES' }))?.code, 'COURIER_NOT_OFFERED');
  assert.equal(courierOfferRefusal(deal({ disbursementType: 'MILESTONE' }))?.code, 'COURIER_NOT_OFFERED');
  assert.equal(courierOfferRefusal(deal({ currency: 'USD' }))?.code, 'COURIER_NOT_OFFERED');
  assert.equal(courierOfferRefusal(deal({ serviceKind: 'DEPOSIT' }))?.code, 'COURIER_NOT_OFFERED');
  assert.equal(courierOfferRefusal(deal({ deliveryFeeState: 'QUOTED' }))?.code, 'QUOTE_CHOSEN');
});

// What the buyer hit: the deal page sent a Nigerian address for a deal marked as going abroad.
test('an address abroad needs its country; a Nigerian one is refused for a deal going abroad and taken for one that is not', () => {
  const lagos = { name: 'Adeola', address: '12 Allen Avenue, Ikeja, Lagos', state: 'Lagos', phone: '08031234567' };
  assert.throws(() => dropoffPlace(lagos, { abroad: true }), /Choose the country it is going to/);
  assert.equal(dropoffPlace(lagos, { abroad: false }).state, 'Lagos');
  const london = { name: 'Adeola', address: '10 Downing Street', city: 'London', postcode: 'SW1A 2AA', country: 'GB', phone: '+447700900123' };
  assert.equal(dropoffPlace(london, { abroad: true }).country, 'GB');
});
