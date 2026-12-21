import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { CostStore } from '../test-support/cost-store';
import { FakeDb } from '../test-support/fake-backend';
import { overviewMetrics, projectOverview, summarizeOverview } from '../functions/shared/overview-rollup';
import { feedItem, recordFeed, readFeed, recordWhatsAppDeal } from '../functions/shared/overview-feed';
import { feesBreakdown, feeRuleLine, signupFunnel, accountsWithoutNin, operationsHealth, deliveryMethods, disputeSplit, topSellers, topCities } from '../functions/shared/overview-insights';
import { previewScope, canViewAdmin } from '../functions/shared/admin-view-permissions';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/admin-query/handler');
const query = (view: string, role: string, params: unknown = {}) => (handler as any)({
  identity: { sub: 'staff', groups: [role] }, arguments: { view, params: JSON.stringify(params) },
});
const tables = { projection: 'projection', aggregate: 'aggregate' };
let store: CostStore;
beforeEach(() => {
  db.tables.clear();
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE' });
  store = new CostStore();
  store.rows.set(store.key('projection', { id: 'META' }), { id: 'META', ready: true, version: 0 });
  Object.assign((globalThis as any).__fakeClient, { overviewStore: store, overviewTables: tables, identities: undefined });
});

test('rollup counts deals waiting on the buyer, time from paid to released, and fees waived on free first deals', () => {
  assert.equal(overviewMetrics('Agreement', { status: 'AWAITING_FUNDING', amount: 100 }).waitingBuyer, 1);
  assert.equal(overviewMetrics('Agreement', { status: 'AWAITING_RECIPIENT', initiatorRole: 'RECIPIENT', amount: 100 }).waitingBuyer, 1);
  assert.equal(overviewMetrics('Agreement', { status: 'AWAITING_RECIPIENT', initiatorRole: 'SENDER', amount: 100 }).waitingBuyer, undefined);
  const released = overviewMetrics('Agreement', { status: 'RELEASED', amount: 100000, fundedAt: '2026-12-01T10:00:00Z', releasedAt: '2026-12-02T10:00:00Z', feeWaived: true });
  assert.equal(released.releaseTimed, 1);
  assert.equal(released.releaseMinutes, 1440);
  assert.equal(released.feesWaived, 265000); // the ₦2,650 fee on ₦100,000, in kobo
  assert.equal(overviewMetrics('Agreement', { status: 'AWAITING_FUNDING', amount: 100000, feeWaived: true }).feesWaived, undefined);
});

test('summary compares the period with the same number of days before it and splits each day into released and held', () => {
  const now = new Date('2026-12-21T12:00:00Z');
  const daily = [
    { bucket: '2026-12-21#0', metrics: { agreements: 2, agreementValue: 30000, 'status:RELEASED:value': 10000, 'status:FUNDED:value': 20000, cleerRevenue: 500, releaseTimed: 1, releaseMinutes: 120 } },
    { bucket: '2026-12-14#0', metrics: { agreements: 1, agreementValue: 10000, cleerRevenue: 250 } },
  ];
  const totals = { 'status:FUNDED:count': 3, 'status:AWAITING_FUNDING:count': 2, 'status:RELEASED:count': 9, 'status:CANCELLED:count': 4, waitingBuyer: 2 };
  const r: any = summarizeOverview(totals, daily, 7, now);
  assert.equal(r.analytics.agreementValue, 300);
  assert.equal(r.analytics.previous.agreementValue, 100);
  assert.equal(r.analytics.previous.cleerRevenue, 2.5);
  assert.equal(r.analytics.avgReleaseHours, 2);
  const today = r.analytics.daily.at(-1);
  assert.deepEqual([today.released, today.held], [100, 200]);
  assert.equal(r.openTransactions, 5);
  assert.equal(r.waitingOnBuyer, 2);
  assert.equal((summarizeOverview(totals, daily, 0, now) as any).analytics.previous, null);
});

