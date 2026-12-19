import test from 'node:test';
import assert from 'node:assert/strict';

// Delivered with the buyer's handover code: a 1-hour check (30 minutes for food), then the seller is paid at once.
// The buyer's own release pays at once too. A delivery with no code keeps the longer check and the usual wait.

const { RULES, inspectionWindowMs, reminderPoints, releaseWaitMs } = await import('../functions/shared/rules');
const { agreementPatch, milestonePatch } = await import('../functions/shared/client-write-rules');
const { releaseCoolOffMs } = await import('../functions/shared/password-reset-guard');
const { handoverCodeConfirmed } = await import('../functions/shared/inspection');

const H = 3_600_000, MIN = 60_000;

test('the check after a handover code is 1 hour, and 30 minutes for food', () => {
  assert.equal(inspectionWindowMs({ deliveryMethod: 'RIDER', codeUsed: true }), 1 * H);
  assert.equal(inspectionWindowMs({ deliveryMethod: 'RIDER', codeUsed: true, isPerishable: true }), 30 * MIN);
  // A Gold seller gets no different a window once the code is used.
  assert.equal(inspectionWindowMs({ deliveryMethod: 'RIDER', codeUsed: true, sellerLevel: 'GOLD' }), 1 * H);
});

test('with no code the longer checks stay as they were', () => {
  assert.equal(inspectionWindowMs({ deliveryMethod: 'COURIER' }), RULES.inspection.standardMs);
  assert.equal(inspectionWindowMs({ deliveryMethod: 'COURIER', isPerishable: true }), RULES.inspection.perishableMs);
  assert.equal(inspectionWindowMs({ deliveryMethod: 'COURIER', codeUsed: false }), 24 * H);
  // Goods sent abroad keep their own window even when a code is used; a meetup still releases at the handover.
  assert.equal(inspectionWindowMs({ deliveryMethod: 'RIDER', codeUsed: true, abroad: true }), RULES.international.inspectionMs);
  assert.equal(inspectionWindowMs({ deliveryMethod: 'MEETUP', codeUsed: true }), 0);
});

test('reminders fit the short checks', () => {
  assert.deepEqual(reminderPoints(1 * H).map(r => r.key), ['30m', '10m']);
  assert.deepEqual(reminderPoints(30 * MIN).map(r => r.key), ['15m', '5m']);
  for (const w of [1 * H, 30 * MIN]) for (const r of reminderPoints(w)) assert.ok(r.leftMs < w, 'a reminder must fall inside the check');
  // The older windows are unchanged.
  assert.deepEqual(reminderPoints(2 * H).map(r => r.key), ['1h', '15m']);
  assert.deepEqual(reminderPoints(24 * H).map(r => r.key), ['12h', '4h', '1h']);
});

test('a release after a handover code is paid at once; any other release waits the usual time', () => {
  assert.equal(releaseWaitMs(true), 0);
  assert.equal(releaseWaitMs(false), RULES.release.coolOffMs);
  const now = Date.UTC(2026, 11, 19, 10), stored = { status: 'READY_FOR_RELEASE' };
  const fast = agreementPatch({ status: 'PROCESSING_RELEASE' }, stored, now, 0, releaseWaitMs(true));
  assert.equal(Date.parse(fast.releaseEligibleAt), now);
  // Without the lower floor nothing can shorten the wait, whatever is passed.
  const usual = agreementPatch({ status: 'PROCESSING_RELEASE' }, stored, now, 0);
  assert.equal(Date.parse(usual.releaseEligibleAt), now + RULES.release.coolOffMs);
  // A stage of a job never takes the short path.
  assert.equal(Date.parse(milestonePatch({ status: 'PROCESSING_RELEASE' }, stored, now, 0).releaseEligibleAt), now + RULES.release.coolOffMs);
});

test('a release soon after a password reset still waits, even with a handover code', () => {
  const now = Date.UTC(2026, 11, 19, 10), resetAt = now - 1 * H;
  const rules = { release: { coolOffMs: releaseWaitMs(true) }, security: RULES.security };
  assert.equal(releaseCoolOffMs(now, 0, rules), 0);
  assert.equal(releaseCoolOffMs(now, resetAt, rules), RULES.security.passwordResetReleaseWaitMs - 1 * H);
});

const clientWith = (shipment: any, events: any[]) => ({ models: {
  Shipment: { get: async () => ({ data: shipment }) },
  DeliveryEvent: { deliveryEventsByShipment: async () => ({ data: events, nextToken: null }) },
} });

test('only a typed handover code counts as “code used”', async () => {
  const rider = { id: 's1', method: 'RIDER' };
  assert.equal(await handoverCodeConfirmed(clientWith(rider, [{ type: 'CODE_CONFIRMED' }]), { activeShipmentId: 's1' }), true);
  assert.equal(await handoverCodeConfirmed(clientWith(rider, [{ type: 'PICKED_UP' }]), { activeShipmentId: 's1' }), false);
  assert.equal(await handoverCodeConfirmed(clientWith(rider, [{ type: 'CODE_CONFIRMED' }]), { activeShipmentId: null }), false);
  assert.equal(await handoverCodeConfirmed(clientWith(null, []), { activeShipmentId: 's1' }), false);
});
