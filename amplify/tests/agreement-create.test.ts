import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/client-write/handler');
const create = (input: any, sub = 'buyer') => handler({ identity: { sub }, arguments: { action: 'createAgreement', input: JSON.stringify(input) } });
const base = { initiatorRole: 'SENDER', amount: 5000, currency: 'NGN', disbursementType: 'ONE_TIME', category: 'physical_goods', description: 'Phone', expectedReleaseDate: '2030-01-01', recipientAccountNumber: 'PENDING', recipientBankCode: 'PENDING' };
beforeEach(() => {
  db.tables.clear();
  for (const id of ['buyer', 'seller']) db.seed('User', { id, firstName: id });
  db.seed('User', { id: 'invitee', firstName: 'Ada', phoneNumber: '+2348030000000', isPhoneVerified: true });
  db.seed('PayoutDestination', { accountNumber: '0123456789', bankCode: '044', userId: 'seller', accountName: 'Seller' });
});

test('a buyer offer is created, configured and published in one call, with the caller as buyer', async () => {
  const out = JSON.parse(await create({ agreement: { ...base, senderId: 'someone-else', status: 'FUNDED', initiatorId: 'x', serviceKind: 'RIDER_DELIVERY' }, options: { feeBearer: 'SPLIT', invitedPhone: '+2348030000000' } }));
  const a = db.table('Agreement').get(out.id)!;
  assert.equal(a.status, 'AWAITING_RECIPIENT');
  assert.equal(a.senderId, 'buyer'); assert.equal(a.initiatorId, 'buyer');
  assert.deepEqual(a.participants, ['buyer']);
  assert.equal('recipientId' in a, false, 'null index keys are refused by DynamoDB');
  assert.equal(a.serviceKind ?? null, null);
  assert.equal(a.feeBearer, 'SPLIT'); assert.equal(a.invitedPhone, '+2348030000000'); assert.equal(a.linkLocked, true);
  assert.match(out.shortCode, /^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$/);
  assert.equal(db.rows('Activity').filter((r: any) => r.userId === 'invitee').length, 1);
});

test('milestones are saved before publishing and must add up to the amount', async () => {
  await assert.rejects(create({ agreement: { ...base, disbursementType: 'MILESTONES' }, milestones: [{ name: 'A', amount: 1000, expectedReleaseDate: '2030-01-01' }] }), /MILESTONES_MUST_EQUAL_AMOUNT/);
  await assert.rejects(create({ agreement: { ...base, disbursementType: 'MILESTONES' }, milestones: [{ name: 'A', amount: 5000 }] }), /INVALID_MILESTONES/);
  assert.equal(db.rows('Agreement').length, 0);
  const out = JSON.parse(await create({ agreement: { ...base, disbursementType: 'MILESTONES' }, milestones: [{ name: 'Design', amount: 2000, expectedReleaseDate: '2030-01-01' }, { name: 'Build', amount: 3000, expectedReleaseDate: '2030-02-01' }] }));
  const ms = db.rows('Milestone').filter((m: any) => m.agreementId === out.id);
  assert.equal(ms.length, 2); assert.ok(ms.every((m: any) => m.status === 'PENDING'));
  assert.equal(db.table('Agreement').get(out.id)!.status, 'AWAITING_RECIPIENT');
});

test('a seller request needs the seller’s own payout account and goes straight to awaiting payment', async () => {
  const req = { ...base, initiatorRole: 'RECIPIENT', recipientAccountNumber: '0123456789', recipientBankCode: '044' };
  await assert.rejects(create({ agreement: req }, 'buyer'), /PAYOUT_NOT_YOURS/);
  const out = JSON.parse(await create({ agreement: req }, 'seller'));
  const a = db.table('Agreement').get(out.id)!;
  assert.equal(a.status, 'AWAITING_FUNDING'); assert.equal(a.recipientId, 'seller'); assert.equal('senderId' in a, false);
});

