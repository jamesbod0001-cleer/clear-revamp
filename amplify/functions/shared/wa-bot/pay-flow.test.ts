import assert from 'node:assert/strict';
import test from 'node:test';
import { payInChat, payReference, payStep, type PayDeps, type PayQuote } from './pay-flow';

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
  const out = (await payInChat('buyer', '7Q2K-ABCD', d)).replies;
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
  const out = (await payInChat('buyer', '7Q2K-ABCD', d)).replies;
  assert.match(out[0].text, /^\*Agreed\. Pay ₦25,400 by bank transfer\*/);
  assert.match(out[0].text, /This account is for this payment only\.$/);
});

test('a deal delivered to an address asks for the address on Cleer first, and no account is issued', async () => {
  const { d, calls } = deps({}, { ...DEAL, deliveryChoice: null, deliveryPickup: '{"state":"Lagos"}' });
  const out = (await payInChat('buyer', '7Q2K-ABCD', d)).replies;
  assert.deepEqual(calls, ['join:7Q2K-ABCD']);
  assert.match(out[0].text, /^\*You’re in\. One step before you pay\*\nAnkara dress is delivered to you/);
  assert.match(out[0].text, /agreements\/details\/deal-0001-abcd\?action=pay/);
});

test('the app’s refusals are passed on in its own words; nothing is issued; unknown failures say nothing was charged', async () => {
  const limited = deps({ join: async () => { throw new Error('LIMIT_EXCEEDED|Confirm your ID to pay on Cleer.'); } });
  assert.equal((await payInChat('buyer', '7Q2K-ABCD', limited.d)).replies[0].text, 'Confirm your ID to pay on Cleer.\nSend *ID* to confirm who you are, then send the code again.');
  assert.deepEqual(limited.calls, []);
  const changed = deps({ account: async () => { throw new Error('PRICE_CHANGED|The total to pay has changed. Check the new total before paying.'); } });
  assert.equal((await payInChat('buyer', '7Q2K-ABCD', changed.d)).replies[0].text, `The total to pay has changed. Check the new total before paying.\nYou can also open it on Cleer: ${WEB}/agreements/details/deal-0001-abcd?action=pay`);
  const down = deps({ customer: async () => { throw new Error('socket hang up'); } });
  assert.match((await payInChat('buyer', '7Q2K-ABCD', down.d)).replies[0].text, /^That didn’t go through just now\. Nothing was charged\./);
  // Someone else's deal, a deal already paid, and too many tries never reach the provider.
  const other = deps({}, { ...DEAL, senderId: 'someone-else' });
  assert.match((await payInChat('buyer', '7Q2K-ABCD', other.d)).replies[0].text, /^I couldn’t open deal \*7Q2K-ABCD\* for you\./);
  const paid = deps({}, { ...DEAL, status: 'FUNDED' });
  assert.match((await payInChat('buyer', '7Q2K-ABCD', paid.d)).replies[0].text, /isn’t waiting for payment any more/);
  const busy = deps({ limit: async () => false });
  assert.match((await payInChat('buyer', '7Q2K-ABCD', busy.d)).replies[0].text, /^Too many tries just now/);
  assert.deepEqual([...other.calls, ...paid.calls, ...busy.calls], ['join:7Q2K-ABCD', 'join:7Q2K-ABCD']);
});

