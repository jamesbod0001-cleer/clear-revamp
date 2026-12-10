import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../../test-support/fake-backend';
import { GUEST_TEXT_MAX, guestPaidText, guestText, guestTrackKey, guestTrackKeyOk, guestTrackLink } from './guest-texts';
import { guestNotMe, guestStep, guestTrack } from './guest-track';
import { guestUserId } from './guest-deal';

const NG = '+2348031234567', SECRET = 'k';
const seed = (extra: any = {}) => {
  const db = new FakeDb();
  db.seed('User', { id: 'tunde', firstName: 'Tunde Bakare', accountStatus: 'ACTIVE' });
  db.seed('User', { id: guestUserId(NG), firstName: 'Ngozi', accountStatus: 'ACTIVE' });
  db.seed('Agreement', { id: 'a1', shortCode: 'HEAD-45AB-CD12', senderId: guestUserId(NG), recipientId: 'tunde', invitedPhone: NG, amount: 25_000, currency: 'NGN',
    description: 'Wireless headphones', status: 'FUNDED', deliveryChoice: 'SELF', deliveryDropoff: 'sealed', deliveryDropoffArea: 'Ikeja, Lagos', recipientAccountNumber: '0123456789', ...extra });
  return db;
};
const key = guestTrackKey(SECRET, 'a1', NG);

test('the tracking key belongs to one deal and one number', () => {
  assert.equal(key.length, 16);
  assert.ok(guestTrackKeyOk(SECRET, 'a1', NG, key));
  assert.ok(!guestTrackKeyOk(SECRET, 'a2', NG, key));
  assert.ok(!guestTrackKeyOk(SECRET, 'a1', '+2348099990000', key));
  assert.ok(!guestTrackKeyOk('other', 'a1', NG, key));
  assert.ok(!guestTrackKeyOk(SECRET, 'a1', NG, 'x'));
});

test('a text: the update, the link, the warning, never a code or an address; short', () => {
  const link = guestTrackLink('https://cleerpayments.com/', 'HEAD-45AB-CD12', key);
  assert.equal(link, `https://cleerpayments.com/t/HEAD-45AB-CD12?k=${key}`);
  const t = guestText('Rider on the way\nCode 4821', link);
  assert.ok(t.includes(link), 'the link is never cut');
  assert.match(t, /Cleer never asks for your code/);
  assert.match(t, /Not you\?/);
  assert.ok(!/\n/.test(t));
  assert.ok(t.length <= GUEST_TEXT_MAX);
  assert.ok(guestText('x'.repeat(500), link).length <= GUEST_TEXT_MAX);
  assert.match(guestPaidText('Tunde', link), /Paid and held safely\. Tunde has your order/);
});

test('the tracking page: the order, its step and the seller’s first name; never the address, bank or full number', async () => {
  const t = await guestTrack(seed().client(), 'head-45ab-cd12', key, SECRET);
  assert.equal(t.step, 'PAID');
  assert.equal(t.sellerFirstName, 'Tunde');
  assert.equal(t.number, '0803 ••• 4567');
  assert.equal(t.collect, true);
  const shown = JSON.stringify(t);
  for (const secretBit of ['sealed', '0123456789', '8031234567']) assert.ok(!shown.includes(secretBit), secretBit);
  await assert.rejects(guestTrack(seed().client(), 'HEAD-45AB-CD12', 'wrongwrongwrong1', SECRET), /NOT_FOUND/);
  await assert.rejects(guestTrack(seed({ senderId: 'someone' }).client(), 'HEAD-45AB-CD12', key, SECRET), /NOT_FOUND/, 'only guest deals');
});

test('the steps follow the deal', () => {
  assert.equal(guestStep({ status: 'AWAITING_FUNDING' }), 'WAITING_PAYMENT');
  assert.equal(guestStep({ status: 'IN_PROGRESS', activeShipmentId: 's' }), 'SENT');
  assert.equal(guestStep({ status: 'READY_FOR_RELEASE' }), 'DELIVERED');
  assert.equal(guestStep({ status: 'RELEASED' }), 'DONE');
  assert.equal(guestStep({ status: 'DISPUTED' }), 'PROBLEM');
  assert.equal(guestStep({ status: 'CANCELLED' }), 'CANCELLED');
});

test('“This wasn’t me” on a paid order: payout held, a high case for staff, the guest number frozen', async () => {
  const db = seed();
  assert.deepEqual(await guestNotMe(db.client(), 'HEAD-45AB-CD12', key, SECRET), { stopped: true, paid: true });
  const a: any = db.table('Agreement').get('a1');
  assert.equal(a.payoutHold, true);
  assert.equal(a.payoutHoldReason, 'GUEST_NOT_ME');
  const c: any = db.table('ExceptionCase').get('guest-not-me-a1');
  assert.equal(c.severity, 'HIGH');
  assert.match(c.suggestedAction, /Never refund anywhere else/);
  assert.equal((db.table('User').get(guestUserId(NG)) as any).accountStatus, 'FROZEN');
  await guestNotMe(db.client(), 'HEAD-45AB-CD12', key, SECRET);
  assert.equal(db.rows('ExceptionCase').length, 1, 'pressed twice, one case');
});

test('“This wasn’t me” on an unpaid order: its time to pay ends now, for the usual sweep to cancel', async () => {
  const db = seed({ status: 'AWAITING_FUNDING', payBy: '2099-01-01T00:00:00Z' });
  const now = '2026-12-10T10:00:00.000Z';
  assert.deepEqual(await guestNotMe(db.client(), 'HEAD-45AB-CD12', key, SECRET, now), { stopped: true, paid: false });
  const a: any = db.table('Agreement').get('a1');
  assert.ok(Date.parse(a.payBy) < Date.parse(now));
  assert.equal(a.status, 'AWAITING_FUNDING', 'cancelled by the sweep, which first checks no payment is on its way');
});