test('the creator is the only person on a new deal: an id for the other side is never taken from the app', async () => {
  // A seller naming someone as the buyer would put the deal in their account and reveal their verified name.
  const req = { ...base, initiatorRole: 'RECIPIENT', recipientAccountNumber: '0123456789', recipientBankCode: '044', senderId: 'invitee', participants: ['seller', 'invitee'] };
  const out = JSON.parse(await create({ agreement: req }, 'seller'));
  const a = db.table('Agreement').get(out.id)!;
  assert.equal('senderId' in a, false); assert.deepEqual(a.participants, ['seller']);
  await assert.rejects(handler({ identity: { sub: 'seller' }, arguments: { action: 'agreementContext', input: JSON.stringify({ ids: [out.id] }) } }).then(r => {
    if (JSON.parse(r as string)[out.id].senderName) throw new Error('NAME_LEAKED');
    throw new Error('NO_NAME');
  }), /NO_NAME/);
  // The same for a buyer naming a seller.
  const offer = JSON.parse(await create({ agreement: { ...base, recipientId: 'seller' } }, 'buyer'));
  const b = db.table('Agreement').get(offer.id)!;
  assert.equal('recipientId' in b, false); assert.deepEqual(b.participants, ['buyer']);
});

test('the app can’t create a deal directly, only through this checked action', async () => {
  const guard = readFileSync(new URL('../data/write-guard/static.ts', import.meta.url), 'utf8');
  assert.match(guard, /fieldName === 'createAgreement'\) util\.error\('USE_CREATE_AGREEMENT_ACTION'/);
});

test('a deal below the smallest amount is refused', async () => {
  await assert.rejects(create({ agreement: { ...base, amount: 1_000 } }), /at least ₦1,500|AMOUNT_BELOW_MINIMUM/);
  assert.equal(db.rows('Agreement').length, 0);
  JSON.parse(await create({ agreement: { ...base, amount: 1_500 } }));
});

test('bad input is refused before anything is written', async () => {
  for (const bad of [{ amount: 0 }, { amount: 'x' }, { currency: 'USD' }, { description: '' }, { initiatorRole: 'ADMIN' }, { recipientAccountNumber: null }]) {
    await assert.rejects(create({ agreement: { ...base, ...bad } }));
  }
  assert.equal(db.rows('Agreement').length, 0);
});

test('a pay-to-bank deal stores the bank’s own name for the account and refuses a name looked up for another account', async (t) => {
  const realFetch = globalThis.fetch;
  t.after(() => { globalThis.fetch = realFetch; });
  const flw = installFlutterwave({ accountName: 'ADA OBI' });
  const bankDeal = { ...base, recipientAccountNumber: '0987654321', recipientBankCode: '058', payoutLocked: true };
  await assert.rejects(create({ agreement: { ...bankDeal, expectedRecipientName: 'Chidi Okafor' } }), /ACCOUNT_NAME_CHANGED/);
  assert.equal(db.rows('Agreement').length, 0);
  const out = JSON.parse(await create({ agreement: { ...bankDeal, expectedRecipientName: ' ada  obi ' } }));
  assert.equal(db.table('Agreement').get(out.id)!.expectedRecipientName, 'ADA OBI');
  globalThis.fetch = (async () => new Response('{}', { status: 500 })) as typeof fetch;
  await assert.rejects(create({ agreement: { ...bankDeal, expectedRecipientName: 'Ada Obi' } }), /ACCOUNT_LOOKUP_FAILED/);
  assert.equal(db.rows('Agreement').length, 1);
  void flw;
});

test('a create sent again with the same request id returns the first agreement and invites nobody twice', async () => {
  const requestId = '7b1e6c1e-3a52-4d0e-9a57-0c1d2e3f4a5b';
  const input = { agreement: base, options: { invitedPhone: '+2348030000000' }, requestId };
  const first = JSON.parse(await create(input));
  assert.equal(first.id, requestId);
  const again = JSON.parse(await create(input));
  assert.deepEqual(again, first);
  assert.equal(db.rows('Agreement').length, 1);
  assert.equal(db.rows('Activity').filter((r: any) => r.userId === 'invitee').length, 1);
  await assert.rejects(create(input, 'seller'), /CREATE_FAILED/);
  assert.equal(db.rows('Agreement').length, 1);
  await create({ agreement: base });
  assert.equal(db.rows('Agreement').length, 2, 'a create without a request id is unchanged');
});

