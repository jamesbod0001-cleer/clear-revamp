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

  await assert.rejects(
    () => Promise.resolve(handler({ arguments: { shortCode: 'WXYZ-1234-5678' } } as any, {} as any, () => {})),
    /This link is no longer available/,
  );
});
