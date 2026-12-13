import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { FakeDb } from '../test-support/fake-backend';
import { checkHandoverCode } from '../functions/shared/handover-code';

process.env.HANDOVER_CODE_KEY = 'key';
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler } = await import('../functions/trusted-link/handler');
const token = 't'.repeat(32);
const call = (action: string, payload: any = {}) =>
  Promise.resolve(handler({ arguments: { token, action, payload: JSON.stringify(payload) } } as any, {} as any, () => {})).then(r => JSON.parse(r as string));

beforeEach(() => {
  db.tables.clear();
  db.seed('User', { id: 'buyer', firstName: 'Ada' });
  db.seed('User', { id: 'seller', firstName: 'Tunde' });
  db.seed('TrustedPerson', { id: 'tp', ownerId: 'buyer', agreementId: 'a', name: 'Kemi Obi', status: 'OPENED', canRelease: true, canReport: true,
    checks: ['match', 'works', 'damage'], tokenHash: createHash('sha256').update(token).digest('hex'), linkExpiresAt: new Date(Date.now() + 3600_000).toISOString() });
  db.seed('Agreement', { id: 'a', senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'], amount: 50000, description: 'Phone', category: 'physical_goods',
    status: 'IN_PROGRESS', activeShipmentId: 's', trustedPersonId: 'tp' });
  db.seed('Shipment', { id: 's', agreementId: 'a', method: 'RIDER', status: 'OUT_FOR_DELIVERY', participants: ['buyer', 'seller'] });
  db.seed('HandoverCode', { id: 's', hash: 'buyer-code-hash', attempts: 0 });
});

test('the code shown to a trusted person is the one the rider or seller can enter', async () => {
  const view = await call('revealCode');
  assert.match(view.handoverCode, /^\d{6}$/);
  assert.equal(await checkHandoverCode(db.client(), db.table('Shipment').get('s') as any, view.handoverCode, 'key'), 'OK');
});

test('approval confirms the handover and releases when nothing is held', async () => {
  await call('revealCode');
  const view = await call('approve');
  assert.equal(view.release, 'STARTED');
  assert.equal(db.table('Shipment').get('s')!.status, 'CONFIRMED');
  assert.equal(db.table('Agreement').get('a')!.status, 'PROCESSING_RELEASE');
  const ev = db.rows('DeliveryEvent').find(e => e.type === 'BUYER_CONFIRMED')!;
  assert.equal(ev.source, 'TRUSTED_PERSON');
  assert.equal(ev.actorId, 'TRUSTED:tp');
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'RELEASED' });
  assert.equal((await call('view')).release, 'PAID');
});

test('a trusted person cannot release past a risk hold, and the hold survives', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, autoReleaseBlocked: true, autoReleaseBlockReason: 'RISK_REVIEW' });
  await call('revealCode');
  const view = await call('approve');
  assert.equal(view.status, 'APPROVED');
  assert.equal(view.canRelease, true);
  assert.equal(view.release, 'NONE', 'the page must not say the money was released');
  const a = db.table('Agreement').get('a')!;
  assert.notEqual(a.status, 'PROCESSING_RELEASE');
  assert.equal(a.autoReleaseBlocked, true);
  assert.equal(a.autoReleaseBlockReason, 'RISK_REVIEW');
});

test('a report keeps an existing hold reason instead of replacing it', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, autoReleaseBlocked: true, autoReleaseBlockReason: 'RISK_REVIEW' });
  await call('report', { reason: 'Screen cracked', photoKeys: ['trusted/tp/1.jpg'] });
  assert.equal(db.table('Agreement').get('a')!.autoReleaseBlockReason, 'RISK_REVIEW');
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, autoReleaseBlocked: false, autoReleaseBlockReason: null });
  db.seed('TrustedPerson', { ...db.table('TrustedPerson').get('tp')!, status: 'OPENED' });
  await call('report', { reason: 'Screen cracked', photoKeys: ['trusted/tp/1.jpg'] });
  assert.equal(db.table('Agreement').get('a')!.autoReleaseBlockReason, 'TRUSTED_PERSON_REPORT');
});

test('a closed agreement cannot be approved', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, status: 'CANCELLED' });
  await call('revealCode');
  await assert.rejects(call('approve'), /NOT_ACTIVE/);
});

test('a link cannot release on its own when no Cleer delivery has moved the item: the owner confirms', async () => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, activeShipmentId: null });
  await call('revealCode');
  const view = await call('approve');
  assert.equal(db.table('Agreement').get('a')!.status, 'READY_FOR_RELEASE');
  assert.equal(view.status, 'APPROVED');
  assert.equal(view.canRelease, false);
  assert.equal(db.table('TrustedPerson').get('tp')!.canRelease, false);
});

