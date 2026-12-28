import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { FakeDb } from '../test-support/fake-backend';
import { hashPin } from '../functions/shared/pin';
import {
  KINDS, kindOf, usesHandoverCode, proofOf, canMove, refusalFor, allowedActions, courierName,
  SHIPMENT_ACTIONS, START_ACTIONS, ALL_ACTIONS, ACTIVE_STATUSES, type Kind, type Role,
} from '../functions/shared/delivery-rules';
import { STAFF_DELIVERY_ACTIONS } from '../functions/shared/store-staff';

const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/delivery-action/handler');
const call = async (action: string, payload: any = {}, sub = 'buyer') =>
  JSON.parse(await handler({ identity: { sub }, arguments: { agreementId: 'a', action, payload: JSON.stringify(payload) } } as any, {} as any, () => {}) as string);

/** A stored delivery of each kind, as the handler would have written it. */
const SAMPLE: Record<Exclude<Kind, 'UNKNOWN'>, any> = {
  MEETUP: { method: 'MEETUP' },
  RIDER: { method: 'RIDER', riderPhone: '+2348035551234', riderRef: 'ABC123' },
  COURIER_BOOKED: { method: 'COURIER', provider: 'fez', providerRef: 'FZ1', quotedPrice: 2000 },
  COURIER_PRACTICE: { method: 'COURIER', provider: 'mock', providerRef: 'MOCK1', quotedPrice: 2000 },
  OWN_WAYBILL: { method: 'COURIER', provider: 'GIG', waybillNumber: 'W1', externalTracking: true, destinationCountry: 'NG' },
  BUS: { method: 'BUS', busCompany: 'GUO', waybillNumber: 'B1' },
};
const STATUSES = ['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CONFIRMED', 'ISSUE', 'FAILED', 'CANCELLED', 'RETURNING', 'RETURNED'];
const ORDER = ['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CONFIRMED'];
const ROLES: Role[] = ['SELLER', 'BUYER', 'STAFF'];
const deal = (over: any = {}) => ({ id: 'a', senderId: 'buyer', recipientId: 'seller', status: 'IN_PROGRESS', activeShipmentId: 's', ...over });
const actorFor = (r: Role) => r === 'BUYER' ? 'buyer' : 'seller';
const allActions = [...new Set([...Object.keys(SHIPMENT_ACTIONS), ...Object.keys(START_ACTIONS)])].filter(a => a !== 'get');

test('the kind of a delivery is decided by positive facts, never by what it is not', () => {
  for (const [kind, s] of Object.entries(SAMPLE)) assert.equal(kindOf(s), kind, kind);
  // A seller typing a Cleer courier's name on their own waybill is still their own booking.
  assert.equal(kindOf({ method: 'COURIER', provider: 'fez', waybillNumber: 'X', externalTracking: true }), 'OWN_WAYBILL');
  // Anything that does not match exactly can be viewed and reported on, nothing more.
  for (const odd of [null, {}, { method: 'DRONE' }, { method: 'COURIER' }, { method: 'COURIER', provider: 'gig', providerRef: 'G1' },
    { method: 'COURIER', provider: 'fez', providerRef: 'F1', waybillNumber: 'X' }, { method: 'COURIER', provider: 'fez', providerRef: 'F1', externalTracking: true }]) {
    assert.equal(kindOf(odd), 'UNKNOWN', JSON.stringify(odd));
  }
  // The stamped kind wins over later changes to settings or names.
  assert.equal(kindOf({ ...SAMPLE.COURIER_BOOKED, kind: 'COURIER_BOOKED', provider: 'renamed' }), 'COURIER_BOOKED');
});

test('a delivery code exists only where a person takes it at the handover', () => {
  assert.deepEqual(KINDS.filter(usesHandoverCode).sort(), ['MEETUP', 'RIDER']);
  assert.equal(proofOf('COURIER_PRACTICE'), 'BUYER_ONLY', 'nobody at the door to take a code; the seller must not type it');
  assert.equal(proofOf('COURIER_BOOKED'), 'COURIER_RECORD');
  assert.equal(proofOf('UNKNOWN'), 'BUYER_ONLY');
});

test('every action delivery-action runs has rules, so a new action cannot slip in unchecked', () => {
  const src = readFileSync(new URL('../functions/delivery-action/handler.ts', import.meta.url), 'utf8');
  const table = src.slice(src.indexOf('const ACTIONS'), src.indexOf('\n};', src.indexOf('const ACTIONS')));
  const inTable = [...table.matchAll(/^ {2}async (\w+)\(c\)/gm)].map(m => m[1]);
  const early = [...src.matchAll(/if \(action === '(\w+)'\) return/g)].map(m => m[1]);
  assert.ok(inTable.length > 15, 'found the action table');
  for (const name of [...inTable, ...early]) assert.ok(ALL_ACTIONS.has(name), `${name} has no row in delivery-rules`);
  for (const name of STAFF_DELIVERY_ACTIONS) assert.ok(ALL_ACTIONS.has(name), `staff action ${name} has no row`);
});

