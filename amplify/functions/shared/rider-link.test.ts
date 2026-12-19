import test from 'node:test';
import assert from 'node:assert/strict';
import { renewRiderLink, riderLinkEndsMs, RIDER_LINK_DAYS, RIDER_LINK_MAX_DAYS } from './rider-link';

const DAY = 86_400_000;
const fakeClient = (updates: any[]) => ({ models: { RiderAccess: { update: async (input: any) => { updates.push(input); return { data: input }; } } } });

test('a rider link in use is pushed on a week, but never past 30 days from the day it was made', async () => {
  const made = Date.parse('2026-12-01T09:00:00Z');
  const link = { id: 'h', createdAt: new Date(made).toISOString(), expiresAt: new Date(made + RIDER_LINK_DAYS * DAY).toISOString() };
  const updates: any[] = [];
  // Day 3: an ordinary renewal, a week on from now.
  await renewRiderLink(fakeClient(updates), link, made + 3 * DAY);
  assert.equal(updates.length, 1);
  assert.equal(Date.parse(updates[0].expiresAt), made + 3 * DAY + RIDER_LINK_DAYS * DAY);
  // Day 27: a week on would be day 34, so it stops at day 30.
  const late = { ...link, expiresAt: new Date(made + 28 * DAY).toISOString() };
  await renewRiderLink(fakeClient(updates), late, made + 27 * DAY);
  assert.equal(Date.parse(updates[1].expiresAt), made + RIDER_LINK_MAX_DAYS * DAY);
  assert.equal(riderLinkEndsMs(link), made + RIDER_LINK_MAX_DAYS * DAY);
  // Day 29.5, already ending on day 30: nothing left to add.
  const atCap = { ...link, expiresAt: new Date(made + RIDER_LINK_MAX_DAYS * DAY).toISOString() };
  await renewRiderLink(fakeClient(updates), atCap, made + 29.5 * DAY);
  assert.equal(updates.length, 2);
});

test('a link with no known start is not renewed', async () => {
  const updates: any[] = [];
  await renewRiderLink(fakeClient(updates), { id: 'h', expiresAt: new Date(Date.now() + DAY).toISOString() });
  assert.equal(updates.length, 0);
});
