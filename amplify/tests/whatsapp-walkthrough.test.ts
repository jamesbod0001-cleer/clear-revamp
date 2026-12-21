import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { DeleteCommand, DynamoDBDocumentClient, GetCommand, PutCommand, TransactWriteCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { LambdaClient } from '@aws-sdk/client-lambda';
import { FakeDb, installFlutterwave } from '../test-support/fake-backend';
import { hashPin } from '../functions/shared/pin';
import { collectTotal, feeShares } from '../functions/shared/level-perks';
import { naira } from '../functions/shared/wa-bot/deals';
import { dealAlertCard } from '../functions/shared/wa-bot/seller-cards';
import { waThreadId } from '../functions/shared/whatsapp-support';

/**
 * "Cleer on WhatsApp", screen by screen, through the real code: a Termii webhook post goes to the webhook handler,
 * which hands it to the whatsapp-assistant handler (the Lambda the webhook invokes), whose replies go out through the
 * real support store to Termii (captured here). Money and deal steps run the app's own client-write and cancel code on
 * the in-memory FakeDb. Only the network edges are fakes: DynamoDB, Lambda invoke and fetch.
 */

const DEVICE = '01a232a3-99ac-7321-a8d9-dc67bee447f9';
const HOOK_TOKEN = 't'.repeat(40);
const WEB = 'https://testing.cleerpayments.com';
Object.assign(process.env, {
  WHATSAPP_WEBHOOK_ENABLED: 'true', WHATSAPP_PROVIDER: 'termii', WHATSAPP_WEBHOOK_VERIFY_TOKEN: HOOK_TOKEN,
  WHATSAPP_BUSINESS_ACCOUNT_ID: 'termii', WHATSAPP_PHONE_NUMBER_ID: DEVICE, WHATSAPP_SUPPORT_ENABLED: 'true',
  WHATSAPP_TERMII_BASE_URL: 'https://v3.api.termii.com', WHATSAPP_API_KEY: 'k'.repeat(16),
  WHATSAPP_ASSISTANT_ENABLED: 'true', WHATSAPP_ASSISTANT_FUNCTION: 'assistant-fn', WHATSAPP_PIN_PAGE_ENABLED: 'true',
  WHATSAPP_CHAT_NUMBER: '2348140779765', WHATSAPP_MEDIA_BASE: `${WEB}/wa`, PUBLIC_WEB_BASE: WEB,
  AMPLIFY_DATA_BUSINESS_ENV: 'sandbox', CLIENT_WRITE_FUNCTION: 'client-write-fn',
  AI_BUDGET_TABLE: 'kv', WHATSAPP_THREAD_TABLE: 'threads', WHATSAPP_MESSAGE_TABLE: 'messages',
});
console.info = () => {}; // the webhook logs each Termii event's shape
delete process.env.WHATSAPP_SIGNUP_ENABLED; delete process.env.WHATSAPP_RIDER_CHAT_ENABLED; delete process.env.PIN_PEPPER;

// ---------- DynamoDB (document client): just the expressions these stores write ----------
const tables = new Map<string, Map<string, any>>();
const tbl = (name: string) => { if (!tables.has(name)) tables.set(name, new Map()); return tables.get(name)!; };
const failed = (name = 'ConditionalCheckFailedException') => Object.assign(new Error(name), { name });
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
function update(row: any, expr: string, v: Record<string, any>) {
  const next = { ...row };
  const set = /SET (.+?)(?= ADD |$)/.exec(expr)?.[1];
  for (const part of set ? set.split(',') : []) { const [k, val] = part.split('=').map(s => s.trim()); next[k] = v[val]; }
  const add = /ADD (.+?)(?= SET |$)/.exec(expr)?.[1];
  for (const part of add ? add.split(',') : []) { const [k, val] = part.trim().split(/\s+/); next[k] = (next[k] ?? 0) + v[val]; }
  return next;
}
async function dynamo(c: any) {
  const i = c.input;
  if (c instanceof GetCommand) return { Item: structuredClone(tbl(i.TableName).get(i.Key.id)) };
  if (c instanceof PutCommand) {
    if (!holds(i.ConditionExpression, tbl(i.TableName).get(i.Item.id), i.ExpressionAttributeValues)) throw failed();
    tbl(i.TableName).set(i.Item.id, structuredClone(i.Item)); return {};
  }
  if (c instanceof DeleteCommand) {
    if (!holds(i.ConditionExpression, tbl(i.TableName).get(i.Key.id), i.ExpressionAttributeValues)) throw failed();
    tbl(i.TableName).delete(i.Key.id); return {};
  }
  if (c instanceof UpdateCommand) {
    const old = tbl(i.TableName).get(i.Key.id);
    if (!holds(i.ConditionExpression, old, i.ExpressionAttributeValues)) throw failed();
    const next = update(old ?? { id: i.Key.id }, i.UpdateExpression, i.ExpressionAttributeValues ?? {});
    tbl(i.TableName).set(i.Key.id, next); return { Attributes: structuredClone(next) };
  }
  if (c instanceof TransactWriteCommand) {
    for (const item of i.TransactItems) {
      const op = item.Put ?? item.ConditionCheck;
      const id = item.Put ? op.Item.id : op.Key.id;
      if (!holds(op.ConditionExpression, tbl(op.TableName).get(id), op.ExpressionAttributeValues)) throw failed('TransactionCanceledException');
    }
    for (const item of i.TransactItems) if (item.Put) tbl(item.Put.TableName).set(item.Put.Item.id, structuredClone(item.Put.Item));
    return {};
  }
  throw new Error(`fake DynamoDB: unsupported ${c.constructor.name}`);
}
(DynamoDBDocumentClient.prototype as any).send = function (c: any) { return dynamo(c); };

// ---------- The app's data (FakeDb) and the two Lambdas the chat invokes ----------
const db = new FakeDb();
(globalThis as any).__fakeClient = db.client();
const { handler: webhook } = await import('../functions/whatsapp-webhook/handler');
const { handler: assistant } = await import('../functions/whatsapp-assistant/handler');
const { handler: clientWrite } = await import('../functions/client-write/handler');
const { whatsAppLinkAction } = await import('../functions/shared/wa-bot/link-actions');
const { WhatsAppSupportStore } = await import('../functions/shared/whatsapp-support-store');
const assistantResults: any[] = [];
(LambdaClient.prototype as any).send = async function (c: any) {
  const event = JSON.parse(Buffer.from(c.input.Payload).toString('utf8'));
  if (c.input.FunctionName === 'assistant-fn') { assistantResults.push(await (assistant as any)(event, {}, () => {})); return { StatusCode: 202 }; }
  if (c.input.FunctionName === 'client-write-fn') {
    try { return { Payload: Buffer.from(JSON.stringify(await (clientWrite as any)(event))) }; }
    catch (e: any) { return { FunctionError: 'Unhandled', Payload: Buffer.from(JSON.stringify({ errorMessage: String(e?.message ?? e) })) }; }
  }
  return {};
};

// ---------- Termii: what reaches the customer's phone ----------
type Sent = { to: string; text: string; buttons: { id: string; title: string }[]; rows: { id: string; title: string; description?: string }[];
  kind: 'text' | 'buttons' | 'list' | 'image'; header?: string; footer?: string; button?: string; image?: string; raw: any };
let outbox: Sent[] = [];
const flw = installFlutterwave({ accountName: 'ADAEZE OKAFOR' });
const flwFetch = globalThis.fetch;
globalThis.fetch = (async (url: string, init?: RequestInit) => {
  if (!String(url).startsWith('https://v3.api.termii.com/')) return flwFetch(url, init);
  const b = JSON.parse(String(init?.body));
  outbox.push({ to: `+${b.phone_number}`, raw: b, header: b.header_text, footer: b.footer_text, button: b.button_text, image: b.media_url,
    kind: b.type === 'image' ? 'image' : b.interactive_type === 'button' ? 'buttons' : b.interactive_type === 'list' ? 'list' : 'text',
    text: b.content ?? b.body_text ?? b.caption ?? '', buttons: b.buttons ?? [], rows: (b.sections ?? []).flatMap((s: any) => s.rows) });
  return new Response(JSON.stringify({ code: 'ok', message_id: `tm${outbox.length}` }), { status: 200 });
}) as typeof fetch;
void flw;

// ---------- People and deals (amounts deliberately not the design's, so a copied literal would show) ----------
const TUNDE = 'user-tunde-0001', ADAEZE = 'user-adaeze-0002', STRANGER = 'user-stranger-03';
const TUNDE_WA = '+2348031230142', ADAEZE_WA = '+2348035550519', NEW_WA = '+2348099990001';
const PIN = '482913';
const iso = (days: number) => new Date(Date.now() + days * 86400_000).toISOString();
let seq = 0;
function seedWorld() {
  db.tables.clear(); tables.clear(); outbox = []; assistantResults.length = 0;
  db.seed('User', { id: TUNDE, firstName: 'Tunde', lastName: 'Adeyemi', phoneNumber: TUNDE_WA, isPhoneVerified: true, kycTier: 'PHONE', lifetimeVolume: 0, reservedVolume: 0, trustScore: 80, completedCount: 3 });
  db.seed('User', { id: ADAEZE, firstName: 'Adaeze', lastName: 'Okafor', phoneNumber: ADAEZE_WA, isPhoneVerified: true, kycTier: 'NIN', lifetimeVolume: 0, reservedVolume: 0, trustScore: 80, completedCount: 5 });
  db.seed('User', { id: STRANGER, firstName: 'Sam', lastName: 'Other', kycTier: 'PHONE', lifetimeVolume: 0, reservedVolume: 0 });
  db.seed('PayoutDestination', { accountNumber: '0123457731', bankCode: '057', bankName: 'Zenith Bank', accountName: 'ADAEZE OKAFOR', userId: ADAEZE, updatedAt: iso(-3) });
  db.seed('PayoutDestination', { accountNumber: '2210098812', bankCode: '058', bankName: 'Guaranty Trust Bank', accountName: 'TUNDE ADEYEMI', userId: TUNDE, updatedAt: iso(-2) });
  db.seed('UserPin', { id: TUNDE, hash: hashPin(PIN, ''), attempts: 0 });
  const base = { currency: 'NGN', disbursementType: 'ONE_TIME', category: 'physical_goods', initiatorRole: 'SENDER', feeBearer: 'SENDER' };
  const deal = (id: string, over: any) => db.seed('Agreement', { id, ...base, createdAt: iso(-10 + seq++), ...over,
    participants: [over.senderId, over.recipientId].filter(Boolean), initiatorId: over.initiatorId ?? over.senderId ?? over.recipientId });
  // Tunde's deals, as on "My deals": one ready to release, one he sells awaiting payment, one in progress, one disputed.
  deal('deal-phone-0001', { shortCode: '7KQ3-M4PE', description: 'iPhone 13, 128 GB, Midnight', amount: 437_500, status: 'READY_FOR_RELEASE',
    senderId: TUNDE, recipientId: ADAEZE, recipientAccountNumber: '0123457731', recipientBankCode: '057', expectedReleaseDate: '2026-12-14' });
  deal('deal-sofa-00002', { shortCode: '9HT4-B7XB', description: 'Sofa set, 3 seats', amount: 176_000, status: 'AWAITING_FUNDING', initiatorRole: 'RECIPIENT',
    senderId: ADAEZE, recipientId: TUNDE, initiatorId: TUNDE, recipientAccountNumber: '2210098812', recipientBankCode: '058', acceptedAt: iso(-1) });
  deal('deal-logo-00003', { shortCode: '4RW9-K2NF', description: 'Logo design', amount: 41_250, status: 'IN_PROGRESS', category: 'service_work',
    senderId: TUNDE, recipientId: ADAEZE, recipientAccountNumber: '0123457731', recipientBankCode: '057' });
  deal('deal-shoe-00004', { shortCode: '2LD6-V9QD', description: 'Sneakers, size 43', amount: 37_900, status: 'DISPUTED',
    senderId: TUNDE, recipientId: ADAEZE, recipientAccountNumber: '0123457731', recipientBankCode: '057' });
  // A deal between two other people: its id must never work in Tunde's chat.
  deal('deal-other-0005', { shortCode: 'ZZZZ-1111', description: 'Not yours', amount: 99_000, status: 'READY_FOR_RELEASE', senderId: STRANGER, recipientId: ADAEZE });
}
const connect = (number: string, userId: string) => {
  tbl('kv').set(`WALINK#NUM#${number}`, { id: `WALINK#NUM#${number}`, userId, status: 'ACTIVE', linkedAt: iso(0) });
  tbl('kv').set(`WALINK#USER#${userId}`, { id: `WALINK#USER#${userId}`, number, linkedAt: iso(0) });
};
const deal = (id: string) => db.table('Agreement').get(id)!;

// ---------- Talking to the chat ----------
let mid = 0;
async function post(number: string, message: string) {
  const body = JSON.stringify({ type: 'inbound', channel: 'whatsapp', receiver: DEVICE, sender: number.slice(1), messageId: `m${++mid}`,
    message, receivedAt: new Date().toISOString(), senderName: 'Tunde A' });
  const r = await (webhook as any)({ requestContext: { http: { method: 'POST' } }, headers: {}, body, isBase64Encoded: false, queryStringParameters: { token: HOOK_TOKEN } });
  assert.equal(r.statusCode, 200, `webhook answered ${r.statusCode} ${r.body}`);
}
/** What the customer sees after this message: every Termii post to their number. */
async function say(number: string, text: string) { const from = outbox.length; await post(number, text); return outbox.slice(from).filter(s => s.to === number); }
/** A tapped button or list row, exactly as Termii hands it over. */
async function tap(number: string, id: string, title = 'x') { return say(number, `Type: button_reply | Title: ${title} | ID: ${id}`); }
const ids = (s: Sent | undefined) => [...(s?.buttons ?? []), ...(s?.rows ?? [])].map(o => o.id);
const titles = (s: Sent | undefined) => [...(s?.buttons ?? []), ...(s?.rows ?? [])].map(o => o.title);
const last = (out: Sent[]) => out.at(-1)!;
const words = (out: Sent[]) => out.map(s => s.text).join('\n');
const FALLBACK = /didn’t understand|didn't understand|couldn’t find|isn’t available|went wrong|That didn’t work/i;
const threadOf = (n: string) => tbl('threads').get(waThreadId('termii', DEVICE, n));
const MAIN = ['wa_deals', 'wa_start', 'wa_more'];
/** Every link the chat sends points at this environment's own Cleer site (or the Cleer chat itself), never elsewhere. */
function linksAreCleer(out: Sent[]) {
  for (const s of out) {
    for (const url of `${s.text} ${s.image ?? ''}`.match(/https?:\/\/[^\s)*_]+/g) ?? []) assert.ok(url.startsWith(`${WEB}/`), `unexpected link ${url}`);
    // Nothing in chat asks for a PIN, password or card; it only says that we never ask.
    assert.doesNotMatch(s.text, /\b(enter|type|send|reply with|share)\b[^.\n]{0,30}\b(pin|password|card number|cvv|bvn)\b/i, s.text);
  }
}