test('statuses only move forward, and nothing moves out of a finished or unknown delivery', () => {
  for (const kind of KINDS) for (const from of STATUSES) for (const to of STATUSES) {
    if (!canMove(kind, from, to)) continue;
    assert.ok(!['CONFIRMED', 'FAILED', 'CANCELLED'].includes(from), `${kind}: ${from} -> ${to}`);
    if (ORDER.includes(from) && ORDER.includes(to)) assert.ok(ORDER.indexOf(to) > ORDER.indexOf(from), `${kind} moves back: ${from} -> ${to}`);
    assert.notEqual(kind, 'UNKNOWN', `${from} -> ${to}`);
  }
  // A courier's failed or returned report after a "delivered" scan still counts until release.
  assert.ok(canMove('COURIER_BOOKED', 'DELIVERED', 'FAILED'));
  assert.ok(!canMove('COURIER_BOOKED', 'DELIVERED', 'PICKED_UP'));
  assert.ok(!canMove('BUS', 'DELIVERED', 'AT_PARK'));
});

test('matrix: every action, kind, stage and role follows the same rules', () => {
  for (const kind of Object.keys(SAMPLE) as Kind[]) for (const status of STATUSES) for (const role of ROLES) for (const agreementStatus of ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED', 'RELEASED']) {
    const shipment = { id: 's', ...SAMPLE[kind as Exclude<Kind, 'UNKNOWN'>], status };
    const a = deal({ status: agreementStatus });
    const input = { role, actor: actorFor(role), agreement: a, shipment, staffActions: STAFF_DELIVERY_ACTIONS };
    const allowed = new Set(allowedActions(input));
    const where = `${kind}/${status}/${role}/${agreementStatus}`;
    // The list the app draws from is exactly what the gate accepts.
    for (const action of allActions) assert.equal(allowed.has(action), refusalFor({ ...input, action }) === null, `${where} ${action}`);
    // No delivery code where nobody can take one.
    if (!usesHandoverCode(kind)) for (const action of ['confirmCode', 'resendCode']) assert.ok(!allowed.has(action), `${where} ${action}`);
    // Staff only ever get their own list.
    if (role === 'STAFF') for (const action of allowed) assert.ok(STAFF_DELIVERY_ACTIONS.has(action), `${where} staff ${action}`);
    // A dispute stops everything but looking and reporting; a finished deal stops everything.
    if (agreementStatus === 'DISPUTED') for (const action of allowed) assert.ok(['reportIssue'].includes(action), `${where} ${action}`);
    if (agreementStatus === 'RELEASED') assert.equal(allowed.size, 0, where);
    // Nothing on a delivery that is over.
    if (['CONFIRMED', 'FAILED', 'CANCELLED', 'RETURNED'].includes(status)) {
      for (const action of allowed) assert.ok(START_ACTIONS[action], `${where} ${action} on a closed delivery`);
    } else {
      // With an open delivery no second one can start (bar a buyer changing their own meetup, or a rider-fee retry).
      for (const action of allowed) if (START_ACTIONS[action]?.startsDelivery) {
        assert.ok((action === 'setMeetup' && kind === 'MEETUP') || (action === 'assignRider' && kind === 'RIDER' && status === 'CREATED'), `${where} ${action}`);
      }
    }
    // Cancel only before the parcel leaves.
    if (allowed.has('cancel')) assert.ok(['CREATED', 'BOOKED'].includes(status) || (kind === 'BUS' && status === 'IN_TRANSIT'), `${where} cancel`);
    // Pickup is only typed for riders; couriers record their own.
    if (allowed.has('markPickedUp')) assert.equal(kind, 'RIDER', where);
    if (allowed.has('busArrived')) assert.equal(kind, 'BUS', where);
    for (const m of ['meetupCheckin', 'meetupLate', 'meetupChecklist']) if (allowed.has(m)) assert.equal(kind, 'MEETUP', `${where} ${m}`);
    if (allowed.has('callRider')) assert.equal(kind, 'RIDER', where);
  }
});

test('an unknown delivery can only be looked at and reported on', () => {
  for (const status of ACTIVE_STATUSES) for (const role of ['SELLER', 'BUYER'] as Role[]) {
    // Looking up courier prices starts nothing, so it stays available to the seller.
    const allowed = allowedActions({ role, actor: actorFor(role), agreement: deal(), shipment: { id: 's', method: 'DRONE', status } })
      .filter(a => !(START_ACTIONS[a] && !START_ACTIONS[a].startsDelivery));
    assert.deepEqual(allowed, ['reportIssue'], `${status} ${role}`);
  }
});

