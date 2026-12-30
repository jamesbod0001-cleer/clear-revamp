import test, { beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';

// Joining a deal by its link (join-agreement) does several things after the deal is claimed: the part over the
// seller's limit is recorded, courier details are settled (and the buyer told), the payout account is linked and the
// acceptance is logged. A join that stops part-way is finished by the next try, and nobody is told anything twice.
// Joining as the seller names who is paid, so a locked account can't, as with acceptBuyerInvitation.
const db = new FakeDb();
const base: any = db.client();
/** The next N calls of model.method fail: 'errors' answers with an error, 'throw' throws. */
const failures = new Map<string, { left: number; how: 'errors' | 'throw' }>();
const failNext = (model: string, method: string, how: 'errors' | 'throw' = 'errors', times = 1) => failures.set(`${model}.${method}`, { left: times, how });
const client = { ...base, models: new Proxy(base.models, { get: (t, model: string) => new Proxy(t[model], { get: (m, method: string) => {
  const f = failures.get(`${model}.${method}`);
  if (!f || typeof m[method] !== 'function') return m[method];
  return async (...args: any[]) => {
    if (f.left <= 0) return m[method](...args);
    f.left--;
    if (f.how === 'throw') throw new Error(`${model}.${method} unavailable`);
    return { data: null, errors: [{ errorType: 'Unavailable', message: 'temporary' }] };
  };
} }) }) };
(globalThis as any).__fakeClient = client;
const { handler: join } = await import('../functions/join-agreement/handler');
const { lockServices } = await import('../functions/shared/takeover-lock');
const { dayRowId, lagosDay, overLimitRowId } = await import('../functions/shared/limits');

const code = 'JOIN-RTRY-TEST';
const call = async (sub: string, options?: unknown): Promise<any> =>
  join({ arguments: { shortCode: code, ...(options === undefined ? {} : { options: JSON.stringify(options) }) }, identity: { sub } } as any, {} as any, () => {});
const pickup = { name: 'Ada Stores', address: '12 Allen Avenue, Ikeja', state: 'Lagos', phone: '+2348012345678' };
const activities = (userId: string, heading: string) => db.rows('Activity').filter(a => a.userId === userId && a.heading === heading);
const accepted = () => db.rows('LinkEvent').filter(e => e.type === 'ACCEPTED');
let locked: string[] = [];
lockServices.store = { send: async (c: any) => (locked.includes(String(c.input?.Key?.id).replace('LOCK#', '')) ? { Item: { id: c.input.Key.id, lockedAt: Date.now() } } : {}) } as any;

/** A buyer's offer, open for a seller to join. */
const buyerDeal = (extra: Record<string, unknown> = {}) => db.seed('Agreement', { id: 'a', shortCode: code, initiatorId: 'buyer', senderId: 'buyer', initiatorRole: 'SENDER',
  status: 'AWAITING_RECIPIENT', amount: 30000, currency: 'NGN', category: 'physical_goods', description: 'Phone', disbursementType: 'ONE_TIME', participants: ['buyer'], ...extra });

beforeEach(() => {
  db.tables.clear(); failures.clear(); locked = [];
  process.env.ACCOUNT_SECURITY_TABLE = 'security';
  process.env.TAKEOVER_LOCK_ENABLED = 'true';
  db.seed('User', { id: 'buyer', firstName: 'Buyer', lastName: 'Bello', kycTier: 'PHONE', lifetimeVolume: 0, accountStatus: 'ACTIVE' });
  db.seed('User', { id: 'seller', firstName: 'Seller', lastName: 'Okafor', kycTier: 'PHONE', lifetimeVolume: 0, accountStatus: 'ACTIVE' });
});
afterEach(() => { delete process.env.ACCOUNT_SECURITY_TABLE; delete process.env.TAKEOVER_LOCK_ENABLED; });

test('accept anyway: a join that stopped before the part over was recorded records it on the next try', async () => {
  // ₦40,000 of the seller's ₦50,000 used today: ₦20,001 of this ₦30,000 deal is over.
  db.seed('VolumeLedger', { id: dayRowId('seller', lagosDay()), userId: 'seller', agreementId: `DAY#${lagosDay()}`, amount: 40000, status: 'COUNTED' });
  buyerDeal();
  failNext('VolumeLedger', 'create');
  await assert.rejects(call('seller', { acceptOverLimit: true }), /TRY_AGAIN/);
  assert.ok(db.table('Agreement').get('a')!.participants.includes('seller'), 'the deal itself was claimed');
  assert.equal(await call('seller', { acceptOverLimit: true }), 'a');
  const carry = db.table('VolumeLedger').get(overLimitRowId('a', 'seller'));
  assert.deepEqual([carry?.amount, carry?.status], [20001, 'RESERVED']);
  assert.equal(accepted().length, 1);
  // Opening the link again later, without asking to accept anyway, is not a new limit check.
  assert.equal(await call('seller'), 'a');
  assert.equal(db.rows('VolumeLedger').filter(r => String(r.id).startsWith('OVERLIMIT#')).length, 1);
});

test('a courier price from another seller comes off on the next try, and the buyer is told once', async () => {
  buyerDeal({ amount: 12000, deliveryFee: 2000, deliveryFeeState: 'QUOTED', deliveryQuote: JSON.stringify({ sellerId: 'someone-else', price: 2000 }),
    deliveryPickup: JSON.stringify(pickup), deliveryChoice: 'COURIER' });
  failNext('Agreement', 'update');
  await call('seller').catch(() => null);
  assert.equal(await call('seller'), 'a');
  const a = db.table('Agreement').get('a')!;
  assert.deepEqual([a.amount, a.deliveryFee, a.deliveryFeeState, a.deliveryQuote, a.deliveryPickup], [10000, null, null, null, null]);
  assert.equal(activities('buyer', 'Choose delivery again').length, 1);
  assert.equal(accepted().length, 1);
});

test('a join that failed after the seller offered courier finishes on the next try, with one note to the buyer', async () => {
  buyerDeal({ amount: 10000 });
  const options = { courier: { pickup, weightKg: 2 } };
  failNext('LinkEvent', 'create', 'throw');
  await assert.rejects(call('seller', options));
  assert.equal(await call('seller', options), 'a');
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.deliveryParcelConfirmed, true);
  assert.equal(JSON.parse(a.deliveryParcel).weightKg, 2);
  assert.equal(activities('buyer', 'Courier delivery available').length, 1);
  assert.equal(accepted().length, 1);
  // A finished join opened again changes nothing and tells nobody.
  assert.equal(await call('seller', options), 'a');
  assert.equal(activities('buyer', 'Courier delivery available').length, 1);
  assert.equal(accepted().length, 1);
});

