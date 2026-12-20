import test from 'node:test';
import assert from 'node:assert/strict';
import { parseSale, saleStart, saleStep } from './sale-flow';
import type { CreateDeps } from './create-flow';

function deps(over: Partial<{ payouts: any[]; fail: string }> = {}) {
  const calls: any[] = [];
  const d: CreateDeps = {
    payouts: async () => over.payouts ?? [{ accountNumber: '0123456789', bankCode: '058', bankName: 'Guaranty Trust Bank', accountName: 'TUNDE BAKARE' }],
    banks: async () => [], lookup: async () => ({}),
    create: async (userId, request) => { calls.push([userId, request]); if (over.fail) throw new Error(over.fail); return { id: 'deal-1', shortCode: '7Q2K', status: 'PENDING' }; },
    webBase: 'https://testing.cleerpayments.com', ownNumber: '2348021234567', now: () => Date.parse('2026-12-20T10:00:00Z'),
  };
  return { d, calls };
}

test('one message is the item and the price: the last number is the price', () => {
  assert.deepEqual(parseSale('Ankara dress 25000'), { description: 'Ankara dress', amount: 25000 });
  assert.deepEqual(parseSale('iPhone 12, ₦250,000'), { description: 'iPhone 12', amount: 250000 });
  assert.deepEqual(parseSale('2 bags of rice 85k'), { description: '2 bags of rice', amount: 85000 });
  assert.deepEqual(parseSale('Wig for 40,000 naira'), { description: 'Wig', amount: 40000 });
  assert.equal(parseSale('Ankara dress'), null);
  assert.equal(parseSale('25000'), null);
  assert.equal(parseSale('sweet 200'), null, 'below the least a deal can be');
});

test('item and price, one tap, then three messages: ready, the one to forward, and wait for PAID', async () => {
  const { d, calls } = deps();
  assert.match(saleStart().replies[0].text, /^\*What are you selling, and for how much\?\*\nExample: Ankara dress 25000/);
  const check = await saleStep('q_item', {}, 'Ankara dress 25000', undefined, 'user-1', d);
  assert.match(check.replies[0].text, /^\*Ankara dress\* · ₦25,000\nYou receive ₦25,000 into Guaranty Trust Bank •••• 6789\.\nThe buyer pays ₦/);
  assert.equal(calls.length, 0, 'nothing is created before the tap');
  const made = await saleStep(check.next!.step, check.next!.draft, '', 'wa_q_create', 'user-1', d);
  assert.deepEqual(made.created, { id: 'deal-1', shortCode: '7Q2K', amount: 25000 });
  assert.deepEqual(calls[0], ['user-1', { agreement: { initiatorRole: 'RECIPIENT', amount: 25000, disbursementType: 'ONE_TIME', category: 'physical_goods', description: 'Ankara dress',
    expectedReleaseDate: '2026-12-27', recipientAccountNumber: '0123456789', recipientBankCode: '058' }, options: { feeBearer: 'SENDER' }, milestones: [] }]);
  assert.equal(made.replies.length, 3);
  assert.match(made.replies[0].text, /^✅ \*Ready\.\* You will receive \*₦25,000\*\. The buyer pays the Cleer fee\.\nForward the next message to your buyer\.$/);
  assert.equal(made.replies[1].text, 'Pay safely for Ankara dress, ₦25,000. Your money is held until you receive it and check it.\nTap to start: https://testing.cleerpayments.com/a/7Q2K');
  assert.match(made.replies[2].text, /Do not send anything until I say \*PAID\*/);
});

test('no saved bank asks for it first; a refusal from the app is shown as written; Change and CANCEL work', async () => {
  const none = deps({ payouts: [] });
  assert.equal((await saleStep('q_item', {}, 'Ankara dress 25000', undefined, 'u', none.d)).needsBank, true);
  const refused = deps({ fail: 'ID_REQUIRED|Verify your ID before your first transaction.' });
  const draft = { description: 'Ankara dress', amount: 25000, payout: { accountNumber: '0123456789', bankCode: '058', bankName: 'GTB', accountName: 'T' } };
  assert.match((await saleStep('q_confirm', draft, '', 'wa_q_create', 'u', refused.d)).replies[0].text, /^The deal wasn’t created: Verify your ID before your first transaction\./);
  const forged = deps();
  assert.equal((await saleStep('q_confirm', { description: 'x' }, '', 'wa_q_create', 'u', forged.d)).created, undefined);
  assert.equal(forged.calls.length, 0, 'a create tap without a checked draft creates nothing');
  assert.match((await saleStep('q_confirm', draft, '', 'wa_q_change', 'u', forged.d)).replies[0].text, /What are you selling/);
  assert.equal((await saleStep('q_item', {}, 'cancel', undefined, 'u', forged.d)).next, null);
  assert.match((await saleStep('q_item', {}, 'hmm', undefined, 'u', forged.d)).replies[0].text, /Send what it is and the price together/);
});