test('a recompute backfill adds new metrics to entities that were already projected', async () => {
  const row = { id: 'a1', status: 'RELEASED', amount: 50, createdAt: '2026-12-01T10:00:00Z', fundedAt: '2026-12-01T10:00:00Z', releasedAt: '2026-12-01T16:00:00Z' };
  await projectOverview('Agreement', { ...row, fundedAt: undefined }, {}, undefined, '', store, tables);
  await projectOverview('Agreement', row, {}, undefined, '', store, tables); // ordinary backfill: already projected, skipped
  const before = store.rows.get(store.key('projection', { id: 'ENTITY#Agreement#a1' }));
  assert.equal(before.metrics.releaseTimed, undefined);
  await projectOverview('Agreement', row, {}, undefined, '', store, tables, [], true);
  const after = store.rows.get(store.key('projection', { id: 'ENTITY#Agreement#a1' }));
  assert.equal(after.metrics.releaseMinutes, 360);
  const total = [...store.rows.values()].filter(r => r.scope === 'TOTAL').reduce((n, r) => n + (r.metrics.releaseTimed ?? 0) + (r.metrics.agreements ?? 0) * 10, 0);
  assert.equal(total, 11, 'the deal is still counted once');
});

test('activity lines carry no personal data and only reach staff who may open the record', async () => {
  assert.equal(feedItem('Agreement', { id: 'a', status: 'DRAFT' }, {}), null);
  assert.equal(feedItem('Agreement', { id: 'a', status: 'FUNDED', shortCode: 'AB12' }, { id: 'a', status: 'FUNDED' }), null);
  const paid = feedItem('Agreement', { id: 'a', status: 'FUNDED', shortCode: 'AB12', amount: 5000, description: 'Ada’s phone' }, { id: 'a', status: 'AWAITING_FUNDING' })!;
  assert.equal(paid.text, 'Deal AB12 paid and held');
  assert.doesNotMatch(JSON.stringify(feedItem('SupportThread', { id: 't', status: 'WAITING_HUMAN', channel: 'WHATSAPP', channelAddress: '+2348035551234', subject: 'Ada' }, { id: 't', status: 'AI' })), /2348|Ada/);
  await recordFeed('Agreement', { id: 'a', status: 'FUNDED', shortCode: 'AB12', amount: 5000 }, { id: 'a', status: 'AWAITING_FUNDING' }, 'e1', Date.now() / 1000, store, 'aggregate');
  await recordFeed('StaffMember', { id: 's2', role: 'SUPERVISOR' }, { id: 's2', role: 'SUPPORT_AGENT' }, 'e2', Date.now() / 1000, store, 'aggregate');
  await recordFeed('SupportThread', { id: 't', status: 'WAITING_HUMAN' }, { id: 't', status: 'AI' }, 'e3', Date.now() / 1000, store, 'aggregate');
  const support = await readFeed('SUPPORT_AGENT', null, undefined, store, 'aggregate');
  assert.deepEqual(support.items.map(i => i.cat).sort(), ['SUPPORT', 'TRANSACTIONS']);
  const finance = await readFeed('FINANCE_OPS', null, undefined, store, 'aggregate');
  assert.deepEqual(finance.items.map(i => i.cat), ['TRANSACTIONS']);
  const admin = await readFeed('SUPER_ADMIN', null, 'STAFF', store, 'aggregate');
  assert.deepEqual(admin.items.map(i => i.text), ['Staff role changed to supervisor']);
  await assert.rejects(readFeed('SUPER_ADMIN', null, 'NOPE', store, 'aggregate'), /INVALID_CATEGORY/);
  // The view: the same lines through admin-query, refused category names included.
  const viaView = JSON.parse(await query('activityFeed', 'FINANCE_OPS'));
  assert.deepEqual(viaView.items.map((i: any) => i.cat), ['TRANSACTIONS']);
});

test('fees panel: charged less provider charges, VAT and messages; waived fees shown, not taken off twice', () => {
  const f = feesBreakdown({ cleerRevenue: 10000, gatewayFees: 3000, feesWaived: 2650 }, { sms: 100, whatsapp: 50 });
  assert.equal(f.vat, 750);
  assert.equal(f.messageCost, 100 * 5 + 50 * 10);
  assert.equal(f.left, 10000 - 3000 - 750 - 1000);
  assert.equal(f.feesWaived, 2650);
  assert.match(feeRuleLine(), /2\.5% \+ ₦150 per deal, at least ₦250, at most ₦5,000/);
});

