import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/storefront-action/handler');
const call = async (action: string, payload: Record<string, unknown>, sub: string) =>
  JSON.parse(await handler({ identity: { sub }, arguments: { action, payload: JSON.stringify(payload) } }) as string);

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'owner', firstName: 'Tunde', kycTier: 'NIN', phoneNumber: '+2348030000001' });
  db.seed('User', { id: 'kemi', firstName: 'Kemi', lastName: 'Adeyemi', phoneNumber: '+2348030000002' });
  db.seed('User', { id: 'sam', firstName: 'Sam', phoneNumber: '+2348030000003' });
  db.seed('Storefront', { id: 'shop', ownerId: 'owner', name: 'Tunde Gadgets', handle: 'tunde', status: 'LIVE' });
});

test('the owner invites by phone, the person accepts, and the team shows first name and initial', async () => {
  const { id } = await call('staffInvite', { phone: '0803 000 0002', role: 'LISTINGS' }, 'owner');
  await assert.rejects(call('staffInvite', { phone: '08030000002', role: 'LISTINGS' }, 'owner'), /ALREADY_STAFF/);
  await assert.rejects(call('staffInvite', { phone: '08099999999', role: 'LISTINGS' }, 'owner'), /NOT_ON_CLEER/);
  assert.equal((await call('myStaffShops', {}, 'kemi')).shops[0].status, 'INVITED');
  await call('staffRespond', { id, accept: true }, 'kemi');
  assert.deepEqual((await call('staffList', {}, 'owner')).staff.map((s: any) => [s.name, s.role, s.status]), [['Kemi A', 'LISTINGS', 'ACTIVE']]);
});

test('products staff add listings for the owner but cannot touch promos, settings or leads', async () => {
  const { id } = await call('staffInvite', { phone: '08030000002', role: 'LISTINGS' }, 'owner');
  await assert.rejects(call('upsertListing', { asStoreId: 'shop', title: 'Case', price: 5000 }, 'kemi'), /FORBIDDEN/, 'not active until accepted');
  await call('staffRespond', { id, accept: true }, 'kemi');
  const l = await call('upsertListing', { asStoreId: 'shop', title: 'Case', price: 5000, category: 'physical_goods' }, 'kemi');
  assert.equal(l.ownerId, 'owner', 'the listing is the owner’s, so payouts go to the owner');
  for (const action of ['promoSet', 'update', 'setStatus', 'warmLeads', 'staffInvite', 'staffOrders']) {
    await assert.rejects(call(action, { asStoreId: 'shop' }, 'kemi'), /FORBIDDEN/, action);
  }
  await call('staffRemove', { id }, 'owner');
  await assert.rejects(call('upsertListing', { asStoreId: 'shop', title: 'Case 2', price: 5000 }, 'kemi'), /FORBIDDEN/, 'removed staff lose access at once');
});

test('shipping staff see paid shop orders without amounts, and cannot edit products', async () => {
  const { id } = await call('staffInvite', { phone: '08030000003', role: 'SHIPPING' }, 'owner');
  await call('staffRespond', { id, accept: true }, 'sam');
  db.seed('Agreement', { id: 'o1', recipientId: 'owner', senderId: 'kemi', storefrontListingId: 'l1', status: 'FUNDED', shortCode: 'AAAA-BBBB', description: 'iPhone 13', amount: 300000, createdAt: new Date().toISOString() });
  const { orders } = await call('staffOrders', { asStoreId: 'shop' }, 'sam');
  assert.deepEqual(orders.map((o: any) => [o.code, o.item, o.buyer]), [['AAAA-BBBB', 'iPhone 13', 'Kemi']]);
  assert.equal(JSON.stringify(orders).includes('300000'), false);
  await assert.rejects(call('upsertListing', { asStoreId: 'shop', title: 'X', price: 5000 }, 'sam'), /FORBIDDEN/);
});