beforeEach(() => { seedWorld(); });

test('01 first message · an unconnected number gets the welcome card and a one-time connect link, and taps do nothing', async () => {
  const out = await say(TUNDE_WA, 'Hi Cleer');
  assert.equal(out[0].kind, 'image', 'the Welcome to Cleer card');
  assert.equal(out[0].image, `${WEB}/wa/wa-welcome.png`);
  assert.match(out[0].text, /^\*Welcome to Cleer\*\nBuy and sell with anyone, safely\./);
  const link = /https:\/\/testing\.cleerpayments\.com\/w\/([A-Za-z0-9_-]{20,})/.exec(out[0].text);
  assert.ok(link, 'Connect your account link');
  assert.match(out[0].text, /New to Cleer\? The same link lets you sign up\./);
  assert.match(out[0].text, /Link valid for 15 minutes · Reply AGENT for help/);
  linksAreCleer(out);
  // Not connected: a deal button (say from an old message) only gets the connect link again, and nothing runs.
  const tapped = await tap(TUNDE_WA, 'wa_act:release:deal-phone-0001', 'Confirm & release');
  assert.match(tapped[0].text, /\/w\/[A-Za-z0-9_-]{20,}/);
  assert.equal(deal('deal-phone-0001').status, 'READY_FOR_RELEASE');
  assert.equal([...tbl('kv').keys()].filter(k => k.startsWith('WAPIN#')).length, 0);
  // AGENT works before connecting too.
  assert.match(words(await say(TUNDE_WA, 'AGENT')), /A Cleer team member will reply here/);
});

