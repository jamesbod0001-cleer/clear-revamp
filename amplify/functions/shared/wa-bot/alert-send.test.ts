import test from 'node:test';
import assert from 'node:assert/strict';
import { sendWhatsAppAlert, type AlertSendDeps } from './alert-send';
import { parseCardPath } from '../wa-card';
import type { WaSession } from './store';

const KEY = 'k'.repeat(40);
const BASE = 'https://testing.cleerpayments.com/wa';
const TO = '+2348061232210';
const DEAL = { shortCode: 'ABCD-1234', description: 'iPhone 13', amount: 450000, senderId: 'buyer-1', recipientId: 'seller-1' };
const paid = { userId: 'seller-1', heading: 'Check your payment in Cleer', entityId: 'deal-1' };

function deps(session: WaSession | null, over: Partial<AlertSendDeps> = {}) {
  const sent: any[] = []; const saved: any[] = [];
  const d: AlertSendDeps = {
    session: async () => session, saveSession: async (n, s) => { saved.push([n, s]); },
    context: async () => ({ deal: DEAL, otherName: 'Tunde Bello' }),
    image: async (n, url, caption) => { sent.push({ kind: 'image', n, url, caption }); },
    interactive: async (n, m) => { sent.push({ kind: 'buttons', n, m }); },
    template: async (n, id, data) => { sent.push({ kind: 'template', n, id, data }); },
    templateMedia: async (n, id, data, url) => { sent.push({ kind: 'card-template', n, id, data, url }); },
    cardBase: BASE, cardKey: KEY, updateTemplate: 'tpl-update', ...over,
  };
  return { d, sent, saved };
}
const card = (url: string) => parseCardPath(new URL(url).pathname, KEY);

test('in the open chat, a deal alert comes on its card, and the numbers do what the buttons did', async () => {
  const { d, sent, saved } = deps({ step: 'menu' });
  assert.equal(await sendWhatsAppAlert(TO, 'Ada', paid, d), 'card');
  assert.deepEqual(card(sent[0].url), { stage: 'funded', amount: 450000 });
  assert.match(sent[0].caption, /^🛡️ \*PAID · held safely\*\nTunde paid \*₦450,000\* for ABCD-1234, confirmed by the bank\./);
  assert.match(sent[0].caption, /Reply \*1\* to track delivery, \*2\* if you can’t send it or \*3\* to report a problem\.$/);
  assert.deepEqual(saved, [[TO, { step: 'menu', options: ['wa_act:track:deal-1', 'wa_act:cantsend:deal-1', 'wa_act:problem:deal-1'] }]]);
});

test('each alert has its step’s card', async () => {
  const cases: [any, string][] = [
    [{ userId: 'seller-1', heading: 'Agreement Received' }, 'received'],
    [{ userId: 'seller-1', heading: 'Payout sent' }, 'earned'],
    [{ userId: 'seller-1', heading: 'Item Received' }, 'earned'],
    [{ userId: 'buyer-1', heading: 'Funds Secured' }, 'paid'],
    [{ userId: 'buyer-1', heading: 'Out for delivery' }, 'onway'],
    [{ userId: 'buyer-1', heading: 'Confirm Item Received' }, 'release'],
  ];
  for (const [a, stage] of cases) {
    const { d, sent } = deps({ step: 'menu' });
    await sendWhatsAppAlert(TO, 'Ada', { ...a, entityId: 'deal-1' }, d);
    assert.equal(card(sent[0].url)?.stage, stage, a.heading);
  }
  const { d, sent } = deps({ step: 'menu' });
  await sendWhatsAppAlert(TO, 'Ada', { userId: 'buyer-1', heading: 'Confirm Item Received', entityId: 'deal-1' }, d);
  assert.match(sent[0].caption, /Something wrong\? Don’t release\.\n\nReply \*1\* to confirm and release or \*2\* to report a problem\.$/);
});

test('a chat in the middle of something keeps its choices: the alert comes with buttons, as before', async () => {
  const { d, sent, saved } = deps({ step: 'c_amount' });
  assert.equal(await sendWhatsAppAlert(TO, 'Ada', paid, d), 'buttons');
  assert.equal(sent[0].m.kind, 'buttons');
  assert.equal(saved.length, 0);
  // No cards (no site), or the picture refused: buttons too.
  const off = deps({ step: 'menu' }, { cardBase: '' });
  assert.equal(await sendWhatsAppAlert(TO, 'Ada', paid, off.d), 'buttons');
  const refused = deps({ step: 'menu' }, { image: async () => { throw new Error('WHATSAPP_MEDIA_REFUSED'); } });
  assert.equal(await sendWhatsAppAlert(TO, 'Ada', paid, refused.d), 'buttons');
});

test('outside the chat: the update template, with the card as its picture once that template is set', async () => {
  const text = deps(null);
  assert.equal(await sendWhatsAppAlert(TO, 'Ada', paid, text.d), 'template');
  assert.deepEqual(text.sent[0], { kind: 'template', n: TO, id: 'tpl-update', data: { '1': 'Ada', '2': 'Check your payment in Cleer', '3': 'Open Cleer for details.' } });
  const withCard = deps(null, { updateCardTemplate: 'tpl-update-card' });
  assert.equal(await sendWhatsAppAlert(TO, 'Ada', paid, withCard.d), 'card-template');
  assert.equal(withCard.sent[0].id, 'tpl-update-card');
  assert.deepEqual(card(withCard.sent[0].url), { stage: 'funded', amount: 450000 });
  // Not a deal alert (a security notice, say): the text template, without reading any deal.
  let read = 0;
  const other = deps(null, { updateCardTemplate: 'tpl-update-card', context: async () => { read++; return {}; } });
  assert.equal(await sendWhatsAppAlert(TO, 'Ada', { userId: 'seller-1', heading: 'New sign-in' }, other.d), 'template');
  assert.equal(read, 0);
});
