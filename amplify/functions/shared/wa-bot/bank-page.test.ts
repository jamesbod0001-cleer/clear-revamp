import assert from 'node:assert/strict';
import test from 'node:test';
import { waBankAction, type BankPageDeps } from './bank-page';
import { bankStep, type BankDeps } from './bank-flow';

const ACCOUNT = { accountNumber: '0123456789', bankCode: '058', bankName: 'GTBank', accountName: 'ADA OBI' };
const TOKEN = 'tok_abcdefghijklmnopqrstuv';

function page(over: { hasPin?: boolean; chatAccount?: boolean; pinOk?: boolean; nameOk?: boolean; action?: string } = {}) {
  const log: string[] = [];
  const texts: string[] = [];
  let used = false, tries = 0, code: string | null = null;
  const deps: BankPageDeps = {
    store: {
      pinToken: async (t: string) => t === TOKEN && !used && tries < 5 ? { number: '+2348030000001', userId: 'u1', action: (over.action ?? 'bank') as any, dealId: '', tries, data: ACCOUNT } : null,
      pinTokenTry: async () => { tries += 1; },
      usePinToken: async () => { if (used) return false; used = true; return true; },
      isChatAccount: async () => over.chatAccount === true,
      newPinCode: async () => { code = '482913'; return code; },
      usePinCode: async (_u: string, c: string) => c === code,
    },
    pin: async () => ({ hasPin: over.hasPin !== false, locked: false }),
    phone: async () => '+2348030000001',
    sms: async (_to: string, text: string) => { texts.push(text); },
    asUser: async (_u: string, action: string, input: Record<string, unknown>) => {
      log.push(action);
      if (action === 'confirmWithPin' && over.pinOk === false) throw new Error('PIN_WRONG|That PIN is not correct. 4 tries left.');
      if (action === 'confirmWithPin') assert.ok(input.pin === '135790' || typeof input.password === 'string');
      if (action === 'checkPayoutAccount') return JSON.stringify({ ok: over.nameOk !== false, bankName: 'ADA OBI' });
      return { ok: true };
    },
    save: async () => { log.push('save'); },
    done: async () => { log.push('done'); },
    limit: async () => true,
    chatNumber: '2349000000000',
  };
  return { deps, log, texts, tries: () => tries };
}

test('the bank page shows the account chosen in the chat and saves it only after the Cleer PIN is right', async () => {
  const p = page();
  const view = await waBankAction(TOKEN, 'bankView', {}, p.deps);
  assert.deepEqual(view, { action: 'bank', bankName: 'GTBank', accountNumber: '0123456789', accountName: 'ADA OBI', chatLink: 'https://wa.me/2349000000000', step: 'enter', locked: false });
  await assert.rejects(waBankAction(TOKEN, 'bankSave', { pin: '12' }, p.deps), /^Error: PIN_INVALID\|/);
  assert.deepEqual(p.log, []);
  const done = await waBankAction(TOKEN, 'bankSave', { pin: '135790' }, p.deps);
  assert.equal(done.step, 'done');
  assert.deepEqual(p.log, ['confirmWithPin', 'checkPayoutAccount', 'save', 'done']);
  assert.match(p.texts.at(-1) ?? '', /^Cleer: a bank account \(GTBank, ending 6789\) was just added to your Cleer account\. If this wasn't you, message Cleer now: wa\.me\/2349000000000$/);
  // The link is spent.
  await assert.rejects(waBankAction(TOKEN, 'bankView', {}, p.deps), /^Error: EXPIRED\|/);
});

test('a wrong PIN saves nothing and counts against the link; a link for something else is refused', async () => {
  const p = page({ pinOk: false });
  await assert.rejects(waBankAction(TOKEN, 'bankSave', { pin: '135790' }, p.deps), /^Error: PIN_WRONG\|/);
  assert.deepEqual(p.log, ['confirmWithPin']);
  assert.equal(p.tries(), 1);
  await assert.rejects(waBankAction(TOKEN, 'bankView', {}, page({ action: 'release' }).deps), /^Error: EXPIRED\|/);
  await assert.rejects(waBankAction('nope', 'bankView', {}, p.deps), /^Error: EXPIRED\|/);
});

test('an account that no longer passes the name rule is not saved, even with the right PIN', async () => {
  const p = page({ nameOk: false });
  await assert.rejects(waBankAction(TOKEN, 'bankSave', { pin: '135790' }, p.deps), /^Error: NOT_YOUR_NAME\|/);
  assert.ok(!p.log.includes('save'));
});

test('an account made in chat with no PIN yet sets one with a texted code, then the bank account is saved', async () => {
  const p = page({ hasPin: false, chatAccount: true });
  const view = await waBankAction(TOKEN, 'bankView', {}, p.deps);
  assert.equal(view.step, 'create'); assert.equal(view.codeTo, '+234803 ••• 0001');
  assert.equal((await waBankAction(TOKEN, 'sendCode', {}, p.deps)).codeSent, true);
  await assert.rejects(waBankAction(TOKEN, 'bankSave', { pin: '135790', confirm: '135790', code: '000000' }, p.deps), /^Error: CODE_WRONG\|/);
  assert.equal((await waBankAction(TOKEN, 'bankSave', { pin: '135790', confirm: '135790', code: '482913' }, p.deps)).step, 'done');
  assert.deepEqual(p.log, ['setPin', 'confirmWithPin', 'checkPayoutAccount', 'save', 'done']);
});

test('in the chat: a first account is saved at once; another one gets the secure link and is not saved', async () => {
  const saved: string[] = [];
  const deps = (link: string | null): BankDeps => ({ banks: async () => [], check: async () => ({ ok: true, name: 'ADA OBI' }),
    save: async (_u: string, a: { accountNumber: string }) => { saved.push(a.accountNumber); }, secure: async () => link });
  const first = await bankStep('b_confirm', ACCOUNT, '', 'wa_b_yes', 'u1', deps(null), '+2348030000001');
  assert.equal(first.saved, true); assert.deepEqual(saved, ['0123456789']);
  const second = await bankStep('b_confirm', ACCOUNT, '', 'wa_b_yes', 'u1', deps('https://testing.cleerpayments.com/w/pin/abc'), '+2348030000001');
  assert.equal(second.saved, undefined); assert.equal(second.next, null); assert.deepEqual(saved, ['0123456789']);
  assert.match(second.replies[0].text, /^\*One more step, to keep your money safe\*\nYou already have a bank account on Cleer, so confirm \*GTBank\* · 0123456789 with your Cleer PIN on our secure page\. The link works once, for 10 minutes:\nhttps:\/\/testing\.cleerpayments\.com\/w\/pin\/abc\n\n_Never type your PIN in this chat/);
});
