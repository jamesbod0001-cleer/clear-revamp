import test from 'node:test';
import assert from 'node:assert/strict';
import { sellerAlertCard, sellerAlertKind } from './seller-cards';

const ids = (c: ReturnType<typeof sellerAlertCard>) => c?.kind === 'buttons' ? c.options.map(o => o.id) : [];

test('a new deal for the seller comes with Accept, Decline and Main menu', () => {
  const card = sellerAlertCard({ heading: 'Agreement Received', entityId: 'd1', formattedAmount: '₦450,000', description: 'iPhone 13' });
  assert.deepEqual(ids(card), ['wa_act:accept:d1', 'wa_act:decline:d1', 'wa_menu']);
  assert.ok(card?.kind === 'buttons' && card.body.includes('*₦450,000* for iPhone 13'));
  assert.ok(card?.kind === 'buttons' && card.body.includes('held safely'));
  assert.ok(card?.kind === 'buttons' && card.options.every(o => o.title.length <= 20));
  assert.deepEqual(ids(sellerAlertCard({ heading: 'Confirm a buyer’s amount', entityId: 'd2' })), ['wa_act:accept:d2', 'wa_act:decline:d2', 'wa_menu']);
});

test('paid and paid-out alerts carry their own buttons', () => {
  assert.deepEqual(ids(sellerAlertCard({ heading: 'Check your payment in Cleer', entityId: 'd1' })), ['wa_act:track:d1', 'wa_act:problem:d1']);
  const out = sellerAlertCard({ heading: 'Payout sent', entityId: 'd1', supportingText: '₦450,000 sent to your bank account.' });
  assert.deepEqual(ids(out), ['wa_act:receipt:d1']);
  assert.ok(out?.kind === 'buttons' && out.body.includes('₦450,000 sent to your bank account.'));
});

test('other alerts, and alerts with no deal, keep the plain update', () => {
  assert.equal(sellerAlertKind({ heading: 'Funds Secured', entityId: 'd1' }), null);
  assert.equal(sellerAlertCard({ heading: 'Agreement Received' }), null);
  assert.equal(sellerAlertCard({ heading: 'Payout sent', entityId: '' }), null);
});

test('no wording says the money is held by Cleer', () => {
  for (const heading of ['Agreement Received', 'Check your payment in Cleer', 'Payout sent']) {
    const c = sellerAlertCard({ heading, entityId: 'd', formattedAmount: '₦1', supportingText: 'x' });
    assert.ok(c?.kind === 'buttons' && !/held by cleer/i.test(`${c.body} ${c.footer}`));
  }
});
