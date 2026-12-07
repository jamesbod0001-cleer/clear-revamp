import { test } from 'node:test';
import assert from 'node:assert/strict';
import { nigerianPhone } from '../functions/shared/courier-quote';

test('only Nigerian mobile numbers are accepted for a courier, in any common way of writing them', () => {
  for (const ok of ['08031234567', '0803 123 4567', '+2348031234567', '2348031234567', '+234 803-123-4567', '803 123 4567']) assert.equal(nigerianPhone(ok), '+2348031234567');
  for (const bad of ['', undefined, '+14155550123', '0803123456', '01234567890', 'abc']) assert.equal(nigerianPhone(bad), undefined);
});

test('one address check for every courier booking: street, a known state and a Nigerian phone, with field-specific messages', async () => {
  const { courierPlace } = await import('../functions/shared/courier-quote');
  const good = { name: 'Ada', address: '12 Allen Avenue, Ikeja', state: 'lagos state', phone: '0803 123 4567' };
  assert.deepEqual(courierPlace(good, { role: 'PICKUP' }), { name: 'Ada', address: '12 Allen Avenue, Ikeja', state: 'Lagos', phone: '+2348031234567' });
  assert.equal(courierPlace({ ...good, state: 'Abuja' }, { role: 'DROPOFF' }).state, 'FCT');
  // No phone typed: the person's own Cleer number is used, when it is Nigerian.
  assert.equal(courierPlace({ ...good, phone: '' }, { role: 'DROPOFF', phoneFallback: '+2348099999999' }).phone, '+2348099999999');
  assert.throws(() => courierPlace({ ...good, phone: '' }, { role: 'DROPOFF', phoneFallback: '+14155550123' }), /INVALID_PHONE\|Enter the buyer’s Nigerian phone/);
  assert.throws(() => courierPlace({ ...good, phone: '+14155550123' }, { role: 'PICKUP' }), /INVALID_PICKUP\|Enter a Nigerian phone number the courier can call you on/);
  assert.throws(() => courierPlace({ ...good, state: 'Atlantis' }, { role: 'PICKUP' }), /Choose the pickup state/);
  assert.throws(() => courierPlace({ ...good, address: 'Lagos' }, { role: 'DROPOFF' }), /Enter the delivery street and area/);
});

test('the practice courier refuses what real couriers refuse, so tests meet the same failures', async () => {
  const { courierByName } = await import('../functions/shared/providers/courier-provider');
  const mock = courierByName('mock');
  await assert.rejects(mock.book('q', { name: 'Shop', phone: '+14155550123' }, { name: 'Buyer', phone: '08031234567' }, { agreementId: 'a', description: 'x' }), (e: Error) => e.name === 'COURIER_REJECTED');
  assert.ok((await mock.book('q', { name: 'Shop', phone: '08031234567' }, { name: 'Buyer', phone: '+2348031234568' }, { agreementId: 'a', description: 'x' })).providerRef);
});

test('a picked state wins for Fez even when the shop or street is named after another state', async () => {
  const { fezStateOf } = await import('../functions/shared/providers/fez');
  assert.equal(fezStateOf({ name: 'Kano Fabrics', address: '3 Ogun Street, Ikeja', state: 'Lagos' }), 'Lagos');
});
