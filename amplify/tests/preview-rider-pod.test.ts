import test from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/preview-agreement/handler');

test('public Rider QR preview confirms escrow without exposing deal details', async () => {
  db.seed('Agreement', {
    id: 'agreement-1',
    shortCode: 'ABCD-EFGH-JKLM',
    status: 'IN_PROGRESS',
    activeShipmentId: 'shipment-1',
    participants: ['buyer-1', 'seller-1'],
    linkLocked: true,
    invitedPhone: '+2348000000000',
    linkExpiresAt: '2020-01-01T00:00:00.000Z',
    amount: 48000,
    currency: 'NGN',
    description: 'Private item details',
    category: 'PHYSICAL_GOODS',
    initiatorId: 'seller-1',
    initiatorRole: 'SENDER',
  });
  db.seed('Shipment', {
    id: 'shipment-1',
    agreementId: 'agreement-1',
    method: 'RIDER',
    status: 'BOOKED',
  });

  const preview = await handler({
    arguments: { shortCode: 'ABCD-EFGH-JKLM' },
  } as any, {} as any, () => {}) as any;

  assert.equal(preview?.isInvitee, false);
  assert.equal(preview?.fundsSecured, true);
  assert.equal(preview?.amount, 0);
  assert.equal(preview?.description, '');
  assert.equal('initiator' in (preview ?? {}), false);
});

test('public Rider QR preview rejects a non-Rider shipment', async () => {
  db.seed('Agreement', {
    id: 'agreement-2',
    shortCode: 'WXYZ-1234-5678',
    status: 'IN_PROGRESS',
    activeShipmentId: 'shipment-2',
    participants: ['buyer-2', 'seller-2'],
  });
  db.seed('Shipment', {
    id: 'shipment-2',
    agreementId: 'agreement-2',
    method: 'COURIER',
    status: 'BOOKED',
  });

  // Not a rider's link: a deal under way, so someone not on it learns only that it was accepted (30 Dec 2026).
  await assert.rejects(
    () => Promise.resolve(handler({ arguments: { shortCode: 'WXYZ-1234-5678' } } as any, {} as any, () => {})),
    /LINK_ALREADY_USED\|This deal has already been accepted\./,
  );
});

test('who arranges delivery is shown on the full view and never on the locked preview', async () => {
  db.seed('User', { id: 'buyer-9', firstName: 'Bola', lastName: 'Ade', phoneNumber: '+2348011111111' });
  db.seed('User', { id: 'seller-9', firstName: 'Sade', lastName: 'Obi', phoneNumber: '+2348022222222' });
  db.seed('Agreement', {
    id: 'agreement-9', shortCode: 'SELF-RIDE-0009', status: 'AWAITING_RECIPIENT', participants: ['buyer-9'],
    linkLocked: true, invitedPhone: '+2348022222222', amount: 12500, deliveryFee: 2500, deliveryChoice: 'SELF', currency: 'NGN',
    description: 'Wig', category: 'PHYSICAL_GOODS', initiatorId: 'buyer-9', initiatorRole: 'RECIPIENT',
  });
  // Signed out, holding only the link: the locked preview.
  const locked = await handler({ arguments: { shortCode: 'SELF-RIDE-0009' } } as any, {} as any, () => {}) as any;
  assert.equal(locked.isInvitee, false);
  assert.equal(locked.amount, 0);
  assert.equal('deliveryChoice' in locked, false);
  assert.equal('deliveryFee' in locked, false);
  // The invited number, signed in: the full view.
  const full = await handler({ arguments: { shortCode: 'SELF-RIDE-0009' }, identity: { sub: 'seller-9' } } as any, {} as any, () => {}) as any;
  assert.equal(full.isInvitee, true);
  assert.equal(full.amount, 12500);
  assert.equal(full.deliveryChoice, 'SELF');
  // A deal with no delivery choice returns null, not a guess.
  db.seed('Agreement', { ...db.table('Agreement').get('agreement-9')!, deliveryChoice: undefined });
  const none = await handler({ arguments: { shortCode: 'SELF-RIDE-0009' }, identity: { sub: 'seller-9' } } as any, {} as any, () => {}) as any;
  assert.equal(none.deliveryChoice, null);
});