test('a repeat that arrives while the first create is still running is refused, and a stale draft is replaced', async () => {
  const requestId = '7b1e6c1e-3a52-4d0e-9a57-0c1d2e3f4a5c';
  db.seed('Agreement', { id: requestId, initiatorId: 'buyer', status: 'DRAFT', createdAt: new Date().toISOString() });
  await assert.rejects(create({ agreement: base, requestId }), /CREATE_IN_PROGRESS/);
  assert.equal(db.table('Agreement').get(requestId)!.status, 'DRAFT');
  db.seed('Agreement', { id: requestId, initiatorId: 'buyer', status: 'DRAFT', createdAt: new Date(Date.now() - 5 * 60 * 1000).toISOString() });
  const fake = (globalThis as any).__fakeClient;
  const graphql = fake.graphql;
  fake.graphql = async (request: any) => {
    if (!/deleteAgreement\(/.test(request.query)) return graphql(request);
    const row = db.table('Agreement').get(request.variables.input.id);
    if (row?.status === request.variables.condition.status.eq) db.table('Agreement').delete(row!.id);
    return { data: {} };
  };
  const out = JSON.parse(await create({ agreement: base, requestId }).finally(() => { fake.graphql = graphql; }));
  assert.equal(out.id, requestId);
  assert.equal(db.table('Agreement').get(requestId)!.status, 'AWAITING_RECIPIENT');
});

test('a retried create never keeps stages left behind by the abandoned attempt, wherever they sit in the table', async (t) => {
  const requestId = '7b1e6c1e-3a52-4d0e-9a57-0c1d2e3f4a5d';
  const fake = (globalThis as any).__fakeClient;
  const { graphql, models } = fake;
  t.after(() => { fake.graphql = graphql; fake.models = models; });
  fake.graphql = async (request: any) => {
    if (!/deleteAgreement\(/.test(request.query)) return graphql(request);
    const row = db.table('Agreement').get(request.variables.input.id);
    if (row?.status === request.variables.condition.status.eq) db.table('Agreement').delete(row!.id);
    return { data: {} };
  };
  // The list answers one row per page, as a scan of a large table answers a few matches per page.
  let undeletable: string | undefined, scanSeesNothing = false, refusedStage: string | undefined;
  fake.models = new Proxy({}, { get: (_t, name: string) => name !== 'Milestone' ? models[name] : new Proxy(models.Milestone, { get: (m: any, prop: string) => {
    if (prop === 'list') return async (args: any) => {
      const all = scanSeesNothing ? [] : (await m.list(args)).data, at = Number(args.nextToken ?? 0);
      return { data: all.slice(at, at + 1), nextToken: at + 1 < all.length ? String(at + 1) : null };
    };
    if (prop === 'create') return async (input: any) => input.name === refusedStage ? { data: null, errors: [{ errorType: 'Throttled' }] } : m.create(input);
    if (prop === 'delete') return async (input: any) => input.id === undeletable ? { data: null, errors: [{ errorType: 'Throttled' }] } : m.delete(input);
    return m[prop];
  } }) });
  const abandon = () => {
    db.seed('Agreement', { id: requestId, initiatorId: 'buyer', status: 'DRAFT', createdAt: new Date(Date.now() - 5 * 60 * 1000).toISOString() });
    for (const n of [1, 2, 3]) db.seed('Milestone', { id: `left-${n}`, agreementId: requestId, name: `Old ${n}`, amount: 1000, status: 'PENDING' });
  };
  const staged = { agreement: { ...base, disbursementType: 'MILESTONES' }, requestId, milestones: [{ name: 'Design', amount: 2000, expectedReleaseDate: '2030-01-01' }, { name: 'Build', amount: 3000, expectedReleaseDate: '2030-02-01' }] };
  const stages = () => db.rows('Milestone').filter((m: any) => m.agreementId === requestId);

  abandon();
  undeletable = 'left-3';
  await assert.rejects(create(staged), /CREATE_FAILED/, 'not created again while an old stage is still stored');
  assert.equal(db.table('Agreement').get(requestId)!.status, 'DRAFT');
  assert.deepEqual(stages().map((m: any) => m.id), ['left-3']);

  undeletable = undefined;
  const out = JSON.parse(await create(staged));
  assert.equal(out.id, requestId);
  assert.deepEqual(stages().map((m: any) => m.name).sort(), ['Build', 'Design']);
  assert.equal(stages().reduce((sum: number, m: any) => sum + m.amount, 0), 5000);

  // A create refused part-way removes the stages it wrote by their ids, even when a scan does not show them yet.
  db.table('Agreement').clear(); db.table('Milestone').clear();
  scanSeesNothing = true; refusedStage = 'Build';
  await assert.rejects(create(staged), /CREATE_FAILED/);
  assert.equal(db.table('Agreement').has(requestId), false);
  assert.equal(stages().length, 0, 'no stage outlives its discarded draft');
});

test('a request id only returns an agreement that is new and still waiting', async () => {
  const requestId = '7b1e6c1e-3a52-4d0e-9a57-0c1d2e3f4a5e';
  const first = JSON.parse(await create({ agreement: base, requestId }));
  const row = db.table('Agreement').get(requestId)!;
  db.seed('Agreement', { ...row, status: 'IN_PROGRESS' });
  await assert.rejects(create({ agreement: base, requestId }), /ALREADY_CREATED\|This agreement has already been created/);
  db.seed('Agreement', { ...row, createdAt: new Date(Date.now() - 60 * 60 * 1000).toISOString() });
  await assert.rejects(create({ agreement: base, requestId }), /ALREADY_CREATED/);
  db.seed('Agreement', row);
  assert.deepEqual(JSON.parse(await create({ agreement: base, requestId })), first);
  assert.equal(db.rows('Agreement').length, 1);
});

test('a lock number is normalised, and one that cannot be read is refused instead of leaving the link open', async () => {
  for (const typed of ['+234 803 000 0000', '+234-803-000-0000', '+23408030000000']) {
    const out = JSON.parse(await create({ agreement: base, options: { invitedPhone: typed } }));
    const a = db.table('Agreement').get(out.id)!;
    assert.equal(a.invitedPhone, '+2348030000000', typed); assert.equal(a.linkLocked, true);
  }
  const before = db.rows('Agreement').length;
  for (const bad of ['+2342348030000000', '0803', '+234803000000', '+2341030000000', 12345]) {
    await assert.rejects(create({ agreement: base, options: { invitedPhone: bad } }), /INVALID_INVITED_PHONE/, String(bad));
  }
  assert.equal(db.rows('Agreement').length, before);
  const open = JSON.parse(await create({ agreement: base, options: { invitedPhone: '' } }));
  assert.equal(db.table('Agreement').get(open.id)!.linkLocked ?? false, false);
  const abroad = JSON.parse(await create({ agreement: base, options: { invitedPhone: '+12025550199' } }));
  assert.equal(db.table('Agreement').get(abroad.id)!.invitedPhone, '+12025550199');
});

test('a delivery date that has already ended in Lagos is refused; today in Lagos is fine', async () => {
  const lagosToday = new Date(Date.now() + 3_600_000).toISOString().slice(0, 10);
  const yesterday = new Date(Date.now() + 3_600_000 - 86_400_000).toISOString().slice(0, 10);
  await assert.rejects(create({ agreement: { ...base, expectedReleaseDate: yesterday } }), /DATE_IN_PAST/);
  await assert.rejects(create({ agreement: { ...base, disbursementType: 'MILESTONES' }, milestones: [{ name: 'A', amount: 5000, expectedReleaseDate: yesterday }] }), /DATE_IN_PAST/);
  assert.equal(db.rows('Agreement').length, 0);
  const out = JSON.parse(await create({ agreement: { ...base, expectedReleaseDate: lagosToday } }));
  assert.equal(db.table('Agreement').get(out.id)!.expectedReleaseDate, lagosToday);
});

test('a seller’s payment request expires if it is never paid', async () => {
  const out = JSON.parse(await create({ agreement: { ...base, initiatorRole: 'RECIPIENT', recipientAccountNumber: '0123456789', recipientBankCode: '044' } }, 'seller'));
  const a = db.table('Agreement').get(out.id)!;
  assert.equal(a.status, 'AWAITING_FUNDING');
  const hours = (Date.parse(a.payBy) - Date.now()) / 3_600_000;
  assert.ok(hours > 71 && hours <= 72, `payBy about 72h away, got ${hours}`);
});