test('people rules: who ordered a rider cancels and shares it, and only the seller cancels a courier', () => {
  const rider = { id: 's', ...SAMPLE.RIDER, status: 'BOOKED', riderFeeAgreementId: 'fee', orderedById: 'buyer' };
  assert.equal(refusalFor({ action: 'cancel', role: 'SELLER', actor: 'seller', agreement: deal(), shipment: rider })?.code, 'FORBIDDEN');
  assert.equal(refusalFor({ action: 'cancel', role: 'BUYER', actor: 'buyer', agreement: deal(), shipment: rider }), null);
  assert.equal(refusalFor({ action: 'shareRiderLink', role: 'SELLER', actor: 'seller', agreement: deal(), shipment: rider })?.code, 'FORBIDDEN');
  const courier = { id: 's', ...SAMPLE.COURIER_BOOKED, status: 'BOOKED' };
  assert.equal(refusalFor({ action: 'cancel', role: 'BUYER', actor: 'buyer', agreement: deal(), shipment: courier })?.code, 'FORBIDDEN');
  assert.equal(refusalFor({ action: 'cancel', role: 'SELLER', actor: 'seller', agreement: deal(), shipment: { ...courier, status: 'IN_TRANSIT' } })?.code, 'MUST_DISPUTE');
});

test('people see courier names, never internal ids', () => {
  assert.equal(courierName(SAMPLE.COURIER_BOOKED), 'Fez Delivery');
  assert.equal(courierName(SAMPLE.COURIER_PRACTICE), 'Practice courier');
  assert.equal(courierName(SAMPLE.OWN_WAYBILL), 'GIG');
  assert.equal(courierName(SAMPLE.RIDER), null);
});

// ---- Through the real handler: the bugs the review found stay fixed. ----

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', identityId: 'buyer-storage' });
  db.seed('UserPin', { id: 'buyer', hash: hashPin('482913', ''), attempts: 0 });
  db.seed('User', { id: 'seller', identityId: 'seller-storage' });
  db.seed('Agreement', { id: 'a', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], status: 'IN_PROGRESS', activeShipmentId: 's', category: 'physical_goods', disbursementType: 'ONE_TIME' });
});
const ship = (kind: Exclude<Kind, 'UNKNOWN'>, status: string, over: any = {}) =>
  db.seed('Shipment', { id: 's', agreementId: 'a', participants: ['buyer', 'seller'], ...SAMPLE[kind], status, ...over });

test('a courier booked through Cleer has no delivery code: the seller cannot enter one and the buyer is not shown one', async () => {
  ship('COURIER_BOOKED', 'OUT_FOR_DELIVERY');
  await assert.rejects(call('confirmCode', { code: '123456' }, 'seller'), /NO_HANDOVER_CODE/);
  await assert.rejects(call('resendCode'), /NO_HANDOVER_CODE/);
  assert.equal(db.table('Shipment').get('s')!.status, 'OUT_FOR_DELIVERY');
  const seller = await call('get', {}, 'seller'), buyer = await call('get');
  assert.equal(seller.kind, 'COURIER_BOOKED');
  assert.equal(seller.usesHandoverCode, false);
  assert.equal(seller.courierName, 'Fez Delivery');
  assert.ok(!seller.actions.includes('confirmCode') && !buyer.actions.includes('resendCode'));
  assert.ok(buyer.actions.includes('buyerConfirm') && buyer.actions.includes('reportIssue'));
});

test('bus parcels have no delivery code either', async () => {
  ship('BUS', 'IN_TRANSIT');
  await assert.rejects(call('confirmCode', { code: '123456' }, 'seller'), /NO_HANDOVER_CODE/);
  await assert.rejects(call('resendCode'), /NO_HANDOVER_CODE/);
});

test('"at the park" only works for a bus parcel on its way, so it cannot stop a courier being tracked', async () => {
  ship('COURIER_BOOKED', 'IN_TRANSIT');
  await assert.rejects(call('busArrived'), /NOT_BUS/);
  assert.equal(db.table('Shipment').get('s')!.status, 'IN_TRANSIT');
  ship('BUS', 'IN_TRANSIT');
  await call('busArrived');
  assert.equal(db.table('Shipment').get('s')!.status, 'AT_PARK');
  await assert.rejects(call('busArrived'), /WRONG_STATUS/);
});

