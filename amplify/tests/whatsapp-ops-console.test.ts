import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { CognitoIdentityProviderClient } from '@aws-sdk/client-cognito-identity-provider';
import { FakeDb } from '../test-support/fake-backend';
import { waQueue, decisionsFor, innerDecision, timeline, ownerOf } from '../functions/shared/wa-exceptions';
import { opsSwitches, forgetOpsSwitches, opsSwitchRows, OPS_SWITCH_CACHE_MS } from '../functions/shared/ops-switches';
import { boostRows, dropRows, promoRows, pauseBoost, resumeBoost, endPriceDrop, endPromo, PROMO_BUSY_PER_DAY } from '../functions/shared/store-oversight';
import { DUAL_APPROVAL } from '../functions/shared/admin-permissions';
import { canViewAdmin } from '../functions/shared/admin-view-permissions';

const db = new FakeDb();
const client = db.client();
(globalThis as any).__fakeClient = client;
(CognitoIdentityProviderClient.prototype as any).send = async (command: any) => {
  const name = command.constructor.name;
  if (name === 'ListUsersCommand') return { Users: [{ Username: `login-${/sub = "(.+)"/.exec(command.input.Filter)![1]}` }] };
  if (name === 'AdminGetUserCommand') return { UserMFASettingList: ['SOFTWARE_TOKEN_MFA'] };
  return {};
};
process.env.USER_POOL_ID = 'pool';
const { handler } = await import('../functions/admin-action/handler');
const act = async (action: string, role: string, payload: unknown = {}, sub = 'staff') => (handler as any)({
  identity: { sub, groups: [role], claims: { jti: 'session' } }, arguments: { action, payload: JSON.stringify(payload), reason: 'Checked the chat and the photos' },
});

const now = Date.parse('2026-12-21T12:00:00Z');
const ago = (min: number) => new Date(now - min * 60_000).toISOString();

beforeEach(() => {
  db.tables.clear();
  forgetOpsSwitches();
  db.seed('StaffMember', { id: 'staff', name: 'Staff', status: 'ACTIVE', shift: '00:00–00:00', refundLimit: 1_000_000 });
  db.seed('StaffMember', { id: 'boss', name: 'Boss', status: 'ACTIVE', shift: '00:00–00:00' });
  db.seed('StaffSecurityPolicy', { id: 'default', requireMoneyReauth: false, blockLinkedAccounts: false, alertOffShift: false });
});

test('the WhatsApp queue holds only cases from the chat or on WhatsApp deals: high first, then oldest, late after an hour', () => {
  const rows = waQueue([
    { id: 'c1', kind: 'PAYOUT_FAILED', severity: 'MEDIUM', status: 'OPEN', agreementId: 'wa1', createdAt: ago(300) },
    { id: 'WHATSAPP-PROBLEM-wa2', kind: 'USER_REPORT', severity: 'HIGH', status: 'OPEN', agreementId: 'wa2', createdAt: ago(90) },
    { id: 'c3', kind: 'USER_REPORT', severity: 'HIGH', status: 'OPEN', agreementId: 'wa1', createdAt: ago(10) },
    { id: 'c4', kind: 'USER_REPORT', severity: 'HIGH', status: 'OPEN', agreementId: 'app-only', createdAt: ago(500) },
    { id: 'c5', kind: 'SUSPICIOUS_LINK', severity: 'HIGH', status: 'RESOLVED', agreementId: 'wa1', createdAt: ago(500) },
    { id: 'c6', kind: 'COURIER_LOST', severity: 'HIGH', status: 'IN_PROGRESS', assigneeId: 'staff', agreementId: 'wa1', createdAt: ago(200) },
  ], new Set(['wa1']), now);
  assert.deepEqual(rows.map(r => r.id), ['c6', 'WHATSAPP-PROBLEM-wa2', 'c3', 'c1']);
  assert.deepEqual(rows.map(r => r.late), [false, true, false, false]);
  assert.deepEqual(rows.map(r => r.owner), ['Deliveries', 'Disputes', 'Disputes', 'Finance']);
  assert.equal(rows[1].ageMinutes, 90);
  assert.equal(ownerOf('ANYTHING_NEW'), 'Support');
});

