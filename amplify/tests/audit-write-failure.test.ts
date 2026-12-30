import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { Logger } from '@aws-lambda-powertools/logger';
import { GetCommand, PutCommand, DeleteCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { FakeDb } from '../test-support/fake-backend';
import { WaStore } from '../functions/shared/wa-bot/store';
import { whatsAppLinkAction } from '../functions/shared/wa-bot/link-actions';
import { showServiceCode } from '../functions/shared/service-code';
import { recordOverLimitAcceptance } from '../functions/shared/over-limit-hold';

// An audit row for something a customer or the system did (linking WhatsApp, a service code, an over-limit hold) that
// can't be written is never dropped quietly: it is logged as AUDIT_WRITE_FAILED, which backend.ts turns into an alarm.
// None of these move money, so the customer's action still goes through.

const logged: { message: string; extra: any }[] = [];
(Logger.prototype as any).error = function (message: string, ...extra: any[]) { logged.push({ message, extra }); };
const failures = () => logged.filter(l => l.message === 'AUDIT_WRITE_FAILED').map(l => l.extra[0]);
beforeEach(() => { logged.length = 0; });

type How = 'errors' | 'throw';
const failingAudit = (how: How) => ({
  create: async () => { if (how === 'throw') throw new Error('DynamoDB unavailable'); return { data: null, errors: [{ message: 'write failed' }] }; },
});

/** Just enough of DynamoDB for the WhatsApp link store. */
function linkDb() {
  const rows = new Map<string, any>();
  return { async send(c: any) {
    const i = c.input;
    if (c instanceof GetCommand) return { Item: rows.get(i.Key.id) };
    if (c instanceof PutCommand) { rows.set(i.Item.id, i.Item); return {}; }
    if (c instanceof DeleteCommand) { rows.delete(i.Key.id); return {}; }
    if (c instanceof UpdateCommand) {
      const next = { ...(rows.get(i.Key.id) ?? { id: i.Key.id }) }, v = i.ExpressionAttributeValues ?? {};
      const set = /SET (.+?)(?= ADD |$)/.exec(i.UpdateExpression)?.[1];
      for (const part of set ? set.split(',') : []) { const [k, val] = part.split('=').map((s: string) => s.trim()); next[k] = v[val]; }
      rows.set(i.Key.id, next); return { Attributes: next };
    }
    return {};
  } };
}

for (const how of ['errors', 'throw'] as How[]) {
  test(`linking and unlinking WhatsApp still work when the audit write fails (${how}), and the failure raises the alarm`, async () => {
    const store = new WaStore(linkDb(), 'table', () => Date.parse('2026-12-29T09:00:00Z'));
    const me = { id: 'u1', isPhoneVerified: true, phoneNumber: '+2348031112233' };
    const client = { models: { AdminAuditLog: failingAudit(how) } };
    const token = await store.newLinkToken('+2348031112233');
    const act = (action: string, p: any) => whatsAppLinkAction(client, me, 'u1', action, p, store, async () => true, async () => {});
    assert.deepEqual(await act('linkWhatsApp', { token }), { linked: true, maskedNumber: '+23480•••33' });
    assert.deepEqual(await act('unlinkWhatsApp', {}), { linked: false });
    assert.deepEqual(failures().map(f => [f.action, f.actorId, f.targetId]), [['whatsapp.link', 'u1', 'u1'], ['whatsapp.unlink', 'u1', 'u1']]);
    assert.ok(failures().every(f => typeof f.error === 'string' && f.error.length > 0));
  });

  test(`a service code is still shown when its audit write fails (${how}), and the failure raises the alarm`, async () => {
    const db = new FakeDb();
    db.seed('Agreement', { id: 'job', status: 'IN_PROGRESS', currency: 'NGN', disbursementType: 'ONE_TIME', category: 'service_work', amount: 5000,
      senderId: 'buyer', recipientId: 'seller', participants: ['buyer', 'seller'] });
    const real = db.client();
    const models: any = real.models;
    const client = { ...real, models: new Proxy({}, { get: (_t, name: string) => name === 'AdminAuditLog' ? failingAudit(how) : models[name] }) };
    const shown = await showServiceCode(client, 'buyer', 'job', 'test-handover-key');
    assert.match(shown.code, /^\d{4}$/);
    assert.deepEqual(failures().map(f => [f.action, f.actorId, f.targetId]), [['serviceCode.issued', 'buyer', 'job']]);
  });

  test(`accepting over the limit still stands when its audit write fails (${how}), and the failure raises the alarm`, async () => {
    const ledger = new Map<string, any>();
    const client = { models: {
      VolumeLedger: { get: async ({ id }: any) => ({ data: ledger.get(id) ?? null }), create: async (r: any) => { ledger.set(r.id, r); return { data: r }; } },
      AdminAuditLog: failingAudit(how),
    } };
    const o = { amount: 30000, fits: 9999, overBy: 20001, allowed: true, tier: 'PHONE', limit: 50000, remaining: 10000 };
    assert.equal(await recordOverLimitAcceptance(client, 'seller', { id: 'a', amount: 30000 }, o as any), true);
    assert.deepEqual(failures().map(f => [f.action, f.actorId, f.targetId]), [['limit.acceptOverLimit', 'seller', 'a']]);
  });
}

test('every function that writes these audit rows has the AUDIT_WRITE_FAILED alarm', () => {
  const backend = readFileSync(new URL('../backend.ts', import.meta.url), 'utf8');
  // growthAction: WhatsApp link, service codes, accept anyway · whatsappAssistant: accept anyway from WhatsApp ·
  // joinAgreement: accept anyway · processPayouts: over-limit holds and releases.
  for (const fn of ['growthAction', 'whatsappAssistant', 'joinAgreement', 'processPayouts']) {
    assert.match(backend, new RegExp(`\\['AUDIT_WRITE_FAILED[A-Z_]*', backend\\.${fn}\\]`), fn);
  }
});
