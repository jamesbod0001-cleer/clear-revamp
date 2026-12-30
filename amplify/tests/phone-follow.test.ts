import test from 'node:test';
import assert from 'node:assert/strict';
import { contactChangeText, followPhoneChange } from '../functions/shared/contact-change';

/**
 * Chidi opened Cleer on his personal number and now sells from a WhatsApp Business line. Signed in, he changes the
 * account's phone to the business number (password, then the code texted to it). That one change carries Cleer on
 * WhatsApp and his shop's order number along with it.
 */
const OLD = '+2348031110000', NEW = '+2349052220000', OTHER = '+2347063330000';

function wa(linked: string | null, fail = false) {
  const calls: string[] = [];
  return {
    calls,
    async linkedNumber() { if (fail) throw Object.assign(new Error('x'), { name: 'ResourceNotFoundException' }); return linked; },
    async linkNumber(n: string, u: string, o?: { phone?: string }) { calls.push(`link ${n} ${u} ${o?.phone}`); return n; },
    async setLinkPhone(n: string, u: string, p: string) { calls.push(`phone ${n} ${u} ${p}`); },
  };
}
function data(shop: { id: string; whatsapp?: string | null } | null, updateFails = false) {
  const updates: any[] = [];
  return {
    updates,
    models: { Storefront: {
      async storefrontByOwner({ ownerId }: any) { assert.equal(ownerId, 'chidi'); return { data: shop ? [shop] : [] }; },
      async update(row: any) { updates.push(row); return updateFails ? { errors: [{ message: 'denied' }] } : { data: row }; },
    } },
  };
}

test('WhatsApp on the old number and a shop on the old number both move to the new one', async () => {
  const w = wa(OLD), c = data({ id: 'shop1', whatsapp: '+2348031110000' });
  const audits: any[] = [];
  const r = await followPhoneChange(c, 'chidi', OLD, NEW, { wa: w, audit: async e => audits.push(e) });
  assert.deepEqual(r, { whatsapp: 'moved', shop: true });
  assert.deepEqual(w.calls, [`link ${NEW} chidi ${NEW}`]);
  assert.deepEqual(c.updates, [{ id: 'shop1', whatsapp: NEW }]);
  assert.equal(audits.length, 1);
  assert.equal(audits[0].action, 'contact.phoneFollow');
  assert.ok(!JSON.stringify(audits).includes(NEW), 'the audit keeps the number masked');
});

test('a WhatsApp on a separate line stays connected, re-tied to the new phone', async () => {
  const w = wa(OTHER);
  const r = await followPhoneChange(data(null), 'chidi', OLD, NEW, { wa: w });
  assert.equal(r.whatsapp, 'kept');
  assert.deepEqual(w.calls, [`phone ${OTHER} chidi ${NEW}`]);
});

test('WhatsApp already on the new number stays, re-tied to it', async () => {
  const w = wa(NEW);
  assert.equal((await followPhoneChange(data(null), 'chidi', OLD, NEW, { wa: w })).whatsapp, 'kept');
  assert.deepEqual(w.calls, [`phone ${NEW} chidi ${NEW}`]);
});

test('an account that never connected WhatsApp gets no connection', async () => {
  const w = wa(null), audits: any[] = [];
  const r = await followPhoneChange(data(null), 'chidi', OLD, NEW, { wa: w, audit: async e => audits.push(e) });
  assert.deepEqual(r, { whatsapp: null, shop: false });
  assert.deepEqual(w.calls, []);
  assert.equal(audits.length, 0);
});

test('a shop order number set to another number stays; one written 0803… still counts as the old number', async () => {
  const kept = data({ id: 'shop1', whatsapp: OTHER });
  assert.equal((await followPhoneChange(kept, 'chidi', OLD, NEW, { wa: null })).shop, false);
  assert.deepEqual(kept.updates, []);
  const local = data({ id: 'shop1', whatsapp: '08031110000' });
  assert.equal((await followPhoneChange(local, 'chidi', OLD, NEW, { wa: null })).shop, true);
  const none = data({ id: 'shop1', whatsapp: null });
  assert.equal((await followPhoneChange(none, 'chidi', OLD, NEW, { wa: null })).shop, false);
});

test('a failure in either part leaves the phone change standing and reports only what moved', async () => {
  const r = await followPhoneChange(data({ id: 'shop1', whatsapp: OLD }, true), 'chidi', OLD, NEW, { wa: wa(OLD, true) });
  assert.deepEqual(r, { whatsapp: null, shop: false });
  const broken = { models: { Storefront: { async storefrontByOwner() { throw new Error('down'); } } } };
  assert.deepEqual(await followPhoneChange(broken, 'chidi', OLD, NEW, { wa: wa(OLD) }), { whatsapp: 'moved', shop: false });
});

test('a removed or unchanged phone moves nothing', async () => {
  const w = wa(OLD);
  assert.deepEqual(await followPhoneChange(data({ id: 's', whatsapp: OLD }), 'chidi', OLD, '', { wa: w }), { whatsapp: null, shop: false });
  assert.deepEqual(await followPhoneChange(data({ id: 's', whatsapp: OLD }), 'chidi', OLD, OLD, { wa: w }), { whatsapp: null, shop: false });
  assert.deepEqual(w.calls, []);
});

test('the change message says what came along with the new number', () => {
  const change = [{ kind: 'PHONE' as const, from: OLD, to: NEW }];
  assert.match(contactChangeText(change, { whatsapp: 'moved', shop: true }).body, /Cleer on WhatsApp and your shop’s order number now use •••0000 too\./);
  assert.match(contactChangeText(change, { whatsapp: null, shop: true }).body, /Your shop’s order number now uses •••0000 too\./);
  assert.doesNotMatch(contactChangeText(change, { whatsapp: 'kept', shop: false }).body, /too\./);
  assert.doesNotMatch(contactChangeText(change).body, /too\./);
});