test('money decisions follow the deal: a dispute is decided as a dispute; otherwise refund, or release only a held deal', () => {
  const funded = { id: 'a', status: 'FUNDED' };
  assert.deepEqual(decisionsFor(funded, null).map(d => d.action), ['refund.issue']);
  assert.deepEqual(decisionsFor({ ...funded, autoReleaseBlocked: true }, null).map(d => `${d.decision}:${d.action}`), ['REFUND_BUYER:refund.issue', 'RELEASE_TO_SELLER:release.unblock']);
  assert.deepEqual(decisionsFor({ ...funded, autoReleaseBlocked: true, cancelRequestStatus: 'REVIEW' }, null).map(d => d.decision), ['REFUND_BUYER']);
  assert.deepEqual(decisionsFor({ id: 'a', status: 'RELEASED' }, null), []);
  const disputed = { id: 'a', status: 'DISPUTED', activeDisputeId: 'd' };
  assert.deepEqual(decisionsFor(disputed, { id: 'd', status: 'OPEN' }).map(d => d.decision), ['REFUND_BUYER', 'RELEASE_TO_SELLER', 'SPLIT']);
  assert.deepEqual(decisionsFor(disputed, null), []);
  assert.throws(() => innerDecision({ decision: 'SPLIT', disputeId: 'd', splitPercentToSeller: 95 }, disputed, { id: 'd', status: 'OPEN' }), /10% to 90%/);
  assert.throws(() => innerDecision({ decision: 'SPLIT', disputeId: 'old', splitPercentToSeller: 50 }, disputed, { id: 'd', status: 'OPEN' }), /^Error: CHANGED/);
  assert.throws(() => innerDecision({ decision: 'RELEASE_TO_SELLER' }, funded, null), /NOT_AVAILABLE/);
  assert.deepEqual(innerDecision({ decision: 'SPLIT', disputeId: 'd', splitPercentToSeller: 60 }, disputed, { id: 'd', status: 'OPEN' }).payload,
    { disputeId: 'd', decision: 'SPLIT', splitPercentToSeller: 60, publicNote: 'Cleer reviewed this order and made a decision. Open the deal to see it.' });
});

test('the case timeline is words in order, without delivery rows', () => {
  assert.deepEqual(timeline([
    { entityType: 'AGREEMENT', newStatus: 'FUNDED', createdAt: '2026-12-20T10:00:00Z' },
    { entityType: 'AGREEMENT', newStatus: 'AWAITING_RECIPIENT', createdAt: '2026-12-20T09:00:00Z' },
    { entityType: 'SHIPMENT', newStatus: 'IN_TRANSIT', createdAt: '2026-12-20T11:00:00Z' },
    { entityType: 'AGREEMENT', newStatus: 'DISPUTED', createdAt: '2026-12-20T12:00:00Z' },
  ]).map(t => t.step), ['Deal made', 'Paid and held by Cleer', 'Problem reported']);
});

test('a money decision on a WhatsApp case needs a second admin, then refunds and resolves the case', async () => {
  db.seed('Agreement', { id: 'deal', status: 'FUNDED', amount: 50_000, senderId: 'buyer', recipientId: 'seller' });
  db.seed('ExceptionCase', { id: 'WHATSAPP-PROBLEM-deal', kind: 'USER_REPORT', severity: 'HIGH', status: 'OPEN', agreementId: 'deal', summary: 'Problem' });
  const asked = await act('waCase.decide', 'FINANCE_OPS', { caseId: 'WHATSAPP-PROBLEM-deal', agreementId: 'deal', action: 'refund.issue', decision: 'REFUND_BUYER' });
  assert.equal(asked.ok, false);
  assert.ok(asked.pendingApprovalId, 'queued for a second admin');
  assert.equal(db.table('Agreement').get('deal')!.status, 'FUNDED', 'nothing moved yet');
  // Nobody approves their own decision, whatever their role.
  await assert.rejects(act('approval.decide', 'SUPER_ADMIN', { id: asked.pendingApprovalId, approve: true }), /SELF_APPROVAL/);
  await act('approval.decide', 'SUPER_ADMIN', { id: asked.pendingApprovalId, approve: true }, 'boss');
  const done = await act('approval.execute', 'FINANCE_OPS', { id: asked.pendingApprovalId });
  assert.equal(done.ok, true, done.message);
  assert.equal(db.table('Agreement').get('deal')!.status, 'CANCELLED');
  const c = db.table('ExceptionCase').get('WHATSAPP-PROBLEM-deal')!;
  assert.equal(c.status, 'RESOLVED');
  assert.match(c.resolution, /Full refund to buyer, approved by a second admin/);
  assert.ok(db.rows('AdminAuditLog').some(r => r.action === 'waCase.decide' && r.targetId === 'WHATSAPP-PROBLEM-deal'));
});

