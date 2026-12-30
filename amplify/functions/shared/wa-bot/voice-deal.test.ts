import assert from 'node:assert/strict';
import test from 'node:test';
import { checkFields, dealFromWords, draftFromVoice, heardMessage, maskedPhone, missing, phoneFromSpeech, spokenAmounts } from './voice-deal';
import { hearVoiceNote, noteFormat, VOICE_NOTE } from '../speech';
import { fetchWhatsAppAudio, mediaHostAllowed } from '../wa-media';
import { parseWhatsAppEvents } from '../whatsapp-support';
import { termiiAudio } from '../termii-whatsapp';
import { inviteLine, inviteSms, inviteTemplate, inviteToDeal } from '../deal-invite';
import { WhatsAppAssistant, type AssistantDeps, type Incoming } from './assistant';
import { WaStore } from './store';
import { GetCommand, PutCommand, DeleteCommand } from '@aws-sdk/lib-dynamodb';

// The Svc-9 board's sample: the tailor's voice note.
const SAID = 'Ngozi, a dress, twenty five thousand naira, ready Saturday. Her number is 0806 123 2210.';
const TODAY = '2026-12-14'; // a Monday in Lagos

test('phone numbers are read from the words, in figures or said digit by digit', () => {
  assert.equal(phoneFromSpeech(SAID), '+2348061232210');
  assert.equal(phoneFromSpeech('her number na zero eight zero six one two three double two one zero'), '+2348061232210');
  assert.equal(phoneFromSpeech('call plus two three four eight zero six one two three two two one zero'), '+2348061232210');
  assert.equal(phoneFromSpeech('08061232210'), '+2348061232210');
  assert.equal(phoneFromSpeech('twenty five thousand, ready Saturday'), null);
  assert.equal(phoneFromSpeech('my account is 0123456789'), null, 'an account number is not a phone number');
  assert.equal(maskedPhone('+2348061232210'), '0806 ••• 2210');
});

test('amounts in words count as said', () => {
  assert.ok(spokenAmounts('twenty five thousand naira').has(25000));
  assert.ok(spokenAmounts('one hundred and fifty thousand').has(150000));
  assert.ok(spokenAmounts('two million five hundred thousand').has(2_500_000));
  assert.ok(spokenAmounts('forty-five thousand').has(45000));
});

test('only what the seller said is kept; dates must be soon and not past', () => {
  const ok = checkFields({ customerName: 'Ngozi', description: 'a dress', amount: 25000, readyDate: '2026-12-19', category: 'service_work' }, SAID, TODAY);
  assert.deepEqual(ok, { customerName: 'Ngozi', description: 'a dress', amount: 25000, readyDate: '2026-12-19', category: 'service_work' });
  const made = checkFields({ customerName: 'Mrs Ngozi Okafor', description: 'a silk gown', amount: 30000, readyDate: '2026-12-01', category: 'other' }, SAID, TODAY);
  assert.deepEqual(made, { customerName: null, description: null, amount: null, readyDate: null, category: null }, 'invented name, item, price, a past date: all dropped');
  assert.equal(checkFields({ readyDate: '2027-09-01' }, SAID, TODAY).readyDate, null, 'months away is not trusted');
});

test('number runs are taken out before the model; prices stay', async () => {
  const { withoutNumbers } = await import('./voice-deal');
  assert.equal(withoutNumbers(SAID), 'Ngozi, a dress, twenty five thousand naira, ready Saturday. Her number is [number] .');
  assert.equal(withoutNumbers('zero eight zero six one two three double two one zero, price 25,000'), '[number] price 25,000');
  assert.equal(withoutNumbers('four hundred and fifty thousand'), 'four hundred and fifty thousand');
});

test('the phone number never goes to the model', async () => {
  let seen = '';
  const f = await dealFromWords(SAID, TODAY, async text => { seen = text; return { customerName: 'Ngozi', description: 'a dress', amount: 25000, readyDate: '2026-12-19', category: 'service_work' }; });
  assert.doesNotMatch(seen, /0806|2210/);
  assert.equal(f.phone, '+2348061232210');
  assert.equal(f.amount, 25000);
  // A model failure still leaves the phone, and asks for the rest.
  const broken = await dealFromWords(SAID, TODAY, async () => { throw new Error('down'); });
  assert.deepEqual(missing(broken), ['what it is', 'the price']);
});

