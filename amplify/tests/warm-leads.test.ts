import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { FakeDb } from '../test-support/fake-backend';
import { warmLeads, nudgeLead } from '../functions/shared/warm-leads';

const db = new FakeDb();
const client = db.client() as any;
const now = Date.parse('2026-11-26T10:00:00Z');
const ago = (h: number) => new Date(now - h * 3_600_000).toISOString();

beforeEach(() => {
  db.tables.clear();
  db.seed('Storefront', { id: 'st', ownerId: 'seller', handle: 'tunde', name: 'Tunde Gadgets' });
  db.seed('Listing', { id: 'phone', storefrontId: 'st', ownerId: 'seller', title: 'iPhone 13' });
  db.seed('Listing', { id: 'case', storefrontId: 'st', ownerId: 'seller', title: 'Case' });
  for (const [id, name] of [['ada', 'Adaeze Okafor'], ['bola', 'Bola'], ['chi', 'Chi'], ['dayo', 'Dayo']]) db.seed('User', { id, firstName: name, phoneNumber: '+2348035551234' });
  db.seed('Agreement', { id: 'open', recipientId: 'seller', senderId: 'ada', storefrontListingId: 'phone', status: 'AWAITING_FUNDING', createdAt: ago(5) });
  db.seed('ListingQuestion', { id: 'q', sellerId: 'seller', askerId: 'bola', listingId: 'case', question: 'Colour?', createdAt: ago(30) });
  db.seed('RestockWatch', { id: 'w', listingId: 'phone', buyerId: 'chi', state: 'WAITING', requestedAt: ago(48), requestId: 'r' });
  // Dayo asked, then bought: not a lead.
  db.seed('ListingQuestion', { id: 'q2', sellerId: 'seller', askerId: 'dayo', listingId: 'phone', question: 'Any?', createdAt: ago(20) });
  db.seed('Agreement', { id: 'paid', recipientId: 'seller', senderId: 'dayo', storefrontListingId: 'phone', status: 'IN_PROGRESS', fundedAt: ago(10), createdAt: ago(11) });
  // Too old.
  db.seed('ListingQuestion', { id: 'old', sellerId: 'seller', askerId: 'chi', listingId: 'case', question: 'Old', createdAt: ago(24 * 20) });
});

test('leads come from unpaid checkouts, questions and restock alerts, with first names only', async () => {
  const { leads } = await warmLeads(client, 'seller', now);
  assert.deepEqual(leads.map(l => [l.firstName, l.listingTitle, l.reason]), [['Adaeze', 'iPhone 13', 'CHECKOUT'], ['Bola', 'Case', 'QUESTION'], ['Chi', 'iPhone 13', 'RESTOCK']]);
  const raw = JSON.stringify(leads);
  assert.doesNotMatch(raw, /Okafor|2348035551234|"ada"|"bola"/);
});

test('a reminder goes to the buyer through Cleer, opens their unpaid order, and is limited', async () => {
  const { leads } = await warmLeads(client, 'seller', now);
  const used = new Set<string>();
  const limit = async (name: string, subject: string) => { const k = `${name}|${subject}`; if (name === 'nudgeLead' && used.has(k)) return false; used.add(k); return true; };
  await nudgeLead(client, 'seller', leads[0].id, now, limit);
  const sent = db.rows('Activity').find(a => a.userId === 'ada')!;
  assert.equal(sent.entityId, 'open', 'the reminder opens the order waiting for payment');
  await assert.rejects(nudgeLead(client, 'seller', leads[0].id, now, limit), /ALREADY_REMINDED/);
  await assert.rejects(nudgeLead(client, 'other-seller', leads[1].id, now, limit), /NOT_FOUND/);
});

test('buyers who turned shop reminders off are never shown or reminded', async () => {
  const { leads } = await warmLeads(client, 'seller', now);
  db.seed('User', { ...db.table('User').get('ada'), shopRemindersOff: true });
  assert.equal((await warmLeads(client, 'seller', now)).leads.some(l => l.firstName === 'Adaeze'), false);
  await assert.rejects(nudgeLead(client, 'seller', leads[0].id, now, async () => true), /NOT_FOUND/);
});