test('a WhatsApp case decision needs the inner action’s permission and a matching deal', async () => {
  db.seed('Agreement', { id: 'deal', status: 'FUNDED', amount: 50_000 });
  db.seed('ExceptionCase', { id: 'c', kind: 'USER_REPORT', severity: 'HIGH', status: 'OPEN', agreementId: 'deal', summary: 'Problem' });
  // A support agent can neither refund nor decide disputes.
  await assert.rejects(act('waCase.decide', 'SUPPORT_AGENT', { caseId: 'c', agreementId: 'deal', action: 'refund.issue', decision: 'REFUND_BUYER' }), /FORBIDDEN/);
  // Release is not possible on a deal that is not held: refused when carried out, nothing moves.
  const asked = await act('waCase.decide', 'SUPER_ADMIN', { caseId: 'c', agreementId: 'deal', action: 'release.unblock', decision: 'RELEASE_TO_SELLER' });
  await act('approval.decide', 'SUPER_ADMIN', { id: asked.pendingApprovalId, approve: true }, 'boss');
  await assert.rejects(act('approval.execute', 'SUPER_ADMIN', { id: asked.pendingApprovalId }), /NOT_AVAILABLE/);
  assert.equal(db.table('ExceptionCase').get('c')!.status, 'OPEN');
  assert.ok(DUAL_APPROVAL.has('waCase.decide'));
});

test('emergency switches: each is on until turned off, super admin only, audited, and read fresh after a change', async () => {
  assert.deepEqual(await opsSwitches(client, now), { AI_REPLIES: true, CAMPAIGNS: true, VOICE: true, NEW_PAYMENTS: true });
  await assert.rejects(act('opsSwitch.set', 'SUPERVISOR', { key: 'CAMPAIGNS', enabled: false }), /FORBIDDEN/);
  const off = await act('opsSwitch.set', 'SUPER_ADMIN', { key: 'CAMPAIGNS', enabled: false });
  assert.equal(off.ok, true);
  assert.deepEqual(await opsSwitches(client, now), { AI_REPLIES: true, CAMPAIGNS: false, VOICE: true, NEW_PAYMENTS: true });
  await assert.rejects(act('opsSwitch.set', 'SUPER_ADMIN', { key: 'CAMPAIGNS', enabled: false }), /NO_CHANGE/);
  await assert.rejects(act('opsSwitch.set', 'SUPER_ADMIN', { key: 'EVERYTHING', enabled: false }), /INVALID/);
  const audit = db.rows('AdminAuditLog').find(r => r.action === 'opsSwitch.set')!;
  assert.equal(audit.targetId, 'CAMPAIGNS');
  assert.deepEqual(JSON.parse(audit.after), { enabled: false });
  const rows = await opsSwitchRows(client);
  assert.deepEqual(rows.map(r => [r.key, r.enabled]), [['AI_REPLIES', true], ['CAMPAIGNS', false], ['VOICE', true], ['NEW_PAYMENTS', true]]);
  assert.equal(rows[1].updatedByName, 'Staff');
  assert.equal(canViewAdmin('SUPPORT_AGENT', 'opsSwitches'), false);
  assert.equal(canViewAdmin('SUPERVISOR', 'opsSwitches'), true);
});

test('a switch that cannot be read keeps the last value seen, so a failure never turns it back on', async () => {
  db.seed('OpsSwitch', { id: 'NEW_PAYMENTS', enabled: false });
  assert.equal((await opsSwitches(client, now)).NEW_PAYMENTS, false);
  const broken = { models: { OpsSwitch: { get: async () => ({ data: null, errors: [{ message: 'down' }] }) } } };
  assert.equal((await opsSwitches(broken, now + OPS_SWITCH_CACHE_MS + 1)).NEW_PAYMENTS, false);
});

