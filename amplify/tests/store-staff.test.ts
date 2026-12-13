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

test('the owner invites by name and phone, the person accepts, and the team shows their full name and role', async () => {
  const { id } = await call('staffInvite', { name: 'Kemi', phone: '0803 000 0002', role: 'LISTINGS' }, 'owner');
  await assert.rejects(call('staffInvite', { name: 'Kemi', phone: '08030000002', role: 'LISTINGS' }, 'owner'), /ALREADY_STAFF/);
  await assert.rejects(call('staffInvite', { name: 'Ada', phone: '08099999999', role: 'LISTINGS' }, 'owner'), /NOT_ON_CLEER/);
  assert.equal((await call('myStaffShops', {}, 'kemi')).shops[0].status, 'INVITED');
  await call('staffRespond', { id, accept: true }, 'kemi');
  const list = await call('staffList', {}, 'owner');
  assert.deepEqual(list.staff.map((s: any) => [s.name, s.role, s.roleName, s.status]), [['Kemi Adeyemi', 'LISTINGS', 'Manager', 'ACTIVE']]);
  assert.equal(list.owner.name, 'Tunde');
  assert.equal(list.max, 5);
});

test('a Manager adds products for the owner but cannot touch promos, settings, leads or the team', async () => {
  const { id } = await call('staffInvite', { name: 'Kemi', phone: '08030000002', role: 'LISTINGS' }, 'owner');
  await assert.rejects(call('upsertListing', { asStoreId: 'shop', title: 'Case', price: 5000 }, 'kemi'), /FORBIDDEN/, 'not active until accepted');
  await call('staffRespond', { id, accept: true }, 'kemi');
  const l = await call('upsertListing', { asStoreId: 'shop', title: 'Case', price: 5000, category: 'physical_goods' }, 'kemi');
  assert.equal(l.ownerId, 'owner', 'the listing is the owner’s, so payouts go to the owner');
  for (const action of ['promoSet', 'update', 'setStatus', 'warmLeads', 'staffInvite', 'storefrontCustomers', 'boostListing']) {
    await assert.rejects(call(action, { asStoreId: 'shop' }, 'kemi'), /FORBIDDEN/, action);
  }
  await call('staffRemove', { id }, 'owner');
  await assert.rejects(call('upsertListing', { asStoreId: 'shop', title: 'Case 2', price: 5000 }, 'kemi'), /FORBIDDEN/, 'removed staff lose access at once');
});

test('a Packer sees paid shop orders without amounts, and cannot edit products, accept orders or chat', async () => {
  const { id } = await call('staffInvite', { name: 'Sam', phone: '08030000003', role: 'SHIPPING' }, 'owner');
  await call('staffRespond', { id, accept: true }, 'sam');
  db.seed('Agreement', { id: 'o1', recipientId: 'owner', senderId: 'kemi', storefrontListingId: 'l1', status: 'FUNDED', shortCode: 'AAAA-BBBB', description: 'iPhone 13', amount: 300000, createdAt: new Date().toISOString() });
  const { orders } = await call('staffOrders', { asStoreId: 'shop' }, 'sam');
  assert.deepEqual(orders.map((o: any) => [o.code, o.item, o.buyer]), [['AAAA-BBBB', 'iPhone 13', 'Kemi']]);
  assert.equal(JSON.stringify(orders).includes('300000'), false);
  await assert.rejects(call('upsertListing', { asStoreId: 'shop', title: 'X', price: 5000 }, 'sam'), /FORBIDDEN/);
  for (const action of ['staffAcceptOrder', 'staffChat', 'staffChatSend']) await assert.rejects(call(action, { asStoreId: 'shop', agreementId: 'o1' }, 'sam'), /You don’t have access to this as staff/, action);
});

const activities = (userId: string) => db.rows('Activity').filter((a: any) => a.userId === userId).map((a: any) => a.heading);

test('the invite points at Business tools, and the owner hears when it is accepted or declined', async () => {
  const { id } = await call('staffInvite', { name: 'Kemi', phone: '08030000002', role: 'SHIPPING' }, 'owner');
  const invite = db.rows('Activity').find((a: any) => a.userId === 'kemi')!;
  assert.equal(invite.entityId, 'staff-invite');
  await call('staffRespond', { id, accept: true }, 'kemi');
  assert.deepEqual(activities('owner'), ['Staff invite accepted']);
  // A second tap on an answered invite says so plainly.
  await assert.rejects(call('staffRespond', { id, accept: true }, 'kemi'), /This invite is no longer open/);
  const second = await call('staffInvite', { name: 'Sam', phone: '08030000003', role: 'LISTINGS' }, 'owner');
  await call('staffRespond', { id: second.id, accept: false }, 'sam');
  assert.ok(activities('owner').includes('Staff invite declined'));
});

