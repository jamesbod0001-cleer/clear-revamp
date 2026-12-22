import test from 'node:test';
import assert from 'node:assert/strict';
import { dealAlertCard, dealAlertPicture, isDealAlertHeading, sellerAlertCard, sellerAlertKind } from './seller-cards';

const ids = (c: ReturnType<typeof sellerAlertCard>) => c?.kind === 'buttons' ? c.options.map(o => o.id) : [];
const body = (c: ReturnType<typeof sellerAlertCard>) => c?.kind === 'buttons' ? c.body : '';
const deal = { shortCode: '7KQ2-M4PD', description: 'iPhone 13, 128GB', amount: 450000, senderId: 'buyer', recipientId: 'seller',
  recipientAccountNumber: '0123457730', recipientBankCode: '057' };

test('a new deal for the seller comes with Accept, Decline and Main menu', () => {
  const card = sellerAlertCard({ heading: 'Agreement Received', entityId: 'd1', formattedAmount: '₦450,000', description: 'iPhone 13' });
  assert.deepEqual(ids(card), ['wa_act:accept:d1', 'wa_act:decline:d1', 'wa_menu']);
  assert.ok(body(card).includes('*₦450,000* for iPhone 13'));
  assert.ok(body(card).includes('held safely'));
  assert.ok(card?.kind === 'buttons' && card.options.every(o => o.title.length <= 20));
  assert.deepEqual(ids(sellerAlertCard({ heading: 'Confirm a buyer’s amount', entityId: 'd2' })), ['wa_act:accept:d2', 'wa_act:decline:d2', 'wa_menu']);
});

test('with the deal at hand, the seller’s alerts read like the design: code, buyer’s name and their bank', () => {
  const ctx = { deal, otherName: 'Tunde Adeyemi' };
  const fresh = dealAlertCard({ userId: 'seller', heading: 'Agreement Received', entityId: 'd1' }, ctx);
  assert.equal(fresh?.kind === 'buttons' && fresh.header, 'Deal 7KQ2-M4PD');
  assert.equal(body(fresh), '⏳ *New deal · 7KQ2-M4PD*\nTunde Adeyemi wants to pay you *₦450,000* for iPhone 13, 128GB.\nDon’t send anything until the money is held safely.');
  const paid = dealAlertCard({ userId: 'seller', heading: 'Check your payment in Cleer', entityId: 'd1' }, ctx);
  assert.equal(body(paid), '🛡️ *PAID · held safely*\nTunde paid *₦450,000* for 7KQ2-M4PD, confirmed by the bank. It’s locked for you.\nTrust this message, never a screenshot. Pack it and send it now; you’re paid when Tunde confirms.');
  assert.deepEqual(ids(paid), ['wa_act:track:d1', 'wa_act:cantsend:d1', 'wa_act:problem:d1']);
  const done = dealAlertCard({ userId: 'seller', heading: 'Item Received', entityId: 'd1' }, ctx);
  assert.equal(body(done), '🎉 *You’ve been paid · 7KQ2-M4PD*\nTunde confirmed delivery. Your payment is on its way to Zenith Bank •••• 7730.');
  assert.deepEqual(ids(done), ['wa_sell', 'wa_deals', 'wa_act:receipt:d1']);
});

test('the buyer gets Paid, On its way and Delivered alerts with their buttons', () => {
  const ctx = { deal, otherName: 'Adaeze Okafor' };
  const paid = dealAlertCard({ userId: 'buyer', heading: 'Funds Secured', entityId: 'd1' }, ctx);
  assert.equal(body(paid), '🛡️ *Paid · held safely*\n7KQ2-M4PD · iPhone 13, 128GB\nWe’re holding ₦450,000. Adaeze can see it’s paid and will send the item. Nothing is released until you confirm delivery.');
  assert.deepEqual(ids(paid), ['wa_act:track:d1', 'wa_act:askcancel:d1', 'wa_act:problem:d1']);
  const way = dealAlertCard({ userId: 'buyer', heading: 'Courier collected the parcel', supportingText: 'GIG Logistics has collected the item from the seller.', entityId: 'd1' }, ctx);
  assert.equal(body(way), '🚚 *On its way*\n7KQ2-M4PD · GIG Logistics has collected the item from the seller.\nGive your delivery code only when the parcel is in your hands. Then check it and confirm.');
  assert.deepEqual(ids(way), ['wa_act:track:d1']);
  assert.deepEqual(ids(dealAlertCard({ userId: 'buyer', heading: 'Confirm Item Received', entityId: 'd1' }, ctx)), ['wa_act:release:d1', 'wa_act:problem:d1']);
});

