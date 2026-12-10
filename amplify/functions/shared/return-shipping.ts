/**
 * Edge-Del-Return, done by Cleer rather than by staff (owner, 9 Dec 2026). shared/returns.ts says who pays.
 *
 *  1. The buyer taps "Book the return". Cleer prices a courier from the buyer's address back to the seller's pickup
 *     address, with the courier that delivered it when it can.
 *  2. The buyer pays (they asked to cancel): it is booked at once; Cleer's courier account pays the courier and the
 *     price is recorded as a "Return to sender" charge, taken from the buyer's refund. Never more than that refund.
 *     The seller pays (a wrong or faulty item): they are asked to pay the price into Cleer (a seller courier payment,
 *     like the one for a dearer courier). Once it is paid it is booked, by whoever asks next or by the courier sweep.
 *     Not paid within RULES.returns.sellerPayMs: the buyer keeps the item and is refunded.
 *  3. The courier's delivery scan at the seller refunds the buyer from the held money, as the seller's own "It's back
 *     with me" does.
 * Cleer never books on credit and never pays a return courier itself.
 */
import { randomBytes } from 'node:crypto';
import { fail } from './auth.utils';
import { RULES } from './rules';
import { createActivityRecord } from './activity.utils';
import { openAddress, nigerianPhone } from './courier-quote';
import { storedPlace } from './delivery-commit';
import { courierByName, enabledCouriers, type Addr, type Quote } from './providers/courier-provider';
import { appendDeliveryEvent } from './proof-chain';
import { recordDeliveryCharge, buyerChargesOf } from './delivery-charges';
import { refundAfterReturn } from './returns';
import { finalizeCancel } from './cancel';
import { toKobo, fromKobo } from './money';
import { listAll } from './list-all';

const H = 3_600_000;

/** The return's details, kept as one JSON field on the dispute. */
export type ReturnInfo = { price?: number; provider?: string; paymentId?: string; payDueAt?: string; shipmentId?: string };
export function returnInfo(d: any): ReturnInfo {
  const v = d?.returnInfo;
  if (!v) return {};
  try { return typeof v === 'string' ? JSON.parse(v) : v; } catch { return {}; }
}
const withInfo = (d: any, more: ReturnInfo) => JSON.stringify({ ...returnInfo(d), ...more });
/** A seller's payment for a return courier is told apart by its code. */
export const RETURN_PAYMENT_PREFIX = 'RETPAY-';
export const isReturnPayment = (p: any) => typeof p?.shortCode === 'string' && p.shortCode.startsWith(RETURN_PAYMENT_PREFIX);
const sellerPaysHours = () => RULES.returns.sellerPayMs / H;

/** The buyer's address (collected from) and the seller's pickup address (delivered to), with phone numbers. */
export async function returnRoute(client: any, key: string, a: any): Promise<{ from: Addr; to: Addr; weightKg: number; provider: string | null }> {
  const s = a.activeShipmentId ? (await client.models.Shipment.get({ id: a.activeShipmentId })).data : null;
  let q: any = null;
  try { q = typeof a.deliveryQuote === 'string' ? JSON.parse(a.deliveryQuote) : a.deliveryQuote; } catch { /* none */ }
  const buyerAt = openAddress(key, a.deliveryDropoff) ?? (q?.dropoff?.address ? storedPlace(q.dropoff) : null) ?? (s?.dropoff?.address ? storedPlace(s.dropoff) : null);
  const sellerAt = s?.pickup?.address ? storedPlace(s.pickup) : null;
  if (!buyerAt?.address || !sellerAt?.address) fail('RETURN_ADDRESS_NEEDED', 'Cleer doesn’t have both addresses for this return. Chat with Cleer and we’ll book it for you.');
  const [{ data: buyer }, { data: seller }] = await Promise.all([client.models.User.get({ id: a.senderId }), client.models.User.get({ id: a.recipientId })]);
  const from: Addr = { ...buyerAt!, phone: buyerAt!.phone ?? nigerianPhone(buyer?.phoneNumber), contactName: [buyer?.firstName, buyer?.lastName].filter(Boolean).join(' ') || buyerAt!.contactName };
  const to: Addr = { ...sellerAt!, phone: sellerAt!.phone ?? nigerianPhone(seller?.phoneNumber), contactName: [seller?.firstName, seller?.lastName].filter(Boolean).join(' ') || sellerAt!.contactName };
  if (!from.phone || !to.phone) fail('RETURN_PHONE_NEEDED', 'The courier needs a Nigerian phone number for both of you. Add yours in your profile, then try again.');
  const weightKg = Math.min(50, Math.max(0.1, Number(q?.weightKg ?? q?.w) || 1));
  return { from, to, weightKg, provider: typeof s?.provider === 'string' && s.method === 'COURIER' ? s.provider : null };
}