test('“I heard” shows the deal and the fee, and asks before anything is made', () => {
  const f = { customerName: 'Ngozi', description: 'dress', amount: 25000, readyDate: '2026-12-19', category: 'service_work' as const, phone: '+2348061232210' };
  const r = heardMessage(f, false);
  assert.match(r.text, /^\*I heard:\*\nNgozi · dress · ₦25,000 · ready Sat 19 Dec\nTheir number: 0806 ••• 2210\nCleer fee ₦[\d,]+, paid by Ngozi\n\n\*Is that right\?\*$/);
  assert.deepEqual(r.interactive!.kind === 'buttons' && r.interactive!.options.map(o => o.id), ['wa_v_yes', 'wa_v_again', 'wa_v_type']);
  assert.ok(r.interactive!.kind === 'buttons' && r.interactive!.options.every(o => o.title.length <= 20), 'WhatsApp button titles are 20 characters at most');
  const unsure = heardMessage({ ...f, phone: null }, true);
  assert.match(unsure.text, /hard to hear/);
  assert.match(unsure.text, /I didn’t catch the customer’s phone number/);
  assert.deepEqual(unsure.interactive!.kind === 'buttons' && unsure.interactive!.options.map(o => o.id), ['wa_v_type', 'wa_c_cancel']);
  const d = draftFromVoice(f, Date.parse('2026-12-14T09:00:00Z'));
  assert.deepEqual({ role: d.role, days: d.days, readyDate: d.readyDate, feeBearer: d.feeBearer, phone: d.phone }, { role: 'seller', days: 5, readyDate: '2026-12-19', feeBearer: 'SENDER', phone: '+2348061232210' });
});

test('voice notes: Ogg from WhatsApp is heard directly; the two wordings must agree; limits and sizes hold', async () => {
  assert.equal(noteFormat('audio/ogg; codecs=opus'), 'ogg');
  assert.equal(noteFormat('audio/amr'), null);
  const formats: string[] = [];
  const heard = await hearVoiceNote(Buffer.from('OggS...'), 'audio/ogg; codecs=opus', 'u1', async (_b, format) => { formats.push(format); return SAID; }, async () => true);
  assert.deepEqual(heard, { text: SAID, unsure: false });
  assert.deepEqual(formats, ['ogg', 'ogg']);
  const differ = await hearVoiceNote(Buffer.from('OggS'), 'audio/ogg', 'u1', async (_b, _f, prompt) => prompt.startsWith('Transcribe the speech') ? 'Ngozi dress' : 'Ngozi a dress twenty five thousand', async () => true);
  assert.deepEqual(differ, { text: 'Ngozi dress', unsure: true });
  await assert.rejects(hearVoiceNote(Buffer.alloc(VOICE_NOTE.maxBytes + 1), 'audio/ogg', 'u1', async () => '', async () => true), /too long/);
  await assert.rejects(hearVoiceNote(Buffer.from('x'), 'audio/amr', 'u1', async () => '', async () => true), /only listen to voice notes/);
  await assert.rejects(hearVoiceNote(Buffer.from('x'), 'audio/ogg', 'u1', async () => '', async () => false), /a lot of voice notes/);
});