test('insight panels are worked out from the records', () => {
  const from = '2026-12-01T00:00:00.000Z';
  const cog = (sub: string, status: string, at = '2026-12-10T00:00:00Z') => ({ UserStatus: status, UserCreateDate: new Date(at), Attributes: [{ Name: 'sub', Value: sub }] });
  const f = signupFunnel([cog('u1', 'CONFIRMED'), cog('u2', 'CONFIRMED'), cog('u3', 'UNCONFIRMED'), cog('old', 'CONFIRMED', '2026-01-01T00:00:00Z'), cog('staff', 'CONFIRMED')], new Set(['staff']),
    [{ userId: 'u1', status: 'VERIFIED' }, { userId: 'u2', status: 'FAILED', failureReason: 'NIN_NOT_FOUND' }], [{ id: 'u1' }, { id: 'u2' }], from);
  assert.deepEqual(f.stages.map(s => s.count), [3, 2, 1, 1, 2]);
  assert.deepEqual(f.failures, [{ name: 'CODE_NOT_ENTERED', count: 1 }, { name: 'NIN_NOT_FOUND', count: 1 }]);
  const nin = accountsWithoutNin([{ id: 'a', kycTier: 'PHONE' }, { id: 'b', kycTier: 'NIN', ninVerifiedAt: '2026-12-05' }, { id: 'c', kycTier: 'PHONE', accountStatus: 'FROZEN' }], new Set(),
    [{ targetId: 'a', createdAt: '2026-12-01' }, { targetId: 'b', createdAt: '2026-12-02' }]);
  assert.deepEqual(nin, { total: 2, notified: 2, verifiedSinceAsked: 1, frozen: 1 });
  assert.deepEqual(deliveryMethods([{ id: 's1', method: 'RIDER', createdAt: '2026-12-02' }, { id: 's2', method: 'RIDER', createdAt: '2026-12-03' }], new Set(['s1']), from), [{ method: 'RIDER', count: 2, codeUsed: 1 }]);
  const d = disputeSplit([{ reason: 'NOT_RECEIVED', status: 'RESOLVED', decision: 'REFUND_BUYER', createdAt: '2026-12-02' }, { reason: 'NOT_RECEIVED', status: 'OPEN', createdAt: '2026-12-02' }], from);
  assert.deepEqual(d.outcomes, [{ name: 'OPEN', count: 1 }, { name: 'REFUND_BUYER', count: 1 }]);
  assert.deepEqual(topCities([{ dropoff: { state: 'Lagos' }, createdAt: '2026-12-02' }, { dropoff: { state: 'Lagos' }, createdAt: '2026-12-02' }, { dropoff: { state: 'Oyo' }, createdAt: '2026-12-02' }], from), [{ name: 'Lagos', count: 2 }, { name: 'Oyo', count: 1 }]);
  assert.deepEqual(topSellers([{ status: 'RELEASED', recipientId: 's', amount: 10, createdAt: '2026-12-02' }, { status: 'FUNDED', recipientId: 's', amount: 99, createdAt: '2026-12-02' }], from), [{ sellerId: 's', value: 10, count: 1 }]);
  const ops = operationsHealth({ from, now: Date.parse('2026-12-21T00:00:00Z'), staffIds: new Set(),
    payouts: [{ status: 'SUCCESSFUL', createdAt: '2026-12-02T00:00:00Z', settledAt: '2026-12-02T00:30:00Z' }, { status: 'FAILED', createdAt: '2026-12-02T00:00:00Z' }],
    transactions: [{ paymentMethodType: 'CARD', status: 'FAILED', createdAt: '2026-12-02' }, { paymentMethodType: 'CARD', status: 'SUCCESSFUL', createdAt: '2026-12-02' }, { paymentMethodType: 'CARD', status: 'SUCCESSFUL', createdAt: '2026-12-02' }, { paymentMethodType: 'CARD', status: 'SUCCESSFUL', createdAt: '2026-12-02' }],
    messages: [{ threadId: 't', sender: 'USER', createdAt: '2026-12-02T10:00:00Z' }, { threadId: 't', sender: 'AI', createdAt: '2026-12-02T10:01:00Z' }, { threadId: 't', sender: 'ADMIN', createdAt: '2026-12-02T10:20:00Z' }],
    users: [{ id: 'quiet', createdAt: '2026-01-01' }, { id: 'busy', createdAt: '2026-01-01', lastDealAt: '2026-12-20' }] });
  assert.deepEqual([ops.payoutSuccessRate, ops.medianPayoutMinutes, ops.cardFailureRate, ops.medianFirstReplyMinutes, ops.inactive30, ops.fraudBlocked], [50, 30, 25, 20, 1, null]);
});

