import assert from 'node:assert/strict';
import test from 'node:test';
import { riderChat, currentJob, isRiderTurn, type RiderChatDeps } from './rider-chat';
import { WhatsAppAssistant, type AssistantDeps } from './assistant';
import type { RiderJob } from '../rider-chat-ops';

const PHONE = '+2348031112222';
const job = (over: Partial<RiderJob> = {}): RiderJob => ({ id: 'ship-1', ref: '7KQ2', status: 'BOOKED', step: 0, accepted: false, arrived: false, declined: false, done: false,
  canAct: true, atDoor: false, item: 'Phone, small sealed box', dropArea: 'Ikeja, Lagos', lang: 'en', deliveredAt: null,
  pickup: { name: 'Adaeze', phone: '+2348020000001', address: '12 Allen Avenue, Ikeja', lat: 6.6, lng: 3.35 }, buyer: null,
  fee: { amount: 2500, status: 'AWAITING_RECIPIENT', accepted: false, bankDue: false, bankLast4: null, paidAt: null }, ...over });

function deps(jobs: RiderJob[], answers: Record<string, any> = {}) {
  const acts: any[] = [];
  let langs: string[] = [];
  const d: RiderChatDeps = {
    jobs: async () => jobs,
    act: async (_p, id, action, extra) => { acts.push([id, action, extra]); return answers[action] ?? { ok: true, message: 'ok' }; },
    setLang: async (_p, l) => { langs.push(l); },
    bankLink: async () => 'https://rider.example/?view=bank#tok',
    now: () => Date.parse('2026-12-08T09:00:00Z'),
  };
  return { d, acts, langs: () => langs };
}
const en = { step: 'rider', draft: { lang: 'en' } };

test('a new rider is asked their language first, and the choice is kept for their jobs', async () => {
  const { d, langs } = deps([job()]);
  const first = await riderChat(PHONE, 'hi', undefined, null, d);
  assert.equal(first.out[0].interactive?.kind, 'list');
  assert.deepEqual(first.session?.options, ['r_lang:en', 'r_lang:pcm', 'r_lang:yo', 'r_lang:ha', 'r_lang:ig']);
  // Typing "2" picks Pidgin and shows the job in Pidgin, with Accept and "No be for me".
  const next = await riderChat(PHONE, '2', undefined, first.session, d);
  assert.deepEqual(langs(), ['pcm']);
  assert.match(next.out[0].text, /New delivery work · 7KQ2/);
  assert.deepEqual(next.out[0].interactive && next.out[0].interactive.kind === 'buttons' && next.out[0].interactive.options.map(o => o.title), ['Accept · ₦2,500', 'No be for me']);
});

test('the job card shows the area only, the fee, and passing on closes it', async () => {
  const { d, acts } = deps([job()]);
  const r = await riderChat(PHONE, 'hi', undefined, en, d);
  assert.match(r.out[0].text, /Drop-off: Ikeja, Lagos/);
  assert.match(r.out[0].text, /You get: ₦2,500/);
  const passed = await riderChat(PHONE, '', 'r_pass:ship-1', r.session, d);
  assert.deepEqual(acts.at(-1), ['ship-1', 'decline', undefined]);
  assert.equal(passed.out[0].text, 'Job passed on. Thank you.');
});

test('accepting a fee waits for it to be paid before pickup', async () => {
  const { d, acts } = deps([job()]);
  const r = await riderChat(PHONE, '', 'r_accept:ship-1', en, d);
  assert.deepEqual(acts.map(a => a[1]), ['acceptFee']);
  assert.match(r.out[0].text, /Don’t pick up yet/);
});

test('at pickup: I’m here, then the seller’s code typed in chat; a wrong code is refused', async () => {
  const booked = job({ fee: { amount: 2500, status: 'FUNDED', accepted: true, bankDue: false, bankLast4: null, paidAt: null } });
  const { d, acts } = deps([booked], { pickup: { ok: false, wrongCode: true, message: 'That pickup code doesn’t match.' } });
  const go = await riderChat(PHONE, 'hi', undefined, en, d);
  // One message, as in the design: the fee is secured, where to go, and the buttons, with numbers for phones that can't tap.
  assert.equal(go.out.length, 1);
  assert.match(go.out[0].text, /Your fee is secured\. Go and pick up the parcel\.\n/);
  assert.match(go.out[0].text, /No buttons on this phone\? Type the number: 1 I’m here · 2 Open map · 3 Call /);
  assert.deepEqual(go.out[0].interactive && go.out[0].interactive.kind === 'buttons' && go.out[0].interactive.options.map(o => o.id), ['r_here:ship-1', 'r_map:ship-1', 'r_callseller:ship-1']);
  const here = await riderChat(PHONE, '', 'r_here:ship-1', go.session, d);
  assert.deepEqual(acts.map(a => a[1]), ['accept', 'arrived']);
  assert.equal(here.session?.step, 'rider:pickupCode');
  const wrong = await riderChat(PHONE, '4 8 2 9', undefined, here.session, d);
  assert.deepEqual(acts.at(-1), ['ship-1', 'pickup', { code: '4829' }]);
  assert.match(wrong.out[0].text, /isn’t right/);
});