test('voice notes arrive with their media reference from Meta and Termii', () => {
  const meta = parseWhatsAppEvents({ object: 'whatsapp_business_account', entry: [{ id: '111', changes: [{ field: 'messages', value: { messaging_product: 'whatsapp', metadata: { phone_number_id: '222' },
    messages: [{ from: '2348021234567', id: 'wamid.abc', timestamp: String(Math.floor(Date.now() / 1000)), type: 'audio', audio: { id: '987654321', mime_type: 'audio/ogg; codecs=opus', voice: true } }] } }] }] }, '111', '222');
  assert.deepEqual(meta.messages[0].audio, { provider: 'meta', mediaId: '987654321', mime: 'audio/ogg; codecs=opus' });
  assert.match(meta.messages[0].text, /audio message received/, 'staff still see that a voice note came');
  assert.deepEqual(termiiAudio({ messageType: 'audio', message: { audio: { url: 'https://media.termii.com/x/voice.ogg', mime_type: 'audio/ogg' } } }),
    { audio: { provider: 'termii', url: 'https://media.termii.com/x/voice.ogg', mime: 'audio/ogg' } });
  assert.deepEqual(termiiAudio({ messageType: 'text', message: 'hello' }), {});
  assert.deepEqual(termiiAudio({ messageType: 'audio', mediaUrl: 'http://media.termii.com/v.ogg' }), {}, 'never plain http');
});

test('voice notes are fetched only from the provider’s media hosts, with Cleer’s token only ever sent to Meta', async () => {
  assert.ok(mediaHostAllowed('https://lookaside.fbsbx.com/whatsapp_business/attachments/?mid=1', 'meta'));
  assert.ok(!mediaHostAllowed('https://evil.example/x.ogg', 'termii'));
  assert.ok(!mediaHostAllowed('https://169.254.169.254/latest', 'termii'));
  assert.ok(!mediaHostAllowed('https://media.termii.com/x.ogg', 'meta'));
  const env = { WHATSAPP_OTP_URL: 'https://graph.facebook.com/v27.0/222/messages', WHATSAPP_API_KEY: 'token-abc' };
  const calls: [string, any][] = [];
  const fake = (async (url: string, init: any) => {
    calls.push([url, init.headers]);
    if (url.startsWith('https://graph.facebook.com/v27.0/987654321')) return new Response(JSON.stringify({ url: 'https://lookaside.fbsbx.com/whatsapp_business/attachments/?mid=1', mime_type: 'audio/ogg', file_size: 12 }));
    return new Response(Buffer.from('OggS-voice'), { headers: { 'content-length': '10' } });
  }) as unknown as typeof fetch;
  const got = await fetchWhatsAppAudio({ provider: 'meta', mediaId: '987654321' }, env, fake);
  assert.equal(got.bytes.toString(), 'OggS-voice');
  assert.equal(got.mime, 'audio/ogg');
  assert.ok(calls.every(([, h]) => h.Authorization === 'Bearer token-abc'));
  const elsewhere = (async (url: string) => url.includes('graph.facebook.com') ? new Response(JSON.stringify({ url: 'https://evil.example/x' })) : new Response('x')) as unknown as typeof fetch;
  await assert.rejects(fetchWhatsAppAudio({ provider: 'meta', mediaId: '987654321' }, env, elsewhere), /AUDIO_UNAVAILABLE/);
  const big = (async (url: string) => url.includes('graph') ? new Response(JSON.stringify({ url: 'https://lookaside.fbsbx.com/a', file_size: VOICE_NOTE.maxBytes + 1 })) : new Response('x')) as unknown as typeof fetch;
  await assert.rejects(fetchWhatsAppAudio({ provider: 'meta', mediaId: '987654321' }, env, big), /AUDIO_TOO_LONG/);
  const termiiHeaders: any[] = [];
  await fetchWhatsAppAudio({ provider: 'termii', url: 'https://media.termii.com/v.ogg', mime: 'audio/ogg' }, env,
    (async (_u: string, init: any) => { termiiHeaders.push(init.headers); return new Response('OggS'); }) as unknown as typeof fetch);
  assert.deepEqual(termiiHeaders, [{}], 'no token to Termii’s media host');
});