/** The cheapest price for the route, from the courier that delivered it when it quotes, else from any enabled courier. */
export async function cheapestReturnQuote(route: { from: Addr; to: Addr; weightKg: number; provider: string | null }, itemValue: number, only?: string | null): Promise<Quote> {
  const couriers = only ? [courierByName(only)] : route.provider ? [courierByName(route.provider), ...enabledCouriers().filter(c => c.name !== route.provider)] : enabledCouriers();
  for (const group of only || !route.provider ? [couriers] : [couriers.slice(0, 1), couriers.slice(1)]) {
    const got = (await Promise.allSettled(group.map(c => c.quote(route.from, route.to, route.weightKg, itemValue))))
      .flatMap(r => r.status === 'fulfilled' ? r.value : []).filter(q => q.price > 0).sort((x, y) => x.price - y.price);
    if (got.length) return got[0];
  }
  fail('NO_RETURN_COURIER', 'No courier can take this return right now. Try again later, or chat with Cleer.');
}

/** What a seller is asked to pay: the price with a margin for a dearer price at booking, rounded up to ₦100. What isn't used goes back to them. */
export const sellerReturnCharge = (price: number) => Math.ceil(price * (1 + RULES.returns.priceMarginPercent / 100) / 100) * 100;

/** Books the return and records it. The caller has made sure the side who pays has paid. */
async function bookIt(client: any, key: string, a: any, d: any, actor: string, payer: 'BUYER' | 'SELLER', budgetNgn: number) {
  const route = await returnRoute(client, key, a);
  const quote = await cheapestReturnQuote(route, Number(a.amount) || 0, returnInfo(d).provider ?? null);
  if (quote.price > budgetNgn) fail('RETURN_PRICE_ROSE', payer === 'SELLER'
    ? 'The courier’s price went up past what was paid. Cleer is asking for the difference.'
    : 'The return costs more than your refund, so it can’t be taken from it. Chat with Cleer.');
  // A fixed id reserves the booking: a second request at the same time finds it and books nothing.
  const id = `ret-${d.id}`;
  const made = await client.models.Shipment.create({ id, agreementId: a.id, sellerId: a.recipientId, buyerId: a.senderId, method: 'COURIER', kind: 'COURIER_BOOKED',
    status: 'CREATED', provider: quote.provider, returnForDisputeId: d.id, participants: a.participants, createdAt: new Date().toISOString() } as any);
  if (made.errors?.length) return { state: 'BOOKED' as const, shipmentId: id };
  let bk;
  try { bk = await courierByName(quote.provider).book(quote.quoteId, route.from, route.to, { agreementId: a.id, description: `Return: ${a.description ?? a.shortCode ?? 'item'}` }); }
  catch (e) {
    const name = (e as Error)?.name;
    if (name === 'COURIER_REJECTED' || name === 'COURIER_WALLET_LOW') {
      await client.models.Shipment.delete({ id });
      fail('NO_RETURN_COURIER', 'The courier can’t take this return right now. Try again shortly.');
    }
    // It may or may not have booked: keep the reservation for staff to check with the courier.
    await client.models.ExceptionCase.create({ kind: 'RETURN_REVIEW', severity: 'HIGH', status: 'OPEN', agreementId: a.id, summary: `Return booking unclear with ${quote.provider} · dispute ${d.id}`,
      suggestedAction: 'Check with the courier whether the return was booked. If it was, add its reference to the return delivery; if not, delete the return delivery so it can be booked again.', createdAt: new Date().toISOString() });
    fail('BOOKING_PENDING', 'We’re confirming the booking with the courier. Don’t book again.');
  }
  await client.models.Shipment.update({ id, providerRef: bk.providerRef, trackingUrl: bk.trackingUrl, eta: bk.eta, status: 'BOOKED', quotedPrice: quote.price,
    pickup: placeOf(route.from), dropoff: placeOf(route.to), ...(payer === 'SELLER' ? { paidFromSeller: quote.price } : {}) } as any);
  const s = (await client.models.Shipment.get({ id })).data;
  await appendDeliveryEvent(client, s, { type: 'BOOKED', source: 'COURIER_API', actorId: actor, note: `Return · ${quote.provider} · ${bk.providerRef}` });
  if (payer === 'BUYER') {
    await recordDeliveryCharge(client, { agreement: a, shipment: s, kind: 'RETURN', amount: quote.price, payer: 'BUYER', ref: safeRef(bk.providerRef, d.id) });
  } else if (returnInfo(d).paymentId) {
    await client.models.Agreement.update({ id: returnInfo(d).paymentId, deliveryFeeState: 'BOOKED', deliveryBookedPrice: quote.price, lastUpdatedBy: 'RETURN' } as any);
  }
  await client.models.Dispute.update({ id: d.id, returnState: 'BOOKED', returnInfo: withInfo(d, { shipmentId: id, price: quote.price, provider: quote.provider }), lastUpdatedBy: actor } as any);
  const when = bk.eta ? ` It’s due ${new Date(bk.eta).toLocaleDateString('en-GB', { timeZone: 'Africa/Lagos', weekday: 'short', day: 'numeric', month: 'short' })}.` : '';
  if (a.senderId) await createActivityRecord(client, a.senderId, 'DELIVERY', 'Return courier booked', `The courier will collect the item from you and take it back to the seller.${when} Your refund goes out when it arrives.`, a.id).catch(() => undefined);
  if (a.recipientId) await createActivityRecord(client, a.recipientId, 'DELIVERY', 'Return courier booked', `The item is on its way back to you.${when} When it arrives, Cleer refunds the buyer from the money it was holding.`, a.id).catch(() => undefined);
  return { state: 'BOOKED' as const, shipmentId: id, price: quote.price };
}

