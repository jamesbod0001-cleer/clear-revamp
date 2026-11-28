import test from 'node:test';
import assert from 'node:assert/strict';
import { bookingNoShowAward, requireBookingNoShowClaim } from './booking-no-show';

const booking = {
  bookingStartsAt: '2025-01-01T10:00:00Z', currency: 'NGN', disbursementType: 'ONE_TIME',
  bookingNoShowPercent: 30, recipientId: 'seller',
};

test('no-show claims require the seller, disclosed terms and a finished grace period', () => {
  assert.throws(() => requireBookingNoShowClaim(booking, 'buyer'), /NO_SHOW_NOT_AVAILABLE/);
  assert.throws(() => requireBookingNoShowClaim({ ...booking, bookingNoShowPercent: null }, 'seller'), /NO_SHOW_NOT_AVAILABLE/);
  assert.throws(() => requireBookingNoShowClaim(booking, 'seller', Date.parse('2025-01-01T10:29:59Z')), /BOOKING_TOO_EARLY/);
  assert.doesNotThrow(() => requireBookingNoShowClaim(booking, 'seller', Date.parse('2025-01-01T10:30:00Z')));
});

test('review may refund the buyer or award the agreed deposit', () => {
  assert.equal(bookingNoShowAward(booking, 'seller', 'SPLIT'), 30);
  assert.equal(bookingNoShowAward(booking, 'seller', 'REFUND_BUYER'), undefined);
  assert.throws(() => bookingNoShowAward(booking, 'seller', 'RELEASE_TO_SELLER'), /BOOKING_DECISION_INVALID/);
});
