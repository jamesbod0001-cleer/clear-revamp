import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { whatsappChallenge, verifyWhatsAppSignature, parseWhatsAppEvents, requireWhatsAppReply, waThreadId, waReplyId, whatsappSendFundsReply, WHATSAPP_SEND_FUNDS_ACTOR } from './whatsapp-support';
import { WhatsAppSupportStore, staffChatText } from './whatsapp-support-store';
import { sendMetaWhatsAppSupport } from './meta-whatsapp';
const now = Date.UTC(2026, 10, 13, 12), at = new Date(now - 1000).toISOString();
const source = { WHATSAPP_SUPPORT_ENABLED: 'true', WHATSAPP_PHONE_NUMBER_ID: '123456', WHATSAPP_BUSINESS_ACCOUNT_ID: '654321',
  WHATSAPP_OTP_URL: 'https://graph.facebook.com/v27.0/123456/messages', WHATSAPP_API_KEY: 'test-token',
  WHATSAPP_THREAD_TABLE: 'threads', WHATSAPP_MESSAGE_TABLE: 'messages' };
const inbound = { id: 'wamid.inbound', accountId: '654321', phoneId: '123456', address: '+14695550123', name: 'Customer', text: 'Help please', at };
const tid = waThreadId(inbound.accountId, inbound.phoneId, inbound.address);
const input = { threadId: tid, requestId: 'a'.repeat(32), text: 'How can we help?', actor: 'staff', name: 'Agent', resolve: false };