test('the overview tiles count open transactions, deals waiting on the buyer and everything awaiting review', async () => {
  const funded = { id: 'f', status: 'FUNDED', amount: 100, createdAt: '2026-12-01T00:00:00Z' };
  await projectOverview('Agreement', funded, {}, '1', 's', store, tables);
  await projectOverview('Agreement', { id: 'w', status: 'AWAITING_FUNDING', amount: 50, createdAt: '2026-12-01T00:00:00Z' }, {}, '2', 's', store, tables);
  await projectOverview('IdentityVerification', { id: 'iv', status: 'MANUAL_REVIEW', createdAt: '2026-12-01T00:00:00Z' }, {}, '3', 's', store, tables);
  db.seed('BusinessVerification', { id: 'b', status: 'SUBMITTED' });
  db.seed('SupportThread', { id: 't', status: 'WAITING_HUMAN' });
  const r = JSON.parse(await query('overview', 'SUPPORT_AGENT'));
  assert.deepEqual([r.openTransactions, r.waitingOnBuyer, r.businessChecks, r.supportWaiting, r.awaitingReview], [2, 1, 1, 1, 3]);
});

test('overview panels leave out what the reader may not see, on the server', async () => {
  db.seed('Dispute', { id: 'd', reason: 'NOT_RECEIVED', status: 'OPEN', createdAt: new Date().toISOString() });
  db.seed('NotificationDelivery', { id: 'n1', channel: 'sms', status: 'SENT', createdAt: new Date().toISOString() });
  const full = JSON.parse(await query('overviewInsights', 'SUPER_ADMIN', { days: 7 }));
  assert.equal(full.disputes.total, 1);
  assert.equal(full.messages.sms, 1);
  assert.equal(full.fees.messageCost, 5);
  assert.ok(full.fees.rule.includes('per deal'));
  assert.equal(full.operations.fraudBlocked, null);
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE', permissionOverrides: { 'customers.read': false, 'kyc.review': false, 'support.reply': false } });
  const narrow = JSON.parse(await query('overviewInsights', 'SUPPORT_AGENT', { days: 7 }));
  assert.equal(narrow.topSellers, null);
  assert.equal(narrow.accountsWithoutNin, null);
  assert.equal(narrow.disputes, null);
  assert.equal(narrow.operations.medianFirstReplyMinutes, null);
  await assert.rejects(query('overviewInsights', 'SUPER_ADMIN', { days: 3 }), /INVALID_PERIOD/);
});

test('view as role is Super admin only, read-only, and can only narrow access', async () => {
  assert.throws(() => previewScope('SUPERVISOR', null, 'SUPPORT_AGENT'), /FORBIDDEN/);
  assert.throws(() => previewScope('SUPER_ADMIN', null, 'NOBODY'), /FORBIDDEN/);
  const narrowed = previewScope('SUPER_ADMIN', { 'customers.read': false }, 'SUPPORT_AGENT');
  assert.equal(canViewAdmin(narrowed.role, 'customers', narrowed.overrides), false, 'a permission the admin lost stays lost');
  assert.equal(canViewAdmin(narrowed.role, 'support', narrowed.overrides), true);
  assert.equal(canViewAdmin(narrowed.role, 'kycQueue', narrowed.overrides), false);
  await assert.rejects(query('kycQueue', 'SUPER_ADMIN', { previewRole: 'SUPPORT_AGENT' }), /FORBIDDEN/);
  await assert.rejects(query('transactions', 'SUPERVISOR', { previewRole: 'SUPPORT_AGENT' }), /FORBIDDEN/);
  await assert.rejects(query('transaction', 'SUPER_ADMIN', { previewRole: 'SUPERVISOR', id: 'a', reveal: true, reason: 'Review payment' }), /FORBIDDEN/);
  const me = JSON.parse(await query('me', 'SUPER_ADMIN'));
  assert.ok(me.previewRoles.SUPPORT_AGENT.includes('support.reply'));
  assert.ok(!me.previewRoles.SUPPORT_AGENT.includes('kyc.review'));
  assert.equal(JSON.parse(await query('me', 'SUPERVISOR')).previewRoles, null);
});

test('global search finds deals by code, customers by name or phone, and stores, within the reader’s access', async () => {
  db.seed('Agreement', { id: 'a', shortCode: 'ZX9K-AAAA-BBBB', amount: 10, status: 'FUNDED' });
  db.seed('User', { id: 'u', firstName: 'Ada', lastName: 'Obi', phoneNumber: '+2348035551234' });
  db.seed('Storefront', { id: 'st', ownerId: 'u', name: 'Ada Gadgets', handle: 'adagadgets', status: 'LIVE' });
  assert.equal(JSON.parse(await query('search', 'SUPPORT_AGENT', { q: 'zx9k' })).deals[0].id, 'a');
  const byPhone = JSON.parse(await query('search', 'SUPPORT_AGENT', { q: '0803 555 1234' }));
  assert.equal(byPhone.customers[0].id, 'u');
  assert.doesNotMatch(JSON.stringify(byPhone.customers), /5551234/);
  assert.equal(JSON.parse(await query('search', 'SUPPORT_AGENT', { q: 'gadgets' })).stores[0].handle, 'adagadgets');
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE', permissionOverrides: { 'customers.read': false } });
  const limited = JSON.parse(await query('search', 'SUPPORT_AGENT', { q: 'ada' }));
  assert.equal(limited.customers, null);
  assert.equal(limited.stores, null);
  await assert.rejects(query('search', 'SUPPORT_AGENT', { q: 'a' }), /INVALID/);
});

