import test from 'node:test';
import assert from 'node:assert/strict';
import { WhatsAppAssistant } from './assistant';

// PayBtn-5: "Or send the code to Cleer on WhatsApp · We reply with the same page".
const WEB = 'https://cleerpayments.com';
const make = (payCode: (code: string) => Promise<any>, limit = async () => true) => {
  const replies: string[] = [];
  const bot = new WhatsAppAssistant({
    store: { claim: async () => true, link: async () => null, linkNumber: async () => undefined, newLinkToken: async () => 't', unlinkNumber: async () => undefined,
      session: async () => null, saveSession: async () => undefined, clearSession: async () => undefined } as any,
    threads: { thread: async () => undefined, reply: async (r: any) => { replies.push(r.text); }, setAssistantState: async () => undefined },
    deals: async () => [], deal: async () => null, act: async () => '', limit, webBase: WEB, payCode,
  } as any);
  return { bot, replies };
};
const msg = (text: string) => ({ messageId: `m-${text}`, threadId: 'th', number: '2348031234567', name: 'Ngozi', text });

test('a pay code sent on WhatsApp gets the seller’s own page back, from Cleer’s site, with the warning', async () => {
  const { bot, replies } = make(async code => code === 'HEAD45' ? { title: 'Wireless headphones', seller: 'Tunde B.', url: `${WEB}/p/tunde/headphones?c=code` } : null);
  await bot.handle(msg('head45'));
  assert.match(replies[0], /Wireless headphones/);
  assert.match(replies[0], /Tunde B\./);
  assert.match(replies[0], /https:\/\/cleerpayments\.com\/p\/tunde\/headphones\?c=code/);
  assert.match(replies[0], /never asks for your PIN or a code/);
});

test('an unknown code, a page not on Cleer’s site, or too many tries never sends a link', async () => {
  const none = make(async () => null);
  await none.bot.handle(msg('ZZZ99'));
  assert.match(none.replies[0], /couldn’t find an open pay code \*ZZZ99\*/);
  const elsewhere = make(async () => ({ title: 'x', seller: 'y', url: 'https://evil.example/p/x' }));
  await elsewhere.bot.handle(msg('HEAD45'));
  assert.ok(!elsewhere.replies[0].includes('evil.example/p'), 'only Cleer’s own pages are sent');
  let n = 0;
  const limited = make(async () => ({ title: 'x', seller: 'y', url: `${WEB}/p/x/y` }), async () => (n++ === 0));
  await limited.bot.handle(msg('HEAD45'));
  assert.match(limited.replies[0], /Too many codes/);
});