test('WhatsApp Send Funds only responds to an exact command and returns a testing sign-in link', () => {
  const settings = {
    WHATSAPP_SEND_FUNDS_ENABLED: 'true', AMPLIFY_DATA_BUSINESS_ENV: 'sandbox',
    PUBLIC_WEB_BASE: 'https://testing.cleerpayments.com',
  };
  const reply = whatsappSendFundsReply(' Send Funds ', settings);
  assert.ok(reply);
  const link = new URL(reply.split(' ').at(-1)!);
  assert.equal(link.origin, settings.PUBLIC_WEB_BASE);
  assert.equal(link.pathname, '/login');
  assert.equal(link.searchParams.get('redirect-to'), '/agreements/create_agreement/send');
  assert.equal(whatsappSendFundsReply('How do I send funds?', settings), null);
  // The site comes from PUBLIC_WEB_BASE; a value that isn't a bare https origin gives no link at all.
  assert.equal(whatsappSendFundsReply('send funds', { ...settings, PUBLIC_WEB_BASE: 'http://testing.cleerpayments.com' }), null);
  assert.equal(whatsappSendFundsReply('send funds', { ...settings, PUBLIC_WEB_BASE: 'https://testing.cleerpayments.com/x' }), null);
  assert.equal(whatsappSendFundsReply('send funds', {}), null);
});
function fakeDb() {
  const tables = new Map<string, Map<string, any>>();
  for (const table of ['threads', 'messages']) tables.set(table, new Map());
  let failWrites = false;
  const clone = (x: any) => x === undefined ? undefined : structuredClone(x);
  function check(table: string, id: string, spec: any) {
    const old = tables.get(table)!.get(id);
    if (spec.ConditionExpression === 'attribute_not_exists(id)' ? !!old : spec.ConditionExpression === 'channelRevision = :r' ? old?.channelRevision !== spec.ExpressionAttributeValues[':r'] : false)
      throw Object.assign(new Error('conflict'), { name: 'ConditionalCheckFailedException' });
  }
  const db = { send: async (command: any) => {
    const p = command.input, name = command.constructor.name;
    if (name === 'GetCommand') return { Item: clone(tables.get(p.TableName)!.get(p.Key.id)) };
    if (failWrites) throw new Error('storage outage');
    if (name === 'PutCommand') {
      check(p.TableName, p.Item.id, p); tables.get(p.TableName)!.set(p.Item.id, clone(p.Item)); return {};
    }
    if (name === 'TransactWriteCommand') {
      for (const i of p.TransactItems) { const x = i.Put ?? i.ConditionCheck; check(x.TableName, x.Item?.id ?? x.Key.id, x); }
      for (const i of p.TransactItems) if (i.Put) tables.get(i.Put.TableName)!.set(i.Put.Item.id, clone(i.Put.Item));
      return {};
    }
    throw new Error(`unexpected ${name}`);
  } };
  return { db, tables, setFailWrites: () => { failWrites = true; } };
}
function fixture(deliver?: any) {
  const f = fakeDb(); let sent = 0;
  const send = deliver ?? (async () => { sent++; return { messageId: 'wamid.outbound' }; });
  return { ...f, store: new WhatsAppSupportStore(f.db, source, send, () => now), sent: () => sent };
}
function payload(messages: any[] = [], statuses: any[] = [], phone = '123456', account = '654321') {
  return { object: 'whatsapp_business_account', entry: [{ id: account, changes: [{ field: 'messages', value: {
    messaging_product: 'whatsapp', metadata: { phone_number_id: phone }, messages, statuses,
  } }] }] };
}
test('WhatsApp webhook verifies raw bytes and exact challenge; missing secrets never permit requests', () => {
  const raw = Buffer.from('{"entry": []}'), secret = 's'.repeat(32);
  const signature = 'sha256=' + createHmac('sha256', secret).update(raw).digest('hex');
  assert.equal(verifyWhatsAppSignature(raw, signature, secret), true);
  assert.equal(verifyWhatsAppSignature(Buffer.from('{ "entry": []}'), signature, secret), false);
  assert.equal(verifyWhatsAppSignature(raw, signature, ''), false);
  assert.equal(verifyWhatsAppSignature(raw, 'sha256=oops', secret), false);
  const q = { 'hub.mode': 'subscribe', 'hub.verify_token': secret, 'hub.challenge': '12345' };
  assert.equal(whatsappChallenge(q, secret), '12345');
  assert.equal(whatsappChallenge({ ...q, 'hub.verify_token': 'wrong' }, secret), null);
  assert.equal(whatsappChallenge(q, undefined), null);
});
test('inbound parser isolates account and number, preserves international/BSUID contacts and excludes reactions', () => {
  const m = { id: 'wamid.1', timestamp: String((now - 1000) / 1000), from: '14695550123', type: 'text', text: { body: 'Help' } };
  assert.equal(parseWhatsAppEvents(payload([m]), '654321', '123456', now).messages[0].address, '+14695550123');
  assert.equal(parseWhatsAppEvents(payload([m], [], '999999'), '654321', '123456', now).messages.length, 0);
  assert.equal(parseWhatsAppEvents(payload([m], [], '123456', '999999'), '654321', '123456', now).messages.length, 0);
  const bsuid = { ...m, from: undefined, from_user_id: 'US.123456' };
  assert.equal(parseWhatsAppEvents(payload([bsuid]), '654321', '123456', now).messages[0].address, 'US.123456');
  assert.equal(parseWhatsAppEvents(payload([{ ...m, type: 'reaction' }]), '654321', '123456', now).messages.length, 0);
  assert.equal(parseWhatsAppEvents(payload([{ ...m, timestamp: String((now + 120000) / 1000) }]), '654321', '123456', now).messages.length, 0);
  const media = parseWhatsAppEvents(payload([{ ...m, type: 'image' }]), '654321', '123456', now).messages[0];
  assert.match(media.text, /attachments are not imported/);
});
test('transactional inbound deduplication never reopens a resolved thread on replay; old events do not extend the window', async () => {
  const f = fixture(); await f.store.inbound(inbound);
  assert.equal(f.tables.get('threads')!.get(tid).userId, 'external-whatsapp');
  assert.deepEqual(f.tables.get('threads')!.get(tid).participants, []);
  await f.store.resolve(tid, 'staff', 'Agent');
  await f.store.inbound(inbound);
  assert.equal(f.tables.get('threads')!.get(tid).status, 'RESOLVED');
  await f.store.inbound({ ...inbound, id: 'wamid.older', at: new Date(now - 100000).toISOString() });
  assert.equal(f.tables.get('threads')!.get(tid).status, 'RESOLVED');
  assert.equal(f.tables.get('threads')!.get(tid).lastInboundAt, at);
  await f.store.inbound({ ...inbound, id: 'wamid.newer', at: new Date(now).toISOString() });
  assert.equal(f.tables.get('threads')!.get(tid).status, 'WAITING_HUMAN');
  assert.equal(f.tables.get('messages')!.size, 3);
});
test('concurrent inbound transactions preserve messages and the newest customer timestamp', async () => {
  const f = fixture();
  await Promise.all([f.store.inbound(inbound), f.store.inbound({ ...inbound, id: 'wamid.2', at: new Date(now - 500).toISOString() })]);
  assert.equal(f.tables.get('messages')!.size, 2);
  assert.equal(f.tables.get('threads')!.get(tid).lastInboundAt, new Date(now - 500).toISOString());
});
test('reply requires a durable claim and idempotent request; actor/text reuse cannot bypass it', async () => {
  const f = fixture(); await f.store.inbound(inbound);
  await f.store.reply(input); await f.store.reply(input);
  assert.equal(f.sent(), 1);
  const row = f.tables.get('messages')!.get(waReplyId(tid, input.requestId));
  assert.equal(row.deliveryStatus, 'ACCEPTED');
  await assert.rejects(f.store.reply({ ...input, text: 'changed' }), /does not match/);
  await assert.rejects(f.store.reply({ ...input, actor: 'other-staff' }), /does not match/);
  const broken = fixture(); await broken.store.inbound(inbound); broken.setFailWrites();
  await assert.rejects(broken.store.reply(input), /changed before sending/); assert.equal(broken.sent(), 0);
});