test('a meet-up or a courier Cleer does not track is not proof enough for a link to release', async () => {
  db.seed('Shipment', { ...db.table('Shipment').get('s')!, method: 'MEETUP', status: 'BOOKED' });
  await call('revealCode');
  await call('approve');
  assert.notEqual(db.table('Agreement').get('a')!.status, 'PROCESSING_RELEASE');
});

test('a link tick on an unwitnessed delivery does not record the handover as done', async () => {
  // The link holder's word must not write CONFIRMED or BUYER_CONFIRMED: auto-release reads that as the buyer's own confirmation.
  db.seed('Shipment', { ...db.table('Shipment').get('s')!, method: 'MEETUP', status: 'BOOKED' });
  await call('revealCode');
  await call('approve');
  assert.equal(db.table('Shipment').get('s')!.status, 'BOOKED');
});

test('the code is not shown before the rider has picked the item up', async () => {
  db.seed('Shipment', { ...db.table('Shipment').get('s')!, status: 'BOOKED' });
  await assert.rejects(call('revealCode'), /NOT_YET/);
  assert.equal(db.table('TrustedPerson').get('tp')!.codeRevealedAt ?? null, null);
});

const serviceDeal = (extra: any = {}) => {
  db.seed('Agreement', { ...db.table('Agreement').get('a')!, category: 'services_work', serviceLocation: 'onSiteInNigeria', description: 'Roofing',
    activeShipmentId: null, disbursementType: 'MILESTONES', ...extra });
  db.seed('TrustedPerson', { ...db.table('TrustedPerson').get('tp')!, checks: [], canRelease: false });
  db.seed('Milestone', { id: 'm1', agreementId: 'a', name: 'Foundation', amount: 20000, order: 0, status: 'IN_PROGRESS' });
  db.seed('Milestone', { id: 'm2', agreementId: 'a', name: 'Roof', amount: 30000, order: 1, status: 'PENDING' });
};

test('on a service deal the link confirms a stage to the owner and never starts a release', async () => {
  serviceDeal();
  const before = await call('view');
  assert.equal(before.kind, 'SERVICE');
  assert.deepEqual(before.stage, { name: 'Foundation', amount: 20000, confirmed: false });
  assert.equal(before.handoverCode, null);

  const after = await call('approve');
  assert.equal(after.stage.confirmed, true);
  const a = db.table('Agreement').get('a')!;
  assert.equal(a.status, 'IN_PROGRESS');
  assert.equal(a.releaseEligibleAt ?? null, null);
  assert.equal(db.table('Milestone').get('m1')!.status, 'IN_PROGRESS');
  assert.equal(db.rows('Activity').length, 1);

  await call('approve');
  assert.equal(db.rows('Activity').length, 1, 'the same stage is reported to the owner once');

  // A stage the owner has already approved is not offered for checking again while its payout is on the way.
  db.seed('Milestone', { ...db.table('Milestone').get('m1')!, status: 'PROCESSING_RELEASE' });
  assert.equal((await call('view')).stage.name, 'Roof');

  db.seed('Milestone', { ...db.table('Milestone').get('m1')!, status: 'RELEASED' });
  const next = await call('view');
  assert.deepEqual(next.stage, { name: 'Roof', amount: 30000, confirmed: false });
});

test('a service deal has no delivery code, and a link set to release still cannot', async () => {
  serviceDeal({ disbursementType: 'FULL' });
  db.seed('TrustedPerson', { ...db.table('TrustedPerson').get('tp')!, canRelease: true });
  await assert.rejects(call('revealCode'), /NOT_NEEDED/);
  const view = await call('approve');
  assert.equal(view.status, 'APPROVED');
  assert.equal(view.canRelease, false);
  assert.equal(db.table('Agreement').get('a')!.status, 'IN_PROGRESS');
});

test('the text sent on payment matches the kind of deal', async (t) => {
  const { settleFunding } = await import('../functions/shared/payment-settlement');
  const sent: string[] = [];
  t.mock.method(console, 'log', (...args: unknown[]) => { if (args[0] === '[SMS mock]') sent.push(String(args[2])); });
  const draft = JSON.stringify({ name: 'Kemi Obi', phone: '+2348023456789', relationship: 'FRIEND' });
  for (const [id, category] of [['job', 'services_work'], ['goods', 'physical_goods']]) {
    db.seed('Agreement', { id, senderId: 'buyer', recipientId: 'seller', initiatorId: 'seller', initiatorRole: 'RECIPIENT', amount: 1000,
      category, status: 'AWAITING_FUNDING', trustedPersonDraft: draft });
    db.seed('Transaction', { id: `tx-${id}`, status: 'PENDING', agreementId: id });
    await settleFunding(db.client(), `tx-${id}`, `charge-${id}`);
  }
  assert.equal(sent.length, 2);
  assert.match(sent[0], /check a job on site/);
  assert.doesNotMatch(sent[0], /delivery/);
  assert.match(sent[1], /receive and check a delivery/);
});