test('02 → 03 connect in the app, then the connected main menu arrives in the chat; typed numbers and "hi" work', async () => {
  const first = await say(TUNDE_WA, 'Hi Cleer');
  const token = /\/w\/([A-Za-z0-9_-]{20,})/.exec(first[0].text)![1];
  const me = db.table('User').get(TUNDE);
  // WA-Connect: the preview the app shows, then Connect, run as the signed-in Cleer account.
  const preview: any = await whatsAppLinkAction(db.client(), me, TUNDE, 'whatsAppLinkPreview', { token });
  assert.deepEqual(preview, { maskedNumber: '+23480•••42', matchesVerifiedPhone: true, alreadyLinkedToYou: false });
  const before = outbox.length;
  assert.deepEqual(await whatsAppLinkAction(db.client(), me, TUNDE, 'linkWhatsApp', { token }), { linked: true, maskedNumber: '+23480•••42' });
  // Connect invoked the assistant ("linked"), which greeted the number with the menu: WA-Chat-Menu, first message.
  const welcome = outbox.slice(before);
  assert.equal(welcome.length, 1);
  assert.equal(welcome[0].kind, 'buttons');
  assert.equal(welcome[0].header, 'Cleer');
  assert.match(welcome[0].text, /^✅ \*WhatsApp connected\*\nThis number is now connected to your Cleer account\./);
  assert.match(welcome[0].text, /We never ask for your PIN or card details in chat/);
  assert.equal(welcome[0].footer, 'Cleer · Payment held safely until delivery');
  assert.deepEqual(ids(welcome[0]), MAIN);
  assert.deepEqual(titles(welcome[0]), ['My deals', 'Start a deal', 'More']);
  // The link is used up.
  await assert.rejects(whatsAppLinkAction(db.client(), me, STRANGER, 'linkWhatsApp', { token }), /NOT_AVAILABLE/);
  assert.deepEqual(await whatsAppLinkAction(db.client(), me, TUNDE, 'whatsAppStatus', {}), { linked: true, maskedNumber: '+23480•••42', chatNumber: '2348140779765' });

  // "hi" later: the menu with the name from the Cleer account (not the WhatsApp profile name).
  const hi = await say(TUNDE_WA, 'hi');
  assert.equal(hi.length, 1);
  assert.match(hi[0].text, /^Hi Tunde, what would you like to do\?/);
  assert.deepEqual(ids(hi[0]), MAIN);
  // A typed number picks the same option a tap would: 1 = My deals, 2 = Start a deal, 3 = More.
  assert.match((await say(TUNDE_WA, '1'))[0].text, /^\*Your deals\* \(4\)/);
  await say(TUNDE_WA, 'menu');
  assert.match((await say(TUNDE_WA, '2'))[0].text, /^\*Start a new deal\*/);
  await say(TUNDE_WA, 'menu');
  assert.match((await say(TUNDE_WA, '3'))[0].text, /^\*More options\*/);
});

test('04 my deals and one deal · the list and the deal card come from the records; each button leads on', async () => {
  connect(TUNDE_WA, TUNDE);
  const list = last(await tap(TUNDE_WA, 'wa_deals', 'My deals'));
  assert.equal(list.kind, 'list');
  assert.equal(list.button, 'View deals');
  assert.match(list.text, /^\*Your deals\* \(4\)\nTap a deal to see its details and next step\./);
  const phone = deal('deal-phone-0001');
  // Open deals first, newest first; the other people's deal is not there.
  assert.deepEqual(ids(list), ['wa_deal:deal-shoe-00004', 'wa_deal:deal-logo-00003', 'wa_deal:deal-sofa-00002', 'wa_deal:deal-phone-0001']);
  const row = list.rows.find(r => r.id === `wa_deal:${phone.id}`)!;
  assert.equal(row.title, `${phone.shortCode} · ${naira(phone.amount)}`);
  assert.equal(row.description, `Buying: ${phone.description} · Delivered · ready to release`);
  assert.match(list.rows.find(r => r.id === 'wa_deal:deal-sofa-00002')!.description!, /^Selling: Sofa set, 3 seats · Waiting for payment$/);
  assert.match(list.rows.find(r => r.id === 'wa_deal:deal-shoe-00004')!.description!, /Problem reported$/);

  // A typed number picks a row: 4 = the phone deal.
  const card = last(await say(TUNDE_WA, '4'));
  assert.equal(card.kind, 'buttons');
  assert.equal(card.header, `Deal ${phone.shortCode}`);
  assert.equal(card.text, [`*${phone.description}*`, `${phone.shortCode} · You are buying`, '', `Amount: *${naira(phone.amount)}*`,
    'Status: 📦 Delivered · ready to release', 'Expected by: 14 Dec 2026', '', '*Next step:* choose below.'].join('\n'));
  assert.deepEqual(titles(card), ['Confirm & release', 'Report a problem', 'Main menu']);
  assert.deepEqual(ids(card), [`wa_act:release:${phone.id}`, `wa_act:problem:${phone.id}`, 'wa_menu']);
  // Main menu, typed as 3.
  assert.deepEqual(ids(last(await say(TUNDE_WA, '3'))), MAIN);
  // A deal code typed on its own opens that deal.
  assert.equal(last(await say(TUNDE_WA, phone.shortCode.toLowerCase())).header, `Deal ${phone.shortCode}`);

  // Every other deal's card offers only real next steps, and each of those taps answers with its own screen.
  const sofa = last(await tap(TUNDE_WA, 'wa_deal:deal-sofa-00002'));
  assert.match(sofa.text, /9HT4-B7XB · You are selling/);
  assert.deepEqual(ids(sofa), ['wa_act:remind:deal-sofa-00002', 'wa_menu']);
  assert.match(words(await tap(TUNDE_WA, 'wa_act:remind:deal-sofa-00002', 'Send a reminder')), /^Reminder sent for 9HT4-B7XB\.$/);
  const logo = last(await tap(TUNDE_WA, 'wa_deal:deal-logo-00003'));
  assert.deepEqual(ids(logo), ['wa_act:track:deal-logo-00003', 'wa_act:problem:deal-logo-00003', 'wa_menu']);
  const track = words(await tap(TUNDE_WA, 'wa_act:track:deal-logo-00003', 'Track delivery'));
  assert.match(track, /^\*Delivery · 4RW9-K2NF\*\nStatus: Paid · in progress\n\n\*Live tracking:\*\nhttps:\/\/testing\.cleerpayments\.com\/agreements\/details\/deal-logo-00003\?tab=delivery$/);
  const shoe = last(await tap(TUNDE_WA, 'wa_deal:deal-shoe-00004'));
  assert.deepEqual(ids(shoe), ['wa_act:agent:deal-shoe-00004', 'wa_menu']);
  assert.match(words(await tap(TUNDE_WA, 'wa_act:agent:deal-shoe-00004', 'Talk to the team')), /A person at Cleer will review \*2LD6-V9QD\* and reply here/);
  assert.equal(threadOf(TUNDE_WA).status, 'WAITING_HUMAN');
});

