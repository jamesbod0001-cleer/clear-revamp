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

test('item and price, how it reaches the buyer, one tap, then three messages: ready, the one to forward, wait for PAID', async () => {
  const { d, calls } = deps();
  assert.match(saleStart().replies[0].text, /\n\*What are you selling, and for how much\?\*\nExample: Ankara dress 25000/);
  assert.match(saleStart().replies[0].text, /^✅ Selling on Cleer is free\. Your buyer pays the small Cleer fee\.\n⚡ You’re paid the moment your buyer gives you the code\. If they release without the code, it’s sent 2 hours later\.\n🛡️ No fake alerts/);
  const how = await saleStep('q_item', {}, 'Ankara dress 25000', undefined, 'user-1', d);
  assert.equal(how.replies[0].text, '*Ankara dress* · ₦25,000\nHow will it reach the buyer?');
  assert.deepEqual((how.replies[0].interactive as any).options.map((o: any) => o.title), ['Cleer books a rider', 'My own rider', 'We meet in person']);
  // Cleer books a rider: where to collect it and how big it is.
  const where = await saleStep(how.next!.step, how.next!.draft, '', 'wa_q_dlv:courier', 'user-1', d);
  assert.match(where.replies[0].text, /^\*Where should the rider collect it\?\*\nType the street, area and state\. Example: 12 Herbert Macaulay Way, Yaba, Lagos$/);
  const vague = await saleStep(where.next!.step, where.next!.draft, 'my shop', undefined, 'user-1', d);
  assert.match(vague.replies[0].text, /I need the street, the area and the state/);
  const size = await saleStep(where.next!.step, where.next!.draft, '12 Herbert Macaulay Way, Yaba, Lagos', undefined, 'user-1', d);
  assert.equal(size.replies[0].text, '*How big is the parcel?*');
  const check = await saleStep(size.next!.step, size.next!.draft, '', 'wa_q_size:s', 'user-1', d);
  assert.match(check.replies[0].text, /^\*Ankara dress\* · ₦25,000\nYou receive ₦25,000 into Guaranty Trust Bank •••• 6789\.\nThe buyer pays ₦[\d,.]+ \(the price and the ₦[\d,.]+ Cleer fee\), plus delivery\.\nA rider Cleer books collects it from 12 Herbert Macaulay Way, Yaba, Lagos\./);
  assert.equal(calls.length, 0, 'nothing is created before the tap');
  const made = await saleStep(check.next!.step, check.next!.draft, '', 'wa_q_create', 'user-1', d);
  assert.deepEqual(made.created, { id: 'deal-1', shortCode: '7Q2K', amount: 25000 });
  assert.deepEqual(calls[0], ['user-1', { agreement: { initiatorRole: 'RECIPIENT', amount: 25000, disbursementType: 'ONE_TIME', category: 'physical_goods', description: 'Ankara dress',
    expectedReleaseDate: '2026-12-27', recipientAccountNumber: '0123456789', recipientBankCode: '058' },
    options: { feeBearer: 'SENDER', courier: { pickup: { address: '12 Herbert Macaulay Way, Yaba', state: 'Lagos', phone: '+2348021234567' }, weightKg: 1 } }, milestones: [] }]);
  assert.equal(made.replies.length, 3);
  assert.match(made.replies[0].text, /^✅ \*Ready\.\* You will receive \*₦25,000\*\. The buyer pays delivery and the Cleer fee\.\nForward the next message to your buyer\.$/);
  assert.equal(made.replies[1].text, 'Pay safely for Ankara dress, ₦25,000. Your money is held until you receive it and check it.\nTap to start: https://testing.cleerpayments.com/a/7Q2K');
  assert.match(made.replies[2].text, /Do not send anything until I say \*PAID\*/);
});

test('own rider and meeting in person need no address; typed answers work; an unclear answer asks again', async () => {
  const own = deps();
  const how = await saleStep('q_item', {}, 'Ankara dress 25000', undefined, 'u', own.d);
  const check = await saleStep(how.next!.step, how.next!.draft, 'my own rider', undefined, 'u', own.d);
  assert.match(check.replies[0].text, /You send it with your own rider\.$/);
  await saleStep(check.next!.step, check.next!.draft, '', 'wa_q_create', 'u', own.d);
  assert.deepEqual(own.calls[0][1].options, { feeBearer: 'SENDER', selfDelivery: true });
  const meet = deps();
  const m = await saleStep(how.next!.step, how.next!.draft, '', 'wa_q_dlv:meet', 'u', meet.d);
  assert.match(m.replies[0].text, /You and the buyer meet in person\.$/);
  await saleStep(m.next!.step, m.next!.draft, '', 'wa_q_create', 'u', meet.d);
  assert.deepEqual(meet.calls[0][1].options, { feeBearer: 'SENDER' });
  assert.match((await saleStep(how.next!.step, how.next!.draft, 'hmm', undefined, 'u', own.d)).replies[0].text, /How will it reach the buyer\?$/);
});

test('no saved bank asks for it first; a refusal from the app is shown as written; Change and CANCEL work', async () => {
  const none = deps({ payouts: [] });
  assert.equal((await saleStep('q_item', {}, 'Ankara dress 25000', undefined, 'u', none.d)).needsBank, true);
  const refused = deps({ fail: 'ID_REQUIRED|Verify your ID before your first transaction.' });
  const draft = { description: 'Ankara dress', amount: 25000, delivery: 'meet' as const, payout: { accountNumber: '0123456789', bankCode: '058', bankName: 'GTB', accountName: 'T' } };
  assert.match((await saleStep('q_confirm', draft, '', 'wa_q_create', 'u', refused.d)).replies[0].text, /^The deal wasn’t created: Verify your ID before your first transaction\./);
  const forged = deps();
  assert.equal((await saleStep('q_confirm', { description: 'x' }, '', 'wa_q_create', 'u', forged.d)).created, undefined);
  assert.equal(forged.calls.length, 0, 'a create tap without a checked draft creates nothing');
  assert.match((await saleStep('q_confirm', draft, '', 'wa_q_change', 'u', forged.d)).replies[0].text, /What are you selling/);
  assert.equal((await saleStep('q_item', {}, 'cancel', undefined, 'u', forged.d)).next, null);
  assert.match((await saleStep('q_item', {}, 'hmm', undefined, 'u', forged.d)).replies[0].text, /Send what it is and the price together/);
});