test('the owner moves staff between roles; the new role applies at once', async () => {
  const { id } = await call('staffInvite', { name: 'Kemi', phone: '08030000002', role: 'LISTINGS' }, 'owner');
  await call('staffRespond', { id, accept: true }, 'kemi');
  await call('upsertListing', { asStoreId: 'shop', title: 'Case', price: 5000, category: 'physical_goods' }, 'kemi');
  await assert.rejects(call('staffSetRole', { id, role: 'SHIPPING' }, 'kemi'), /no longer on your team/, 'staff cannot change their own role');
  await call('staffSetRole', { id, role: 'PACKER' }, 'owner');
  assert.equal((await call('staffList', {}, 'owner')).staff[0].roleName, 'Packer');
  assert.ok(activities('kemi').includes('Your shop role changed'));
  await assert.rejects(call('upsertListing', { asStoreId: 'shop', title: 'Case 2', price: 5000 }, 'kemi'), /You don’t have access to this as staff/);
  assert.deepEqual((await call('staffOrders', { asStoreId: 'shop' }, 'kemi')).orders, []);
});

test('staff can leave a team; removed or departed staff are told plainly, not "not found"', async () => {
  const { id } = await call('staffInvite', { name: 'Kemi', phone: '08030000002', role: 'LISTINGS' }, 'owner');
  await call('staffRespond', { id, accept: true }, 'kemi');
  await call('staffLeave', { id }, 'kemi');
  assert.deepEqual((await call('myStaffShops', {}, 'kemi')).shops, []);
  assert.ok(activities('owner').includes('Staff left your team'));
  await assert.rejects(call('staffShop', { asStoreId: 'shop' }, 'kemi'), /You’re no longer on this shop’s team/);
  await assert.rejects(call('staffShop', { asStoreId: 'shop' }, 'sam'), /You’re not on this shop’s team/);
  await assert.rejects(call('staffLeave', { id }, 'kemi'), /no longer on this shop’s team/);
});

test('a restricted staff account cannot act for the shop, and a paused shop says why', async () => {
  const { id } = await call('staffInvite', { name: 'Kemi', phone: '08030000002', role: 'LISTINGS' }, 'owner');
  await call('staffRespond', { id, accept: true }, 'kemi');
  db.seed('User', { ...db.table('User').get('kemi')!, accountStatus: 'FROZEN' });
  await assert.rejects(call('staffShop', { asStoreId: 'shop' }, 'kemi'), /account is restricted/);
  db.seed('User', { ...db.table('User').get('kemi')!, accountStatus: 'ACTIVE' });
  db.seed('Storefront', { ...db.table('Storefront').get('shop')!, status: 'SUSPENDED' });
  await assert.rejects(call('upsertListing', { asStoreId: 'shop', title: 'Case', price: 5000 }, 'kemi'), /Cleer has paused this shop/);
});

test('products staff see the shop’s public details only, never its pickup address or map position', async () => {
  db.seed('Storefront', { ...db.table('Storefront').get('shop')!, pickupPlace: JSON.stringify({ address: '12 Allen Avenue', phone: '+2348011111111' }), nearbyLatitude: 6.6, nearbyLongitude: 3.3, geoCell: 'x', badgeVisits: 9 });
  const { id } = await call('staffInvite', { name: 'Kemi', phone: '08030000002', role: 'LISTINGS' }, 'owner');
  await call('staffRespond', { id, accept: true }, 'kemi');
  const { store } = await call('staffShop', { asStoreId: 'shop' }, 'kemi');
  assert.equal(store.name, 'Tunde Gadgets');
  for (const k of ['pickupPlace', 'nearbyLatitude', 'nearbyLongitude', 'geoCell', 'badgeVisits', 'ownerId']) assert.equal(k in store, false, k);
});

test('the typed name must fit the account on the number, so a wrong number never joins the team', async () => {
  await assert.rejects(call('staffInvite', { name: 'Blessing', phone: '08030000002', role: 'MANAGER' }, 'owner'), /NAME_MISMATCH/);
  await assert.rejects(call('staffInvite', { phone: '08030000002', role: 'MANAGER' }, 'owner'), /INVALID_NAME/);
  await assert.rejects(call('staffInvite', { name: 'Kemi', phone: '08030000002', role: 'BOSS' }, 'owner'), /INVALID_ROLE/);
  // First or last name, any case or accents; the board's role names work.
  const { id } = await call('staffInvite', { name: 'kemi adéyemi', phone: '08030000002', role: 'MANAGER' }, 'owner');
  assert.ok(id);
  assert.equal(db.rows('StoreStaff')[0].role, 'LISTINGS');
  assert.equal(db.rows('StoreStaff').length, 1);
});

const order = (over: any = {}) => ({ id: 'o1', recipientId: 'owner', senderId: 'buyer', initiatorRole: 'SENDER', initiatorId: 'buyer', disbursementType: 'ONE_TIME', acceptBy: new Date(Date.now() + 86_400_000).toISOString(), participants: ['buyer', 'owner'], shortCode: 'AAAA-BBBB', description: 'iPhone 13',
  amount: 300000, recipientAccountNumber: '0123456789', recipientBankCode: '058', createdAt: new Date().toISOString(), ...over });