test('05 start a deal · a seller answers each step (taps and typed numbers), and the app’s createAgreement makes the deal', async () => {
  connect(ADAEZE_WA, ADAEZE);
  // A deal this size is above a personal account's daily limit (₦50,000, or ₦200,000 with NIN and BVN): she sells as a verified business.
  db.seed('User', { ...db.table('User').get(ADAEZE), kycTier: 'BUSINESS' });
  const start = last(await tap(ADAEZE_WA, 'wa_start', 'Start a deal'));
  assert.match(start.text, /^\*Start a new deal\*/);
  assert.deepEqual(ids(start), ['wa_c_role:seller', 'wa_c_role:buyer', 'wa_c_cancel']);
  assert.match(last(await tap(ADAEZE_WA, 'wa_c_role:seller', 'I’m selling')).text, /^_Step 1 of 7_\n\*What is the deal for\?\*/);
  const cat = last(await say(ADAEZE_WA, 'Dining table, 6 chairs'));
  assert.deepEqual(ids(cat), ['wa_c_cat:physical_goods', 'wa_c_cat:service_work', 'wa_c_cancel']);
  // Typed number for "Goods".
  const amountQ = last(await say(ADAEZE_WA, '1'));
  assert.match(amountQ.text, /^_Step 3 of 7_\n\*How much is it\?\*\nType the price in naira/);
  assert.match(amountQ.text, /Reply BACK to change your last answer, or CANCEL to stop\./);
  const amount = 236_400;
  const fee = last(await say(ADAEZE_WA, '236,400'));
  const expectedFee = feeShares(amount, 'SENDER').buyer;
  assert.equal(fee.text, `_Step 4 of 7_\n*Who pays the Cleer fee?*\nThe fee on ${naira(amount)} is *${naira(expectedFee)}*.`);
  assert.deepEqual(titles(fee), ['Buyer pays', 'Split 50/50', 'Seller pays']);
  // Typed 1 = Buyer pays.
  assert.match(last(await say(ADAEZE_WA, '1')).text, /^_Step 5 of 7_\n\*What is the buyer’s phone number\?\*/);
  const days = last(await say(ADAEZE_WA, '0803 123 0142'));
  assert.deepEqual(ids(days), ['wa_c_days:3', 'wa_c_days:7', 'wa_c_days:14', 'wa_c_days:30']);
  const payout = last(await tap(ADAEZE_WA, 'wa_c_days:3', 'Within 3 days'));
  assert.equal(payout.kind, 'list');
  assert.deepEqual(payout.rows.map(r => [r.id, r.title, r.description]), [['wa_c_payout:0', 'Zenith Bank', '•••• 7731 · ADAEZE OKAFOR']]);
  const review = last(await say(ADAEZE_WA, '1'));
  const deliverBy = new Date(Date.now() + 3600_000 + 3 * 86400_000).toISOString().slice(0, 10);
  assert.equal(review.text, ['*Review your deal*', '', 'Selling: Dining table, 6 chairs (Goods)', `Price: ${naira(amount)}`,
    `Cleer fee: ${naira(expectedFee)} (buyer pays)`, `Buyer pays: *${naira(amount + expectedFee)}*`, `Seller receives: *${naira(amount)}*`,
    'Buyer’s phone: +234803 ••• 0142', `Deliver by: ${new Date(`${deliverBy}T12:00:00Z`).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' })}`,
    'Paid into: Zenith Bank •••• 7731 (ADAEZE OKAFOR)', '', 'Tap *Create deal* to send it.'].join('\n'));
  assert.deepEqual(titles(review), ['Create deal', 'Cancel']);
  const done = await tap(ADAEZE_WA, 'wa_c_create', 'Create deal');
  const made = db.rows('Agreement').find((a: any) => a.description === 'Dining table, 6 chairs');
  assert.ok(made, 'the deal exists in the records');
  assert.equal(made.amount, amount); assert.equal(made.recipientId, ADAEZE); assert.equal(made.feeBearer, 'SENDER');
  assert.equal(made.invitedPhone, TUNDE_WA); assert.equal(made.status, 'AWAITING_FUNDING'); assert.equal(made.expectedReleaseDate, deliverBy);
  assert.equal(done[0].kind, 'image');
  assert.equal(done[0].image, `${WEB}/wa/wa-created.png`);
  assert.match(done[0].text, new RegExp(`^\\*Deal ${made.shortCode} created\\*\\nThe buyer \\(\\+234803 ••• 0142\\) pays \\*${naira(amount + expectedFee)}\\*`));
  assert.match(done[0].text, new RegExp(`${WEB}/a/${made.shortCode}`));
  linksAreCleer(done);
  // The conversation is back at the menu: "hi" shows it.
  assert.deepEqual(ids(last(await say(ADAEZE_WA, 'hi'))), MAIN);
  // The app's own rules still apply: an account over its limit is told why, with the app link, and nothing is made.
  db.seed('User', { ...db.table('User').get(ADAEZE), kycTier: 'PHONE' });
  await tap(ADAEZE_WA, 'wa_start');
  for (const step of ['wa_c_role:seller', 'Speaker', 'wa_c_cat:physical_goods', '95000', 'wa_c_fee:SPLIT', '08031230142', 'wa_c_days:7', 'wa_c_payout:0'])
    await (step.startsWith('wa_') ? tap(ADAEZE_WA, step) : say(ADAEZE_WA, step));
  const refused = words(await tap(ADAEZE_WA, 'wa_c_create'));
  assert.match(refused, /^The deal wasn’t created: Your account can pay or be paid .+ Verify your NIN to continue\.\nYou can try again in Cleer: https:\/\/testing\.cleerpayments\.com\/agreements\/create_agreement\/send$/);
  assert.equal(db.rows('Agreement').filter((r: any) => r.description === 'Speaker').length, 0);
  // Cancel works from the first question.
  await tap(ADAEZE_WA, 'wa_start');
  assert.match(words(await tap(ADAEZE_WA, 'wa_c_cancel', 'Cancel')), /^\*Cancelled\*\nNothing was created\./);
});

