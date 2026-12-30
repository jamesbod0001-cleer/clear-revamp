import test from 'node:test';
import assert from 'node:assert/strict';
import { DeleteCommand, GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { WaStore } from '../functions/shared/wa-bot/store';
import { whatsAppLinkAction } from '../functions/shared/wa-bot/link-actions';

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

function setup() {
  const db = fakeDb(); const t = Date.parse('2026-12-29T09:00:00Z');
  const store = new WaStore(db, 'table', () => t);
  const welcomed: any[] = [];
  const me = { id: VICTIM, isPhoneVerified: true, phoneNumber: VICTIM_PHONE };
  const act = (action: string, p: any) => whatsAppLinkAction(client, me, VICTIM, action, p, store, async () => true, async (n, u) => { welcomed.push([n, u]); });
  return { db, store, welcomed, act };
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