test('oversight lists live boosts, price drops and busy promo codes, flagging what needs a look', () => {
  const stores = new Map([['s1', { id: 's1', name: 'Kicks' }]]);
  const listings = new Map([['l1', { id: 'l1', title: 'Sneakers', boostedUntil: ago(-600) }], ['l2', { id: 'l2', title: 'Bag', boostedUntil: null }]]);
  const boosts = boostRows([
    { id: 'b1', listingId: 'l1', storefrontId: 's1', ownerId: 'o', endsAt: ago(-600) },
    { id: 'b2', listingId: 'l2', storefrontId: 's1', ownerId: 'o', endsAt: ago(-60), pausedAt: ago(5) },
    { id: 'b3', listingId: 'l2', storefrontId: 's1', ownerId: 'o', endsAt: ago(60) },
  ], listings, stores, now);
  assert.deepEqual(boosts.map(b => [b.id, b.state]), [['b2', 'PAUSED'], ['b1', 'LIVE']]);
  const drops = dropRows([
    { id: 'l1', storefrontId: 's1', title: 'Sneakers', price: 10_000, priceDropAmount: 9_000, priceDropEndsAt: ago(-60), lastPriceDropAt: ago(60) },
    { id: 'l2', storefrontId: 's1', title: 'Bag', price: 20_000, priceDropAmount: 17_000, priceDropEndsAt: ago(-60), lastPriceDropAt: ago(60), lastPriceIncreaseAt: ago(60 * 24 * 3) },
    { id: 'l3', storefrontId: 's1', title: 'Old', price: 20_000, priceDropAmount: 17_000, priceDropEndsAt: ago(60) },
  ], stores, now);
  assert.deepEqual(drops.map(d => [d.listingId, d.percent, !!d.flag]), [['l2', 15, true], ['l1', 10, false]]);
  const promos = promoRows([
    { storefrontId: 's1', ownerId: 'o', code: 'SAVE20', percent: 20, uses: 30, createdAt: ago(60 * 24 * 2) },
    { storefrontId: 's2', ownerId: 'o', code: 'SLOW', percent: 10, uses: PROMO_BUSY_PER_DAY, createdAt: ago(60 * 24 * 5) },
    { storefrontId: 's3', ownerId: 'o', code: 'OLD', percent: 10, uses: 500, createdAt: ago(60 * 24), endsAt: ago(1) },
  ], stores, now);
  assert.deepEqual(promos.map(x => [x.code, x.usesPerDay, !!x.flag, x.live]), [['SAVE20', 15, true, true], ['SLOW', 2, false, true], ['OLD', 500, false, false]]);
});

test('pausing a boost stops Sponsored without refunding; resuming restores the original end, never over a new boost', async () => {
  const end = new Date(Date.now() + 3 * 86_400_000).toISOString();
  db.seed('Listing', { id: 'l1', title: 'Sneakers', ownerId: 'o', active: true, boostedUntil: end });
  db.seed('ListingBoost', { id: 'b1', listingId: 'l1', storefrontId: 's1', ownerId: 'o', amount: 500, endsAt: end });
  db.seed('User', { id: 'o', referralBalance: 0 });
  const paused = await act('boost.pause', 'RISK_ANALYST', { id: 'b1' });
  assert.equal(paused.ok, true);
  assert.equal(db.table('Listing').get('l1')!.boostedUntil, null);
  assert.ok(db.table('ListingBoost').get('b1')!.pausedAt);
  assert.equal(db.table('User').get('o')!.referralBalance, 0, 'no money moves');
  await assert.rejects(pauseBoost(client, 'b1', 'staff'), /ALREADY_PAUSED/);
  assert.ok(db.rows('Activity').some(a => a.userId === 'o'), 'the seller is told');
  await resumeBoost(client, 'b1');
  assert.equal(db.table('Listing').get('l1')!.boostedUntil, end);
  assert.equal(db.table('ListingBoost').get('b1')!.pausedAt, null);
  // Paused again, and meanwhile the seller bought a new boost: theirs stands.
  await pauseBoost(client, 'b1', 'staff');
  const newer = new Date(Date.now() + 7 * 86_400_000).toISOString();
  db.seed('Listing', { ...db.table('Listing').get('l1')!, boostedUntil: newer });
  await assert.rejects(resumeBoost(client, 'b1'), /ALREADY_BOOSTED/);
  assert.equal(db.table('Listing').get('l1')!.boostedUntil, newer);
  await assert.rejects(act('boost.pause', 'SUPPORT_AGENT', { id: 'b1' }), /FORBIDDEN/);
});