const placeOf = (p: Addr) => Object.fromEntries(Object.entries({ name: p.name, address: p.address, state: p.state, lat: p.lat, lng: p.lng }).filter(([, v]) => v !== undefined));
const safeRef = (ref: string, fallback: string) => (/^[A-Za-z0-9_-]{3,60}$/.test(ref) ? ref : String(ref ?? '').replace(/[^A-Za-z0-9_-]/g, '').slice(0, 60)) || fallback.slice(0, 60);

/** The most a buyer's return can cost: what is still coming back to them from the item. */
function buyerBudget(a: any) {
  const item = toKobo(Number(a.amount) || 0) - toKobo(Number(a.deliveryFee) || 0) - toKobo(buyerChargesOf(a));
  return Math.max(0, fromKobo(item));
}

/** "Book the return" (buyer), and booking once the seller has paid (anyone on the deal, or the sweep). */
export async function bookReturn(client: any, key: string, a: any, d: any, actor: string) {
  if (!d.awaitingReturn || a.status !== 'DISPUTED' || a.activeDisputeId !== d.id) fail('NOT_AVAILABLE', 'There is no return to book on this case.');
  if (d.returnState === 'BOOKED' || d.returnState === 'BACK') return { state: d.returnState, shipmentId: returnInfo(d).shipmentId ?? null };
  const payer = d.returnPayer === 'BUYER' ? 'BUYER' : 'SELLER';
  if (payer === 'BUYER') return bookIt(client, key, a, d, actor, 'BUYER', buyerBudget(a));
  // The seller pays: booked only with their payment in.
  const info = returnInfo(d);
  const paid = info.paymentId ? (await client.models.Agreement.get({ id: info.paymentId })).data : null;
  if (paid && ['FUNDED', 'IN_PROGRESS'].includes(paid.status) && !paid.payoutHold) return bookIt(client, key, a, d, actor, 'SELLER', Number(paid.amount) || 0);
  if (paid?.status === 'AWAITING_FUNDING') return { state: 'WAITING_FOR_SELLER' as const, price: info.price, payDueAt: info.payDueAt, paymentId: paid.id };
  // First request: price it and ask the seller to pay.
  const route = await returnRoute(client, key, a);
  const quote = await cheapestReturnQuote(route, Number(a.amount) || 0);
  const charge = sellerReturnCharge(quote.price);
  const now = Date.now(), tag = randomBytes(5).toString('hex'), id = `ret-pay-${d.id}-${tag}`;
  const made = await client.models.Agreement.create({
    id, shortCode: `${RETURN_PAYMENT_PREFIX}${tag.toUpperCase()}`, amount: charge, currency: 'NGN', category: a.category, disbursementType: 'ONE_TIME',
    description: `Return courier for ${a.shortCode ?? 'your sale'}`, serviceKind: 'DELIVERY_SELLER', deliveryParentAgreementId: a.id,
    deliveryFee: charge, deliveryFeeState: 'QUOTED', initiatorId: a.recipientId, initiatorRole: 'SENDER', senderId: a.recipientId, recipientId: a.recipientId,
    participants: [a.recipientId], recipientAccountNumber: a.recipientAccountNumber, recipientBankCode: a.recipientBankCode, feeBearer: 'SENDER',
    status: 'AWAITING_FUNDING', acceptedAt: new Date(now).toISOString(), payBy: new Date(now + RULES.returns.sellerPayMs).toISOString(),
    deliveryMethod: 'DIGITAL', linkLocked: true, linkSingleUse: true, lastUpdatedBy: actor, createdAt: new Date(now).toISOString(),
  } as any);
  if (made.errors?.length || !made.data) fail('RETURN_PAYMENT_FAILED', 'We couldn’t set up the return. Try again.');
  const due = new Date(now + RULES.returns.sellerPayMs).toISOString();
  await client.models.Dispute.update({ id: d.id, returnState: 'WAITING_FOR_SELLER', returnInfo: withInfo(d, { price: quote.price, provider: quote.provider, paymentId: id, payDueAt: due }), returnBookRequestedAt: new Date(now).toISOString(), lastUpdatedBy: actor } as any);
  if (a.recipientId) await createActivityRecord(client, a.recipientId, 'DISPUTE', 'Pay for the return courier',
    `The item is coming back to you. For a wrong or faulty item you pay the courier: ₦${charge.toLocaleString('en-NG')}, and anything it doesn’t need comes back to you. If it isn’t paid within ${sellerPaysHours()} hours, the buyer keeps the item and is refunded.`, a.id).catch(() => undefined);
  if (a.senderId) await createActivityRecord(client, a.senderId, 'DISPUTE', 'Send the item back to get your refund',
    `We’ve asked the seller to pay for the return courier. Once they do, Cleer books it and tells you when it will collect. If they don’t within ${sellerPaysHours()} hours, you keep the item and are refunded.`, a.id).catch(() => undefined);
  return { state: 'WAITING_FOR_SELLER' as const, price: quote.price, payDueAt: due, paymentId: id };
}