test('the deal goes to the customer: in the app if they have Cleer, else the approved template, else a text', async () => {
  const sent: string[] = [];
  const base = { hasAccount: async () => false, sendSms: async (p: string, t: string) => { sent.push(`sms ${p} ${t}`); }, limit: async () => true };
  const input = { senderId: 'u1', phone: '+2348061232210', seller: 'Bisi', item: 'dress', link: 'https://testing.cleerpayments.com/a/NEWD-1234' };
  assert.equal(await inviteToDeal({ ...base, hasAccount: async () => true }, input), 'app');
  assert.equal(await inviteToDeal({ ...base, template: async (p, s, i, l) => { sent.push(`wa ${p} ${s} ${i} ${l}`); } }, input), 'whatsapp');
  assert.equal(sent.at(-1), 'wa +2348061232210 Bisi dress https://testing.cleerpayments.com/a/NEWD-1234');
  assert.equal(await inviteToDeal({ ...base, template: async () => { throw new Error('refused'); } }, input), 'sms', 'a refused template falls back to a text');
  assert.equal(sent.at(-1), `sms +2348061232210 ${inviteSms('Bisi', 'dress', input.link)}`);
  assert.ok(inviteSms('Bisi', 'dress', input.link).length <= 160);
  assert.equal(await inviteToDeal({ ...base, sendSms: async () => { throw new Error('no'); } }, input), 'none');
  assert.equal(await inviteToDeal({ ...base, limit: async () => false }, input), 'none', 'a seller can’t use Cleer to text many numbers');
  assert.equal(await inviteToDeal(base, { ...input, phone: '123' }), 'none');
  assert.equal(inviteLine('whatsapp', 'Ngozi', true), '✅ *Sent to Ngozi on WhatsApp.* I’ll tell you here when they pay.');
  assert.equal(inviteTemplate({}), undefined);
  assert.equal(typeof inviteTemplate({ WHATSAPP_PROVIDER: 'termii', WHATSAPP_DEAL_INVITE_TEMPLATE: 'deal-invite-1' }), 'function');
  assert.equal(inviteTemplate({ WHATSAPP_DEAL_INVITE_TEMPLATE: 'Bad Name!' }), undefined);
});

test('the Termii invite template gets its values as numbered variables, as Termii\'s template form defines them', async () => {
  const posted: any[] = [];
  const env = { WHATSAPP_PROVIDER: 'termii', WHATSAPP_DEAL_INVITE_TEMPLATE: '01a26075-9ebd-7b67-8193-e243ad95cc58',
    WHATSAPP_TERMII_BASE_URL: 'https://v4.api.termii.com', WHATSAPP_API_KEY: 'termii-key', WHATSAPP_PHONE_NUMBER_ID: 'device-1234' };
  const send = inviteTemplate(env, (async (url: string, init: any) => {
    posted.push({ url, body: JSON.parse(init.body) });
    return new Response(JSON.stringify({ code: 'ok', message_id: '42' }));
  }) as unknown as typeof fetch)!;
  await send('+2348061232210', 'Bisi', 'dress', 'https://testing.cleerpayments.com/a/NEWD-1234');
  assert.equal(posted[0].url, 'https://v4.api.termii.com/api/send/template');
  assert.equal(posted[0].body.template_id, '01a26075-9ebd-7b67-8193-e243ad95cc58');
  assert.deepEqual(posted[0].body.data, { '1': 'Bisi', '2': 'dress', '3': 'https://testing.cleerpayments.com/a/NEWD-1234' });
});

