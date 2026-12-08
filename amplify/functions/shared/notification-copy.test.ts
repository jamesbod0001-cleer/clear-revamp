import assert from 'node:assert/strict';
import test from 'node:test';
import { notificationCopyIssues, pushText } from './notification-copy';

test('Back-4: the lock screen reads the heading first, then the details', () => {
  assert.equal(pushText('Payout sent', '₦22,500 sent to your bank account.'), 'Payout sent. ₦22,500 sent to your bank account.');
  assert.equal(pushText('Check your payment in Cleer?', 'Open the deal.'), 'Check your payment in Cleer? Open the deal.');
  assert.equal(pushText('Payout sent', ''), 'Payout sent');
  assert.equal(pushText(null, 'Only text'), 'Only text');
  assert.equal(pushText('  Two\nlines ', ' and  more '), 'Two lines. and more');
});

test('Back-4: no guilt, no hidden amount', () => {
  assert.deepEqual(notificationCopyIssues({ heading: 'We miss you!', supportingText: 'Come back and sell.' }), ['GUILT']);
  assert.deepEqual(notificationCopyIssues({ heading: 'Payout sent', supportingText: 'Open the app to see how much.', formattedAmount: '₦22,500.00' }), ['AMOUNT_HIDDEN']);
  assert.deepEqual(notificationCopyIssues({ heading: 'Payout sent', supportingText: '₦22,500 sent to your bank account.', formattedAmount: '₦22,500.00' }), []);
  assert.deepEqual(notificationCopyIssues({}), ['EMPTY']);
});