test('"picked up" is only for a rider about to collect, and can never move a delivered parcel back', async () => {
  ship('RIDER', 'DELIVERED');
  await assert.rejects(call('markPickedUp', {}, 'seller'), /ALREADY_DELIVERED/);
  assert.equal(db.table('Shipment').get('s')!.status, 'DELIVERED');
  ship('COURIER_BOOKED', 'BOOKED');
  await assert.rejects(call('markPickedUp', {}, 'seller'), /COURIER_HANDLES/);
  ship('RIDER', 'BOOKED');
  await call('markPickedUp', {}, 'seller');
  assert.equal(db.table('Shipment').get('s')!.status, 'PICKED_UP');
});

test('a courier that already has the parcel cannot be cancelled; the seller is told to report a problem', async () => {
  for (const status of ['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY']) {
    ship('COURIER_BOOKED', status);
    await assert.rejects(call('cancel', {}, 'seller'), /MUST_DISPUTE/);
    assert.equal(db.table('Shipment').get('s')!.status, status);
    assert.equal(db.table('Agreement').get('a')!.activeShipmentId, 's');
  }
});

test('reporting a problem holds the money but keeps the delivery status, so courier updates still arrive', async () => {
  ship('COURIER_BOOKED', 'IN_TRANSIT');
  await call('reportIssue', { note: 'Seller says wrong address' }, 'seller');
  const s = db.table('Shipment').get('s')!;
  assert.equal(s.status, 'IN_TRANSIT');
  assert.ok(s.issueOpenAt);
  assert.equal(db.table('Agreement').get('a')!.autoReleaseBlocked, true);
});

test('during a dispute only looking and reporting are offered and accepted', async () => {
  ship('RIDER', 'PICKED_UP');
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'DISPUTED' });
  const view = await call('get');
  assert.deepEqual(view.actions, ['reportIssue']);
  await assert.rejects(call('buyerConfirm', { pin: '482913' }), /DISPUTED/);
});

test('meetup actions are refused on other deliveries', async () => {
  ship('RIDER', 'BOOKED');
  for (const action of ['meetupCheckin', 'meetupChecklist']) await assert.rejects(call(action, {}), /NOT_MEETUP/);
  await assert.rejects(call('callRider', {}, 'buyer'), /FORBIDDEN/);
  ship('BUS', 'IN_TRANSIT');
  await assert.rejects(call('callRider', {}, 'seller'), /FORBIDDEN/);
});

// ---- The file the app's tests read: what the server allows for every kind, stage and role. ----
// Regenerate with UPDATE_DELIVERY_RULES=1 after changing the rules; this test fails while it is out of date, so the
// app can never be tested against rules the server no longer has.
test('the shared delivery rules file matches the server', async () => {
  const { writeFileSync } = await import('node:fs');
  const file = new URL('../../packages/cleer_core/test/fixtures/delivery_rules.json', import.meta.url);
  const allowed: Record<string, string[]> = {};
  for (const kind of [...Object.keys(SAMPLE), 'UNKNOWN'] as Kind[]) for (const status of STATUSES) for (const role of ['SELLER', 'BUYER'] as Role[]) {
    const shipment = { id: 's', ...(SAMPLE as any)[kind] ?? { method: 'DRONE' }, status };
    allowed[`${kind}/${status}/${role}`] = allowedActions({ role, actor: actorFor(role), agreement: deal(), shipment });
  }
  const expected = {
    note: 'Generated from amplify/functions/shared/delivery-rules.ts by amplify/tests/delivery-rules.test.ts. Do not edit by hand.',
    kinds: [...KINDS], statuses: STATUSES, actions: [...ALL_ACTIONS].sort(),
    usesHandoverCode: KINDS.filter(usesHandoverCode),
    allowed,
  };
  const text = `${JSON.stringify(expected, null, 2)}\n`;
  if (process.env.UPDATE_DELIVERY_RULES === '1') writeFileSync(file, text);
  assert.equal(readFileSync(file, 'utf8'), text, 'run the backend tests with UPDATE_DELIVERY_RULES=1 to refresh the shared delivery rules file');
});

test('a staged deal never starts a delivery, so a handover can’t release stages the buyer didn’t approve', () => {
  const staged = deal({ disbursementType: 'MILESTONES', status: 'FUNDED', activeShipmentId: null });
  for (const action of Object.keys(START_ACTIONS).filter(a => START_ACTIONS[a].startsDelivery)) {
    for (const role of START_ACTIONS[action].roles) {
      assert.equal(refusalFor({ action, role, actor: role === 'BUYER' ? 'buyer' : 'seller', agreement: staged, shipment: null, staffActions: new Set([action]) })?.code, 'NOT_FOR_STAGES', `${action} ${role}`);
    }
  }
  // A one-off sale still can.
  assert.equal(refusalFor({ action: 'assignRider', role: 'SELLER', actor: 'seller', agreement: deal({ disbursementType: 'ONE_TIME', status: 'FUNDED', activeShipmentId: null }), shipment: null }), null);
});
