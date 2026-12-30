import test from 'node:test';
import assert from 'node:assert/strict';
import { DeleteCommand, GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { WaStore } from '../functions/shared/wa-bot/store';
import { whatsAppLinkAction, type OwnerAlert } from '../functions/shared/wa-bot/link-actions';

/**
 * Connecting a WhatsApp number to a Cleer account (gap 5, WhatsApp): a connect link someone forwarded must never tie
 * their number to the account of whoever opens it without that person knowingly confirming the number.
 */

// ---------- Just the DynamoDB expressions the store writes ----------
const failed = () => Object.assign(new Error('cond'), { name: 'ConditionalCheckFailedException' });
function holds(expr: string | undefined, row: any, v: Record<string, any> = {}): boolean {
  if (!expr) return true;
  if (expr.includes(' OR ')) return expr.split(' OR ').some(e => holds(e, row, v));
  return expr.split(' AND ').every(term => {
    const t = term.trim();
    let m = /^attribute_not_exists\((\w+)\)$/.exec(t); if (m) return row?.[m[1]] === undefined;
    m = /^attribute_exists\((\w+)\)$/.exec(t); if (m) return row?.[m[1]] !== undefined;
    m = /^(\w+) (=|<|>) (:\w+)$/.exec(t);
    if (m) { const a = row?.[m[1]], b = v[m[3]]; return a !== undefined && (m[2] === '=' ? a === b : m[2] === '<' ? a < b : a > b); }
    throw new Error(`fake DynamoDB: unsupported condition ${t}`);
  });
}
export function fakeDb() {
  const rows = new Map<string, any>();
  return { rows, async send(c: any) {
    const i = c.input;
    if (c instanceof GetCommand) return { Item: rows.get(i.Key.id) && structuredClone(rows.get(i.Key.id)) };
    if (c instanceof PutCommand) { if (!holds(i.ConditionExpression, rows.get(i.Item.id), i.ExpressionAttributeValues)) throw failed(); rows.set(i.Item.id, structuredClone(i.Item)); return {}; }
    if (c instanceof DeleteCommand) { if (!holds(i.ConditionExpression, rows.get(i.Key.id), i.ExpressionAttributeValues)) throw failed(); rows.delete(i.Key.id); return {}; }
    if (c instanceof UpdateCommand) {
      const old = rows.get(i.Key.id);
      if (!holds(i.ConditionExpression, old, i.ExpressionAttributeValues)) throw failed();
      const next = { ...(old ?? { id: i.Key.id }) }, v = i.ExpressionAttributeValues ?? {};
      const set = /SET (.+?)(?= ADD |$)/.exec(i.UpdateExpression)?.[1];
      for (const part of set ? set.split(',') : []) { const [k, val] = part.split('=').map((s: string) => s.trim()); next[k] = v[val]; }
      const add = /ADD (.+?)(?= SET |$)/.exec(i.UpdateExpression)?.[1];
      for (const part of add ? add.split(',') : []) { const [k, val] = part.trim().split(/\s+/); next[k] = (next[k] ?? 0) + v[val]; }
      rows.set(i.Key.id, next); return { Attributes: structuredClone(next) };
    }
    throw new Error(`fake DynamoDB: unsupported ${c.constructor.name}`);
  } };
}

const VICTIM = 'user-victim', VICTIM_PHONE = '+2348031112233', SCAMMER_WA = '+2348012345567';
const audit: any[] = [];
const client = { models: { AdminAuditLog: { create: async (r: any) => { audit.push(r); return {}; } } } };

function setup(account: Record<string, unknown> = {}, tell?: Partial<OwnerAlert>) {
  const db = fakeDb(); const t = Date.parse('2026-12-29T09:00:00Z');
  const store = new WaStore(db, 'table', () => t);
  const welcomed: any[] = [], told: { by: 'sms' | 'email'; to: string; subject?: string; text: string }[] = [];
  const me = { id: VICTIM, isPhoneVerified: true, phoneNumber: VICTIM_PHONE, email: 'ada@example.com', isEmailVerified: true, ...account };
  const alert: OwnerAlert = {
    sms: async (to, text) => { told.push({ by: 'sms', to, text }); },
    email: async (to, subject, text) => { told.push({ by: 'email', to, subject, text }); },
    now: () => t, ...tell,
  };
  const act = (action: string, p: any) => whatsAppLinkAction(client, me, VICTIM, action, p, store, async () => true, async (n, u) => { welcomed.push([n, u]); }, alert);
  return { db, store, welcomed, told, act };
}

test('a connect link for another number never links on a plain tap: the owner must type the WhatsApp number', async () => {
  const s = setup();
  const token = await s.store.newLinkToken(SCAMMER_WA);
  const preview: any = await s.act('whatsAppLinkPreview', { token });
  assert.equal(preview.matchesVerifiedPhone, false);
  assert.equal(preview.confirmNumberNeeded, true, 'the app is told to ask for the number');
  assert.equal(preview.maskedNumber, '+23480•••67');

  // A tap alone (what an older app, or a hurried victim, sends) links nothing, and leaves the link usable.
  await assert.rejects(s.act('linkWhatsApp', { token }), /CONFIRM_NUMBER/);
  assert.equal(await s.store.link(SCAMMER_WA), null);
  assert.deepEqual(s.welcomed, []);
  assert.ok(await s.store.peekLinkToken(token), 'the link still works for a real owner who goes on to type the number');

  // The victim types their own number (what a forwarded-link victim would know): refused, and the link is spent.
  await assert.rejects(s.act('linkWhatsApp', { token, confirmNumber: '0803 111 2233' }), /NUMBER_MISMATCH/);
  assert.equal(await s.store.link(SCAMMER_WA), null);
  assert.equal(await s.store.peekLinkToken(token), null, 'a wrong number burns the link, so the hidden digits can’t be guessed');
  await assert.rejects(s.act('linkWhatsApp', { token, confirmNumber: '08012345567' }), /NOT_AVAILABLE/);
});

test('the owner of a second WhatsApp line connects it by typing that number, in any common format', async () => {
  const s = setup();
  for (const typed of ['08012345567', '+234 801 234 5567', '234-801-234-5567']) {
    const token = await s.store.newLinkToken(SCAMMER_WA);
    const r: any = await s.act('linkWhatsApp', { token, confirmNumber: typed });
    assert.deepEqual(r, { linked: true, maskedNumber: '+23480•••67' });
    assert.equal((await s.store.link(SCAMMER_WA))?.userId, VICTIM);
  }
  const last = audit.filter(a => a.action === 'whatsapp.link').at(-1);
  assert.equal(JSON.parse(last.after).otherNumber, true, 'staff can see a number other than the account’s own was linked');
});

test('the owner is told by text and email, which the linker doesn’t control, when another number is connected', async () => {
  const s = setup();
  const token = await s.store.newLinkToken(SCAMMER_WA);
  await s.act('linkWhatsApp', { token, confirmNumber: '08012345567' });
  assert.deepEqual(s.told.map(t => [t.by, t.to]), [['sms', VICTIM_PHONE], ['email', 'ada@example.com']], 'the verified phone and the verified email');
  for (const t of s.told) {
    assert.match(t.text, /\+23480•••67/, 'the masked number, as the app shows it');
    assert.doesNotMatch(t.text, /2345567|8012345567/, 'never the whole number');
    assert.match(t.text, /29 Dec 2026, 10:00 \(Lagos time\)/, 'when it happened');
    assert.match(t.text, /Disconnect/, 'how to unlink it');
    assert.match(t.text, /change your password/);
  }
  assert.match(s.told[0].text, /^Cleer: /);
  assert.equal(s.told[1].subject, 'A WhatsApp number was connected to your Cleer account');
});

test('the owner is not alerted when their own verified number connects, and only verified contacts are used', async () => {
  const own = setup();
  await own.act('linkWhatsApp', { token: await own.store.newLinkToken(VICTIM_PHONE) });
  assert.deepEqual(own.told, [], 'connecting the account’s own number is not a surprise');

  const unverified = setup({ isPhoneVerified: false, isEmailVerified: false });
  await unverified.act('linkWhatsApp', { token: await unverified.store.newLinkToken(SCAMMER_WA), confirmNumber: '08012345567' });
  assert.deepEqual(unverified.told, [], 'an unverified phone or email may be the linker’s own, so it is not told');

  const emailOnly = setup({ isPhoneVerified: false, phoneNumber: null });
  await emailOnly.act('linkWhatsApp', { token: await emailOnly.store.newLinkToken(SCAMMER_WA), confirmNumber: '08012345567' });
  assert.deepEqual(emailOnly.told.map(t => t.by), ['email']);
});

test('a failed alert never undoes the connection', async () => {
  const s = setup({}, { sms: async () => { throw new Error('SMS down'); }, email: async () => { throw new Error('SES down'); } });
  const token = await s.store.newLinkToken(SCAMMER_WA);
  assert.deepEqual(await s.act('linkWhatsApp', { token, confirmNumber: '08012345567' }), { linked: true, maskedNumber: '+23480•••67' });
  assert.equal((await s.store.link(SCAMMER_WA))?.userId, VICTIM);
});

test('the account’s own verified number still connects with one tap', async () => {
  const s = setup();
  const token = await s.store.newLinkToken(VICTIM_PHONE);
  const preview: any = await s.act('whatsAppLinkPreview', { token });
  assert.equal(preview.matchesVerifiedPhone, true);
  assert.equal(preview.confirmNumberNeeded, false);
  assert.deepEqual(await s.act('linkWhatsApp', { token }), { linked: true, maskedNumber: '+23480•••33' });
  assert.deepEqual(s.welcomed, [[VICTIM_PHONE, VICTIM]]);
});

test('an account with no verified phone must type the number too', async () => {
  const db = fakeDb(); const store = new WaStore(db, 'table', () => Date.parse('2026-12-29T09:00:00Z'));
  const me = { id: VICTIM, isPhoneVerified: false, phoneNumber: SCAMMER_WA };
  const token = await store.newLinkToken(SCAMMER_WA);
  await assert.rejects(whatsAppLinkAction(client, me, VICTIM, 'linkWhatsApp', { token }, store, async () => true, async () => {}), /CONFIRM_NUMBER/);
});

// ---------- Links that no longer prove who holds the number (gap 5, WhatsApp: recycled SIMs) ----------
const { WhatsAppAssistant } = await import('../functions/shared/wa-bot/assistant');
const DAY = 86_400_000;
const OWNER = 'user-owner', OWNER_PHONE = '+2348031112233', WA = '+2348055554444';
const longAgoDeal = { id: 'deal-0001-aaaa', shortCode: 'ABCD-1234', amount: 450000, description: 'iPhone 13', status: 'READY_FOR_RELEASE',
  senderId: OWNER, recipientId: 'user-seller', initiatorRole: 'RECIPIENT', createdAt: '2026-12-01T10:00:00Z' };

function chat(account: () => any = () => ({ id: OWNER, phoneNumber: OWNER_PHONE, isPhoneVerified: true })) {
  const db = fakeDb(); let t = Date.parse('2026-12-29T09:00:00Z');
  const store = new WaStore(db, 'table', () => t);
  const sent: any[] = [], acts: any[] = [];
  const thread = { id: 'wa_t', status: 'AI', channelAddress: WA };
  const bot = new WhatsAppAssistant({
    store, threads: { thread: async () => thread, reply: async (r: any) => { sent.push(r); }, setAssistantState: async () => {} },
    deals: async () => [longAgoDeal], deal: async id => id === longAgoDeal.id ? longAgoDeal : null,
    act: async (u, a) => { acts.push([u, a]); return 'done'; }, limit: async () => true, webBase: 'https://testing.cleerpayments.com',
    pinPage: true, account: async () => account(), now: () => t,
  });
  let n = 0;
  const say = async (text: string, choiceId?: string) => {
    const from = sent.length;
    await bot.handle({ messageId: `m${n++}`, threadId: 'wa_t', number: WA, name: 'Ada', text, choiceId });
    return sent.slice(from).map(s => s.text).join('\n---\n');
  };
  return { db, store, sent, acts, say, tick: (ms: number) => { t += ms; } };
}

test('a link nobody has used for 90 days stops acting for the account, in the chat and for notifications', async () => {
  const c = chat();
  await c.store.linkNumber(WA, OWNER, { phone: OWNER_PHONE });
  c.tick(91 * DAY);
  assert.equal(await c.store.link(WA), null);
  assert.equal(await c.store.linkedNumber(OWNER), null, 'no deal updates go to a number that may have changed hands');
  const said = await c.say('', 'wa_act:release:deal-0001-aaaa');
  assert.match(said, /hasn’t used Cleer for a while/);
  assert.match(said, /\/w\/[A-Za-z0-9_-]{20,}/, 'a fresh connect link instead');
  assert.doesNotMatch(said, /\/w\/pin\//, 'no PIN-page link for a release');
  assert.equal(c.acts.length, 0);
  assert.equal(c.db.rows.get(`WALINK#NUM#${WA}`), undefined, 'the stale link is removed');
});

test('a link in use keeps going: every message from the number counts as activity', async () => {
  const c = chat();
  await c.store.linkNumber(WA, OWNER, { phone: OWNER_PHONE });
  for (let i = 0; i < 3; i++) {
    c.tick(80 * DAY);
    assert.match(await c.say('hi'), /What would you like to do/);
  }
  assert.equal((await c.store.link(WA))?.userId, OWNER);
});

test('the link ends when the account’s phone number changes, before anything runs', async () => {
  let phone = OWNER_PHONE;
  const c = chat(() => ({ id: OWNER, phoneNumber: phone, isPhoneVerified: true }));
  await c.store.linkNumber(WA, OWNER, { phone: OWNER_PHONE });
  assert.match(await c.say('hi'), /What would you like to do/);
  phone = '+2348099998888';
  const said = await c.say('', 'wa_act:release:deal-0001-aaaa');
  assert.match(said, /phone number on the Cleer account changed/);
  assert.doesNotMatch(said, /\/w\/pin\//);
  assert.equal(await c.store.link(WA), null);
  assert.equal(await c.store.linkedNumber(OWNER), null);
});

test('the link ends when the account is closed', async () => {
  const c = chat(() => ({ id: OWNER, phoneNumber: OWNER_PHONE, accountStatus: 'CLOSED' }));
  await c.store.linkNumber(WA, OWNER, { phone: OWNER_PHONE });
  const said = await c.say('', 'wa_deals');
  assert.match(said, /account it was connected to is closed/);
  assert.doesNotMatch(said, /ABCD-1234/, 'no deals shown');
  assert.equal(await c.store.link(WA), null);
});

test('notifications check the account too: a changed phone or a closed account gets nothing on WhatsApp', async () => {
  const c = chat();
  await c.store.linkNumber(WA, OWNER, { phone: OWNER_PHONE });
  assert.equal(await c.store.linkedNumber(OWNER, { phoneNumber: OWNER_PHONE }), WA);
  assert.equal(await c.store.linkedNumber(OWNER, { phoneNumber: '+2348099998888' }), null);
  assert.equal(await c.store.linkedNumber(OWNER, { phoneNumber: OWNER_PHONE, accountStatus: 'CLOSED' }), null);
  assert.equal(await c.store.linkedNumber(OWNER, null), null);
});

test('a link made before this change is bound to the account’s phone the first time it is used', async () => {
  const c = chat();
  c.db.rows.set(`WALINK#NUM#${WA}`, { id: `WALINK#NUM#${WA}`, userId: OWNER, status: 'ACTIVE', linkedAt: '2026-12-20T09:00:00.000Z' });
  c.db.rows.set(`WALINK#USER#${OWNER}`, { id: `WALINK#USER#${OWNER}`, number: WA, linkedAt: '2026-12-20T09:00:00.000Z' });
  assert.match(await c.say('hi'), /What would you like to do/);
  assert.equal(c.db.rows.get(`WALINK#NUM#${WA}`).phone, OWNER_PHONE);
  assert.equal(await c.store.linkedNumber(OWNER, { phoneNumber: '+2348099998888' }), null);
});

test('a PIN-page link stops working once the WhatsApp link it came from has ended', async () => {
  const c = chat();
  await c.store.linkNumber(WA, OWNER, { phone: OWNER_PHONE });
  const token = await c.store.newPinToken(WA, OWNER, 'release', longAgoDeal.id);
  assert.ok(await c.store.pinToken(token));
  await c.store.unlinkNumber(WA);
  assert.equal(await c.store.pinToken(token), null);
});
