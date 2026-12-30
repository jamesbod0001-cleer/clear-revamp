import assert from 'node:assert/strict';
import test from 'node:test';
import { DeleteCommand, GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { WaStore } from './wa-bot/store';
import { WhatsAppAssistant, menuText, type AssistantDeps, type Incoming } from './wa-bot/assistant';
import { nextActions } from './wa-bot/deals';
import { whatsAppLinkAction } from './wa-bot/link-actions';
import { waPinAction, type PinPageDeps } from './wa-bot/pin-page';
import { publicWebBase } from './public-web-base';
import { parseCardPath } from './wa-card';
import { termiiChoice, termiiInteractiveBody, parseTermiiEvents } from './termii-whatsapp';

/** Enough of DynamoDB for the store: get, put/update/delete with the conditions the store uses. */
function fakeDb() {
  const rows = new Map<string, any>();
  const conditionFails = () => { const e = new Error('cond'); e.name = 'ConditionalCheckFailedException'; return e; };
  return { rows, async send(c: any) {
    const i = c.input;
    if (c instanceof GetCommand) return { Item: rows.get(i.Key.id) };
    if (c instanceof DeleteCommand) {
      if (i.ConditionExpression === 'codeHash = :h' && rows.get(i.Key.id)?.codeHash !== i.ExpressionAttributeValues[':h']) throw conditionFails();
      rows.delete(i.Key.id); return {};
    }
    if (c instanceof PutCommand) {
      if (i.ConditionExpression === 'attribute_not_exists(id)' && rows.has(i.Item.id)) throw conditionFails();
      rows.set(i.Item.id, { ...i.Item }); return {};
    }
    if (c instanceof UpdateCommand) {
      const old = rows.get(i.Key.id);
      if (i.UpdateExpression === 'ADD tries :one') { if (!old) throw conditionFails(); old.tries = (old.tries ?? 0) + 1; return {}; }
      if (i.UpdateExpression === 'ADD attempts :one') {
        const v = i.ExpressionAttributeValues;
        if (!old?.codeHash || !(old.attempts < v[':max']) || !(old.expiresAt > v[':t'])) throw conditionFails();
        old.attempts += 1; return {};
      }
      if (!old || old.usedAt || !(old.expiresAt > i.ExpressionAttributeValues[':t'])) throw conditionFails();
      const next = { ...old, usedAt: i.ExpressionAttributeValues[':now'], usedBy: i.ExpressionAttributeValues[':u'] };
      rows.set(i.Key.id, next); return { Attributes: next };
    }
    throw new Error('unexpected command');
  } };
}

const NUMBER = '+2348021234567', USER = 'user-1', OTHER = 'user-2';
const deal = (over: any = {}) => ({ id: 'deal-0001-aaaa', shortCode: 'ABCD-1234', amount: 450000, description: 'iPhone 13', status: 'AWAITING_FUNDING',
  senderId: USER, recipientId: OTHER, initiatorRole: 'RECIPIENT', createdAt: '2026-12-01T10:00:00Z', ...over });

function harness(over: Partial<AssistantDeps> = {}, linked = true) {
  const db = fakeDb(); let t = Date.parse('2026-12-01T12:00:00Z');
  const store = new WaStore(db, 'table', () => t);
  if (linked) { db.rows.set(`WALINK#NUM#${NUMBER}`, { userId: USER, status: 'ACTIVE', linkedAt: new Date(t).toISOString() }); }
  const sent: any[] = []; const states: any[] = []; const acts: any[] = [];
  const thread: any = { id: 'wa_t', status: 'WAITING_HUMAN', channelAddress: NUMBER };
  const deps: AssistantDeps = {
    store, threads: { thread: async () => thread, reply: async r => { sent.push(r); }, setAssistantState: async (...a) => { states.push(a); } },
    deals: async () => [deal(), deal({ id: 'deal-0002-bbbb', shortCode: 'WXYZ-9876', status: 'RELEASED' })],
    deal: async id => [deal(), deal({ id: 'deal-0002-bbbb', shortCode: 'WXYZ-9876', status: 'RELEASED' })].find(d => d.id === id) ?? null,
    act: async (u, a, d) => { acts.push([u, a, d.id]); return `done ${a}`; },
    limit: async () => true, webBase: 'https://testing.cleerpayments.com', firstName: async () => 'Ada', ...over,
  };
  let n = 0;
  const say = (text: string, choiceId?: string) => new WhatsAppAssistant(deps).handle({ messageId: `m${n++}`, threadId: 'wa_t', number: NUMBER, name: 'Ada Obi', text, choiceId } as Incoming);
  return { db, store, sent, states, acts, thread, say, deps, tick: (s: number) => { t += s * 1000; } };
}

test('an unlinked number only gets a one-time connect link, and taps or codes do nothing for it', async () => {
  const h = harness({}, false);
  await h.say('hello');
  await h.say('', 'wa_act:pay:deal-0001-aaaa');
  assert.equal(h.sent.length, 2);
  for (const s of h.sent) assert.match(s.text, /https:\/\/testing\.cleerpayments\.com\/w\/[A-Za-z0-9_-]{22}/);
  assert.equal(h.acts.length, 0);
  assert.ok([...h.db.rows.keys()].some(k => k.startsWith('WATOKEN#')));
  assert.ok(![...h.db.rows.values()].some(r => JSON.stringify(r).includes(h.sent[0].text.split('/w/')[1].split(/\s/)[0])), 'only the hash of the token is stored');
});

test('the connect link is single use, expires, and links the number to whoever opens it signed in', async () => {
  const h = harness({}, false);
  const token = await h.store.newLinkToken(NUMBER);
  const welcomed: any[] = [];
  const action = (a: string, sub = USER) => whatsAppLinkAction({ models: { AdminAuditLog: { create: async () => ({}) } } }, { isPhoneVerified: true, phoneNumber: NUMBER }, sub, a, { token },
    h.store, async () => true, async (n, u) => { welcomed.push([n, u]); });
  assert.deepEqual(await action('whatsAppLinkPreview'), { maskedNumber: '+23480•••67', matchesVerifiedPhone: true, confirmNumberNeeded: false, alreadyLinkedToYou: false });
  assert.deepEqual(await action('linkWhatsApp'), { linked: true, maskedNumber: '+23480•••67' });
  assert.deepEqual(welcomed, [[NUMBER, USER]]);
  assert.deepEqual(await h.store.link(NUMBER), { userId: USER, linkedAt: '2026-12-01T12:00:00.000Z', lastActiveAt: '2026-12-01T12:00:00.000Z', phone: NUMBER });
  await assert.rejects(action('linkWhatsApp', OTHER), /NOT_AVAILABLE/);
  assert.deepEqual(await action('whatsAppStatus'), { linked: true, maskedNumber: '+23480•••67' });
  const late = await h.store.newLinkToken(NUMBER); h.tick(16 * 60);
  await assert.rejects(whatsAppLinkAction({}, {}, OTHER, 'linkWhatsApp', { token: late }, h.store, async () => true, async () => {}), /NOT_AVAILABLE/);
  assert.deepEqual(await action('unlinkWhatsApp'), { linked: false });
  assert.equal(await h.store.link(NUMBER), null);
});

test('linked customers get the menu, their deals and only the next steps for each deal', async () => {
  const h = harness();
  await h.say('Hi');
  assert.equal(h.sent[0].interactive.kind, 'buttons');
  assert.deepEqual(h.sent[0].interactive.options.map((o: any) => o.id), ['wa_deals', 'wa_start', 'wa_more']);
  assert.match(h.sent[0].text, /Hi Ada/);
  await h.say('1'); // typed number picks "My deals"
  const list = h.sent[1].interactive;
  assert.equal(list.kind, 'list');
  assert.deepEqual(list.sections[0].options.map((o: any) => o.id), ['wa_deal:deal-0001-aaaa', 'wa_deal:deal-0002-bbbb']);
  await h.say('', 'wa_deal:deal-0001-aaaa');
  assert.deepEqual(h.sent[2].interactive.options.map((o: any) => o.id), ['wa_act:pay:deal-0001-aaaa', 'wa_act:decline:deal-0001-aaaa', 'wa_menu']);
  assert.match(h.sent[2].text, /ABCD-1234 · You are buying/);
  assert.equal(h.states.at(-1)[1], 'AI');
  assert.equal(h.states.at(-1)[2], USER);
});

test('money steps only ever produce a link to Cleer, never a chat action', async () => {
  const h = harness();
  await h.say('', 'wa_act:pay:deal-0001-aaaa');
  assert.match(h.sent[0].text, /https:\/\/testing\.cleerpayments\.com\/agreements\/details\/deal-0001-aaaa\?action=pay/);
  assert.equal(h.acts.length, 0);
  // Release is offered only when the deal is ready and only to the buyer; a stale tap is refused.
  await h.say('', 'wa_act:release:deal-0001-aaaa');
  assert.match(h.sent[1].text, /isn’t available any more/);
  assert.deepEqual(nextActions(deal({ status: 'READY_FOR_RELEASE' }), 'buyer'), ['release', 'problem']);
  assert.deepEqual(nextActions(deal({ status: 'READY_FOR_RELEASE' }), 'seller'), ['track', 'problem']);
});

test('Pay shows what the checkout will collect: the amount plus the buyer’s share of the fee', async () => {
  const h = harness({ deal: async () => deal({ feeBearer: 'SENDER' }) });
  await h.say('', 'wa_act:pay:deal-0001-aaaa');
  const text = h.sent[0].text;
  // WA-Chat-Pay: title, the deal, held by Cleer, then "Pay securely:" with the total the checkout collects.
  assert.match(text, /^\*Pay safely through Cleer\*\nPay for deal \*ABCD-1234\*\nYour payment is held safely, not sent to the seller, until you confirm delivery\./);
  assert.match(text, /\*Pay securely:\*\nPay ₦455,000 on Cleer: https:\/\/testing\.cleerpayments\.com\/agreements\/details\/deal-0001-aaaa\?action=pay$/);
  const sellerPays = harness({ deal: async () => deal({ feeBearer: 'RECIPIENT' }) });
  await sellerPays.say('', 'wa_act:pay:deal-0001-aaaa');
  assert.match(sellerPays.sent[0].text, /Pay ₦450,000 on Cleer: /);
});

test('PROBLEM typed after a deal message reports that deal and pauses its release; staff take the chat', async () => {
  const ready = deal({ status: 'READY_FOR_RELEASE' });
  const holds: any[] = [];
  const h = harness({ pinPage: true, deal: async () => ready, deals: async () => [ready], hold: async (u, d) => { holds.push([u, d.id]); } });
  await h.say('', `wa_act:release:${ready.id}`);
  assert.match(h.sent.at(-1).text, /Reply \*PROBLEM\* instead/);
  await h.say('PROBLEM');
  assert.deepEqual(holds, [[USER, ready.id]]);
  assert.equal(h.sent.at(-1).text, '*Sorry about that. We’re on it.*\nA person at Cleer will review *ABCD-1234* and reply here.\nTell us what is wrong (damaged, wrong item, not as described) and send 2 or 3 photos or a short video.\n\n'
    + 'We’ve paused the payment while we look into it, so the seller cannot receive it. Until it’s sorted, don’t release the payment.');
  assert.equal(h.states.at(-1)[1], 'WAITING_HUMAN');
});

test('a problem report still reaches staff when the pause can’t be placed, and unpaid deals aren’t paused', async () => {
  const funded = deal({ status: 'FUNDED' });
  const failing = harness({ deal: async () => funded, deals: async () => [funded], hold: async () => { throw new Error('CHANGED|x'); } });
  await failing.say('', `wa_act:problem:${funded.id}`);
  assert.doesNotMatch(failing.sent.at(-1).text, /paused/);
  assert.match(failing.sent.at(-1).text, /Until it’s sorted, don’t release the payment\./);
  assert.equal(failing.states.at(-1)[1], 'WAITING_HUMAN');
  // Without a deal in the conversation, PROBLEM asks for the code; nothing is paused.
  const holds: any[] = [];
  const plain = harness({ hold: async (u, d) => { holds.push(d.id); } });
  await plain.say('problem');
  assert.match(plain.sent.at(-1).text, /tell us the deal code/);
  assert.equal(holds.length, 0);
});

test('PROBLEM only reaches the caller’s own deal, even if the conversation remembers another', async () => {
  const holds: any[] = [];
  const theirs = deal({ status: 'FUNDED', senderId: 'someone', recipientId: 'else' });
  const h = harness({ deal: async () => theirs, hold: async (u, d) => { holds.push(d.id); } });
  await h.store.saveSession(NUMBER, { step: 'menu', dealId: theirs.id });
  await h.say('problem');
  assert.match(h.sent.at(-1).text, /tell us the deal code/);
  assert.equal(holds.length, 0);
});

test('decline asks first and then runs the existing action as the linked customer; refusals fall back to the app', async () => {
  const h = harness();
  await h.say('', 'wa_act:decline:deal-0001-aaaa');
  assert.deepEqual(h.sent[0].interactive.options.map((o: any) => o.id), ['wa_do:decline:deal-0001-aaaa', 'wa_deal:deal-0001-aaaa']);
  assert.equal(h.acts.length, 0);
  await h.say('', 'wa_do:decline:deal-0001-aaaa');
  assert.deepEqual(h.acts, [[USER, 'decline', 'deal-0001-aaaa']]);
  const refused = harness({ act: async () => { throw new Error('PAYOUT_MISMATCH|Accept with the bank account the buyer named.'); },
    deals: async () => [deal({ status: 'AWAITING_RECIPIENT', initiatorRole: 'SENDER', senderId: OTHER, recipientId: USER })],
    deal: async () => deal({ status: 'AWAITING_RECIPIENT', initiatorRole: 'SENDER', senderId: OTHER, recipientId: USER }) });
  await refused.say('', 'wa_act:accept:deal-0001-aaaa');
  assert.match(refused.sent[0].text, /Accept with the bank account the buyer named\.\n\n\*Finish it in Cleer:\*\nhttps:\/\/testing\.cleerpayments\.com\/agreements\/details\/deal-0001-aaaa/);
});

test('someone else’s deal, a retried message and staff conversations are left alone', async () => {
  const h = harness({ deal: async () => deal({ senderId: 'x', recipientId: 'y' }) });
  await h.say('', 'wa_deal:deal-0001-aaaa');
  assert.match(h.sent[0].text, /couldn’t find that deal/);
  const a = new WhatsAppAssistant(h.deps);
  const msg = { messageId: 'same', threadId: 'wa_t', number: NUMBER, name: 'Ada', text: 'hi' };
  assert.equal(await a.handle(msg), 'handled');
  assert.equal(await a.handle(msg), 'duplicate');
  h.thread.status = 'HUMAN';
  assert.equal(await h.say('my parcel is late'), 'staff');
  assert.equal(await h.say('menu'), 'handled');
});

test('a greeting while a team member is chatting stays with them; while waiting for one, it is answered and stays queued', async () => {
  const now = Date.parse('2026-12-10T10:00:00Z');
  const h = harness({ now: () => now });
  h.thread.status = 'HUMAN'; h.thread.staffRepliedAt = new Date(now - 5 * 60_000).toISOString();
  for (const hello of ['hello', 'Good morning', 'hi!']) assert.equal(await h.say(hello), 'staff');
  assert.equal(h.sent.length, 0);
  h.thread.status = 'WAITING_HUMAN'; h.thread.assistantHandoffAt = new Date(now - 60_000).toISOString();
  assert.equal(await h.say('hey'), 'staff');
  assert.equal(h.sent.length, 1, '"Hi" is never met with silence');
  assert.match(h.sent[0].text, /team member will reply here soon/); assert.match(h.sent[0].text, /reply \*MENU\*/);
  assert.deepEqual(h.sent[0].interactive.options, [{ id: 'wa_menu', title: 'Main menu' }], 'the menu is one tap away');
  assert.equal(h.states.length, 0, 'still in the team’s queue');
  assert.equal(await h.say('my parcel is late'), 'staff');
  assert.equal(h.sent.length, 1, 'other words go to the team as before');
  assert.equal(await h.say('menu'), 'handled');
  assert.deepEqual(h.states.at(-1), ['wa_t', 'AI', USER, true]);
});

test('every greeting while waiting for the team is answered, however it is worded', async () => {
  const h = harness();
  h.thread.status = 'WAITING_HUMAN'; h.thread.assistantHandoffAt = new Date(Date.now() - 60_000).toISOString();
  const hellos = ['hi', 'hello', 'Hi Cleer', 'Hello Cleer 👋', 'Good day o', 'hiii'];
  for (const hello of hellos) assert.equal(await h.say(hello), 'staff', hello);
  assert.equal(h.sent.length, hellos.length, 'no greeting is met with silence');
  assert.equal(h.states.length, 0, 'the chat stays in the team’s queue');
  // The button on that note opens the menu and leaves the queue.
  assert.equal(await h.say('', 'wa_menu'), 'handled');
  assert.deepEqual(h.sent.at(-1).interactive.options.map((o: any) => o.id), ['wa_deals', 'wa_start', 'wa_more']);
});

test('"Hi Cleer" and other ways of saying hello get the menu, or the welcome for a new number', async () => {
  for (const hello of ['Hi Cleer', 'hello cleer', 'Hi 👋', 'Heyyy', 'Good day', 'How far', 'Hi there!', 'Cleer']) {
    const h = harness(); h.thread.status = 'AI';
    assert.equal(await h.say(hello), 'handled', hello);
    assert.equal(h.sent.length, 1, hello);
    assert.match(h.sent[0].text, /^Hi Ada, what would you like to do\?/, hello);
    assert.deepEqual(h.sent[0].interactive.options.map((o: any) => o.id), ['wa_deals', 'wa_start', 'wa_more']);
    const fresh = harness({}, false); fresh.thread.status = 'AI';
    assert.equal(await fresh.say(hello), 'handled', hello);
    assert.match(fresh.sent[0].text, /^\*Welcome to Cleer\*/, hello);
  }
});

test('words the assistant does not know are still answered, with the menu', async () => {
  const h = harness(); h.thread.status = 'AI';
  assert.equal(await h.say('abeg wetin be this'), 'handled');
  assert.match(h.sent[0].text, /didn’t understand/);
  assert.deepEqual(h.sent.at(-1).interactive.options.map((o: any) => o.id), ['wa_deals', 'wa_start', 'wa_more']);
});

test('a team member who stopped replying no longer keeps the chat quiet', async () => {
  const now = Date.parse('2026-12-10T10:00:00Z');
  const h = harness({ now: () => now });
  h.thread.status = 'HUMAN'; h.thread.staffRepliedAt = new Date(now - 3 * 60 * 60_000).toISOString();
  assert.equal(await h.say('hi'), 'handled');
  assert.match(h.sent.at(-1).text, /^Hi Ada, what would you like to do\?/);
});

test('STOP is answered even while the chat is waiting for staff', async () => {
  const h = harness();
  h.thread.status = 'WAITING_HUMAN'; h.thread.assistantHandoffAt = new Date(Date.now() - 60_000).toISOString();
  assert.equal(await h.say('Stop'), 'handled');
  assert.match(h.sent.at(-1).text, /^\*Offers and reminders are off\.\*/);
  assert.equal(await h.say('Disconnect'), 'handled');
  assert.equal(await h.store.link(NUMBER), null);
  assert.match(h.sent.at(-1).text, /no longer connected/);
});

test('a hand-off no team member picked up within 2 hours stops silencing the chat', async () => {
  const at = Date.parse('2026-12-06T05:30:00Z');
  let now = at + 60 * 60 * 1000;
  const h = harness({ now: () => now });
  h.thread.status = 'WAITING_HUMAN'; h.thread.assistantHandoffAt = new Date(at).toISOString();
  assert.equal(await h.say('hello'), 'staff', 'still waiting for the team after an hour');
  now = at + 2 * 60 * 60 * 1000;
  assert.equal(await h.say('hello'), 'handled');
  assert.deepEqual(h.states.at(-1), ['wa_t', 'AI', USER, true]);
  h.thread.status = 'HUMAN'; h.thread.staffRepliedAt = new Date(now - 60_000).toISOString();
  assert.equal(await h.say('hello'), 'staff', 'a team member who replied keeps the chat');
});

test('when the assistant cannot answer, the chat is queued for staff and the customer is told once', async () => {
  const h = harness({ limit: async (name) => name !== 'waBot' });
  h.thread.status = 'AI';
  assert.equal(await h.say('where is my order'), 'limited');
  assert.deepEqual(h.states, [['wa_t', 'WAITING_HUMAN']]);
  assert.equal(h.sent.length, 1);
  assert.match(h.sent[0].text, /team member will reply right here/);
  h.thread.status = 'WAITING_HUMAN'; h.thread.assistantHandoffAt = '2026-12-01T12:00:00Z';
  assert.equal(await h.say('hello?'), 'limited');
  assert.equal(h.sent.length, 1);
});

test('AGENT hands the chat to staff; STOP turns off offers and reminders only; START turns them on; DISCONNECT leaves', async () => {
  const h = harness();
  await h.say('agent');
  assert.equal(h.states.at(-1)[1], 'WAITING_HUMAN');
  await h.say('STOP');
  assert.equal(h.sent.at(-1).text, ['*Offers and reminders are off.*', 'I’ll still message you here about a deal you are in. Send *START* to turn them back on.', '',
    'To disconnect this number from Cleer completely, send *DISCONNECT*. Cleer never asks for your PIN or a code in chat.'].join('\n'));
  assert.equal((await h.store.link(NUMBER))?.userId, USER, 'the number stays connected, so deal messages still arrive');
  assert.equal(await h.store.quiet(NUMBER), true);
  await h.say('start');
  assert.match(h.sent.at(-1).text, /^\*Offers and reminders are back on\.\*/);
  assert.equal(await h.store.quiet(NUMBER), false);
  await h.say('STOP'); await h.say('disconnect');
  assert.equal(await h.store.link(NUMBER), null);
  assert.equal(await h.store.quiet(NUMBER), false, 'disconnecting clears it');
  assert.match(h.sent.at(-1).text, /no longer connected/);
});

test('Termii tap text is turned into the option id, and menus fit WhatsApp’s limits', () => {
  assert.deepEqual(termiiChoice('Type: button_reply | Title: Yes | ID: t_btn_yes'), { id: 't_btn_yes', title: 'Yes' });
  assert.deepEqual(termiiChoice('Type: list_reply | Title: Option B | ID: wa_act:pay:deal-1 | Desc: null'), { id: 'wa_act:pay:deal-1', title: 'Option B' });
  assert.equal(termiiChoice('Type: button_reply please'), null);
  const [m] = parseTermiiEvents({ type: 'inbound', channel: 'whatsapp', messageId: 'x', from: '2348021234567', messageType: 'interactive',
    message: 'Type: button_reply | Title: My deals | ID: wa_deals', receivedAt: '2026-12-01T11:59:00Z' }, 'termii', '01a232a3-99ac-7321-a8d9-dc67bee447f9', Date.parse('2026-12-01T12:00:00Z')).messages;
  assert.deepEqual([m.text, m.choiceId], ['My deals', 'wa_deals']);
  const body: any = termiiInteractiveBody({ kind: 'list', body: 'x', button: 'A very long button label here', sections: [{ title: 'S', options: [{ id: 'a', title: 'A title that is far too long for WhatsApp' }] }] });
  assert.ok(body.button_text.length <= 20 && body.sections[0].rows[0].title.length <= 24);
  assert.throws(() => termiiInteractiveBody({ kind: 'buttons', body: 'x', options: [1, 2, 3, 4].map(i => ({ id: `${i}`, title: `${i}` })) }));
  assert.equal(menuText({ kind: 'buttons', body: 'Pick', options: [{ id: 'a', title: 'One' }, { id: 'b', title: 'Two' }] }), 'Pick\n1. One\n2. Two');
});

import { parseAmount, parsePhone } from './wa-bot/create-flow';

test('prices and phone numbers are read the way Nigerians type them', () => {
  assert.equal(parseAmount('450k'), 450000);
  assert.equal(parseAmount('₦450,000'), 450000);
  assert.equal(parseAmount('1.2m'), 1200000);
  assert.equal(parseAmount('450 000'), 450000);
  assert.equal(parseAmount('50'), null);
  assert.equal(parseAmount('about 400'), null);
  assert.equal(parsePhone('0803 123 4567'), '+2348031234567');
  assert.equal(parsePhone('2348031234567'), '+2348031234567');
  assert.equal(parsePhone('+44 7700 900123'), '+447700900123');
  assert.equal(parsePhone('12345'), null);
});

function createHarness() {
  const created: any[] = [];
  const h = harness({
    now: () => Date.parse('2026-12-01T12:00:00Z'),
    create: {
      payouts: async () => [{ accountNumber: '0123456789', bankCode: '058', bankName: 'GTBank', accountName: 'ADA OBI' }],
      banks: async () => [{ code: '058', name: 'Guaranty Trust Bank' }, { code: '999992', name: 'OPay Digital Services' }],
      lookup: async (_u, acct) => acct === '1111111111' ? { ownAccount: true } : { ownAccount: false, accountName: 'CHIDI OKAFOR', alert: 'NONE' },
      create: async (u, request) => { created.push([u, request]); return { id: 'new-deal', shortCode: 'NEWD-1234-ABCD', status: 'AWAITING_FUNDING' }; },
    },
  });
  return { ...h, created };
}

test('a seller starts a deal in chat; the app’s own createAgreement gets exactly the app’s fields', async () => {
  const h = createHarness();
  await h.say('', 'wa_start');
  await h.say('', 'wa_c_role:seller');
  await h.say('iPhone 13, 128GB, black');
  await h.say('', 'wa_c_cat:physical_goods');
  await h.say('450k');
  await h.say('', 'wa_c_fee:SPLIT');
  await h.say(NUMBER.replace('+234', '0')); // own number is refused
  assert.match(h.sent.at(-2).text, /your own number/);
  await h.say('0803 123 4567');
  await h.say('', 'wa_c_days:7');
  assert.match(h.sent.at(-1).text, /GTBank/);
  await h.say('1'); // typed number picks the first payout account
  assert.deepEqual(h.sent.at(-1).interactive.options.map((o: any) => o.title), ['Create deal', 'Cancel']);
  assert.match(h.sent.at(-1).text, /Selling: iPhone 13, 128GB, black \(Goods\)/);
  assert.match(h.sent.at(-1).text, /Price: ₦450,000[\s\S]*Buyer’s phone: \+234803 ••• 4567[\s\S]*Deliver by: 8 Dec 2026[\s\S]*GTBank •••• 6789 \(ADA OBI\)/);
  assert.equal(h.created.length, 0, 'nothing is created before Create deal');
  await h.say('', 'wa_c_create');
  assert.deepEqual(h.created, [[USER, { agreement: { initiatorRole: 'RECIPIENT', amount: 450000, disbursementType: 'ONE_TIME', category: 'physical_goods',
    description: 'iPhone 13, 128GB, black', expectedReleaseDate: '2026-12-08', recipientAccountNumber: '0123456789', recipientBankCode: '058' },
    options: { feeBearer: 'SPLIT', invitedPhone: '+2348031234567' }, milestones: [] }]]);
  assert.match(h.sent.at(-1).text, /Deal NEWD-1234-ABCD created[\s\S]*https:\/\/testing\.cleerpayments\.com\/a\/NEWD-1234-ABCD/);
  assert.equal(await h.store.session(NUMBER), null);
});

test('a buyer names the seller’s bank account, it is checked by name, and BACK / CANCEL work', async () => {
  const h = createHarness();
  await h.say('', 'wa_start');
  await h.say('', 'wa_c_role:buyer');
  await h.say('Logo design');
  await h.say('', 'wa_c_cat:service_work');
  await h.say('back'); // back to the last question answered
  assert.match(h.sent.at(-1).text, /goods or a service/);
  await h.say('back');
  assert.match(h.sent.at(-1).text, /What is the deal for/);
  await h.say('Logo design for my shop');
  await h.say('', 'wa_c_cat:service_work');
  await h.say('60000');
  await h.say('', 'wa_c_fee:SENDER');
  await h.say('08031234567');
  await h.say('', 'wa_c_days:14');
  await h.say('guaranty'); // one bank matches: no extra question
  assert.match(h.sent.at(-1).text, /10-digit Guaranty Trust Bank account number/);
  await h.say('1111111111');
  assert.match(h.sent.at(-2).text, /your own account/);
  await h.say('0987654321');
  assert.match(h.sent.at(-1).text, /Account name: CHIDI OKAFOR\*\nIs this the seller/);
  await h.say('', 'wa_c_name:yes');
  await h.say('', 'wa_c_create');
  const [, request] = h.created[0];
  assert.deepEqual(request.agreement, { initiatorRole: 'SENDER', amount: 60000, disbursementType: 'ONE_TIME', category: 'service_work',
    description: 'Logo design for my shop', expectedReleaseDate: '2026-12-15', recipientAccountNumber: '0987654321', recipientBankCode: '058',
    payoutLocked: true, expectedRecipientName: 'CHIDI OKAFOR' });
  assert.match(h.sent.at(-1).text, /48 hours to accept/);
  const c = createHarness();
  await c.say('', 'wa_start');
  await c.say('cancel');
  assert.match(c.sent.at(-1).text, /Nothing was created/);
  assert.equal(c.created.length, 0);
});

import { dispatchNotifications } from './notification-dispatch';

test('WhatsApp updates go only to a connected number, once, and only when switched on', async () => {
  const run = async (available: any, number: string | null, prefs?: any) => {
    const sent: string[] = [], claimed = new Set<string>();
    const deps = { available, whatsappNumber: async () => number, claim: async (id: string) => !claimed.has(id) && !!claimed.add(id),
      sent: async () => {}, send: async (c: any) => { sent.push(c); } };
    const user = { phoneNumber: NUMBER, notificationPreferences: prefs };
    await dispatchNotifications({ id: 'act1' }, user, deps);
    await dispatchNotifications({ id: 'act1' }, user, deps);
    return sent;
  };
  assert.deepEqual(await run({ whatsapp: true }, NUMBER), ['whatsapp']);
  assert.deepEqual(await run({ whatsapp: true }, null), []);
  assert.deepEqual(await run({ whatsapp: false }, NUMBER), []);
  assert.deepEqual(await run({ whatsapp: true }, NUMBER, JSON.stringify({ whatsapp: false })), []);
});

import { sendWhatsAppReply } from './whatsapp-provider';

test('branded cards go with the connect, pay and created messages only when a card location is set', async () => {
  const off = harness({}, false);
  await off.say('hello');
  assert.equal(off.sent[0].interactive, undefined);
  const on = harness({ mediaBase: 'https://testing.cleerpayments.com/wa/' }, false);
  await on.say('hello');
  assert.deepEqual(on.sent[0].interactive, { kind: 'image', url: 'https://testing.cleerpayments.com/wa/wa-welcome.png' });
  assert.match(on.sent[0].text, /\*Welcome to Cleer\*/);
  const pay = harness({ mediaBase: 'https://testing.cleerpayments.com/wa' });
  await pay.say('', 'wa_act:pay:deal-0001-aaaa');
  assert.equal(pay.sent[0].interactive.url, 'https://testing.cleerpayments.com/wa/wa-pay.png');
  assert.match(pay.sent[0].text, /agreements\/details\/deal-0001-aaaa\?action=pay/);
  // Menus stay buttons; a greeting uses the Cleer name, not the WhatsApp profile name.
  await pay.say('menu');
  assert.equal(pay.sent.at(-1).interactive.kind, 'buttons');
  assert.equal(pay.sent.at(-1).interactive.header, 'Cleer');
  assert.match(pay.sent.at(-1).text, /^Hi Ada, what would you like to do\?/);
});

const CARD_KEY = 'k'.repeat(40);
const CARDS = 'https://testing.cleerpayments.com/wa';
const cardOf = (url: string) => parseCardPath(new URL(url).pathname, CARD_KEY);

test('deal cards carry the deal’s amount and step, signed so only Cleer’s own cards are drawn', async () => {
  const pay = harness({ mediaBase: CARDS, cardKey: CARD_KEY });
  await pay.say('', 'wa_act:pay:deal-0001-aaaa');
  assert.match(pay.sent[0].interactive.url, /^https:\/\/testing\.cleerpayments\.com\/wa\/card\/c2-pay-450000-[A-Za-z0-9_-]{22}\.png$/);
  assert.deepEqual(cardOf(pay.sent[0].interactive.url), { stage: 'pay', amount: 450000 });
  const ready = deal({ status: 'READY_FOR_RELEASE', amount: 1250000 });
  const release = harness({ mediaBase: CARDS, cardKey: CARD_KEY, deal: async () => ready, deals: async () => [ready] });
  await release.say('', `wa_act:release:${ready.id}`);
  assert.deepEqual(cardOf(release.sent.at(-1).interactive.url), { stage: 'release', amount: 1250000 });
  // Without the key, the same steps use their cards without an amount (never the old example amount).
  const plain = harness({ mediaBase: CARDS, deal: async () => ready, deals: async () => [ready] });
  await plain.say('', `wa_act:release:${ready.id}`);
  assert.equal(plain.sent.at(-1).interactive.url, `${CARDS}/wa-release.png`);
});

async function sellerDeal(invite?: AssistantDeps['invite']) {
  const h = createHarness();
  Object.assign(h.deps, { mediaBase: CARDS, cardKey: CARD_KEY, invite });
  await h.say('', 'wa_start');
  await h.say('', 'wa_c_role:seller');
  await h.say('iPhone 13, 128GB, black');
  await h.say('', 'wa_c_cat:physical_goods');
  await h.say('450k');
  await h.say('', 'wa_c_fee:SPLIT');
  await h.say('0803 123 4567');
  await h.say('', 'wa_c_days:7');
  await h.say('1');
  await h.say('', 'wa_c_create');
  return h.sent.at(-1);
}

test('the "Deal created" card says it was sent to the other person only when Cleer sent it', async () => {
  const sent = await sellerDeal(async () => 'whatsapp');
  assert.deepEqual(cardOf(sent.interactive.url), { stage: 'created', amount: 450000 });
  assert.match(sent.text, /^\*Deal NEWD-1234-ABCD created\*[\s\S]*✅ \*Sent to [^*]+ on WhatsApp\.\*/);
  const notSent = await sellerDeal(async () => 'none');
  assert.deepEqual(cardOf(notSent.interactive.url), { stage: 'shared', amount: 450000 });
  assert.match(notSent.text, /Share the deal link above/);
  const noInvite = await sellerDeal();
  assert.deepEqual(cardOf(noInvite.interactive.url), { stage: 'shared', amount: 450000 });
});

test('"Hi" from a new number: the Cleer logo with a welcome first, then a second message asking to join or log in', async () => {
  for (const hello of ['Hi', 'hi', 'Hello!', 'Hi Cleer', 'good morning']) {
    const h = signupHarness({ mediaBase: 'https://testing.cleerpayments.com/wa' });
    await h.say(hello);
    assert.equal(h.sent.length, 2, hello);
    assert.deepEqual(h.sent[0].interactive, { kind: 'image', url: 'https://testing.cleerpayments.com/wa/wa-welcome.png' });
    assert.match(h.sent[0].text, /^\*Welcome to Cleer\* 👋\nPay and get paid safely\. The buyer’s money is held until the item arrives, then the seller is paid\.$/);
    assert.equal(h.sent[1].interactive.kind, 'buttons');
    assert.match(h.sent[1].text, /^Are you new to Cleer, or do you already have an account\?/);
    assert.deepEqual(h.sent[1].interactive.options, [{ id: 'wa_s_new', title: 'Join Cleer' }, { id: 'wa_s_have', title: 'Log in' }]);
  }
  // "Log in" from a number with no account: the connect card, one message, link valid for 15 minutes.
  const k = signupHarness({ mediaBase: 'https://testing.cleerpayments.com/wa' });
  await k.say('hi'); await k.say('', 'wa_s_have');
  assert.deepEqual(k.sent.at(-1).interactive, { kind: 'image', url: 'https://testing.cleerpayments.com/wa/wa-welcome.png' });
  assert.match(k.sent.at(-1).text, /\*Connect your account:\*\nhttps:\/\/testing\.cleerpayments\.com\/w\/[A-Za-z0-9_-]{22}\n/);
  assert.match(k.sent.at(-1).text, /_Link valid for 15 minutes · Reply AGENT for help_$/);
  const off = harness({ mediaBase: 'https://testing.cleerpayments.com/wa' }, false);
  await off.say('hi');
  assert.doesNotMatch(off.sent[0].text, /JOIN/, 'JOIN is only offered when sign-up in chat is on');
});

test('button messages carry the Cleer header inside them; a card only goes on the last message of a reply', async () => {
  const h = signupHarness({ mediaBase: 'https://testing.cleerpayments.com/wa' });
  await h.say('', 'wa_s_what');
  assert.deepEqual(h.sent.at(-1).interactive.options.map((o: any) => o.title), ['Join Cleer', 'Log in']);
  for (const s of h.sent) assert.notEqual(s.interactive?.kind, 'image');
  assert.equal(h.sent.at(-1).interactive.header, 'Cleer');
  // "I have an account": the connect card comes last, as a single message.
  const k = signupHarness({ mediaBase: 'https://testing.cleerpayments.com/wa' });
  await k.say('', 'wa_s_have');
  assert.equal(k.sent.at(-1).interactive.kind, 'image');
  const linked = harness({ mediaBase: 'https://testing.cleerpayments.com/wa' });
  await linked.say('hi');
  assert.equal(linked.sent.length, 1);
  assert.equal(linked.sent[0].interactive.kind, 'buttons');
  assert.equal(linked.sent[0].interactive.header, 'Cleer');
  assert.equal(linked.sent[0].interactive.footer, 'Cleer · Payment held safely until delivery');
});

test('a linked customer still gets the menu for "Hi" when the site address is missing; only links refuse', async () => {
  const h = harness({ webBase: '' });
  assert.equal(await h.say('Hi'), 'handled');
  assert.match(h.sent[0].text, /^Hi Ada, what would you like to do\?/);
  await assert.rejects(h.say('', 'wa_act:pay:deal-0001-aaaa'), /WHATSAPP_ASSISTANT_NOT_READY/);
});

test('after connecting, the confirmation and the menu arrive as one message', async () => {
  const h = harness();
  await new WhatsAppAssistant(h.deps).welcome('wa_t', NUMBER, USER, 'Ada');
  assert.equal(h.sent.length, 1);
  assert.equal(h.sent[0].interactive.kind, 'buttons');
  assert.equal(h.sent[0].interactive.body, '✅ *WhatsApp connected*\nThis number is now connected to your Cleer account.\n\nWhat would you like to do?\n\n'
    + '🔒 _Paying and releasing money always opens Cleer. We never ask for your PIN or card details in chat._');
  assert.deepEqual(h.sent[0].interactive.options.map((o: any) => o.title), ['My deals', 'Start a deal', 'More']);
});

test('a picture Termii refuses is sent again as plain text', async () => {
  const env = { WHATSAPP_PROVIDER: 'termii', WHATSAPP_SUPPORT_ENABLED: 'true', WHATSAPP_API_KEY: 'k', WHATSAPP_PHONE_NUMBER_ID: 'device-123',
    WHATSAPP_TERMII_BASE_URL: 'https://v4.api.termii.com' };
  const calls: any[] = [];
  const request = (async (_url: string, init: any) => {
    const body = JSON.parse(init.body); calls.push(body);
    return new Response(JSON.stringify({ code: 'ok', message_id: 'x1', message: 'Successfully Sent' }), { status: body.type === 'image' ? 400 : 200 });
  }) as typeof fetch;
  await sendWhatsAppReply('+2348031234567', 'Hello', 'cb', env, { kind: 'image', url: 'https://testing.cleerpayments.com/wa/wa-pay.png' }, request);
  assert.equal(calls[0].type, 'image');
  assert.equal(calls[0].caption, 'Hello');
  assert.equal(calls.length, 2);
  assert.equal(calls[1].content, 'Hello');
});

test('a picture that timed out is not sent again as text, so the card can’t land after its own words', async () => {
  const env = { WHATSAPP_PROVIDER: 'termii', WHATSAPP_SUPPORT_ENABLED: 'true', WHATSAPP_API_KEY: 'k', WHATSAPP_PHONE_NUMBER_ID: 'device-123',
    WHATSAPP_TERMII_BASE_URL: 'https://v4.api.termii.com' };
  const calls: any[] = [];
  const slow = (async (_url: string, init: any) => { calls.push(JSON.parse(init.body)); throw new DOMException('timeout', 'TimeoutError'); }) as typeof fetch;
  await assert.rejects(sendWhatsAppReply('+2348031234567', 'Hello', 'cb', env, { kind: 'image', url: 'https://testing.cleerpayments.com/wa/wa-pay.png' }, slow),
    /WHATSAPP_DELIVERY_UNCONFIRMED/);
  assert.equal(calls.length, 1);
  const refused = (async (_url: string, init: any) => { const b = JSON.parse(init.body); calls.push(b);
    return new Response(JSON.stringify(b.type === 'image' ? { code: 'error', message: 'media' } : { code: 'ok', message_id: 'x2' }), { status: 200 }); }) as typeof fetch;
  await sendWhatsAppReply('+2348031234567', 'Hello', 'cb', env, { kind: 'image', url: 'https://testing.cleerpayments.com/wa/wa-pay.png' }, refused);
  assert.equal(calls.at(-1).content, 'Hello', 'a clear refusal still goes as text');
});

test('the site address comes from PUBLIC_WEB_BASE, as a bare https origin, or not at all', () => {
  assert.equal(publicWebBase({ PUBLIC_WEB_BASE: 'https://testing.cleerpayments.com/' }), 'https://testing.cleerpayments.com');
  assert.equal(publicWebBase({ PUBLIC_WEB_BASE: ' https://shop.example.ng ' }), 'https://shop.example.ng');
  for (const bad of [undefined, '', 'http://cleerpayments.com', 'https://cleerpayments.com/app', 'https://a@cleerpayments.com', 'https://cleerpayments.com/?x=1', 'nonsense'])
    assert.equal(publicWebBase({ PUBLIC_WEB_BASE: bad }), '', String(bad));
});

/** Chat sign-up with a fake account service: codes, the taken check and what reaches start(). */
function signupHarness(over: { taken?: boolean; mediaBase?: string } = {}) {
  const calls: any[] = []; let codeOk = '123456';
  const signup = {
    taken: async () => !!over.taken,
    start: async (input: any) => { calls.push(['start', input]); return 'wa-00000000-0000-0000-0000-000000000000'; },
    resend: async () => { calls.push(['resend']); },
    finish: async (_u: string, _p: string, code: string) => { if (code !== codeOk) throw new Error('SIGNUP_CODE_WRONG'); calls.push(['finish']); return 'new-user'; },
    discard: async () => { calls.push(['discard']); },
  };
  const h = harness({ signup, firstName: async () => 'Ada', ...(over.mediaBase ? { mediaBase: over.mediaBase } : {}) }, false);
  return { ...h, calls, setCode: (c: string) => { codeOk = c; } };
}

test('first contact: "Hi Cleer", Join Cleer explains the ID check, the number is confirmed, then the ID step', async () => {
  const h = signupHarness();
  await h.say('Hi Cleer');
  assert.match(h.sent[0].text, /^\*Welcome to Cleer\* 👋/);
  assert.doesNotMatch(h.sent[0].text + h.sent[1].text, /\/w\//, 'no connect link on first contact');
  await h.say('', 'wa_s_new');
  const why = h.sent.at(-1).text;
  assert.match(why, /^\*To use Cleer, I need to confirm who you are\.\*\nOnce only, about 2 minutes\. Have your NIN ready\. No NIN\? Use your BVN\./);
  assert.match(why, /\/policy\/tos/);
  assert.doesNotMatch(why, /2348021234567/, 'the full number is never repeated back');
  assert.doesNotMatch(why, /name/i, 'no name is asked: it comes from the ID check');
  assert.deepEqual(h.sent.at(-1).interactive.options.map((o: any) => o.title), ['Continue', 'Cancel']);
  await h.say('', 'wa_s_create');
  assert.deepEqual(h.calls[0], ['start', { phone: NUMBER, firstName: 'Pending', lastName: 'Verification' }]);
  assert.match(h.sent.at(-1).text, /6-digit code/);
  await h.say('000000');
  assert.match(h.sent.at(-1).text, /isn’t right/);
  await h.say('123 456');
  assert.equal(h.calls.at(-1)[0], 'finish');
  assert.deepEqual(await h.store.link(NUMBER), { userId: 'new-user', linkedAt: '2026-12-01T12:00:00.000Z', lastActiveAt: '2026-12-01T12:00:00.000Z' });
  const done = h.sent.at(-1).text;
  assert.match(done, /^✅ \*Number confirmed\*/);
  assert.match(done, /\*Next: confirm who you are\*, before any money moves\./);
  assert.match(done, /never ask for your NIN, BVN, PIN or card details in chat/);
  assert.deepEqual(h.sent.at(-1).interactive.options.map((o: any) => o.title), ['My deals', 'Start a deal', 'More']);
  assert.equal(h.states.at(-1)[2], 'new-user');
  await h.say('', 'wa_deals');
  assert.match(h.sent.at(-1).text, /Your deals/);
});

test('first contact: typed numbers and words work; JOIN and buttons from before still open an account', async () => {
  const h = signupHarness();
  await h.say('hello');
  await h.say('1');
  assert.match(h.sent.at(-1).text, /^\*To use Cleer, I need to confirm who you are\.\*/);
  await h.say('continue');
  assert.match(h.sent.at(-1).text, /6-digit code/);
  await h.say('123456');
  assert.match(h.sent.at(-1).text, /Number confirmed/);

  const login = signupHarness();
  await login.say('hello'); await login.say('2');
  assert.match(login.sent.at(-1).text, /Connect your account:/);
  const typed = signupHarness();
  await typed.say('hi'); await typed.say('log in');
  assert.match(typed.sent.at(-1).text, /Connect your account:/);

  const j = signupHarness();
  await j.say('JOIN');
  assert.match(j.sent.at(-1).text, /^\*To use Cleer, I need to confirm who you are\.\*/);
  const old = signupHarness();
  await old.say('', 'wa_s_sell');
  assert.match(old.sent.at(-1).text, /^\*To sell, I need to confirm who you are\.\*/);
  const lost = signupHarness();
  await lost.say('how much is garri');
  assert.match(lost.sent.at(-1).text, /Are you new to Cleer/);
});

test('sign-up: a number already on Cleer gets the connect link; BACK returns to the choices; CANCEL discards', async () => {
  const taken = signupHarness({ taken: true });
  await taken.say('hi'); await taken.say('', 'wa_s_sell');
  assert.match(taken.sent.at(-2).text, /already have a Cleer account/);
  assert.match(taken.sent.at(-1).text, /\/w\/[A-Za-z0-9_-]{22}/);
  assert.equal(taken.calls.length, 0);

  const h = signupHarness();
  await h.say('hi'); await h.say('', 'wa_s_sell');
  await h.say('back'); assert.match(h.sent.at(-1).text, /Are you new to Cleer/);
  await h.say('', 'wa_s_pay'); await h.say('', 'wa_s_create');
  await h.say('cancel');
  assert.deepEqual(h.calls.map(c => c[0]), ['start', 'discard']);
  assert.match(h.sent.at(-1).text, /No account was created/);
  assert.equal(await h.store.link(NUMBER), null);
});

test('sign-up: five wrong codes stop it and remove the unconfirmed account; "Log in" sends the connect link', async () => {
  const h = signupHarness();
  await h.say('hi'); await h.say('', 'wa_s_sell'); await h.say('', 'wa_s_create');
  for (let i = 0; i < 5; i++) await h.say('999999');
  assert.match(h.sent.at(-1).text, /Too many wrong codes/);
  assert.equal(h.calls.at(-1)[0], 'discard');
  assert.equal(await h.store.link(NUMBER), null);

  const k = signupHarness();
  await k.say('hello'); await k.say('', 'wa_s_have');
  assert.match(k.sent.at(-1).text, /Connect your account:/);
});

test('without the sign-up switch, new numbers keep getting the connect link', async () => {
  const h = harness({}, false);
  await h.say('hi');
  assert.match(h.sent[0].text, /\/w\/[A-Za-z0-9_-]{22}/);
  assert.equal(h.sent[0].interactive, undefined);
});

test('with the PIN page on, Confirm & release sends a one-time /w/pin link bound to this number, account and deal', async () => {
  const ready = deal({ status: 'READY_FOR_RELEASE' });
  const h = harness({ pinPage: true, deal: async () => ready, deals: async () => [ready] });
  await h.say('', `wa_act:release:${ready.id}`);
  const text = h.sent.at(-1).text;
  assert.match(text, /release \*₦450,000\*/);
  const token = /\/w\/pin\/([A-Za-z0-9_-]{24})(?![A-Za-z0-9_-])/.exec(text)?.[1];
  assert.ok(token, text);
  assert.doesNotMatch(text, /agreements\/details/, 'no sign-in page for chat customers');
  assert.deepEqual(await h.store.pinToken(token!), { number: NUMBER, userId: USER, action: 'release', dealId: ready.id, tries: 0 });
  h.tick(11 * 60);
  assert.equal(await h.store.pinToken(token!), null, '10 minutes only');
});

const ACCOUNT_PHONE = '+2348031234567';
function pinPage(over: { hasPin?: boolean; chat?: boolean; status?: string; buyer?: string } = {}) {
  const h = harness();
  const d = deal({ status: over.status ?? 'READY_FOR_RELEASE', senderId: over.buyer ?? USER });
  const calls: any[] = []; const done: any[] = []; const texts: [string, string][] = [];
  let hasPin = over.hasPin ?? true; const PIN = '482913';
  const deps: PinPageDeps = {
    store: h.store, deal: async id => id === d.id ? d : null,
    pin: async () => ({ hasPin, locked: false }),
    phone: async u => (u === USER ? ACCOUNT_PHONE : null), sms: async (to, text) => { texts.push([to, text]); },
    asUser: async (u, action, input) => {
      if (action === 'agreementContext') return { [d.id]: { recipientName: 'Tunde Bakare' } };
      calls.push([u, action, input]);
      if (action === 'setPin') { if (hasPin) throw new Error('PIN_CURRENT_REQUIRED|Enter your current PIN to change it.'); hasPin = true; return { set: true }; }
      if (input.pin !== PIN) throw new Error('PIN_WRONG|That PIN is not correct. 4 tries left.');
      d.status = 'PROCESSING_RELEASE'; return { id: d.id };
    },
    done: async (n, u, x) => { done.push([n, u, x.id]); }, limit: async () => true,
    webBase: 'https://testing.cleerpayments.com', chatNumber: '2348000000001',
  };
  const mk = async () => { if (over.chat) await h.store.markChatAccount(USER); return h.store.newPinToken(NUMBER, USER, 'release', d.id); };
  const lastCode = () => texts.at(-1)?.[1].match(/\b(\d{6})\b/)?.[1] ?? '';
  return { h, d, deps, calls, done, mk, PIN, texts, lastCode };
}

test('PIN page: the PIN goes to the app’s own releaseFunds as the customer; the link works once and wrong PINs use it up', async () => {
  const p = pinPage();
  const token = await p.mk();
  const view = await waPinAction(token, 'view', {}, p.deps);
  assert.deepEqual(view, { action: 'release', shortCode: 'ABCD-1234', item: 'iPhone 13', amount: '₦450,000', chatLink: 'https://wa.me/2348000000001',
    appLink: `https://testing.cleerpayments.com/agreements/details/${p.d.id}?action=release`, step: 'enter', locked: false, seller: 'Tunde Bakare' });
  await assert.rejects(waPinAction(token, 'release', { haveItem: true, pin: '12' }, p.deps), /PIN_INVALID/);
  await assert.rejects(waPinAction(token, 'release', { haveItem: true, pin: '111222' }, p.deps), /PIN_WRONG/);
  assert.equal((await p.h.store.pinToken(token))?.tries, 1);
  assert.equal((await waPinAction(token, 'release', { haveItem: true, pin: p.PIN }, p.deps)).step, 'done');
  assert.deepEqual(p.calls.at(-1), [USER, 'releaseFunds', { agreementId: p.d.id, pin: p.PIN }]);
  assert.deepEqual(p.done, [[NUMBER, USER, p.d.id]]);
  await assert.rejects(waPinAction(token, 'view', {}, p.deps), /EXPIRED/, 'single use');

  const q = pinPage(); const t2 = await q.mk();
  for (let i = 0; i < 5; i++) await assert.rejects(waPinAction(t2, 'release', { haveItem: true, pin: '111222' }, q.deps), /PIN_WRONG/);
  await assert.rejects(waPinAction(t2, 'release', { haveItem: true, pin: q.PIN }, q.deps), /EXPIRED/, 'five refused PINs end the link');
  await assert.rejects(waPinAction('not-a-real-token-at-all-xx', 'view', {}, q.deps), /EXPIRED/);
});

test('PIN page: a chat-made account sets its first PIN here; any other account without a PIN confirms with its password, as in the app', async () => {
  const chat = pinPage({ hasPin: false, chat: true });
  const token = await chat.mk();
  const first = await waPinAction(token, 'view', {}, chat.deps);
  assert.equal(first.step, 'create');
  assert.equal(first.codeTo, '+234803 ••• 4567');
  await assert.rejects(waPinAction(token, 'release', { haveItem: true, pin: chat.PIN, confirm: '000000' }, chat.deps), /PIN_MISMATCH/);
  assert.equal((await waPinAction(token, 'sendCode', {}, chat.deps)).codeSent, true);
  assert.equal((await waPinAction(token, 'release', { haveItem: true, pin: chat.PIN, confirm: chat.PIN, code: chat.lastCode() }, chat.deps)).step, 'done');
  assert.deepEqual(chat.calls.map(c => c[1]), ['setPin', 'releaseFunds']);

  const app = pinPage({ hasPin: false });
  const t2 = await app.mk();
  const view = await waPinAction(t2, 'view', {}, app.deps);
  assert.equal(view.step, 'password');
  assert.equal(view.appLink, `https://testing.cleerpayments.com/agreements/details/${app.d.id}?action=release`);
  await assert.rejects(waPinAction(t2, 'release', { haveItem: true, pin: app.PIN, confirm: app.PIN }, app.deps), /REAUTH_REQUIRED/);
  assert.equal(app.calls.length, 0, 'a WhatsApp link never gives an existing account its first PIN');
  await waPinAction(t2, 'release', { haveItem: true, password: 'hunter2!' }, { ...app.deps, asUser: async (u, a, i) => { if (a !== 'agreementContext') app.calls.push([u, a, i]); return {}; } });
  assert.deepEqual(app.calls, [[USER, 'releaseFunds', { agreementId: app.d.id, password: 'hunter2!' }]]);
});

test('PIN page: a first PIN needs the code texted to the account’s phone, so the WhatsApp chat alone can’t set it', async () => {
  const p = pinPage({ hasPin: false, chat: true });
  const token = await p.mk();
  await assert.rejects(waPinAction(token, 'release', { haveItem: true, pin: p.PIN, confirm: p.PIN }, p.deps), /CODE_REQUIRED/);
  await waPinAction(token, 'sendCode', {}, p.deps);
  assert.equal(p.texts.length, 1);
  assert.equal(p.texts[0][0], ACCOUNT_PHONE, 'texted to the phone on the account, by SMS, not to the chat');
  assert.match(p.texts[0][1], /^Your Cleer code is \d{6}\. .*Never share it/);
  const wrong = p.lastCode() === '000000' ? '000001' : '000000';
  await assert.rejects(waPinAction(token, 'release', { haveItem: true, pin: p.PIN, confirm: p.PIN, code: wrong }, p.deps), /CODE_WRONG/);
  assert.equal(p.calls.length, 0, 'no PIN is set on a wrong code');
  assert.equal((await p.h.store.pinToken(token))?.tries, 1, 'a wrong code uses up a try on the link');
  // A newer code replaces the old one.
  const old = p.lastCode();
  await waPinAction(token, 'sendCode', {}, p.deps);
  if (old !== p.lastCode()) await assert.rejects(waPinAction(token, 'release', { haveItem: true, pin: p.PIN, confirm: p.PIN, code: old }, p.deps), /CODE_WRONG/);
  const good = p.lastCode();
  assert.equal((await waPinAction(token, 'release', { haveItem: true, pin: p.PIN, confirm: p.PIN, code: good }, p.deps)).step, 'done');
  assert.equal(await p.h.store.usePinCode(USER, good), false, 'a code works once');

  // Five wrong codes spend it even if the right one comes next; codes expire after 10 minutes.
  const q = pinPage({ hasPin: false, chat: true });
  const code = await q.h.store.newPinCode(USER);
  const miss = code === '111111' ? '222222' : '111111';
  for (let i = 0; i < 5; i++) assert.equal(await q.h.store.usePinCode(USER, miss), false);
  assert.equal(await q.h.store.usePinCode(USER, code), false);
  const late = await q.h.store.newPinCode(USER);
  q.h.tick(601);
  assert.equal(await q.h.store.usePinCode(USER, late), false);

  // Sends are limited, and only the first-PIN step sends at all.
  const r = pinPage({ hasPin: false, chat: true });
  const t3 = await r.mk();
  await assert.rejects(waPinAction(t3, 'sendCode', {}, { ...r.deps, limit: async () => false }), /TOO_MANY/);
  assert.equal(r.texts.length, 0);
  await assert.rejects(waPinAction(t3, 'sendCode', {}, { ...r.deps, phone: async () => null }), /NO_PHONE/);
  const e = pinPage();
  await assert.rejects(waPinAction(await e.mk(), 'sendCode', {}, e.deps), /UNKNOWN_ACTION/);
  assert.equal(e.texts.length, 0);
});

test('PIN page: the buyer must tick that they have the item; the seller is named; a new PIN is texted to the account', async () => {
  const p = pinPage();
  const token = await p.mk();
  await assert.rejects(waPinAction(token, 'release', { pin: p.PIN }, p.deps), /CONFIRM_ITEM\|Tick the box to confirm you have the item/);
  await assert.rejects(waPinAction(token, 'release', { pin: p.PIN, haveItem: 'yes' }, p.deps), /CONFIRM_ITEM/, 'only a real tick counts');
  assert.equal(p.calls.length, 0, 'nothing is released without the tick');
  assert.equal((await p.h.store.pinToken(token))?.tries, 0, 'a missing tick doesn’t use up the link');
  p.d.serviceKind = 'REPAIR';
  await assert.rejects(waPinAction(token, 'release', { pin: p.PIN }, p.deps), /the work is done/);
  assert.equal((await waPinAction(token, 'view', {}, p.deps)).service, true);
  // The name lookup failing never blocks the page; a bank-account deal falls back to the checked account name.
  const q = pinPage(); q.d.expectedRecipientName = 'ADA OBI STORES';
  const failing = { ...q.deps, asUser: async (u: string, a: any, i: any) => { if (a === 'agreementContext') throw new Error('LOOKUP_FAILED'); return q.deps.asUser(u, a, i); } };
  assert.equal((await waPinAction(await q.mk(), 'view', {}, failing)).seller, 'ADA OBI STORES');

  const chat = pinPage({ hasPin: false, chat: true });
  const t = await chat.mk();
  await waPinAction(t, 'sendCode', {}, chat.deps);
  await waPinAction(t, 'release', { haveItem: true, pin: chat.PIN, confirm: chat.PIN, code: chat.lastCode() }, chat.deps);
  const alert = chat.texts.at(-1)!;
  assert.equal(alert[0], ACCOUNT_PHONE);
  assert.match(alert[1], /a PIN was just set on your Cleer account\. If this wasn't you, message Cleer now: wa\.me\/2348000000001/);
  assert.match(alert[1], /never ask for your PIN or ask you to release/);
});

test('PIN page: only the buyer, only while the payment is ready to release', async () => {
  const notBuyer = pinPage({ buyer: OTHER });
  await assert.rejects(waPinAction(await notBuyer.mk(), 'view', {}, notBuyer.deps), /EXPIRED/);
  const early = pinPage({ status: 'FUNDED' });
  await assert.rejects(waPinAction(await early.mk(), 'release', { haveItem: true, pin: early.PIN }, early.deps), /NOT_AVAILABLE/);
  assert.equal(early.calls.length, 0);
  const already = pinPage({ status: 'RELEASED' });
  assert.equal((await waPinAction(await already.mk(), 'view', {}, already.deps)).step, 'done');
});

test('after the PIN page releases, the chat says so once and shows the menu', async () => {
  const h = harness();
  const a = new WhatsAppAssistant(h.deps);
  h.thread.channelAddress = NUMBER;
  assert.equal(await a.released('wa_t', NUMBER, deal({ status: 'PROCESSING_RELEASE' })), 'sent');
  assert.match(h.sent.at(-1).text, /Payment released · ABCD-1234/);
  assert.match(h.sent.at(-1).text, /paying the seller ₦450,000/);
  assert.equal(await a.released('wa_t', '+2348000000000', deal()), 'no-thread', 'never to another number');
});

test('with cards, "Payment released" comes on its card, with the menu to reply to by number', async () => {
  const h = harness({ mediaBase: CARDS, cardKey: CARD_KEY });
  h.thread.channelAddress = NUMBER;
  assert.equal(await new WhatsAppAssistant(h.deps).released('wa_t', NUMBER, deal({ status: 'PROCESSING_RELEASE' })), 'sent');
  assert.deepEqual(cardOf(h.sent.at(-1).interactive.url), { stage: 'released', amount: 450000 });
  assert.match(h.sent.at(-1).text, /^✅ \*Payment released · ABCD-1234\*\n[\s\S]*What next\? Reply \*1\* for My deals, \*2\* for Start a deal or \*3\* for More\.$/);
  await h.say('1');
  assert.match(h.sent.at(-1).text, /^\*Your deals\*/);
});

// Find a product by typing in chat (wa-bot/find-flow.ts).
const findDeps = (sellers: any[] = [{ name: 'Kemi Phones', handle: 'kemi-phones', city: 'Ikeja', product: 'iPhone 13 128GB', listingId: 'listing-0001', price: 450000, salePrice: null, match: 'exact', delivery: ['COURIER', 'MEETUP'], pickup: true }]) => {
  const searches: any[] = [];
  return { searches, find: { search: async (_u: string, product: string, city: string) => { searches.push([product, city]); return { sellers, outside: 0 }; } } };
};

test('a typed request finds the item and answers with its price, shop and a Cleer link to buy it', async () => {
  const f = findDeps();
  const h = harness({ find: f.find });
  await h.say('I dey find iPhone 13 for Ikeja');
  assert.deepEqual(f.searches, [['iPhone 13', 'Ikeja']]);
  assert.equal(h.sent.length, 1);
  assert.match(h.sent[0].text, /iPhone 13 128GB\* · ₦450,000/);
  assert.match(h.sent[0].text, /Kemi Phones, Ikeja · courier, meet up, pick up/);
  assert.match(h.sent[0].text, /Buy safely: https:\/\/testing\.cleerpayments\.com\/s\/kemi-phones\?listing=listing-0001\n/);
  assert.equal(h.acts.length, 0, 'finding never acts on a deal');
  assert.equal(await h.store.session(NUMBER), null);
});

test('with no place said, the place is asked for and the answer runs the search', async () => {
  const f = findDeps();
  const h = harness({ find: f.find });
  await h.say('find bone straight wig');
  assert.match(h.sent[0].text, /Where should I look for “bone straight wig”/);
  assert.equal(f.searches.length, 0);
  await h.say('around Lekki');
  assert.deepEqual(f.searches, [['bone straight wig', 'Lekki']]);
  assert.match(h.sent[1].text, /Found on Cleer/);
});

test('"Find a product" from More asks what to look for; MENU leaves it', async () => {
  const f = findDeps();
  const h = harness({ find: f.find });
  await h.say('', 'wa_more');
  assert.match(h.sent[0].text, /Find a product/);
  await h.say('', 'wa_find');
  assert.match(h.sent[1].text, /What are you looking for, and where\?/);
  await h.say('menu');
  assert.match(h.sent[2].text, /what would you like to do/i);
  assert.equal(f.searches.length, 0);
  await h.say('', 'wa_find');
  await h.say('ankara fabric in Wuse');
  assert.deepEqual(f.searches, [['ankara fabric', 'Wuse']]);
});

test('nothing found says so and links to the full search; shop-only results are not offered as items', async () => {
  const f = findDeps([{ shop: { handle: 'kemi-phones', name: 'Kemi Phones' } }]);
  const h = harness({ find: f.find });
  await h.say('find ps5 in Ikeja');
  assert.match(h.sent[0].text, /Nothing on Cleer yet for “ps5” near Ikeja/);
  assert.match(h.sent[0].text, /https:\/\/testing\.cleerpayments\.com\/nearby\?q=ps5&area=Ikeja/);
  assert.doesNotMatch(h.sent[0].text, /Buy safely/);
});

test('a request for help is not taken as shopping, and other words still get the menu with the FIND hint', async () => {
  const f = findDeps();
  const h = harness({ find: f.find });
  await h.say('I need help with my deal');
  assert.match(h.sent[0].text, /didn’t understand/);
  assert.match(h.sent[0].text, /reply \*FIND\*/);
  assert.equal(f.searches.length, 0);
});

test('searches from one number are limited, and a failed search says to try again', async () => {
  const f = findDeps();
  const limited = harness({ find: f.find, limit: async name => name !== 'waFind' });
  await limited.say('find iPhone 13 in Ikeja');
  assert.match(limited.sent[0].text, /searched a lot/);
  assert.equal(f.searches.length, 0);
  const broken = harness({ find: { search: async () => { throw new Error('SEARCH_UNAVAILABLE|We could not search right now. Try again.'); } } });
  await broken.say('find iPhone 13 in Ikeja');
  assert.match(broken.sent[0].text, /could not search right now/);
});

test('without the find feature a typed request is answered as before', async () => {
  const h = harness();
  await h.say('find iPhone 13 in Ikeja');
  assert.match(h.sent[0].text, /didn’t understand/);
  assert.doesNotMatch(h.sent[0].text, /FIND/);
});

test('a buyer with no account sends the seller’s deal code: the deal, the verified seller and the one place to pay', async () => {
  const offers: Record<string, any> = { '7Q2K-ABCD-EFGH': { item: 'Ankara dress', amount: 25000, seller: 'Tunde B.', verified: true, url: 'https://testing.cleerpayments.com/a/7Q2K-ABCD-EFGH' } };
  const h = harness({ dealOffer: async (code: string) => offers[code] ?? null }, false);
  await h.say('I want to pay for Ankara dress (7Q2K-ABCD-EFGH)');
  assert.equal(h.sent.at(-1).text, ['*Hi, this is Cleer.*', 'Tunde B. (ID verified) is selling: *Ankara dress* · ₦25,000.',
    'You see it before the seller is paid: your money is held until you receive it and check it.', '',
    '*Agree and pay safely here:*', 'https://testing.cleerpayments.com/a/7Q2K-ABCD-EFGH', '',
    '_No app needed. You do not need to send a screenshot: the bank tells us when you pay. We never ask for your PIN or a code in chat._'].join('\n'));
  // A code that is not an open offer says so, and never a link.
  await h.say('zzzz-zzzz-zzzz');
  assert.match(h.sent.at(-1).text, /^We couldn’t find an open deal \*ZZZZ-ZZZZ-ZZZZ\*\./);
  assert.doesNotMatch(h.sent.at(-1).text, /\/a\//);
  // A link that points anywhere but this Cleer site is never passed on.
  const fake = harness({ dealOffer: async () => ({ item: 'x', amount: 5000, seller: 'A', verified: false, url: 'https://evil.example/a/7Q2K-ABCD-EFGH' }) }, false);
  await fake.say('7Q2K-ABCD-EFGH');
  assert.match(fake.sent.at(-1).text, /^We couldn’t find an open deal/);
});

test('a photo or file is never taken as proof of payment: the bank is the only proof, and a person is one word away', async () => {
  const h = harness();
  for (const said of ['[image message received. Ask the customer to describe it in text; attachments are not imported.]',
    '[Message without text received. Ask the customer to describe it in text; attachments are not imported.]']) {
    await h.say(said);
    assert.match(h.sent.at(-1).text, /^\*I can’t open photos or files in this chat\.\*\nIf that is a payment screenshot: I never confirm a payment from a screenshot\. I only trust the bank/);
    assert.match(h.sent.at(-1).text, /Reply \*AGENT\*/);
  }
});

test('a buyer with an account sends a seller’s code: Agree and pay stays in the chat with a bank account number', async () => {
  const offer = { item: 'Ankara dress', amount: 25000, seller: 'Tunde B.', verified: true, url: 'https://testing.cleerpayments.com/a/7Q2K-ABCD-EFGH' };
  const deal = { id: 'deal-0001-abcd', senderId: USER, status: 'AWAITING_FUNDING', amount: 25000, description: 'Ankara dress', deliveryChoice: 'SELF' };
  const joined: string[] = [];
  const h = harness({ dealOffer: async () => offer, pay: {
    join: async (userId: string, code: string) => { joined.push(`${userId}:${code}`); return deal.id; }, deal: async () => deal, total: () => 25200,
    customer: async () => 'cus_1', account: async () => ({ accountNumber: '9912345678', bankName: 'Wema Bank', amount: 25200 }) } });
  await h.say('I want to pay for Ankara dress (7q2k-abcd-efgh)');
  const card = h.sent.at(-1);
  assert.deepEqual(card.interactive.options.map((o: { id: string }) => o.id), ['wa_offer:7Q2K-ABCD-EFGH', 'wa_offerlink:7Q2K-ABCD-EFGH', 'wa_menu']);
  assert.match(card.interactive.body, /^Tunde B\. \(ID verified\) is selling: \*Ankara dress\* · ₦25,000\./);
  assert.deepEqual(joined, [], 'nothing is agreed until the tap');
  await h.say('1');
  assert.deepEqual(joined, [`${USER}:7Q2K-ABCD-EFGH`]);
  assert.deepEqual(h.sent.slice(-3).map((s: { text: string }) => s.text.split('\n')[0]), ['*Agreed. Pay ₦25,200 by bank transfer*', '9912345678',
    'Send exactly *₦25,200*, fees included. I’ll confirm here the moment the bank tells us. No screenshot needed.']);
  // The other button is the page, for card or USSD.
  await h.say('Pay on Cleer', 'wa_offerlink:7Q2K-ABCD-EFGH');
  assert.equal(h.sent.at(-1).text, 'Pay by card, USSD or transfer on Cleer:\nhttps://testing.cleerpayments.com/a/7Q2K-ABCD-EFGH');
});

test('RATE 5 rates the newest finished deal with the app’s own rule; refusals are said in its words', async () => {
  const rated: string[] = [];
  let refuse = '';
  const finished = { id: 'deal-0009-done', shortCode: '9DN4-E5FG', status: 'RELEASED', amount: 25000, senderId: USER, recipientId: 'seller', participants: [USER, 'seller'], updatedAt: '2026-12-20T10:00:00Z' };
  const h = harness({ deals: async () => [finished], rate: async (userId: string, dealId: string, stars: number) => { if (refuse) throw new Error(refuse); rated.push(`${userId}:${dealId}:${stars}`); } });
  await h.say('rate 5');
  assert.deepEqual(rated, [`${USER}:deal-0009-done:5`]);
  assert.match(h.sent.at(-1).text, /^⭐ \*Thank you\.\* You gave 5 out of 5 for \*9DN4-E5FG\*\./);
  await h.say('4 stars');
  assert.equal(rated.at(-1), `${USER}:deal-0009-done:4`);
  refuse = 'ALREADY_RATED|You already rated this deal.';
  await h.say('RATE 3');
  assert.equal(h.sent.at(-1).text, 'You already rated this deal.');
  // A bare number is still a menu choice, never a rating; 6 is not a rating at all.
  const before = rated.length;
  await h.say('rate 6'); await h.say('5');
  assert.equal(rated.length, before);
  const none = harness({ deals: async () => [], rate: async () => { throw new Error('never'); } });
  await none.say('rate 5');
  assert.match(none.sent.at(-1).text, /^You have no finished deal to rate yet\./);
});