test('with the card template set, the invite goes with the "New deal" card as its picture; without a card, the text one', async () => {
  const posted: any[] = [];
  const env = { WHATSAPP_PROVIDER: 'termii', WHATSAPP_DEAL_INVITE_TEMPLATE: 'text-template-1', WHATSAPP_DEAL_INVITE_CARD_TEMPLATE: 'card-template-1',
    WHATSAPP_TERMII_BASE_URL: 'https://v4.api.termii.com', WHATSAPP_API_KEY: 'termii-key', WHATSAPP_PHONE_NUMBER_ID: 'device-1234' };
  const send = inviteTemplate(env, (async (url: string, init: any) => {
    posted.push({ url, body: JSON.parse(init.body) });
    return new Response(JSON.stringify({ code: 'ok', message_id: '42' }));
  }) as unknown as typeof fetch)!;
  const card = 'https://testing.cleerpayments.com/wa/wa-received.png';
  await send('+2348061232210', 'Bisi', 'dress', 'https://testing.cleerpayments.com/a/NEWD-1234', card);
  assert.equal(posted[0].url, 'https://v4.api.termii.com/api/send/template/media');
  assert.equal(posted[0].body.template_id, 'card-template-1');
  assert.deepEqual(posted[0].body.media, { url: card, caption: 'Cleer' });
  assert.deepEqual(posted[0].body.data, { '1': 'Bisi', '2': 'dress', '3': 'https://testing.cleerpayments.com/a/NEWD-1234' });
  await send('+2348061232210', 'Bisi', 'dress', 'https://testing.cleerpayments.com/a/NEWD-1234');
  assert.equal(posted[1].url, 'https://v4.api.termii.com/api/send/template');
  assert.equal(posted[1].body.template_id, 'text-template-1');
  // Only an https picture goes to Termii.
  await assert.rejects(send('+2348061232210', 'Bisi', 'dress', 'x', 'http://example.com/a.png'), /WHATSAPP_REPLY_INVALID/);
  // The inviter's input carries the card through to the template.
  const seen: any[] = [];
  assert.equal(await inviteToDeal({ hasAccount: async () => false, sendSms: async () => undefined, limit: async () => true,
    template: async (...a) => { seen.push(a); } }, { senderId: 'u1', phone: '+2348061232210', seller: 'Bisi', item: 'dress', link: 'https://x.test/a/1', card }), 'whatsapp');
  assert.equal(seen[0][4], card);
});

/** Enough of the store's DynamoDB for links and sessions. */
function db() {
  const rows = new Map<string, any>();
  return { rows, async send(c: any) {
    const i = c.input;
    if (c instanceof GetCommand) return { Item: rows.get(i.Key.id) };
    if (c instanceof PutCommand) { if (i.ConditionExpression === 'attribute_not_exists(id)' && rows.has(i.Item.id)) { const e = new Error('c'); e.name = 'ConditionalCheckFailedException'; throw e; } rows.set(i.Item.id, { ...i.Item }); return {}; }
    if (c instanceof DeleteCommand) { rows.delete(i.Key.id); return {}; }
    return {};
  } };
}

function voiceBot(over: { payouts?: number; heard?: string; fields?: any; textEnabled?: boolean } = {}) {
  const d = db();
  const NUMBER = '+2348021234567';
  d.rows.set(`WALINK#NUM#${NUMBER}`, { userId: 'u1', status: 'ACTIVE', linkedAt: '2026-12-14T08:00:00.000Z' });
  const sent: any[] = [], created: any[] = [], invited: any[] = [];
  const payouts = Array.from({ length: over.payouts ?? 1 }, (_, i) => ({ accountNumber: `012345678${i}`, bankCode: '058', bankName: 'GTBank', accountName: 'BISI ADE' }));
  const deps: AssistantDeps = {
    store: new WaStore(d, 'table', () => Date.parse('2026-12-14T09:00:00Z')),
    threads: { thread: async () => ({ id: 'wa_t', status: 'AI' }), reply: async r => { sent.push(r); }, setAssistantState: async () => {} },
    deals: async () => [], deal: async () => null, act: async () => '', limit: async () => true, webBase: 'https://testing.cleerpayments.com',
    now: () => Date.parse('2026-12-14T09:00:00Z'),
    create: { payouts: async () => payouts, banks: async () => [], lookup: async () => ({}),
      create: async (u, r) => { created.push([u, r]); return { id: 'new', shortCode: 'NEWD-1234', status: 'AWAITING_RECIPIENT' }; } },
    sellerText: over.textEnabled ? (text, today) => dealFromWords(text, today, async () => over.fields ?? { customerName: 'Ngozi', description: 'dress', amount: 25000, readyDate: '2026-12-19', category: 'service_work' }) : undefined,
    voice: {
      fetchAudio: async () => ({ bytes: Buffer.from('OggS'), mime: 'audio/ogg' }),
      hear: async () => ({ text: over.heard ?? SAID, unsure: false }),
      extract: async () => over.fields ?? { customerName: 'Ngozi', description: 'dress', amount: 25000, readyDate: '2026-12-19', category: 'service_work' },
    },
    invite: async (u, deal, phone, item) => { invited.push([u, deal.shortCode, phone, item]); return 'whatsapp'; },
  };
  let n = 0;
  const send = (m: Partial<Incoming>) => new WhatsAppAssistant(deps).handle({ messageId: `m${n++}`, threadId: 'wa_t', number: NUMBER, name: 'Bisi', text: '', ...m } as Incoming);
  return { sent, created, invited, deps, db: d, text: (text: string) => send({ text }), voice: () => send({ text: '[audio message received]', audio: { provider: 'meta', mediaId: '1' } }), tap: (choiceId: string) => send({ choiceId }) };
}