async function manager() {
  db.seed('User', { id: 'buyer', firstName: 'Tolu', phoneNumber: '+2348030000009' });
  const { id } = await call('staffInvite', { name: 'Kemi', phone: '08030000002', role: 'MANAGER' }, 'owner');
  await call('staffRespond', { id, accept: true }, 'kemi');
}

test('a Manager sees orders waiting for an answer or payment, from the shop and payment links; a Packer sees only paid ones', async () => {
  await manager();
  const { id } = await call('staffInvite', { name: 'Sam', phone: '08030000003', role: 'PACKER' }, 'owner');
  await call('staffRespond', { id, accept: true }, 'sam');
  db.seed('Agreement', order({ id: 'o1', paymentLinkId: 'pl1', status: 'AWAITING_RECIPIENT' }));
  db.seed('Agreement', order({ id: 'o2', shortCode: 'CCCC-DDDD', storefrontListingId: 'l1', status: 'FUNDED' }));
  db.seed('Agreement', order({ id: 'o3', shortCode: 'EEEE-FFFF', status: 'FUNDED' })); // a private deal, not the shop's
  const m = (await call('staffOrders', { asStoreId: 'shop' }, 'kemi')).orders;
  assert.deepEqual(m.map((o: any) => [o.code, o.canAccept]).sort(), [['AAAA-BBBB', true], ['CCCC-DDDD', false]]);
  const p = (await call('staffOrders', { asStoreId: 'shop' }, 'sam')).orders;
  assert.deepEqual(p.map((o: any) => o.code), ['CCCC-DDDD']);
  assert.equal(JSON.stringify([m, p]).match(/300000|0123456789/), null, 'no amounts or bank details');
});

test('a Manager accepts an order through the app’s own accept, as the owner; never one that needs the owner’s bank', async () => {
  await manager();
  db.seed('User', { ...db.table('User').get('owner')!, legalFirstName: 'Tunde', legalLastName: 'Bakare' });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '058', userId: 'owner', accountName: 'TUNDE BAKARE' });
  db.seed('Agreement', order({ paymentLinkId: 'pl1', status: 'AWAITING_RECIPIENT' }));
  db.seed('Agreement', order({ id: 'o2', paymentLinkId: 'pl1', status: 'AWAITING_RECIPIENT', recipientAccountNumber: 'PENDING' }));
  db.seed('Agreement', order({ id: 'o3', status: 'AWAITING_RECIPIENT' }));
  await assert.rejects(call('staffAcceptOrder', { asStoreId: 'shop', agreementId: 'o2' }, 'kemi'), /OWNER_ONLY/);
  await assert.rejects(call('staffAcceptOrder', { asStoreId: 'shop', agreementId: 'o3' }, 'kemi'), /isn’t one of the shop’s/);
  await call('staffAcceptOrder', { asStoreId: 'shop', agreementId: 'o1' }, 'kemi');
  assert.equal(db.table('Agreement').get('o1')!.status, 'AWAITING_FUNDING');
  assert.ok(activities('owner').includes('Order accepted by your team'));
  await assert.rejects(call('staffAcceptOrder', { asStoreId: 'shop', agreementId: 'o1' }, 'kemi'), /already been answered/);
});

test('a Manager reads the buyer chat with numbers hidden and replies as the shop, named; a closed order can’t be answered', async () => {
  await manager();
  db.seed('Agreement', order({ storefrontListingId: 'l1', status: 'FUNDED' }));
  db.seed('AgreementMessage', { id: 'm1', agreementId: 'o1', senderId: 'buyer', kind: 'TEXT', body: 'Call me on 0803 123 4567', participants: ['buyer', 'owner'], createdAt: '2026-12-09T10:00:00Z' });
  const chat = await call('staffChat', { asStoreId: 'shop', agreementId: 'o1' }, 'kemi');
  assert.deepEqual(chat.messages.map((m: any) => [m.from, m.body]), [['BUYER', 'Call me on [number hidden]']]);
  const sent = await call('staffChatSend', { asStoreId: 'shop', agreementId: 'o1', body: 'Packing it now' }, 'kemi');
  assert.equal(sent.body, 'Kemi (Tunde Gadgets team): Packing it now');
  const row = db.rows('AgreementMessage').find((m: any) => m.id !== 'm1')!;
  assert.equal(row.senderId, 'owner', 'it reads as the shop’s message on both sides');
  assert.deepEqual(row.participants, ['buyer', 'owner']);
  await assert.rejects(call('staffChatSend', { asStoreId: 'shop', agreementId: 'o1', body: '' }, 'kemi'), /INVALID_MESSAGE/);
  db.seed('Agreement', order({ storefrontListingId: 'l1', status: 'RELEASED' }));
  await assert.rejects(call('staffChatSend', { asStoreId: 'shop', agreementId: 'o1', body: 'Hi' }, 'kemi'), /chat is closed/);
});