test('a courier sale: the buyer types the address, picks a courier price, and only then gets the account for the new total', async () => {
  let deal: Record<string, any> = { ...DEAL, deliveryChoice: null, deliveryPickup: '{"state":"Lagos"}' };
  const asked: string[] = [];
  const quotes: PayQuote[] = [{ label: 'Kwik', service: 'Bike', price: 2500, etaHours: 4, token: 'tok-kwik' }, { label: 'GIG Logistics', service: 'Next day', price: 1800, etaHours: 30, token: 'tok-gig' }];
  const { d, calls } = deps({
    deal: async () => deal, total: (a: Record<string, any>) => Number(a.amount) + 200,
    quotes: async (_u: string, id: string, to: { address: string; state: string; phone: string }) => { asked.push(`${id}|${to.address}|${to.state}|${to.phone}`); return quotes; },
    choose: async (_u: string, _id: string, token: string) => { calls.push(`choose:${token}`); deal = { ...deal, amount: 27500, deliveryFee: 2500, deliveryFeeState: 'QUOTED' }; },
  });
  const start = await payInChat('buyer', '7Q2K-ABCD', d);
  assert.equal(start.next?.step, 'p_addr');
  assert.match(start.replies[0].text, /^\*You’re in\. Where should it be delivered\?\*\nSend the street, the area and the state in one message/);
  assert.deepEqual(calls, ['join:7Q2K-ABCD'], 'no account before delivery is settled');
  // An address without a state is asked for again.
  const vague = await payStep('p_addr', start.next!.draft, 'my house', undefined, 'buyer', '+2348030000009', d);
  assert.equal(vague.next?.step, 'p_addr'); assert.equal(asked.length, 0);
  const priced = await payStep('p_addr', start.next!.draft, '12 Allen Avenue, Ikeja, Lagos', undefined, 'buyer', '+2348030000009', d);
  assert.deepEqual(asked, ['deal-0001-abcd|12 Allen Avenue, Ikeja|Lagos|+2348030000009']);
  assert.equal(priced.next?.step, 'p_quote');
  const card: any = priced.replies[0].interactive;
  assert.deepEqual(card.sections[0].options.map((o: { id: string; title: string }) => [o.id, o.title]),
    [['wa_p_q:0', 'Kwik · ₦2,500'], ['wa_p_q:1', 'GIG Logistics · ₦1,800'], ['wa_p_addr', 'Change the address']]);
  for (const o of card.sections[0].options) assert.ok(o.title.length <= 24, o.title);
  // Something that is not a choice keeps the prices; the pick commits it and the account is for the new total.
  assert.equal((await payStep('p_quote', priced.next!.draft, 'hmm', undefined, 'buyer', '+2348030000009', d)).next?.step, 'p_quote');
  const paid = await payStep('p_quote', priced.next!.draft, 'Kwik', 'wa_p_q:0', 'buyer', '+2348030000009', d);
  assert.equal(paid.next, null);
  assert.deepEqual(calls.slice(1), ['choose:tok-kwik', 'customer', `account:deal-0001-abcd:cus_1:27700:${payReference('deal-0001-abcd', 1_797_777_712_345)}`]);
  assert.equal(paid.replies[0].text, 'Delivery added: Kwik · ₦2,500.');
  assert.equal(paid.replies[2].text, '9912345678');
});

test('delivery in chat: a price that ran out is said in the app’s words and the address is asked again; CANCEL leaves the deal open', async () => {
  const { d } = deps({ quotes: async () => [{ label: 'Kwik', price: 2500, token: 't' }], choose: async () => { throw new Error('QUOTE_EXPIRED|That delivery price has expired. Check prices again.'); } });
  const draft = { code: '7Q2K-ABCD', dealId: 'deal-0001-abcd', quotes: [{ label: 'Kwik', price: 2500, token: 't' }] };
  const late = await payStep('p_quote', draft, '1', 'wa_p_q:0', 'buyer', '+2348030000009', d);
  assert.match(late.replies[0].text, /^That delivery price has expired\. Check prices again\./);
  assert.equal(late.next?.step, 'p_addr');
  const stop = await payStep('p_addr', draft, 'cancel', undefined, 'buyer', '+2348030000009', d);
  assert.equal(stop.next, null); assert.match(stop.replies[0].text, /^Okay\. Deal \*7Q2K-ABCD\* is still open/);
  // No courier: the address is asked again, with the page as the other way.
  const none = deps({ quotes: async () => [], choose: async () => {} });
  const empty = await payStep('p_addr', draft, '12 Allen Avenue, Ikeja, Lagos', undefined, 'buyer', '+2348030000009', none.d);
  assert.equal(empty.next?.step, 'p_addr'); assert.match(empty.replies[0].text, /^No courier gave a price to that address just now\./);
});

test('a refusal that is only a code is never shown to the customer as it is', async () => {
  const { d } = deps({ join: async () => { throw new Error('NOT_FOUND|NOT_FOUND'); } });
  const out = await payInChat('buyer', '7Q2K-ABCD', d);
  assert.match(out.replies[0].text, /^That didn’t go through just now\. Nothing was charged\./);
  assert.doesNotMatch(out.replies[0].text, /NOT_FOUND/);
});
