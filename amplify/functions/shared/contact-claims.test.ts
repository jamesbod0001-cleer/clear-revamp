import test from 'node:test';
import assert from 'node:assert/strict';
import { canonicalEmail, canonicalPhone, contactClaimId, isContactClaim, isThrowawayEmail } from './contact-claims';

test('Gmail dots, +tags, case and googlemail.com all reduce to one address', () => {
  for (const spelling of ['kennedy@gmail.com', 'Kennedy+1@gmail.com', 'ken.nedy+2@GMAIL.com', ' k.e.n.n.e.d.y@googlemail.com ', 'kennedy+promo+x@gmail.com'])
    assert.equal(canonicalEmail(spelling), 'kennedy@gmail.com', spelling);
  assert.equal(contactClaimId('EMAIL', 'ken.nedy+9@gmail.com'), contactClaimId('EMAIL', 'kennedy@gmail.com'));
});

test('other providers drop a +tag but keep dots, which they treat as real', () => {
  assert.equal(canonicalEmail('Ada.Obi+shop@Outlook.com'), 'ada.obi@outlook.com');
  assert.notEqual(canonicalEmail('ada.obi@yahoo.com'), canonicalEmail('adaobi@yahoo.com'));
});

test('unreadable values give no claim', () => {
  for (const v of ['', 'no-at-sign', '@gmail.com', 'a@', '+tag@gmail.com', 'a b@gmail.com', 42, null]) assert.equal(canonicalEmail(v), undefined, String(v));
  assert.equal(contactClaimId('PHONE', '0803'), undefined);
});

test('phones are compared in E.164, with the +2340 slip corrected', () => {
  assert.equal(canonicalPhone('+234 0803 000 0001'), '+2348030000001');
  assert.equal(contactClaimId('PHONE', '+2348030000001'), contactClaimId('PHONE', '+23408030000001'));
  assert.equal(canonicalPhone('08030000001'), undefined);
});

test('throwaway inboxes are recognised, including their subdomains', () => {
  assert.equal(isThrowawayEmail('x@mailinator.com'), true);
  assert.equal(isThrowawayEmail('x+1@Sub.YopMail.com'), true);
  assert.equal(isThrowawayEmail('x@gmail.com'), false);
});

test('contact claims are told apart from ID-number claims', () => {
  assert.equal(isContactClaim({ id: contactClaimId('EMAIL', 'a@b.co') }), true);
  assert.equal(isContactClaim({ id: 'a'.repeat(64) }), false);
});
