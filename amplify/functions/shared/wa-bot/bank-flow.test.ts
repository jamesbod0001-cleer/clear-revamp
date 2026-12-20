import test from 'node:test';
import assert from 'node:assert/strict';
import { bankStart, bankStep, findBanks, type BankDeps } from './bank-flow';

const BANKS = [{ code: '058', name: 'Guaranty Trust Bank' }, { code: '044', name: 'Access Bank' }, { code: '063', name: 'Access Bank (Diamond)' },
  { code: '033', name: 'United Bank For Africa' }, { code: '100004', name: 'Opay' }, { code: '011', name: 'First Bank of Nigeria' }];
function deps(ok = true) {
  const calls: any[] = [];
  const d: BankDeps = { banks: async () => BANKS,
    check: async (u, a, b) => { calls.push(['check', u, a, b]); return ok ? { ok: true, name: 'TUNDE ADEWALE BAKARE' } : { ok: false, name: null }; },
    save: async (u, acct) => { calls.push(['save', u, acct]); } };
  return { d, calls };
}

test('what people call their bank finds the bank: GTBank, UBA, First Bank, Opay; a vague word offers the choices', () => {
  assert.deepEqual(findBanks('GTBank', BANKS).map(b => b.code), ['058']);
  assert.deepEqual(findBanks('gtb', BANKS).map(b => b.code), ['058']);
  assert.deepEqual(findBanks('UBA', BANKS).map(b => b.code), ['033']);
  assert.deepEqual(findBanks('first bank', BANKS).map(b => b.code), ['011']);
  assert.deepEqual(findBanks('opay', BANKS).map(b => b.code), ['100004']);
  assert.deepEqual(findBanks('Access Bank', BANKS).map(b => b.code), ['044']);
  assert.deepEqual(findBanks('acc', BANKS).map(b => b.code), ['044', '063']);
  assert.deepEqual(findBanks('x', BANKS), []);
});

test('one message adds the account: number and bank, the name checked against the ID, one tap to confirm', async () => {
  const { d, calls } = deps();
  assert.match(bankStart().replies[0].text, /^\*Where should I pay you\?\*\nType your account number and bank\. Example: 0123456789 GTBank/);
  const asked = await bankStep('b_ask', {}, '0123456789 GTBank', undefined, 'user-1', d);
  assert.deepEqual(calls[0], ['check', 'user-1', '0123456789', '058']);
  assert.match(asked.replies[0].text, /^\*Guaranty Trust Bank\* · 0123456789\nTUNDE ADEWALE BAKARE\n\nThe name matches your ID\. Pay you here\?$/);
  assert.deepEqual(asked.replies[0].interactive!.kind === 'buttons' && asked.replies[0].interactive.options.map(o => o.title), ['Yes, pay me here', 'Use another account', 'Cancel']);
  const done = await bankStep(asked.next!.step, asked.next!.draft, '', 'wa_b_yes', 'user-1', d);
  assert.equal(done.saved, true); assert.equal(done.next, null);
  assert.match(done.replies[0].text, /All set\. You can sell now\./);
  assert.deepEqual(calls[1], ['save', 'user-1', { accountNumber: '0123456789', bankCode: '058', bankName: 'Guaranty Trust Bank', accountName: 'TUNDE ADEWALE BAKARE' }]);
  // The bank first, and spaces in the number, work too.
  const other = deps();
  await bankStep('b_ask', {}, 'UBA 0123 456 789', undefined, 'user-1', other.d);
  assert.deepEqual(other.calls[0], ['check', 'user-1', '0123456789', '033']);
});

test('an account in someone else’s name is refused without showing that name; nothing is saved without the tap', async () => {
  const { d, calls } = deps(false);
  const r = await bankStep('b_ask', {}, '0123456789 Opay', undefined, 'user-1', d);
  assert.match(r.replies[0].text, /^\*That account isn’t in your verified name\*/);
  assert.equal(r.next!.step, 'b_ask');
  assert.equal(calls.filter(c => c[0] === 'save').length, 0);
  const forged = await bankStep('b_confirm', { accountNumber: '0123456789' }, '', 'wa_b_yes', 'user-1', d);
  assert.equal(forged.saved, undefined, 'a confirm tap with no checked account saves nothing');
});

test('unclear messages are asked again; "Use another account" and CANCEL work; a vague bank lists the choices', async () => {
  const { d, calls } = deps();
  assert.match((await bankStep('b_ask', {}, 'GTBank', undefined, 'u', d)).replies[0].text, /10-digit account number and the bank/);
  assert.match((await bankStep('b_ask', {}, '0123456789', undefined, 'u', d)).replies[0].text, /Which bank is 0123456789 with\?/);
  assert.match((await bankStep('b_ask', {}, '0123456789 Bank of Mars', undefined, 'u', d)).replies[0].text, /couldn’t find a bank called “Bank of Mars”/);
  assert.match((await bankStep('b_ask', {}, '0123456789 acc', undefined, 'u', d)).replies[0].text, /Which one did you mean\?\n• Access Bank\n• Access Bank \(Diamond\)/);
  assert.equal(calls.length, 0, 'the bank is not asked until the message is clear');
  assert.match((await bankStep('b_confirm', { accountNumber: '1' }, '', 'wa_b_other', 'u', d)).replies[0].text, /^\*Use another account\*/);
  const stop = await bankStep('b_ask', {}, 'cancel', undefined, 'u', d);
  assert.equal(stop.next, null); assert.match(stop.replies[0].text, /No bank account was added/);
});