test('the buyer never sees the seller’s bank, and nobody gets the other side’s buttons', () => {
  // "Release Initiated" goes to both sides: only the seller's copy is an alert.
  assert.equal(dealAlertCard({ userId: 'buyer', heading: 'Release Initiated', entityId: 'd1' }, { deal }), null);
  assert.equal(dealAlertCard({ userId: 'buyer', heading: 'Agreement Received', entityId: 'd1' }, { deal }), null);
  assert.equal(dealAlertCard({ userId: 'seller', heading: 'Funds Secured', entityId: 'd1' }, { deal }), null);
  assert.equal(dealAlertCard({ userId: 'someone', heading: 'Item Received', entityId: 'd1' }, { deal }), null);
  // Without the deal, a heading that goes to both sides stays a plain update.
  assert.equal(dealAlertCard({ heading: 'Release Initiated', entityId: 'd1' }), null);
  const noBank = dealAlertCard({ userId: 'seller', heading: 'Item Received', entityId: 'd1' }, { deal: { ...deal, recipientAccountNumber: undefined } });
  assert.match(body(noBank), /on its way to your bank account\./);
});

test('paid-out and other alerts, and alerts with no deal, behave as before', () => {
  const out = sellerAlertCard({ heading: 'Payout sent', entityId: 'd1', supportingText: '₦450,000 sent to your bank account.' });
  assert.deepEqual(ids(out), ['wa_sell', 'wa_deals', 'wa_act:receipt:d1']);
  assert.ok(body(out).includes('₦450,000 sent to your bank account.'));
  assert.equal(sellerAlertKind({ heading: 'Your Cleer receipt is ready', entityId: 'd1' }), null);
  assert.equal(sellerAlertCard({ heading: 'Agreement Received' }), null);
  assert.equal(sellerAlertCard({ heading: 'Payout sent', entityId: '' }), null);
  assert.equal(isDealAlertHeading('Funds Secured'), true);
  assert.equal(isDealAlertHeading('Back in stock'), false);
});

test('a malformed short code or long text from the records never breaks the message', () => {
  const card = dealAlertCard({ userId: 'seller', heading: 'Agreement Received', entityId: 'd1' },
    { deal: { ...deal, shortCode: '*bold* http://x', description: 'x'.repeat(500) }, otherName: 'A'.repeat(200) });
  assert.ok(card?.kind === 'buttons' && !card.header && !body(card).includes('http://x') && body(card).length < 1024);
});

test('no wording says the money is held by Cleer', () => {
  for (const heading of ['Agreement Received', 'Check your payment in Cleer', 'Payout sent', 'Item Received', 'Funds Secured', 'Out for delivery', 'Confirm Item Received']) {
    const side = ['Funds Secured', 'Out for delivery', 'Confirm Item Received'].includes(heading) ? 'buyer' : 'seller';
    const c = dealAlertCard({ userId: side, heading, entityId: 'd', formattedAmount: '₦1', supportingText: 'x' }, { deal, otherName: 'Tunde' });
    assert.ok(c?.kind === 'buttons' && !/held by cleer/i.test(`${c.body} ${c.footer}`), heading);
  }
});

test('the Delivered alert says how long the buyer has to check, from the deal, and that the seller is then paid', () => {
  const d = { shortCode: '7KQ2-M4PD', description: 'Ankara dress', amount: 25000, senderId: 'buyer', recipientId: 'seller' };
  const text = (window?: number) => (dealAlertCard({ userId: 'buyer', heading: 'Confirm Item Received', entityId: 'd1' }, { deal: { ...d, inspectionWindowSec: window } }) as any).body as string;
  assert.match(text(3600), /Check it now\. You have 1 hour; after that the seller is paid automatically\. All good\? Confirm to pay the seller\./);
  assert.match(text(1800), /You have 30 minutes; after that/);
  assert.match(text(7200), /You have 2 hours; after that/);
  assert.match(text(undefined), /Check it now\. All good\? Confirm to pay the seller\. Something wrong\? Don’t release\./);
});

test('when the payout is sent, the seller reads what was sent and to which bank, then Sell again and My deals', () => {
  const sent = { userId: 'seller', heading: 'Payout sent', entityId: 'd1', supportingText: '₦450,000 sent to your bank account for iPhone 13, 128GB.' };
  const goods = dealAlertCard(sent, { deal: { ...deal, category: 'physical_goods' }, otherName: 'Tunde Adeyemi' });
  assert.equal(body(goods), '✅ *Delivered and accepted · 7KQ2-M4PD*\n₦450,000 sent to Zenith Bank •••• 7730 for iPhone 13, 128GB.\nTap *Get receipt* for your receipt.');
  assert.ok(goods?.kind === 'buttons');
  assert.deepEqual(goods.options.map(o => o.title), ['Sell again', 'My deals', 'Get receipt']);
  // Any other payout never claims a delivery: a service, or a deal that ended for a stated reason.
  for (const d of [{ ...deal, category: 'services' }, { ...deal, category: 'physical_goods', statusReason: 'TRIP_BACK' }, deal])
    assert.match(body(dealAlertCard(sent, { deal: d })), /^💸 \*Payout sent · 7KQ2-M4PD\*\n/);
  // On its card, the buttons become numbered replies that say what each does.
  const card = dealAlertPicture(sent, { deal: { ...deal, category: 'physical_goods' } });
  assert.match(card!.caption, /Reply \*1\* to sell again, \*2\* to see your deals or \*3\* for the receipt\.$/);
  assert.deepEqual(card!.options, ['wa_sell', 'wa_deals', 'wa_act:receipt:d1']);
});
