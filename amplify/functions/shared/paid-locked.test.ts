import test from 'node:test';
import assert from 'node:assert/strict';
import { buyerPhoneChecked } from './paid-locked';

test('number checked: a verified account number on the address', () => {
  const account = { phoneNumber: '+2348031234417', isPhoneVerified: true };
  assert.equal(buyerPhoneChecked('0803 123 4417', { account }), true);
  assert.equal(buyerPhoneChecked('0803 999 4417', { account }), false, 'a different number than the verified one');
  assert.equal(buyerPhoneChecked('0803 123 4417', { account: { ...account, isPhoneVerified: false } }), false);
  assert.equal(buyerPhoneChecked('0803 123 4417', { account: null }), false);
  assert.equal(buyerPhoneChecked(undefined, { account }), false);
});

test('number checked: a guest’s number confirmed with the texted code', () => {
  assert.equal(buyerPhoneChecked('08031234417', { isGuest: true, invitedPhone: '+2348031234417' }), true);
  assert.equal(buyerPhoneChecked('08031234418', { isGuest: true, invitedPhone: '+2348031234417' }), false);
  assert.equal(buyerPhoneChecked('08031234417', { isGuest: true, invitedPhone: null }), false);
});
