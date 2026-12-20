import assert from 'node:assert/strict';
import test from 'node:test';
import { payInChat, payReference, type PayDeps } from './pay-flow';

const WEB = 'https://testing.cleerpayments.com';
const DEAL = { id: 'deal-0001-abcd', shortCode: '7Q2K-ABCD', senderId: 'buyer', recipientId: 'seller', status: 'AWAITING_FUNDING', amount: 25000,
  description: 'Ankara dress', disbursementType: 'ONE_TIME', category: 'physical_goods', deliveryChoice: 'SELF' };

function deps(over: Partial<PayDeps> = {}, deal: Record<string, any> = DEAL) {
  const calls: string[] = [];
  const d: PayDeps = {
    join: async (_u: string, code: string) => { calls.push(`join:${code}`); return deal.id; },
    deal: async () => deal,
    total: () => 25200,
    customer: async () => { calls.push('customer'); return 'cus_1'; },
    account: async (_u: string, a: Record<string, any>, customerId: string, total: number, reference: string) => {
      calls.push(`account:${a.id}:${customerId}:${total}:${reference}`);
      return { accountNumber: '9912345678', bankName: 'Wema Bank', expiresAt: '2026-12-20T14:45:00Z', amount: 25200 };
    },
    limit: async () => true, webBase: WEB, now: () => 1_797_777_712_345, ...over,
  };
  return { d, calls };
}

test('agree and pay in chat: the buyer joins, then gets the bank, the account number on its own line and the exact amount', async () => {
  const { d, calls } = deps();
  const out = await payInChat('buyer', '7Q2K-ABCD', d);
  assert.deepEqual(calls, ['join:7Q2K-ABCD', 'customer', `account:deal-0001-abcd:cus_1:25200:${payReference('deal-0001-abcd', 1_797_777_712_345)}`]);
  assert.equal(payReference('deal-0001-abcd', 1_797_777_712_345), 'deal000177712345');
  assert.equal(out.length, 3);
  assert.equal(out[0].text, ['*Agreed. Pay ₦25,200 by bank transfer*', 'Ankara dress · 7Q2K-ABCD', '', 'Bank: *Wema Bank*',
    'Account number: in the next message, so it is easy to copy.', 'This account is for this payment only and works until 3:45 pm.'].join('\n'));
  assert.equal(out[1].text, '9912345678');
  assert.equal(out[2].text, ['Send exactly *₦25,200*, fees included. I’ll confirm here the moment the bank tells us. No screenshot needed.',
    'Your money is held until you receive the item and check it.', '', `Prefer card or USSD? ${WEB}/agreements/details/deal-0001-abcd?action=pay`].join('\n'));
});

test('when the provider adds its own fee, the amount to send is the one the bank account expects', async () => {
  const { d } = deps({ account: async () => ({ accountNumber: '9912345678', bankName: 'Wema Bank', amount: 25400 }) });
  const out = await payInChat('buyer', '7Q2K-ABCD', d);
  assert.match(out[0].text, /^\*Agreed\. Pay ₦25,400 by bank transfer\*/);
  assert.match(out[0].text, /This account is for this payment only\.$/);
});

test('a deal delivered to an address asks for the address on Cleer first, and no account is issued', async () => {
  const { d, calls } = deps({}, { ...DEAL, deliveryChoice: null, deliveryPickup: '{"state":"Lagos"}' });
  const out = await payInChat('buyer', '7Q2K-ABCD', d);
  assert.deepEqual(calls, ['join:7Q2K-ABCD']);
  assert.match(out[0].text, /^\*You’re in\. One step before you pay\*\nAnkara dress is delivered to you/);
  assert.match(out[0].text, /agreements\/details\/deal-0001-abcd\?action=pay/);
});

test('the app’s refusals are passed on in its own words; nothing is issued; unknown failures say nothing was charged', async () => {
  const limited = deps({ join: async () => { throw new Error('LIMIT_EXCEEDED|Confirm your ID to pay on Cleer.'); } });
  assert.equal((await payInChat('buyer', '7Q2K-ABCD', limited.d))[0].text, 'Confirm your ID to pay on Cleer.\nSend *ID* to confirm who you are, then send the code again.');
  assert.deepEqual(limited.calls, []);
  const changed = deps({ account: async () => { throw new Error('PRICE_CHANGED|The total to pay has changed. Check the new total before paying.'); } });
  assert.equal((await payInChat('buyer', '7Q2K-ABCD', changed.d))[0].text, `The total to pay has changed. Check the new total before paying.\nYou can also open it on Cleer: ${WEB}/agreements/details/deal-0001-abcd?action=pay`);
  const down = deps({ customer: async () => { throw new Error('socket hang up'); } });
  assert.match((await payInChat('buyer', '7Q2K-ABCD', down.d))[0].text, /^I couldn’t get a bank account for this payment just now\. Nothing was charged\./);
  // Someone else's deal, a deal already paid, and too many tries never reach the provider.
  const other = deps({}, { ...DEAL, senderId: 'someone-else' });
  assert.match((await payInChat('buyer', '7Q2K-ABCD', other.d))[0].text, /^I couldn’t open deal \*7Q2K-ABCD\* for you\./);
  const paid = deps({}, { ...DEAL, status: 'FUNDED' });
  assert.match((await payInChat('buyer', '7Q2K-ABCD', paid.d))[0].text, /isn’t waiting for payment any more/);
  const busy = deps({ limit: async () => false });
  assert.match((await payInChat('buyer', '7Q2K-ABCD', busy.d))[0].text, /^Too many tries just now/);
  assert.deepEqual([...other.calls, ...paid.calls, ...busy.calls], ['join:7Q2K-ABCD', 'join:7Q2K-ABCD']);
});