test('06 pay, then held · the buyer’s pay link and total come from the deal; the paid alert’s buttons work', async () => {
  connect(TUNDE_WA, TUNDE);
  const a = db.seed('Agreement', { ...deal('deal-phone-0001'), status: 'AWAITING_FUNDING' });
  const card = last(await tap(TUNDE_WA, `wa_deal:${a.id}`));
  assert.deepEqual(ids(card), [`wa_act:pay:${a.id}`, `wa_act:decline:${a.id}`, 'wa_menu']);
  const pay = await tap(TUNDE_WA, `wa_act:pay:${a.id}`, 'Pay now');
  const total = collectTotal(a as any);
  assert.equal(pay[0].kind, 'image'); assert.equal(pay[0].image, `${WEB}/wa/wa-pay.png`);
  // WA-Chat-Pay: one message, the card on top; "Pay securely:" then the total the checkout collects and its link.
  assert.ok(pay[0].text.startsWith(`*Pay safely through Cleer*\nPay for deal *${a.shortCode}*\nYour payment is held safely, not sent to the seller`));
  assert.ok(pay[0].text.includes(`*Pay securely:*\nPay ${naira(total)} on Cleer: ${WEB}/agreements/details/${a.id}?action=pay`));
  linksAreCleer(pay);
  assert.equal(deal(a.id).status, 'AWAITING_FUNDING', 'paying in chat moves nothing: it is a link');
  // More → Pay for a deal lists only deals waiting for this buyer's payment.
  await tap(TUNDE_WA, 'wa_more');
  const pick = last(await say(TUNDE_WA, '3'));
  assert.deepEqual(ids(pick), [`wa_act:pay:${a.id}`]);

  // The payment lands (FUNDED). The buyer's "Paid · held safely" alert, then its buttons.
  db.seed('Agreement', { ...a, status: 'FUNDED' });
  const alert = dealAlertCard({ userId: TUNDE, heading: 'Funds Secured', entityId: a.id }, { deal: deal(a.id), otherName: 'Adaeze Okafor' })!;
  assert.equal(alert.body, `🛡️ *Paid · held safely*\n${a.shortCode} · ${a.description}\nWe’re holding ${naira(a.amount)}. Adaeze can see it’s paid and will send the item. Nothing is released until you confirm delivery.`);
  const [trackId, cancelId, problemId] = alert.kind === 'buttons' ? alert.options.map(o => o.id) : [];
  assert.match(words(await tap(TUNDE_WA, trackId, 'Track delivery')), new RegExp(`\\?tab=delivery$`));
  // "Cancel my order" asks first: nobody cancels alone after paying, and the fee is not refunded.
  assert.match(words(await tap(TUNDE_WA, cancelId, 'Cancel my order')), /^\*Cancel this order\?\*\nIt has not been sent yet\. If the seller agrees, you get your money back\. The Cleer fee is not refunded/);
  const prob = words(await tap(TUNDE_WA, problemId, 'Report a problem'));
  assert.match(prob, new RegExp(`review \\*${a.shortCode}\\*`));
  assert.match(prob, /We’ve paused the payment while we look into it, so the seller cannot receive it\./);
  assert.equal(deal(a.id).autoReleaseBlocked, true);
  // "On its way" alert: one Track button.
  const way = dealAlertCard({ userId: TUNDE, heading: 'Courier collected the parcel', supportingText: 'GIG Logistics has collected the item from the seller.', entityId: a.id }, { deal: deal(a.id) })!;
  assert.deepEqual(way.kind === 'buttons' && way.options.map(o => o.id), [`wa_act:track:${a.id}`]);
});

test('07 what the seller gets · New deal → Accept / Decline / Main menu, Paid → Track / Problem, Paid out → Get receipt', async () => {
  connect(ADAEZE_WA, ADAEZE);
  await say(ADAEZE_WA, 'hi'); // an open chat: alerts come with buttons only while it is
  const offer = db.seed('Agreement', { id: 'deal-new-000006', shortCode: '5MN2-P8QR', description: 'Camera, Canon R50', amount: 512_300, currency: 'NGN',
    disbursementType: 'ONE_TIME', category: 'physical_goods', initiatorRole: 'SENDER', initiatorId: TUNDE, senderId: TUNDE, recipientId: ADAEZE,
    participants: [TUNDE, ADAEZE], status: 'AWAITING_RECIPIENT', feeBearer: 'SENDER', recipientAccountNumber: '0123457731', recipientBankCode: '057', createdAt: iso(0) });
  const ctx = { deal: offer, otherName: 'Tunde Adeyemi' };
  const fresh = dealAlertCard({ userId: ADAEZE, heading: 'Agreement Received', entityId: offer.id }, ctx)!;
  assert.equal(fresh.kind === 'buttons' && fresh.header, `Deal ${offer.shortCode}`);
  assert.equal(fresh.body, `⏳ *New deal · ${offer.shortCode}*\nTunde Adeyemi wants to pay you *${naira(offer.amount)}* for ${offer.description}.\nDon’t send anything until the money is held safely.`);
  assert.deepEqual(fresh.kind === 'buttons' && fresh.options.map(o => o.title), ['Accept deal', 'Decline', 'Main menu']);
  // Accept runs the app's acceptAsSeller as Adaeze.
  const accepted = words(await tap(ADAEZE_WA, `wa_act:accept:${offer.id}`, 'Accept deal'));
  assert.equal(accepted, `✅ You accepted ${offer.shortCode}. We’ll tell you on WhatsApp when the buyer pays. Don’t send the item before then.`);
  assert.equal(deal(offer.id).status, 'AWAITING_FUNDING');
  // Tapping Accept again later is refused politely, with the deal's real state.
  assert.equal(words(await tap(ADAEZE_WA, `wa_act:accept:${offer.id}`)).split('\n')[0], 'That isn’t available any more. The deal is now: Waiting for payment.');
  // Main menu from the alert.
  assert.deepEqual(ids(last(await tap(ADAEZE_WA, 'wa_menu', 'Main menu'))), MAIN);

  // Paid: Track delivery / Report a problem.
  db.seed('Agreement', { ...deal(offer.id), status: 'FUNDED' });
  const paid = dealAlertCard({ userId: ADAEZE, heading: 'Check your payment in Cleer', entityId: offer.id }, { deal: deal(offer.id), otherName: 'Tunde Adeyemi' })!;
  assert.equal(paid.body, `🛡️ *PAID · held safely*\nTunde paid *${naira(offer.amount)}* for ${offer.shortCode}, confirmed by the bank. It’s locked for you.\nTrust this message, never a screenshot. Pack it and send it now; you’re paid when Tunde confirms.`);
  assert.match(words(await tap(ADAEZE_WA, `wa_act:track:${offer.id}`, 'Track delivery')), /\?tab=delivery$/);

  // Paid out: the alert goes out when the buyer releases (PROCESSING_RELEASE); its Get receipt must work then.
  db.seed('Agreement', { ...deal(offer.id), status: 'PROCESSING_RELEASE' });
  const out = dealAlertCard({ userId: ADAEZE, heading: 'Item Received', entityId: offer.id }, { deal: deal(offer.id), otherName: 'Tunde Adeyemi' })!;
  assert.equal(out.body, `🎉 *You’ve been paid · ${offer.shortCode}*\nTunde confirmed delivery. Your payment is on its way to Zenith Bank •••• 7731.\nSend *SELL* for your next sale.`);
  const receipt = words(await tap(ADAEZE_WA, `wa_act:receipt:${offer.id}`, 'Get receipt'));
  assert.equal(receipt, `*Receipt · ${offer.shortCode}*\n${WEB}/agreements/details/${offer.id}?action=receipt`);
  db.seed('Agreement', { ...deal(offer.id), status: 'RELEASED' });
  assert.equal(words(await tap(ADAEZE_WA, `wa_act:receipt:${offer.id}`, 'Get receipt')), receipt);

  // Decline on a fresh offer asks first, then runs the app's own decline.
  const other = db.seed('Agreement', { ...offer, id: 'deal-new-000007', shortCode: '6PQ3-R9ST', status: 'AWAITING_RECIPIENT', acceptedAt: undefined });
  const ask = last(await tap(ADAEZE_WA, `wa_act:decline:${other.id}`, 'Decline'));
  assert.match(ask.text, /^\*Decline this deal\?\*\nThis can’t be undone\./);
  assert.deepEqual(ids(ask), [`wa_do:decline:${other.id}`, `wa_deal:${other.id}`]);
  assert.equal(last(await say(ADAEZE_WA, '2')).header, `Deal ${other.shortCode}`, 'typed 2 = No, go back');
  await tap(ADAEZE_WA, `wa_act:decline:${other.id}`);
  assert.match(words(await tap(ADAEZE_WA, `wa_do:decline:${other.id}`, 'Yes, decline')), new RegExp(`^Deal ${other.shortCode} was declined`));
  assert.ok(['REJECTED', 'CANCELLED'].includes(deal(other.id).status));
});

