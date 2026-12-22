import { fail } from './auth.utils';
import { blockedEitherWay } from './blocks';
import { lockPhone } from './agreement-create';
import { RULES } from './rules';
import { sellerMayAcceptOrders } from './public-seller';

/**
 * Home "Pay again" (CEO, 22 Dec 2026): the people this buyer paid in a deal that finished cleanly, to start a new
 * deal with one tap. Clean means: released to the seller, with no dispute ever opened, and neither person has blocked
 * the other. The app sees a name and initials only, never the seller's number: a new deal names the old one
 * (`repeatOf`), and the server finds the number itself (repeatInvite below).
 */
async function cleanRepeat(client: any, sub: string, id: unknown) {
  if (typeof id !== 'string' || !/^[a-zA-Z0-9-]{1,64}$/.test(id)) return null;
  const { data: deal } = await client.models.Agreement.get({ id });
  if (!deal || deal.senderId !== sub || deal.status !== 'RELEASED' || !deal.recipientId || deal.recipientId === sub) return null;
  const { data: disputes } = await client.models.Dispute.disputesByAgreementId({ agreementId: id }, { limit: 1 });
  if (disputes?.length) return null;
  if (await blockedEitherWay(client, sub, deal.recipientId)) return null;
  const { data: seller } = await client.models.User.get({ id: deal.recipientId });
  const phone = lockPhone(seller?.phoneNumber);
  // An account that is frozen, closed or paused can't take a new deal (the same rule shops use).
  if (!seller || !phone || !sellerMayAcceptOrders(seller) || seller.isPhoneVerified === false) return null;
  return { deal, seller, phone };
}

const initials = (first: string, last: string) => `${first.charAt(0)}${last.charAt(0)}`.toUpperCase() || '·';

/** Of the finished deals the app names (newest first), up to RULES.comeBack.payAgainShown different sellers. */
export async function payAgain(client: any, sub: string, p: any) {
  const { buyAgainCandidates, payAgainShown } = RULES.comeBack;
  const ids = [...new Set((Array.isArray(p?.agreementIds) ? p.agreementIds : []).filter((x: unknown) => typeof x === 'string'))].slice(0, buyAgainCandidates);
  const people: { agreementId: string; name: string; initials: string }[] = [];
  const sellers = new Set<string>();
  for (const id of ids) {
    if (people.length >= payAgainShown) break;
    const r = await cleanRepeat(client, sub, id);
    if (!r || sellers.has(r.seller.id)) continue;
    sellers.add(r.seller.id);
    // The name the app already shows on deals; an account still being set up ("Pending") is left out.
    const first = String(r.seller.legalFirstName ?? r.seller.firstName ?? '').trim(), last = String(r.seller.legalLastName ?? r.seller.lastName ?? '').trim();
    if (!first || first === 'Pending') continue;
    people.push({ agreementId: r.deal.id, name: first, initials: initials(first, last) });
  }
  return { people };
}

/** The number a new deal is sent to when it repeats [repeatOf]; refused unless that deal is one the caller may repeat. */
export async function repeatInvite(client: any, sub: string, repeatOf: unknown): Promise<string> {
  const r = await cleanRepeat(client, sub, repeatOf);
  if (!r) fail('REPEAT_NOT_ALLOWED', 'You can’t pay this person again from here. Start a new deal with their number.');
  return r!.phone;
}