/** The courier sweep: book every return the seller has paid for. */
export async function bookPaidReturns(client: any, key: string) {
  const waiting = await listAll<any>(nextToken => client.models.Dispute.list({ filter: { returnState: { eq: 'WAITING_FOR_SELLER' } }, nextToken }));
  for (const d of waiting) {
    try {
      const pay = returnInfo(d).paymentId ? (await client.models.Agreement.get({ id: returnInfo(d).paymentId })).data : null;
      if (!pay || !['FUNDED', 'IN_PROGRESS'].includes(pay.status)) continue;
      const a = (await client.models.Agreement.get({ id: d.agreementId })).data;
      if (a) await bookReturn(client, key, a, d, 'SYSTEM');
    } catch { /* tried again on the next sweep; a staff case was opened where the courier's answer was unclear */ }
  }
}

/** The payout sweep: a seller who hasn't paid for the return in time loses it, and the buyer keeps the item. */
export async function expireUnpaidReturns(client: any, now = Date.now()) {
  const waiting = await listAll<any>(nextToken => client.models.Dispute.list({ filter: { returnState: { eq: 'WAITING_FOR_SELLER' } }, nextToken }));
  for (const d of waiting) {
    try {
      const info = returnInfo(d);
      if (!info.payDueAt || Date.parse(info.payDueAt) > now) continue;
      const pay = info.paymentId ? (await client.models.Agreement.get({ id: info.paymentId })).data : null;
      // Paid, or a payment still going through: it is booked by the courier sweep instead.
      if (pay && ['FUNDED', 'IN_PROGRESS'].includes(pay.status)) continue;
      if (pay) {
        const txs = await listAll<any>(nextToken => client.models.Transaction.list({ filter: { agreementId: { eq: pay.id } }, nextToken }));
        if (txs.some(t => t.status === 'PENDING')) continue;
      }
      const a = (await client.models.Agreement.get({ id: d.agreementId })).data;
      if (!a) continue;
      await refundAfterReturn(client, a, d, 'SYSTEM', 'UNPAID');
      if (pay?.status === 'AWAITING_FUNDING') await finalizeCancel(client, pay, 'UNPAID', 'RETURN');
    } catch { /* tried again on the next sweep */ }
  }
}

/** A seller's return payment once its case has ended: what the courier used stays spent, the rest goes back to them. */
export async function closeReturnPayment(client: any, p: any) {
  // The case it pays for is the item deal's open dispute; once that has ended, so has the return.
  const parent = p.deliveryParentAgreementId ? (await client.models.Agreement.get({ id: p.deliveryParentAgreementId })).data : null;
  const d = parent?.activeDisputeId ? (await client.models.Dispute.get({ id: parent.activeDisputeId })).data : null;
  const mine = !!d && returnInfo(d).paymentId === p.id;
  const over = !d || !d.awaitingReturn || ['RESOLVED', 'DISMISSED'].includes(d.status);
  if (p.status === 'AWAITING_FUNDING') { if (!mine || over) await finalizeCancel(client, p, 'UNPAID', 'RETURN'); return; }
  if (mine && !over) return;
  await finalizeCancel(client, p, 'MUTUAL', 'RETURN');
}