test('Svc-9: voice note → “I heard” → yes: the deal is made by the app’s createAgreement and sent to Ngozi', async () => {
  const b = voiceBot();
  await b.voice();
  assert.match(b.sent.at(-1).text, /^\*I heard:\*\nNgozi · dress · ₦25,000 · ready Sat 19 Dec/);
  assert.equal(b.created.length, 0, 'nothing is made before the seller says yes');
  await b.tap('wa_v_yes');
  assert.equal(b.created.length, 1);
  const [user, request] = b.created[0];
  assert.equal(user, 'u1');
  assert.deepEqual({ role: request.agreement.initiatorRole, amount: request.agreement.amount, description: request.agreement.description, due: request.agreement.expectedReleaseDate, category: request.agreement.category,
    account: request.agreement.recipientAccountNumber, phone: request.options.invitedPhone, fee: request.options.feeBearer },
    { role: 'RECIPIENT', amount: 25000, description: 'dress', due: '2026-12-19', category: 'service_work', account: '0123456780', phone: '+2348061232210', fee: 'SENDER' });
  assert.deepEqual(b.invited, [['u1', 'NEWD-1234', '+2348061232210', 'dress']]);
  // One message: the "Deal created" card keeps its picture, with how it was sent at the end.
  assert.match(b.sent.at(-1).text, /^\*Deal NEWD-1234 created\*[\s\S]*\n\n✅ \*Sent to Ngozi on WhatsApp\.\* I’ll tell you here when they pay\.$/);
  assert.doesNotMatch(b.sent.map(s => s.text).join('\n'), /We’ve sent it/);
});

test('Svc-9: several payout accounts are asked first; a missing number is asked for; “say it again” waits', async () => {
  const many = voiceBot({ payouts: 2 });
  await many.voice();
  await many.tap('wa_v_yes');
  assert.equal(many.created.length, 0);
  assert.match(many.sent.at(-1).text, /Where should we pay you/);
  await many.tap('wa_c_payout:1');
  assert.match(many.sent.at(-1).text, /Review your deal[\s\S]*Finish by: 19 Dec 2026/);
  await many.tap('wa_c_create');
  assert.equal(many.created[0][1].agreement.recipientAccountNumber, '0123456781');
  assert.equal(many.invited.length, 1, 'the typed flow sends it too');

  const noNumber = voiceBot({ heard: 'Ngozi, a dress, twenty five thousand naira, ready Saturday' });
  await noNumber.voice();
  assert.match(noNumber.sent.at(-1).text, /I didn’t catch the customer’s phone number/);
  await noNumber.tap('wa_v_yes');
  assert.equal(noNumber.created.length, 0, 'never made with something missing');
  await noNumber.tap('wa_v_type');
  assert.match(noNumber.sent.at(-1).text, /How much is it\?/, 'the typed flow carries on from what was heard');

  const again = voiceBot();
  await again.voice();
  await again.tap('wa_v_again');
  assert.match(again.sent.at(-1).text, /Send another voice note/);
  assert.equal(again.created.length, 0);
});


