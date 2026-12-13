import { fail } from './auth.utils';
import { RULES } from './rules';

export const bookingNoShowReason = 'booking_no_show';
export const bookingNoShowPercent = RULES.orders.bookingNoShowPercent;
export const bookingNoShowTerms = 'If you miss the appointment, the seller can claim 30% of the booking price. Cleer reviews the claim before any money moves.';

export const bookingLateCancelTerms = 'If you cancel less than 48 hours before your booking, the seller keeps 30% of the booking price and you get 70% back. The original payment fee is kept.';
export const bookingLateCancelReason = 'BUYER_LATE_BOOKING_CANCEL';

export function isLateBookingSettlement(a: any) {
  return a.bookingLateCancelAccepted === true && !!a.cancelledAt && a.statusReason === `SPLIT:${bookingNoShowPercent}`;
}

export function requireBookingNoShowClaim(agreement: any, sellerId: string | null | undefined, now = Date.now()) {
  if (!sellerId || agreement.recipientId !== sellerId || agreement.currency !== 'NGN' ||
    agreement.disbursementType !== 'ONE_TIME' || agreement.bookingNoShowPercent !== bookingNoShowPercent) {
    fail('NO_SHOW_NOT_AVAILABLE', 'This booking does not have a no-show deposit.');
  }
  const start = Date.parse(agreement.bookingStartsAt);
  if (!Number.isFinite(start) || now < start + RULES.orders.bookingNoShowWaitMs) {
    fail('BOOKING_TOO_EARLY', 'Wait until 30 minutes after the booking time to report a missed appointment.');
  }
}

export function bookingNoShowAward(agreement: any, sellerId: string | null | undefined, decision: string) {
  requireBookingNoShowClaim(agreement, sellerId);
  if (decision === 'SPLIT') return bookingNoShowPercent;
  if (decision === 'REFUND_BUYER') return undefined;
  fail('BOOKING_DECISION_INVALID', 'For a missed booking, choose a full refund or the agreed 30% deposit.');
}
