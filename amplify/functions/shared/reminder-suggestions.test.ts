import assert from 'node:assert/strict';
import test from 'node:test';
import { reminderSuggestions, reminderSuggestionsFor, SUGGEST } from './reminder-suggestions';

const NOW = Date.parse('2026-12-20T10:00:00Z');
const DAY = 86_400_000;
let n = 0;
/** A finished shop order the buyer made [daysAgo] days ago. */
const deal = (daysAgo: number, o: Record<string, unknown> = {}) => ({
  id: `d${++n}`, senderId: 'buyer', recipientId: 'sunny', status: 'RELEASED', category: 'service_work', description: 'Fade',
  storefrontListingId: 'l-cut', releasedAt: new Date(NOW - daysAgo * DAY).toISOString(), ...o,
});

test('repeat: three haircuts three weeks apart suggest the next one this week, with the usual gap', () => {
  const cuts = [deal(61), deal(40), deal(19)];
  const [s, ...rest] = reminderSuggestions(cuts, 'buyer', NOW);
  assert.equal(rest.length, 0);
  assert.equal(s.kind, 'repeat');
  assert.equal(s.everyWeeks, 3);
  assert.equal(s.agreementId, cuts[2].id);
  assert.equal(s.sellerId, 'sunny');
  assert.equal(s.title, 'Fade');
  assert.equal(s.nextAt, new Date(NOW + 2 * DAY).toISOString());
});

test('repeat: overdue by less than one gap still shows; far ahead or long overdue does not', () => {
  assert.equal(reminderSuggestions([deal(70), deal(49), deal(28)], 'buyer', NOW).length, 1); // a week late
  assert.equal(reminderSuggestions([deal(84), deal(63), deal(42)], 'buyer', NOW).length, 0); // three weeks late: the habit stopped
  assert.equal(reminderSuggestions([deal(42), deal(21), deal(1)], 'buyer', NOW).length, 0); // next one is in 20 days
});

test('repeat needs at least three visits at a steady gap', () => {
  assert.equal(reminderSuggestions([deal(40), deal(19)], 'buyer', NOW).length, 0);
  // Two orders the same day are one visit.
  assert.equal(reminderSuggestions([deal(40), deal(19), deal(19.2)], 'buyer', NOW).length, 0);
  // Irregular: 5 days then 50 days.
  assert.equal(reminderSuggestions([deal(60), deal(55), deal(5)], 'buyer', NOW).length, 0);
  // More often than weekly is not a rhythm worth a reminder.
  assert.equal(reminderSuggestions([deal(9), deal(6), deal(3)], 'buyer', NOW).length, 0);
  assert.ok(SUGGEST.REPEAT_MIN === 3);
});

test('repeat is per seller and kind: the same seller selling something else does not count', () => {
  assert.equal(reminderSuggestions([deal(61), deal(40, { category: 'physical_goods' }), deal(19)], 'buyer', NOW).length, 0);
  assert.equal(reminderSuggestions([deal(61), deal(40, { recipientId: 'other' }), deal(19)], 'buyer', NOW).length, 0);
});

test('anniversary: a cake bought a year ago shows in the two weeks before the day, once', () => {
  const cake = deal(365 - 10, { recipientId: 'bimbo', category: 'physical_goods', description: 'Red velvet, 3 tiers', storefrontListingId: 'l-cake' });
  const [s] = reminderSuggestions([cake], 'buyer', NOW);
  assert.equal(s.kind, 'anniversary');
  assert.equal(s.everyWeeks, null);
  assert.equal(s.agreementId, cake.id);
  assert.equal(Math.round((Date.parse(s.nextAt) - NOW) / DAY), 10);
  // Too early, past the day, or repeated since: nothing.
  assert.equal(reminderSuggestions([deal(365 - 20, { recipientId: 'bimbo' })], 'buyer', NOW).length, 0);
  assert.equal(reminderSuggestions([deal(365 + 3, { recipientId: 'bimbo' })], 'buyer', NOW).length, 0);
  assert.equal(reminderSuggestions([deal(355, { recipientId: 'bimbo' }), deal(100, { recipientId: 'bimbo' })], 'buyer', NOW).length, 0);
});

test('only the buyer’s own finished shop orders count, at most three, soonest first', () => {
  const cuts = [deal(61), deal(40), deal(19)];
  assert.equal(reminderSuggestions(cuts.map(d => ({ ...d, senderId: 'someone' })), 'buyer', NOW).length, 0);
  assert.equal(reminderSuggestions(cuts.map(d => ({ ...d, status: 'FUNDED' })), 'buyer', NOW).length, 0);
  assert.equal(reminderSuggestions(cuts.map(d => ({ ...d, storefrontListingId: null })), 'buyer', NOW).length, 0);
  assert.equal(reminderSuggestions(cuts.map(d => ({ ...d, releasedAt: null })), 'buyer', NOW).length, 0);
  const many = ['a', 'b', 'c', 'd'].flatMap((seller, i) => [deal(365 - 3 - i, { recipientId: seller })]);
  const r = reminderSuggestions([...many, ...cuts], 'buyer', NOW);
  assert.equal(r.length, SUGGEST.SHOWN);
  assert.deepEqual(r.map(s => s.sellerId), ['sunny', 'a', 'b']);
});

function client(deals: any[]) {
  const queried: any[] = [];
  return { queried, models: {
    Agreement: {
      agreementsByBuyerAndDate: async (key: any) => { queried.push(key); return { data: deals.filter(d => d.senderId === key.senderId) }; },
      get: async ({ id }: any) => ({ data: deals.find(d => d.id === id) ?? null }),
    },
    Listing: { get: async ({ id }: any) => ({ data: { id, storefrontId: 's1', title: 'Fade (any length)', price: 3000, active: true, category: 'service_work' } }) },
    Storefront: { get: async () => ({ data: { id: 's1', handle: 'sunny-cuts', name: 'Sunny Cuts', ownerId: 'sunny', status: 'LIVE' } }) },
    User: { get: async () => ({ data: { id: 'sunny', kycTier: 'NIN', accountStatus: 'ACTIVE', trustScore: 80 } }) },
  } };
}

test('growth action: the caller’s own suggestions with the shop as it is today, nothing when suggestions are off', async () => {
  const cuts = [deal(61), deal(40), deal(19)];
  const c = client([...cuts, ...[deal(61), deal(40), deal(19)].map(d => ({ ...d, senderId: 'other' }))]);
  const r: any = await reminderSuggestionsFor(c, { notificationPreferences: null }, 'buyer', NOW);
  assert.deepEqual(c.queried, [{ senderId: 'buyer' }]);
  assert.equal(r.on, true);
  assert.equal(r.items.length, 1);
  assert.deepEqual({ ...r.items[0], nextAt: undefined, lastAt: undefined }, {
    kind: 'repeat', agreementId: cuts[2].id, listingId: 'l-cut', storeName: 'Sunny Cuts', handle: 'sunny-cuts', title: 'Fade (any length)',
    category: 'service_work', available: true, everyWeeks: 3, nextAt: undefined, lastAt: undefined,
  });
  const off: any = await reminderSuggestionsFor(c, { notificationPreferences: JSON.stringify({ suggestions: false }) }, 'buyer', NOW);
  assert.deepEqual(off, { on: false, items: [] });
  // Another person asking sees none of the buyer's deals.
  const stranger: any = await reminderSuggestionsFor(client(cuts), {}, 'someone', NOW);
  assert.deepEqual(stranger.items, []);
});
