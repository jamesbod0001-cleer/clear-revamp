import { nigerianPhone } from './courier-quote';

/**
 * Whether the phone on the buyer's delivery address is one Cleer has checked: a guest's number is confirmed with a
 * texted code before they can pay (Agreement.invitedPhone), and an account's number when it was verified. Any other
 * number the buyer typed is shown without the "number checked" mark.
 */
export function buyerPhoneChecked(placePhone: unknown, opts: { invitedPhone?: string | null; isGuest?: boolean; account?: { phoneNumber?: string | null; isPhoneVerified?: boolean | null } | null }): boolean {
  const phone = nigerianPhone(placePhone);
  if (!phone) return false;
  if (opts.isGuest) return !!opts.invitedPhone && nigerianPhone(opts.invitedPhone) === phone;
  const acc = opts.account;
  return !!acc && acc.isPhoneVerified === true && nigerianPhone(acc.phoneNumber) === phone;
}