test('automated handoff sends once and keeps the human support queue assignment', async () => {
  const f = fixture();
  await f.store.inbound({ ...inbound, text: 'Send funds' });
  const automatic = { ...input, actor: WHATSAPP_SEND_FUNDS_ACTOR, name: 'Cleer' };
  await f.store.reply(automatic);
  await f.store.reply(automatic);
  assert.equal(f.sent(), 1);
  const thread = f.tables.get('threads')!.get(tid);
  assert.equal(thread.status, 'WAITING_HUMAN');
  assert.equal(thread.assignedAdminId, undefined);
});
test('ambiguous provider failure stays UNKNOWN and the same request is never sent again', async () => {
  let sends = 0;
  const f = fixture(async () => { sends++; throw new Error('provider token must not leak'); });
  await f.store.inbound(inbound);
  await assert.rejects(f.store.reply(input), /acceptance is unconfirmed/);
  await assert.rejects(f.store.reply(input), /will not be sent again/);
  assert.equal(sends, 1);
  assert.equal(f.tables.get('messages')!.get(waReplyId(tid, input.requestId)).deliveryStatus, 'UNKNOWN');
});
test('failure after provider acceptance cannot cause a repeated outbound send', async () => {
  const f = fixture(async () => { f.setFailWrites(); return { messageId: 'wamid.accepted' }; });
  await f.store.inbound(inbound);
  await assert.rejects(f.store.reply(input), /storage outage/);
  await assert.rejects(f.store.reply(input), /will not be sent again/);
});
test('delivery receipts during acceptance cannot regress, and a new customer message prevents concurrent resolution', async () => {
  const f = fixture(async (_to: string, _text: string, id: string) => {
    await f.store.delivery({ id, providerId: 'wamid.outbound', phoneId: '123456', address: inbound.address, status: 'DELIVERED', at });
    await f.store.inbound({ ...inbound, id: 'wamid.new', at: new Date(now).toISOString() });
    return { messageId: 'wamid.outbound' };
  });
  await f.store.inbound(inbound); await f.store.reply({ ...input, resolve: true });
  const id = waReplyId(tid, input.requestId);
  assert.equal(f.tables.get('messages')!.get(id).deliveryStatus, 'DELIVERED');
  assert.equal(f.tables.get('threads')!.get(tid).status, 'HUMAN');
  await f.store.delivery({ id, providerId: 'wamid.outbound', phoneId: '123456', address: inbound.address, status: 'SENT', at });
  assert.equal(f.tables.get('messages')!.get(id).deliveryStatus, 'DELIVERED');
  await f.store.delivery({ id, providerId: 'wamid.other', phoneId: '123456', address: inbound.address, status: 'READ', at });
  assert.equal(f.tables.get('messages')!.get(id).deliveryStatus, 'DELIVERED');
});
test('closed windows, disabled support and wrong account cannot be bypassed by client requests', async () => {
  const thread = { channel: 'WHATSAPP', channelPhoneNumberId: '123456', channelAccountId: '654321', lastInboundAt: at };
  assert.doesNotThrow(() => requireWhatsAppReply(thread, now, source));
  assert.throws(() => requireWhatsAppReply({ ...thread, lastInboundAt: new Date(now - 86400000).toISOString() }, now, source), /window has closed/);
  assert.throws(() => requireWhatsAppReply(thread, now, { ...source, WHATSAPP_SUPPORT_ENABLED: 'false' }), /not enabled/);
  assert.throws(() => requireWhatsAppReply(thread, now, { ...source, WHATSAPP_BUSINESS_ACCOUNT_ID: 'other' }), /does not match/);
  const f = fixture(); await f.store.inbound({ ...inbound, at: new Date(now - 86400000).toISOString() });
  await assert.rejects(f.store.reply(input), /window has closed/); assert.equal(f.sent(), 0);
});
test('support API sends the stored phone/BSUID and opaque id with no automatic retry', async () => {
  for (const to of ['+14695550123', 'US.123456']) {
    const request = (async (_url, init) => {
      const body = JSON.parse(String(init?.body));
      assert.equal(body[to.startsWith('+') ? 'to' : 'recipient'], to);
      assert.equal(body.biz_opaque_callback_data, waReplyId(tid, input.requestId));
      assert.equal(body.text.preview_url, false);
      return Response.json({ messaging_product: 'whatsapp', messages: [{ id: 'wamid.outbound' }] });
    }) as typeof fetch;
    await sendMetaWhatsAppSupport(to, 'Reply', waReplyId(tid, input.requestId), source, request);
  }
});