test('08 → 09 confirm and release · the one-time link opens the secure PIN page; the PIN goes to releaseFunds; the chat says so', async () => {
  connect(TUNDE_WA, TUNDE);
  const a = deal('deal-phone-0001');
  await tap(TUNDE_WA, `wa_deal:${a.id}`);
  const rel = await say(TUNDE_WA, '1'); // typed 1 = Confirm & release
  assert.equal(rel[0].kind, 'image'); assert.equal(rel[0].image, `${WEB}/wa/wa-release.png`);
  const text = rel[0].text;
  assert.match(text, new RegExp(`^\\*Confirm delivery · ${a.shortCode}\\*\\nIf everything arrived as agreed, release \\*${naira(a.amount)}\\* to the seller\\. You’ll confirm with your Cleer PIN on a secure Cleer page\\.`));
  assert.match(text, /_Link works once, for 10 minutes\. Never share it\._\nSomething wrong\? Don’t release\. Reply \*PROBLEM\* instead\.$/);
  linksAreCleer(rel);
  const token = new RegExp(`${WEB}/w/pin/([A-Za-z0-9_-]{20,})`).exec(text)![1];
  assert.equal(deal(a.id).status, 'READY_FOR_RELEASE', 'the chat never releases by itself');

  const page = async (action: string, payload: any = {}) => JSON.parse(await (assistant as any)({ fieldName: 'whatsAppPinAction', arguments: { token, action, payload } }, {}, () => {}));
  // WA-Pin: deal, item, the seller's name from the app, the amount, Back to WhatsApp and Use the Cleer app instead.
  const view = await page('view');
  assert.deepEqual(view, { action: 'release', shortCode: a.shortCode, item: a.description, amount: naira(a.amount), chatLink: 'https://wa.me/2348140779765',
    step: 'enter', locked: false, seller: 'Adaeze Okafor', appLink: `${WEB}/agreements/details/${a.id}?action=release` });
  // The "I have the item" box must be ticked, and a wrong PIN is refused by the app's own check.
  await assert.rejects(page('release', { pin: PIN }), /CONFIRM_ITEM/);
  await assert.rejects(page('release', { pin: '111222', haveItem: true }), /PIN_WRONG|PIN_INCORRECT|wrong/i);
  assert.equal(deal(a.id).status, 'READY_FOR_RELEASE');
  const before = outbox.length;
  assert.deepEqual(await page('release', { pin: PIN, haveItem: true }), { action: 'release', shortCode: a.shortCode, item: a.description, amount: naira(a.amount),
    chatLink: 'https://wa.me/2348140779765', step: 'done' });
  assert.equal(deal(a.id).status, 'PROCESSING_RELEASE');
  // Back in the chat: Payment released, on the "Payment released" card, with the menu to reply to by number.
  const told = outbox.slice(before);
  assert.equal(told.length, 1);
  assert.equal(told[0].kind, 'image');
  assert.equal(told[0].image, `${WEB}/wa/wa-released.png`);
  assert.equal(told[0].text, `✅ *Payment released · ${a.shortCode}*\nYou confirmed delivery, so Cleer is now paying the seller ${naira(a.amount)}. Thanks for using Cleer.\nHow was it? Once the seller is paid, reply *RATE* and a number from 1 to 5, like *RATE 5*.\n\nWhat next? Reply *1* for My deals, *2* for Start a deal or *3* for More.`);
  // The link worked once.
  await assert.rejects(page('view'), /EXPIRED/);
  // Typed 1 after "Payment released" = My deals.
  assert.match(last(await say(TUNDE_WA, '1')).text, /^\*Your deals\*/);
});

test('10 report a problem · PROBLEM after the release message pauses that deal; staff reply as themselves; MENU comes back', async () => {
  connect(TUNDE_WA, TUNDE);
  const a = deal('deal-phone-0001');
  await tap(TUNDE_WA, `wa_act:release:${a.id}`, 'Confirm & release');
  const out = await say(TUNDE_WA, 'PROBLEM');
  assert.equal(words(out), `*Sorry about that. We’re on it.*\nA person at Cleer will review *${a.shortCode}* and reply here.\nTell us what is wrong (damaged, wrong item, not as described) and send 2 or 3 photos or a short video.\n\nWe’ve paused the payment while we look into it, so the seller cannot receive it. Until it’s sorted, don’t release the payment.`);
  assert.equal(deal(a.id).autoReleaseBlocked, true);
  assert.equal(threadOf(TUNDE_WA).status, 'WAITING_HUMAN');
  // The customer's own words go to staff, unanswered by the bot. A greeting is never met with silence: it gets the
  // "you're in the queue" note with the menu button, and the chat stays with the team.
  assert.equal((await say(TUNDE_WA, 'The phone is locked to another network.')).length, 0);
  const queued = await say(TUNDE_WA, 'hello?');
  assert.equal(queued.length, 1);
  assert.match(queued[0].text, /team member will reply here soon/);
  assert.deepEqual(ids(queued[0]), ['wa_menu']);
  assert.equal(threadOf(TUNDE_WA).status, 'WAITING_HUMAN');
  // Ngozi from the Cleer team replies from the inbox.
  const before = outbox.length;
  await new WhatsAppSupportStore().reply({ threadId: waThreadId('termii', DEVICE, TUNDE_WA), requestId: 'a'.repeat(32), text: `Hi Tunde, I’ve paused ${naira(a.amount)} on ${a.shortCode}.`,
    actor: 'admin-ngozi', name: 'Ngozi Eze', resolve: false });
  assert.equal(outbox[before].text, `_Ngozi from the Cleer team joined_\n\n*Ngozi · Cleer team*\nHi Tunde, I’ve paused ${naira(a.amount)} on ${a.shortCode}.\n\n_Type MENU to go back to the Cleer menu_`);
  assert.equal((await say(TUNDE_WA, 'ok thanks')).length, 0, 'staff have the chat');
  assert.deepEqual(ids(last(await say(TUNDE_WA, 'MENU'))), MAIN);
  // More → Report a problem lists the paid deals and reaches the same step.
  connect(ADAEZE_WA, ADAEZE);
  await tap(ADAEZE_WA, 'wa_more');
  const which = last(await tap(ADAEZE_WA, 'wa_pick:problem', 'Report a problem'));
  assert.match(which.text, /^\*Which deal\?\*/);
  assert.ok(ids(which).includes('wa_act:problem:deal-logo-00003'));
  assert.match(words(await say(ADAEZE_WA, String(ids(which).indexOf('wa_act:problem:deal-logo-00003') + 1))), /review \*4RW9-K2NF\*/);
});