test('WhatsApp sales lists the deals the assistant marked, with totals', async () => {
  db.seed('Agreement', { id: 'wa1', shortCode: 'WA01', amount: 2000, status: 'RELEASED', createdAt: '2026-12-01T00:00:00Z' });
  db.seed('Agreement', { id: 'app', shortCode: 'AP01', amount: 9000, status: 'RELEASED', createdAt: '2026-12-01T00:00:00Z' });
  await recordWhatsAppDeal('wa1', 'CREATED', store, 'aggregate');
  await recordWhatsAppDeal('wa1', 'JOINED', store, 'aggregate');
  const r = JSON.parse(await query('whatsappSales', 'FINANCE_OPS'));
  assert.deepEqual(r.rows.map((x: any) => x.code), ['WA01']);
  assert.deepEqual(r.rows[0].inChat.sort(), ['CREATED', 'JOINED']);
  assert.deepEqual(r.totals, { deals: 1, paid: 1, paidValue: 2000, released: 1 });
});

test('sellers and stores lists each store with its seller, listings and paid orders', async () => {
  db.seed('User', { id: 'u', firstName: 'Ada', lastName: 'Obi', phoneNumber: '+2348035551234' });
  db.seed('Storefront', { id: 'st', ownerId: 'u', name: 'Ada Gadgets', handle: 'adagadgets', status: 'LIVE', views: 12 });
  db.seed('Listing', { id: 'l1', storefrontId: 'st' });
  db.seed('Agreement', { id: 'o1', recipientId: 'u', storefrontListingId: 'l1', status: 'FUNDED', amount: 500 });
  db.seed('Agreement', { id: 'o2', recipientId: 'u', storefrontListingId: 'l1', status: 'CANCELLED', amount: 900 });
  const r = JSON.parse(await query('stores', 'SUPPORT_AGENT'));
  assert.equal(r.summary.LIVE, 1);
  assert.deepEqual([r.stores[0].listings, r.stores[0].views, r.stores[0].orders, r.stores[0].salesValue], [1, 12, 1, 500]);
  assert.equal(r.stores[0].seller.name, 'Ada O.');
  await assert.rejects(query('stores', 'FINANCE_OPS', { previewRole: 'X' }), /FORBIDDEN/);
});

test('the operations copilot reads open disputes and waiting chats only for staff who may see them, as status and timing', async () => {
  const { avaStaffReview } = await import('../functions/shared/ava-staff');
  db.seed('Dispute', { id: 'd1', reason: 'NOT_RECEIVED', description: 'Ada said the phone never came, call 08035551234', status: 'OPEN', stage: 'AWAITING_RESPONSE', respondBy: '2020-01-01T00:00:00Z' });
  db.seed('SupportThread', { id: 't1', status: 'WAITING_HUMAN', channel: 'WHATSAPP', channelAddress: '+2348035551234', subject: 'Ada' });
  db.seed('Payout', { id: 'p1', status: 'FAILED', amount: 10 });
  let seen = '';
  const completion = async (_s: string, input: string) => { seen = input; return JSON.stringify({ summary: 'ok', draft: '', checks: [], sourceIds: [] }); };
  const client = (globalThis as any).__fakeClient;
  await avaStaffReview(client, 'staff', 'OPERATIONS', 'What should I handle first?', completion, { money: false, disputes: true, support: true });
  assert.match(seen, /dispute:d1/); assert.match(seen, /support:t1/); assert.match(seen, /"replyOverdue":true/);
  assert.doesNotMatch(seen, /payout:p1|2348035551234|never came|Ada/);
  await avaStaffReview(client, 'staff', 'OPERATIONS', 'Summarise today', completion, { money: true, disputes: false, support: false });
  assert.match(seen, /payout:p1/); assert.doesNotMatch(seen, /dispute:d1|support:t1/);
});