test('a locked account cannot join a buyer’s deal as the seller, nor finish a join it started', async () => {
  buyerDeal({ amount: 10000 });
  locked = ['seller'];
  const before = structuredClone(db.table('Agreement').get('a'));
  await assert.rejects(call('seller'), /ACCOUNT_LOCKED/);
  assert.deepEqual(db.table('Agreement').get('a'), before);
  db.seed('Agreement', { ...before, participants: ['buyer', 'seller'], recipientId: 'seller' });
  await assert.rejects(call('seller'), /ACCOUNT_LOCKED/);
  locked = [];
  assert.equal(await call('seller'), 'a');
});

test('where the lock is switched off, a stored lock does not stop the join', async () => {
  process.env.TAKEOVER_LOCK_ENABLED = 'false';
  buyerDeal({ amount: 10000 });
  locked = ['seller'];
  assert.equal(await call('seller'), 'a');
});

test('a buyer joining a seller’s request to pay it is not stopped by a lock (nothing is paid out to them)', async () => {
  db.seed('Agreement', { id: 'a', shortCode: code, initiatorId: 'seller', recipientId: 'seller', initiatorRole: 'RECIPIENT', status: 'AWAITING_FUNDING', amount: 10000,
    currency: 'NGN', category: 'physical_goods', description: 'Phone', disbursementType: 'ONE_TIME', participants: ['seller'], recipientAccountNumber: '0123456789', recipientBankCode: '058' });
  locked = ['buyer'];
  assert.equal(await call('buyer'), 'a');
  assert.deepEqual(db.table('Agreement').get('a')!.participants, ['seller', 'buyer']);
});

test('someone either side has blocked cannot join', async () => {
  buyerDeal({ amount: 10000 });
  db.seed('UserBlock', { id: 'buyer_seller', blockerId: 'buyer', blockedId: 'seller' });
  await assert.rejects(call('seller'), /BLOCKED/);
  assert.deepEqual(db.table('Agreement').get('a')!.participants, ['buyer']);
});

test('the join function is given the lock switch and may read the lock', async () => {
  const { readFileSync } = await import('node:fs');
  const backend = readFileSync(new URL('../backend.ts', import.meta.url), 'utf8');
  const resource = readFileSync(new URL('../functions/join-agreement/resource.ts', import.meta.url), 'utf8');
  assert.ok(backend.includes('otpLimits.grantReadData(backend.joinAgreement.resources.lambda);'));
  assert.ok(backend.includes("(backend.joinAgreement.resources.lambda as LambdaFn).addEnvironment('ACCOUNT_SECURITY_TABLE', otpLimits.tableName);"));
  assert.match(resource, /TAKEOVER_LOCK_ENABLED: process\.env\.TAKEOVER_LOCK_ENABLED \?\? 'false'/);
});
