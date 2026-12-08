import { test } from 'node:test';
import assert from 'node:assert/strict';
import { applyTrustChange, computeTrust, recordLostDispute, trustDropWorthAlert, CANCEL_AFTER_ACCEPT_HEADING, TRUST_DROP_HEADING } from './trust';

/** Minimal stand-in for the Amplify data client: users and trust events in memory. */
function fakeClient(user: Record<string, any>) {
  const users: Record<string, any> = { [user.id]: { ...user } };
  const events: any[] = [], activities: any[] = [];
  return {
    users, events, activities,
    models: {
      Activity: { create: async (row: any) => { activities.push(row); return { data: row }; } },
      User: {
        get: async ({ id }: any) => ({ data: users[id] ? { ...users[id] } : null }),
        update: async (patch: any) => { users[patch.id] = { ...users[patch.id], ...patch }; return { data: { id: patch.id } }; },
      },
      TrustEvent: {
        list: async ({ filter }: any) => ({ data: events.filter(e => e.userId === filter.userId.eq && e.entityId === filter.entityId.eq && e.heading === filter.heading.eq) }),
        create: async (row: any) => { events.push(row); return { data: row }; },
      },
    },
  };
}

test('trustAdjust is added to the formula and clamped to 0..100', () => {
  assert.equal(computeTrust({ completedCount: 0 }), 40);
  assert.equal(computeTrust({ completedCount: 0, trustAdjust: -5 }), 35);
  assert.equal(computeTrust({ completedCount: 40, kycTier: 'NIN', isEmailVerified: true, trustAdjust: 50 }), 100);
  assert.equal(computeTrust({ trustAdjust: -90 }), 0);
});

test('cancelling after acceptance takes 5 points once, and the history adds up to the score', async () => {
  const c = fakeClient({ id: 'u1', completedCount: 0 });
  await applyTrustChange(c, 'u1', { points: -5, heading: CANCEL_AFTER_ACCEPT_HEADING, entityId: 'a1' });
  await applyTrustChange(c, 'u1', { points: -5, heading: CANCEL_AFTER_ACCEPT_HEADING, entityId: 'a1' }); // retry: no second penalty
  assert.equal(c.users.u1.trustScore, 35);
  assert.equal(c.events.length, 1);
  assert.equal(c.events[0].points, -5);
  assert.equal(c.events[0].scoreAfter, 35);
});

test('a penalty near zero records only the points the score really lost', async () => {
  const c = fakeClient({ id: 'u2', completedCount: 0, trustAdjust: -37 }); // score 3
  await applyTrustChange(c, 'u2', { points: -5, heading: CANCEL_AFTER_ACCEPT_HEADING, entityId: 'a9' });
  assert.equal(c.users.u2.trustScore, 0);
  assert.equal(c.events[0].points, -3);
});

test('a lost dispute is counted once and recorded with its drop', async () => {
  const c = fakeClient({ id: 'u3', completedCount: 10, lostDisputes: 0, trustScore: 80 });
  await recordLostDispute(c, 'u3', 'd1');
  assert.equal(c.users.u3.lostDisputes, 1);
  assert.equal(c.users.u3.trustScore, 80 - 20);
  assert.equal(c.events[0].heading, 'A dispute was decided against you');
  assert.equal(c.events[0].points, -20);
});

test('a real drop sends one "trust score went down" alert that opens the score history; small moves do not', async () => {
  const c = fakeClient({ id: 'u4', completedCount: 10, lostDisputes: 0, trustScore: 80 });
  await recordLostDispute(c, 'u4', 'd2');
  assert.equal(c.activities.length, 1);
  assert.equal(c.activities[0].heading, TRUST_DROP_HEADING);
  assert.equal(c.activities[0].entityId, 'trust:score');
  assert.match(c.activities[0].supportingText, /now 60/);
  assert.equal(trustDropWorthAlert(72, 70), false);
  assert.equal(trustDropWorthAlert(61, 59), true); // into a lower band
  assert.equal(trustDropWorthAlert(70, 75), false);
});