test('11 more options · every row leads to its screen; Disconnect asks first, Keep connected keeps it', async () => {
  connect(TUNDE_WA, TUNDE);
  db.seed('Agreement', { ...deal('deal-sofa-00002'), id: 'deal-buy-000008', shortCode: '8BU1-Y2ER', senderId: TUNDE, recipientId: ADAEZE, initiatorRole: 'SENDER', initiatorId: TUNDE, participants: [TUNDE, ADAEZE] });
  db.seed('Agreement', { ...deal('deal-logo-00003'), id: 'deal-done-00009', shortCode: '3DN4-E5FG', status: 'RELEASED' });
  const more = last(await tap(TUNDE_WA, 'wa_more', 'More'));
  assert.equal(more.kind, 'list'); assert.equal(more.button, 'See options');
  assert.match(more.text, /^\*More options\*\nChoose what you need\./);
  assert.deepEqual(titles(more), ['Sell something', 'Bank account', 'Pay for a deal', 'Confirm delivery', 'Report a problem', 'Receipts', 'Find a product', 'Talk to the Cleer team', 'Disconnect WhatsApp']);
  // Sell something and Bank account open the same chats as typing SELL and BANK.
  assert.match(words(await tap(TUNDE_WA, 'wa_sell', 'Sell something')), /sell|price/i);
  assert.match(words(await tap(TUNDE_WA, 'wa_bank', 'Bank account')), /account number/i);
  await tap(TUNDE_WA, 'wa_menu');
  // Pay for a deal → only the deal waiting for his payment → the pay link.
  const pay = last(await tap(TUNDE_WA, 'wa_pick:pay'));
  assert.deepEqual(ids(pay), ['wa_act:pay:deal-buy-000008']);
  assert.match(words(await say(TUNDE_WA, '1')), /\?action=pay/);
  // Confirm delivery → only the deal ready to release → the PIN link.
  assert.deepEqual(ids(last(await tap(TUNDE_WA, 'wa_pick:release'))), ['wa_act:release:deal-phone-0001']);
  assert.match(words(await say(TUNDE_WA, '1')), /\/w\/pin\//);
  // Receipts → each listed deal gives its receipt link (not "isn’t available").
  const receipts = last(await tap(TUNDE_WA, 'wa_pick:receipt', 'Receipts'));
  assert.ok(ids(receipts).length >= 3);
  for (const id of ids(receipts)) {
    const r = words(await tap(TUNDE_WA, id));
    assert.doesNotMatch(r, FALLBACK, id);
    assert.match(r, /^\*Receipt · [A-Z0-9-]+\*\nhttps:\/\/testing\.cleerpayments\.com\/agreements\/details\/[\w-]+\?action=receipt$/);
  }
  // Talk to the Cleer team.
  assert.match(words(await tap(TUNDE_WA, 'wa_agent', 'Talk to the Cleer team')), /^\*A Cleer team member will reply here\*/);
  assert.equal(threadOf(TUNDE_WA).status, 'WAITING_HUMAN');
  // Disconnect asks first; typed 2 = Keep connected.
  const ask = last(await tap(TUNDE_WA, 'wa_unlink', 'Disconnect WhatsApp'));
  assert.match(ask.text, /^\*Disconnect WhatsApp\?\*\nYou’ll stop getting deal updates on this number\./);
  assert.deepEqual(titles(ask), ['Disconnect', 'Keep connected']);
  assert.deepEqual(ids(last(await say(TUNDE_WA, '2'))), MAIN);
  assert.ok(tbl('kv').get(`WALINK#NUM#${TUNDE_WA}`));
  await tap(TUNDE_WA, 'wa_unlink');
  assert.match(words(await say(TUNDE_WA, '1')), /^\*WhatsApp disconnected\*/);
  assert.equal(tbl('kv').get(`WALINK#NUM#${TUNDE_WA}`), undefined);
  // After that the number is a stranger again: a menu tap gets the connect link.
  assert.match(words(await tap(TUNDE_WA, 'wa_deals')), /\/w\/[A-Za-z0-9_-]{20,}/);
});

test('garbled text, out-of-range numbers, someone else’s deal and stale buttons all get a clear answer and the menu', async () => {
  connect(TUNDE_WA, TUNDE);
  await say(TUNDE_WA, 'hi');
  // A lone emoji asks for nothing, so it is greeted with the menu like "hi".
  assert.deepEqual(ids(last(await say(TUNDE_WA, '😀'))), MAIN);
  for (const garbled of ['asdf qwerty', '9', 'qq', 'x'.repeat(2000)]) {
    const out = await say(TUNDE_WA, garbled);
    assert.equal(out[0].text, 'Sorry, we didn’t understand that. Choose an option below, reply *ALL* to see everything you can do here, or reply *AGENT* to chat with the Cleer team.\n\nTo find something to buy, reply *FIND* and what you want, for example _FIND iPhone 13 in Ikeja_.', garbled.slice(0, 10));
    assert.deepEqual(ids(out[1]), MAIN);
  }
  // Another person's deal, by button or by code: never shown, never acted on.
  assert.equal(words(await tap(TUNDE_WA, 'wa_deal:deal-other-0005')).split('\n')[0], 'We couldn’t find that deal on your account.');
  assert.equal(words(await tap(TUNDE_WA, 'wa_act:release:deal-other-0005')).split('\n')[0], 'I couldn’t find that deal on your account.');
  assert.equal(words(await tap(TUNDE_WA, 'wa_do:decline:deal-other-0005')).split('\n')[0], 'That isn’t available any more.');
  assert.match(words(await say(TUNDE_WA, 'ZZZZ-1111')), /^We couldn’t find an open deal \*ZZZZ-1111\*\. Check the code with the seller\./, 'a code that is nobody’s open offer says so plainly, with no link');
  assert.equal([...tbl('kv').keys()].filter(k => k.startsWith('WAPIN#')).length, 0);
  assert.equal(deal('deal-other-0005').status, 'READY_FOR_RELEASE');
  // A made-up or malformed id.
  assert.equal(words(await tap(TUNDE_WA, 'wa_deal:x')).split('\n')[0], 'We couldn’t find that deal on your account.');
  assert.match(words(await tap(TUNDE_WA, 'wa_deal:../../etc')), /didn’t understand/, 'an id Termii would never send is just text');
  assert.equal(words(await tap(TUNDE_WA, 'wa_nonsense:1')).split('\n')[0], 'Sorry, we didn’t understand that. Choose an option below, reply *ALL* to see everything you can do here, or reply *AGENT* to chat with the Cleer team.');
  // A button from an old message after the deal moved on.
  db.seed('Agreement', { ...deal('deal-phone-0001'), status: 'RELEASED' });
  assert.equal(words(await tap(TUNDE_WA, 'wa_act:release:deal-phone-0001')).split('\n')[0], 'That isn’t available any more. The deal is now: Completed.');
  // An expired PIN link.
  db.seed('Agreement', { ...deal('deal-phone-0001'), status: 'READY_FOR_RELEASE' });
  const token = /\/w\/pin\/([A-Za-z0-9_-]+)/.exec(words(await tap(TUNDE_WA, 'wa_act:release:deal-phone-0001')))![1];
  for (const [k, row] of tbl('kv')) if (k.startsWith('WAPIN#')) tbl('kv').set(k, { ...row, expiresAt: 1 });
  await assert.rejects((assistant as any)({ fieldName: 'whatsAppPinAction', arguments: { token, action: 'view' } }), /^Error: EXPIRED\|This link has expired or was already used\.$/);
  // A retried webhook delivery is answered once.
  const body = JSON.stringify({ type: 'inbound', channel: 'whatsapp', receiver: DEVICE, sender: TUNDE_WA.slice(1), messageId: 'dup-1', message: 'hi', receivedAt: new Date().toISOString() });
  const ev = { requestContext: { http: { method: 'POST' } }, headers: {}, body, isBase64Encoded: false, queryStringParameters: { token: HOOK_TOKEN } };
  const from = outbox.length;
  await (webhook as any)(ev); await (webhook as any)(ev);
  assert.equal(outbox.length - from, 1);
});

test('a backend failure gives a friendly reply and hands the chat to staff, never a crash or internals', async () => {
  connect(TUNDE_WA, TUNDE);
  const pinToken = /\/w\/pin\/([A-Za-z0-9_-]+)/.exec(words(await tap(TUNDE_WA, 'wa_act:release:deal-phone-0001')))![1];
  await say(TUNDE_WA, 'hi');
  const model = db.model.bind(db);
  db.model = ((name: string) => { if (name === 'Agreement') throw new Error('DynamoDB is down: secret-table-name'); return model(name); }) as any;
  try {
    const out = await say(TUNDE_WA, '1');
    assert.equal(words(out), 'Thanks for your message. A Cleer team member will reply right here as soon as possible.');
    assert.deepEqual(assistantResults.at(-1), { result: 'failed' });
    assert.equal(threadOf(TUNDE_WA).status, 'WAITING_HUMAN');
    // The PIN page says "try again", not the error.
    await assert.rejects((assistant as any)({ fieldName: 'whatsAppPinAction', arguments: { token: pinToken, action: 'view' } }), /^Error: TRY_AGAIN\|That didn’t go through\. Try again\.$/);
  } finally { db.model = model as any; }
  // A refusal from the app's own rules is said in its own words, with the app link to finish there; nothing changes.
  // Here: a pay-to-bank deal can only be accepted with the account the buyer named, and that account isn't Adaeze's.
  connect(ADAEZE_WA, ADAEZE);
  const locked = db.seed('Agreement', { id: 'deal-lock-00011', shortCode: '1AB2-C3DE', description: 'Laptop', amount: 288_000, currency: 'NGN', disbursementType: 'ONE_TIME',
    category: 'physical_goods', initiatorRole: 'SENDER', initiatorId: TUNDE, senderId: TUNDE, recipientId: ADAEZE, participants: [TUNDE, ADAEZE], status: 'AWAITING_RECIPIENT',
    payoutLocked: true, recipientAccountNumber: '9990001112', recipientBankCode: '044', expectedRecipientName: 'SOMEONE ELSE', feeBearer: 'SENDER', createdAt: iso(0) });
  const out = words(await tap(ADAEZE_WA, `wa_act:accept:${locked.id}`, 'Accept deal'));
  assert.equal(out, `Accept with the bank account the buyer named, in your own name.\n\n*Finish it in Cleer:*\n${WEB}/agreements/details/${locked.id}`);
  assert.equal(deal(locked.id).status, 'AWAITING_RECIPIENT');
});

test('links in every reply point only at this environment’s Cleer site; no step asks for a PIN, password or card in chat', async () => {
  connect(TUNDE_WA, TUNDE);
  for (const [kind, arg] of [['tap', 'wa_deals'], ['tap', 'wa_deal:deal-phone-0001'], ['tap', 'wa_act:release:deal-phone-0001'], ['tap', 'wa_act:track:deal-logo-00003'],
    ['tap', 'wa_start'], ['tap', 'wa_c_role:buyer'], ['say', 'menu'], ['tap', 'wa_more'], ['tap', 'wa_pick:receipt']] as const) {
    if (kind === 'tap') await tap(TUNDE_WA, arg); else await say(TUNDE_WA, arg);
  }
  linksAreCleer(outbox);
  // Every message with buttons fits WhatsApp's limits (the Termii body was built without refusing).
  for (const s of outbox) {
    assert.ok(s.buttons.length <= 3 && s.rows.length <= 10);
    for (const o of [...s.buttons, ...s.rows]) assert.ok(o.title.length <= 24 && o.id.length <= 200);
  }
});

test('seller-scoped commerce flag · anonymous catalog, linked tracking and seller-only follow-up through real WhatsApp handlers', async () => {
  const previous = process.env.WHATSAPP_COMMERCE_ASSISTANT_ENABLED;
  process.env.WHATSAPP_COMMERCE_ASSISTANT_ENABLED = 'true';
  try {
    db.seed('Storefront', { id: 'shop-adaeze', ownerId: ADAEZE, handle: 'adaeze-shop', name: 'Adaeze Shop', status: 'LIVE' });
    db.seed('Listing', { id: 'item-adaeze', storefrontId: 'shop-adaeze', ownerId: ADAEZE, active: true, title: 'Blue polo', stock: 2, price: 18000 });
    db.seed('Listing', { id: 'item-other', storefrontId: 'shop-adaeze', ownerId: STRANGER, active: true, title: 'Foreign polo', stock: 2, price: 10000 });
    const catalog = words(await say(NEW_WA, 'SHOP adaeze-shop polo under 20k'));
    assert.match(catalog, /Blue polo/);
    assert.doesNotMatch(catalog, /Foreign polo/);
    assert.match(words(await say(NEW_WA, 'PRODUCT polo')), /Blue polo/);
    assert.match(words(await say(NEW_WA, 'STATUS 7KQ3-M4PE')), /Connect your Cleer account/);
    connect(TUNDE_WA, TUNDE);
    assert.match(words(await say(TUNDE_WA, 'STATUS 7KQ3-M4PE')), /Deal 7KQ3-M4PE/);
    assert.match(words(await say(TUNDE_WA, 'STATUS ZZZZ-1111')), /couldn’t find that deal/);
    assert.match(words(await say(TUNDE_WA, 'FOLLOW UP 9HT4-B7XB')), /draft — not sent/);
    connect(ADAEZE_WA, ADAEZE);
    assert.match(words(await say(ADAEZE_WA, 'FOLLOW UP 9HT4-B7XB')), /couldn’t find that deal/);
    assert.match(words(await say(ADAEZE_WA, 'LOW STOCK')), /Blue polo: 2 left/);
    assert.equal(deal('deal-sofa-00002').status, 'AWAITING_FUNDING');
  } finally {
    if (previous === undefined) delete process.env.WHATSAPP_COMMERCE_ASSISTANT_ENABLED;
    else process.env.WHATSAPP_COMMERCE_ASSISTANT_ENABLED = previous;
  }
});
