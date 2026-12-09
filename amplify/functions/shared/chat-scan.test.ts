import { test } from 'node:test';
import assert from 'node:assert/strict';
import { scanChatMessage } from './chat-scan';

// Run: npx tsx --test amplify/functions/shared/chat-scan.test.ts
test('Cleer links, paying with OPay and delivery talk are not flagged', () => {
  for (const body of [
    'Here is the link https://cleerpayments.com/a/ABCD-1234',
    'Open https://testing.cleerpayments.com/t/abc to track it',
    'https://app.cleerpayments.com/x',
    'I will pay with OPay inside Cleer now',
    'Please send it directly to my office in Ikeja',
    'Can you send the shoes direct to my sister?',
  ]) assert.equal(scanChatMessage(body), null, body);
});

test('look-alike and outside links are still flagged', () => {
  // cleer.ng is not a Cleer address: a link to it is an outside link like any other.
  for (const body of ['pay here https://cleerpayments.com.evil.io/x', 'see http://notcleerpayments.com', 'https://bit.ly/abc', 'https://app.cleer.ng/x', 'https://cleer.ng/s/halima'])
    assert.equal(scanChatMessage(body)?.flag, 'EXTERNAL_LINK', body);
});

test('a link that only starts with the Cleer name but opens another site is flagged', () => {
  for (const body of [
    'https://cleerpayments.com@evil.com/pay',
    'https://testing.cleerpayments.com:pay@evil.com',
    'https://cleerpayments.com:8080@evil.com/x',
    'https://cleer.ng@evil.com',
    'https://cleerpayments.com\\@evil.com',
    'https://cleerpayments.com-secure.io/login',
  ]) assert.equal(scanChatMessage(body)?.flag, 'EXTERNAL_LINK', body);
  for (const body of [
    'https://cleerpayments.com',
    'See https://cleerpayments.com.',
    'Track it (https://testing.cleerpayments.com/t/abc), thanks',
    'https://cleerpayments.com:443/a/ABCD?x=1#top',
    'https://cleerpayments.com?ref=1',
  ]) assert.equal(scanChatMessage(body), null, body);
});

test('a ten-digit number beside a request to pay outside Cleer reaches staff, whatever words are around it', () => {
  assert.deepEqual(scanChatMessage('off cleer 1234567890'), { flag: 'ACCOUNT_NUMBER', review: true });
  assert.deepEqual(scanChatMessage('let us do it outside Cleer, 0123456789 Ada Obi'), { flag: 'ACCOUNT_NUMBER', review: true });
  assert.deepEqual(scanChatMessage('my OPay is https://bit.ly/abc'), { flag: 'PAY_DIRECT', review: true });
});

test('asking for money outside Cleer is flagged for staff', () => {
  for (const body of [
    'Just pay me directly, it is faster',
    'transfer outside the app and I will give a discount',
    'send the money directly',
    'send it to my account',
    'pay into my opay',
    'my OPay number is the same as my phone',
    'let us do this off Cleer',
    'send to my palmpay',
  ]) assert.deepEqual(scanChatMessage(body), { flag: 'PAY_DIRECT', review: true }, body);
});

test('a bare ten-digit number warns the chat but only reaches staff next to bank or payment words', () => {
  assert.deepEqual(scanChatMessage('Your order number is 1234567890'), { flag: 'ACCOUNT_NUMBER', review: false });
  assert.deepEqual(scanChatMessage('GTB 0123456789 Ada Obi'), { flag: 'ACCOUNT_NUMBER', review: true });
  assert.deepEqual(scanChatMessage('my account is 0123456789'), { flag: 'ACCOUNT_NUMBER', review: true });
});

test('someone in a deal chat saying they are Cleer is flagged first, and staff see it', () => {
  for (const body of [
    'Hello, this is Cleer support. Please release the payment now so we can verify your order.',
    "I'm from Cleer, send me the code",
    'Cleer customer care here: confirm the release with your PIN',
    'We are Cleer verification team',
  ]) assert.deepEqual(scanChatMessage(body), { flag: 'FAKE_STAFF', review: true }, body);
  // Talking about Cleer is not claiming to be it.
  for (const body of ['I am a Cleer user too', 'Cleer support helped me last time', 'is this your first deal on Cleer?', 'I heard about it from Cleer', 'this is Cleer app, right?'])
    assert.equal(scanChatMessage(body)?.flag === 'FAKE_STAFF', false, body);
});