test('at the door: a wrong buyer’s code says how many tries are left; the right one asks for the bank by link', async () => {
  const onWay = job({ status: 'OUT_FOR_DELIVERY', accepted: true, arrived: true, atDoor: true, buyer: { name: 'Tunde', phone: '+2348030000002', address: '14 Adeniyi Jones Ave' },
    fee: { amount: 2500, status: 'FUNDED', accepted: true, bankDue: false, bankLast4: null, paidAt: null } });
  let tries = 0;
  const { d } = deps([onWay]);
  d.act = async (_p, _id, action) => action === 'delivered' && tries++ === 0 ? { ok: false, wrongCode: true, triesLeft: 4, message: 'x' } : { ok: true, message: 'Delivered. Code confirmed.' };
  const s = { step: 'rider:doorCode', draft: { lang: 'en', jobId: 'ship-1' } };
  const wrong = await riderChat(PHONE, '482 193', undefined, s, d);
  assert.match(wrong.out[0].text, /4 tries left/);
  const right = await riderChat(PHONE, '482913', undefined, s, d);
  assert.match(right.out[0].text, /Delivered\. Thank you/);
  assert.match(right.out[0].text, /handed to Tunde at 10:00/); // Lagos time
  assert.match(right.out[1].text, /https:\/\/rider\.example\/\?view=bank#tok/);
  assert.match(right.out[1].text, /never ask for bank details, NIN or a PIN in this chat/);
});

test('couldn’t deliver: reasons in a list, then taking it back with “buyer called”; something else asks for a note', async () => {
  const onWay = job({ status: 'OUT_FOR_DELIVERY', accepted: true, arrived: true, buyer: { name: 'Tunde', phone: null, address: null } });
  const { d, acts } = deps([onWay]);
  const list = await riderChat(PHONE, '', 'r_fail:ship-1', en, d);
  assert.equal(list.out[0].interactive?.kind, 'list');
  const back = await riderChat(PHONE, '1', undefined, list.session, d);
  assert.deepEqual(acts.at(-1), ['ship-1', 'couldntDeliver', { reason: 'UNREACHABLE' }]);
  assert.match(back.out[0].text, /neighbour or gateman/);
  assert.match(back.out[1].text, /Taking it back/);
  const other = await riderChat(PHONE, '5', undefined, list.session, d);
  assert.equal(other.session?.step, 'rider:note');
  const note = await riderChat(PHONE, 'Gate locked, nobody home', undefined, other.session, d);
  assert.deepEqual(acts.at(-1), ['ship-1', 'problem', { note: 'Gate locked, nobody home' }]);
  assert.match(note.out[0].text, /Problem recorded/);
});

test('menu: jobs today, earnings and talk to Cleer', async () => {
  const done = job({ id: 'ship-0', ref: '3MX8', status: 'DELIVERED', done: true, deliveredAt: '2026-12-08T08:30:00Z',
    fee: { amount: 3800, status: 'RELEASED', accepted: true, bankDue: false, bankLast4: '3321', paidAt: '2026-12-08T08:45:00Z' } });
  const { d } = deps([done, job()]);
  const menu = await riderChat(PHONE, 'menu', undefined, en, d);
  assert.deepEqual(menu.out[0].interactive && menu.out[0].interactive.kind === 'buttons' && menu.out[0].interactive.options.map(o => o.id), ['r_jobs', 'r_earn', 'r_staff']);
  const jobs = await riderChat(PHONE, '', 'r_jobs', en, d);
  assert.match(jobs.out[0].text, /3MX8 · Adaeze · delivered · ₦3,800/);
  assert.match(jobs.out[0].text, /7KQ2 · Adaeze · new · ₦2,500/);
  const earn = await riderChat(PHONE, '', 'r_earn', en, d);
  assert.match(earn.out[0].text, /Today: ₦3,800 from 1 job/);
  assert.match(earn.out[0].text, /Paid to your bank: ₦3,800/);
  const staff = await riderChat(PHONE, '', 'r_staff', en, d);
  assert.equal(staff.handoff, true);
});

test('which job and which turn', () => {
  assert.equal(currentJob([job({ id: 'a', declined: true }), job({ id: 'b' })])?.id, 'b');
  assert.equal(currentJob([job({ id: 'a' }), job({ id: 'b', accepted: true })])?.id, 'b');
  assert.equal(isRiderTurn(null, 'r_jobs'), true);
  assert.equal(isRiderTurn({ step: 'rider' }, 'wa_menu'), false);
  assert.equal(isRiderTurn({ step: 'menu' }, undefined, 'rider'), true);
});

test('the assistant hands a rider with no Cleer account to the rider chat, and keeps customers where they were', async () => {
  const sessions = new Map<string, any>(); const sent: any[] = [];
  const store: any = { claim: async () => true, link: async (n: string) => n === '+2348099999999' ? { userId: 'u1' } : null, session: async (n: string) => sessions.get(n) ?? null,
    saveSession: async (n: string, s: any) => { sessions.set(n, s); }, clearSession: async (n: string) => { sessions.delete(n); } };
  const { d } = deps([job()]);
  const a = new WhatsAppAssistant({ store, threads: { thread: async () => ({ status: 'AI' }), reply: async (r: any) => { sent.push(r); }, setAssistantState: async () => undefined },
    deals: async () => [], deal: async () => null, act: async () => '', limit: async () => true, webBase: 'https://testing.cleerpayments.com', rider: d } as AssistantDeps);
  await a.handle({ messageId: 'm1', threadId: 't', number: PHONE, name: 'Musa', text: 'hello' });
  assert.match(sent.at(-1).text, /Which language do you want/);
  assert.equal(sessions.get(PHONE).step, 'rider');
  // A linked customer is not pulled into the rider chat by a greeting.
  await a.handle({ messageId: 'm2', threadId: 't2', number: '+2348099999999', name: 'Ada', text: 'hi' });
  assert.doesNotMatch(sent.at(-1).text, /Which language/);
});

test('the job card shows how far the drop-off is, and a rider with a saved bank sees where the fee goes', async () => {
  const saved = job({ dropKm: 4.2, fee: { amount: 3800, status: 'AWAITING_RECIPIENT', accepted: false, bankDue: false, bankLast4: '3321', bankName: 'Opay', paidAt: null } });
  const { d } = deps([saved]);
  const r = await riderChat(PHONE, 'hi', undefined, en, d);
  assert.match(r.out[0].text, /Drop-off: Ikeja, Lagos · about 4\.2 km/);
  assert.match(r.out[0].text, /You get: ₦3,800 · paid to Opay •••• 3321/);
  const plain = await riderChat(PHONE, 'hi', undefined, en, deps([job()]).d);
  assert.match(plain.out[0].text, /You get: ₦2,500 · Cleer pays it to your bank/);
  assert.doesNotMatch(plain.out[0].text, /about .* km/, 'no distance is made up without both pins');
});

test('couldn’t deliver: when Cleer is calling the buyer the rider is told, and the seller must confirm the return', async () => {
  const onWay = job({ status: 'OUT_FOR_DELIVERY', accepted: true, arrived: true, buyer: { name: 'Tunde', phone: '+2348030000002', address: '14 Adeniyi Jones Ave' },
    fee: { amount: 2500, status: 'FUNDED', accepted: true, bankDue: false, bankLast4: null, paidAt: null } });
  const { d, acts } = deps([onWay], { couldntDeliver: { ok: true, message: 'Recorded. We’re calling the buyer now. If they call you, go again. If not, take it back to the seller.' } });
  const r = await riderChat(PHONE, '', 'r_reason:UNREACHABLE', { step: 'rider:reason', draft: { lang: 'en', jobId: 'ship-1' } }, d);
  const back = r.out.find(o => o.interactive)!;
  assert.match(back.text, /Ask for their 4-digit return code and type it here/);
  assert.equal(r.session?.step, 'rider');
  await riderChat(PHONE, '1111', undefined, r.session, d);
  assert.equal(acts.some(([, action]) => action === 'returned'), false);
});

test('a paid rider sees where the money went, can get a receipt, and is told they won’t be asked for the bank again', async () => {
  const paid = job({ status: 'CONFIRMED', accepted: true, arrived: true, done: true, deliveredAt: '2026-12-08T08:50:00Z',
    fee: { amount: 2500, status: 'RELEASED', accepted: true, bankDue: false, bankLast4: '3321', bankName: 'Opay', paidAt: '2026-12-08T09:14:00Z' } });
  const { d } = deps([paid]);
  const earn = await riderChat(PHONE, '', 'r_earn', en, d);
  const msg = earn.out.find(o => o.interactive)!;
  assert.match(msg.text, /💸 \*₦2,500 sent to your bank\*\nOpay •••• 3321\nJob 7KQ2 · 10:14 AM/);
  assert.equal(msg.interactive!.kind === 'buttons' && msg.interactive!.options[0].id, 'r_receipt:ship-1');
  assert.ok(earn.out.some(o => /No need to add it again/.test(o.text)));
  const receipt = await riderChat(PHONE, '', 'r_receipt:ship-1', earn.session, d);
  assert.match(receipt.out[0].text, /Cleer receipt\*\nJob 7KQ2\nDelivery fee: ₦2,500\nPaid to: Opay •••• 3321\nSent: 10:14 AM/);
  // Someone else's job id never produces a receipt.
  const none = await riderChat(PHONE, '', 'r_receipt:not-mine', earn.session, d);
  assert.ok(!none.out.some(o => /receipt/i.test(o.text)));
});

test('the bank step in chat only ever points to the secure page and never asks for numbers here', async () => {
  const atDoor = job({ status: 'OUT_FOR_DELIVERY', accepted: true, arrived: true, atDoor: true, buyer: { name: 'Tunde', phone: null, address: null },
    fee: { amount: 2500, status: 'FUNDED', accepted: true, bankDue: false, bankLast4: null, paidAt: null } });
  const { d } = deps([atDoor], { delivered: { ok: true, message: 'Delivered. Code confirmed.' } });
  const r = await riderChat(PHONE, '482913', undefined, { step: 'rider:doorCode', draft: { lang: 'en', jobId: 'ship-1' } }, d);
  assert.match(r.out[0].text, /handed to Tunde at 10:00 AM/);
  const bank = r.out.find(o => /Add your bank/.test(o.text))!;
  assert.match(bank.text, /Add bank on a secure Cleer page: https:\/\/rider\.example\/\?view=bank#tok/);
  assert.match(bank.text, /We never ask for bank details, NIN or a PIN in this chat/);
});

test('a changed address is shown to a rider in chat, with “Can’t go there” (tapped or typed)', async () => {
  const onWay = job({ status: 'OUT_FOR_DELIVERY', accepted: true, arrived: true, fee: null,
    buyer: { name: 'Tunde', phone: '+2348030000142', address: '14 Allen Avenue, Ikeja' }, move: { state: 'MOVED', area: 'Lagos', km: 1.4, extra: null } });
  const { d, acts } = deps([onWay], { noNewAddress: { ok: true, message: 'Noted. Deliver to the first address.' } });
  const r = await riderChat(PHONE, 'hi', undefined, en, d);
  assert.match(r.out[0].text, /The buyer changed the address \(1\.4 km from the first\)/);
  const card = r.out.at(-1)!.interactive!;
  // Four choices: a list (WhatsApp allows three buttons).
  assert.equal(card.kind, 'list');
  assert.ok(card.kind === 'list' && card.sections[0].options.some(o => o.id === 'r_nomove:ship-1'));
  const no = await riderChat(PHONE, '', 'r_nomove:ship-1', r.session, d);
  assert.deepEqual(acts.at(-1), ['ship-1', 'noNewAddress', undefined]);
  assert.match(no.out[0].text, /Take it to the first address/);
  await riderChat(PHONE, 'cant go there', undefined, en, d);
  assert.deepEqual(acts.at(-1), ['ship-1', 'noNewAddress', undefined]);
  // Waiting for the buyer to pay: the rider keeps to the first address.
  const wait = deps([{ ...onWay, move: { state: 'PENDING', area: 'Lagos', km: 11, extra: 1750 } }]);
  const w = await riderChat(PHONE, 'hi', undefined, en, wait.d);
  assert.match(w.out[0].text, /They pay ₦1,750 extra first\. Keep going to the first address/);
});