test('a team member’s first reply says they joined and how to get back to the menu; the inbox keeps their own words', async () => {
  const texts: string[] = [];
  const f = fixture(async (_to: string, text: string) => { texts.push(text); return { messageId: `wamid.${texts.length}` }; });
  await f.store.inbound(inbound);
  await f.store.reply({ ...input, actor: 'staff-ngozi', name: 'Ngozi' });
  await f.store.reply({ ...input, requestId: 'b'.repeat(32), text: 'Can you send a photo?', actor: 'staff-ngozi', name: 'Ngozi' });
  assert.equal(texts[0], '_Ngozi from the Cleer team joined_\n\n*Ngozi · Cleer team*\nHow can we help?\n\n_Type MENU to go back to the Cleer menu_');
  assert.equal(texts[1], '*Ngozi · Cleer team*\nCan you send a photo?');
  assert.equal(f.tables.get('messages')!.get(waReplyId(tid, input.requestId)).text, 'How can we help?');
  // A second team member joining is announced too.
  await f.store.reply({ ...input, requestId: 'c'.repeat(32), text: 'Hi', actor: 'staff-bola', name: 'Bola Ade' });
  assert.match(texts[2], /^_Bola from the Cleer team joined_/);
});

test('automated replies and unusable names go out exactly as written', async () => {
  assert.equal(staffChatText('Hello', '', true), 'Hello');
  assert.equal(staffChatText('Hello', '<script>', true), '_script from the Cleer team joined_\n\n*script · Cleer team*\nHello\n\n_Type MENU to go back to the Cleer menu_');
  assert.equal(staffChatText('x'.repeat(4090), 'Ngozi', true), 'x'.repeat(4090));
  const texts: string[] = [];
  const f = fixture(async (_to: string, text: string) => { texts.push(text); return { messageId: 'wamid.x' }; });
  await f.store.inbound(inbound);
  await f.store.reply({ ...input, actor: 'system:whatsapp-assistant', name: 'Cleer assistant' });
  assert.equal(texts[0], 'How can we help?');
});