test('ending a price drop or a promo code stops the lower price for new orders only', async () => {
  const later = new Date(Date.now() + 86_400_000).toISOString();
  db.seed('Listing', { id: 'l1', title: 'Bag', ownerId: 'o', price: 20_000, priceDropAmount: 17_000, priceDropEndsAt: later });
  const ended = await act('priceDrop.end', 'SUPERVISOR', { listingId: 'l1', warn: true });
  assert.equal(ended.ok, true);
  assert.equal(db.table('Listing').get('l1')!.priceDropAmount, null);
  assert.equal(db.table('Listing').get('l1')!.price, 20_000);
  assert.ok(db.rows('Activity').some(a => /warning/.test(a.title ?? a.heading ?? JSON.stringify(a))));
  await assert.rejects(endPriceDrop(client, 'l1'), /NOT_LIVE/);
  // StorePromo is keyed by its shop.
  const promos = new Map<string, any>([['s1', { storefrontId: 's1', ownerId: 'o', code: 'SAVE20', percent: 20, uses: 3 }]]);
  const promoClient = { models: { StorePromo: {
    get: async ({ storefrontId }: any) => ({ data: promos.get(storefrontId) ?? null }),
    update: async (input: any) => { promos.set(input.storefrontId, { ...promos.get(input.storefrontId), ...input }); return { data: promos.get(input.storefrontId) }; },
  } } };
  await endPromo(promoClient, 's1', now);
  assert.equal(promos.get('s1').endsAt, new Date(now).toISOString());
  await assert.rejects(endPromo(promoClient, 's1', now + 1), /NOT_LIVE/);
  await assert.rejects(endPromo(promoClient, 'nope', now), /NOT_FOUND/);
});

const { handler: queryHandler } = await import('../functions/admin-query/handler');
const query = async (view: string, role: string, params: unknown = {}) => JSON.parse(await (queryHandler as any)({
  identity: { sub: 'staff', groups: [role], claims: { jti: 'session' } }, arguments: { view, params: JSON.stringify(params) },
}));

test('staff see the WhatsApp case with people masked and only the decisions their role and the deal allow', async () => {
  db.seed('User', { id: 'buyer', firstName: 'Tunde', lastName: 'Adeyemi', phoneNumber: '+2348031234534' });
  db.seed('Agreement', { id: 'deal', shortCode: 'CLR-1', status: 'FUNDED', amount: 50_000, senderId: 'buyer', autoReleaseBlocked: true, autoReleaseBlockReason: 'WHATSAPP_PROBLEM' });
  db.seed('ExceptionCase', { id: 'WHATSAPP-PROBLEM-deal', kind: 'USER_REPORT', severity: 'HIGH', status: 'OPEN', agreementId: 'deal', summary: 'Customer reported a problem', createdAt: new Date(Date.now() - 2 * 3_600_000).toISOString() });
  db.seed('ExceptionCase', { id: 'other', kind: 'USER_REPORT', severity: 'HIGH', status: 'OPEN', agreementId: 'app-deal', summary: 'App problem' });
  const queue = await query('whatsappExceptions', 'SUPPORT_AGENT');
  assert.deepEqual(queue.rows.map((r: any) => r.id), ['WHATSAPP-PROBLEM-deal']);
  assert.equal(queue.late, 1);
  const finance = await query('whatsappException', 'FINANCE_OPS', { id: 'WHATSAPP-PROBLEM-deal' });
  assert.equal(finance.buyer.name, 'Tunde A.');
  assert.doesNotMatch(JSON.stringify(finance), /2348031234534|Adeyemi/);
  assert.deepEqual(finance.decisions.map((d: any) => d.decision), ['REFUND_BUYER', 'RELEASE_TO_SELLER']);
  assert.equal(finance.aiSummary, null, 'no dispute, so no AI summary is offered');
  const agent = await query('whatsappException', 'SUPPORT_AGENT', { id: 'WHATSAPP-PROBLEM-deal' });
  assert.deepEqual(agent.decisions, [], 'a support agent sees the case but no money decisions');
  await assert.rejects(query('whatsappException', 'SUPER_ADMIN', { id: 'other' }), /NOT_FOUND/);
});

test('the team page carries the role and permission table the server enforces', async () => {
  const team = await query('team', 'SUPERVISOR');
  assert.deepEqual(team.roles.SUPPORT_AGENT, ['customers.read', 'account.access', 'support.reply', 'delivery.manage']);
  assert.ok(team.secondAdmin.includes('waCase.decide'));
});