test('seller text drafts ask category, fee, delivery, payout and explicit final review; confirm only once', async () => {
  const b = voiceBot({ textEnabled: true });
  await b.text('I just sold Ngozi a dress for 25k. Her number is 0806 123 2210.');
  assert.match(b.sent.at(-2).text, /New seller deal draft/);
  assert.match(b.sent.at(-2).text, /25,000/);
  assert.equal(b.created.length, 0);
  await b.tap('wa_c_cat:physical_goods');
  assert.match(b.sent.at(-1).text, /Who pays/);
  await b.tap('wa_c_fee:SPLIT');
  assert.match(b.sent.at(-1).text, /When should/);
  await b.tap('wa_c_days:3');
  await b.tap('wa_c_payout:0');
  const review = b.sent.at(-1);
  assert.match(review.text, /Review your deal/);
  const confirm = review.interactive.options[0].id;
  assert.match(confirm, /^wa_c_create:[a-f0-9]{24}$/);
  await b.tap('wa_c_create:stale');
  assert.equal(b.created.length, 0);
  await Promise.all([b.tap(confirm), b.tap(confirm)]);
  assert.equal(b.created.length, 1);
  assert.equal(b.invited.length, 1);
  assert.equal(b.created[0][0], 'u1');
  assert.equal(b.created[0][1].agreement.amount, 25000);
  assert.equal(b.created[0][1].options.invitedPhone, '+2348061232210');
  assert.equal(b.created[0][1].options.feeBearer, 'SPLIT');
  await b.tap(confirm);
  assert.equal(b.created.length, 1);
});

test('text draft flag off and unlinked users cannot create a seller draft', async () => {
  const a = voiceBot();
  await a.text('I sold a dress for 25k to 0806 123 2210.');
  assert.doesNotMatch(a.sent.map(x => x.text).join(' '), /New seller deal draft/);
  const b = voiceBot({ textEnabled: true });
  await b.deps.store.unlinkNumber('+2348021234567');
  await b.text('I sold a dress for 25k to 0806 123 2210.');
  assert.match(b.sent.at(-1).text, /Connect your/);
  assert.equal(b.created.length, 0);
});

test('missing or invented amount and own phone fall back to guided entry', async () => {
  const b = voiceBot({ textEnabled: true, fields: { description: 'dress', amount: 99999 } });
  await b.text('I sold a dress for 25k to 0802 123 4567.');
  await b.tap('wa_c_cat:physical_goods');
  assert.match(b.sent.at(-1).text, /How much/);
  await b.text('25000');
  await b.tap('wa_c_fee:SENDER');
  assert.match(b.sent.at(-1).text, /buyer’s phone number/);
  assert.equal(b.created.length, 0);
});

test('another linked seller cannot resume the first seller’s draft; read-only status is caller scoped', async () => {
  const b = voiceBot({ textEnabled: true });
  await b.text('I sold Ngozi a dress for 25k to 0806 123 2210.');
  const sameNumber = '+2348021234567';
  // Simulate a stale session after an account re-link: the owner check must discard it even if cleanup failed.
  b.db.rows.set(`WALINK#NUM#${sameNumber}`, { userId: 'u2', status: 'ACTIVE', linkedAt: '2026-12-14T08:00:00.000Z' });
  await b.tap('wa_c_cat:physical_goods');
  assert.equal(b.created.length, 0);
  assert.doesNotMatch(b.sent.at(-1).text, /Who pays/);
  const seen: string[] = [];
  b.deps.deals = async user => { seen.push(user); return []; };
  await b.text('Buyer don pay?');
  assert.deepEqual(seen, ['u2']);
  assert.equal(b.created.length, 0);
});


test('disabling seller text discards an unconfirmed draft and prevents its confirmation', async () => {
  const b = voiceBot({ textEnabled: true });
  await b.text('I sold Ngozi a dress for 25k to 0806 123 2210.');
  await b.tap('wa_c_cat:physical_goods');
  await b.tap('wa_c_fee:SENDER');
  await b.tap('wa_c_days:3');
  await b.tap('wa_c_payout:0');
  const confirm = b.sent.at(-1).interactive.options[0].id;
  b.deps.sellerText = undefined;
  await b.tap(confirm);
  assert.equal(b.created.length, 0);
});
