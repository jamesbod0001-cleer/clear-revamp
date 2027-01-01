import { createActivityRecord } from './activity.utils';
import { mapLimit } from './map-limit';
import { listAll } from './list-all';
import { RULES } from './rules';
import { cancelAction, PENDING_PAYOUT } from './cancel';

/**
 * Shop staff (Biz-Staff, Staff-Invite). Two roles, stored as they always were:
 *   LISTINGS = Manager: products, orders (see, accept, send) and replying to buyers in the deal chat.
 *   SHIPPING = Packer: the shop's paid orders, to mark them as sent (with a packing photo).
 * Staff never see payouts or bank details, never release, refund or withdraw money, and never change shop settings
 * (owner decision, 9 Dec 2026). They act through storefront-action (asStoreId) and delivery-action.
 */
const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };
export const STAFF_LIMIT = RULES.shopTeam.maxStaff;
export type StaffRole = 'LISTINGS' | 'SHIPPING';
/** The board's names for the stored roles. */
export const STAFF_ROLE_NAMES: Record<StaffRole, 'Manager' | 'Packer'> = { LISTINGS: 'Manager', SHIPPING: 'Packer' };
/** A role from the app: the board's names, or the stored ones older apps send. */
export function staffRoleOf(v: unknown): StaffRole | null {
  const r = String(v ?? '').toUpperCase();
  return r === 'MANAGER' || r === 'LISTINGS' ? 'LISTINGS' : r === 'PACKER' || r === 'SHIPPING' ? 'SHIPPING' : null;
}

export const STAFF_STORE_ACTIONS: Record<StaffRole, ReadonlySet<string>> = {
  LISTINGS: new Set(['draftListingFromVoice', 'avaListingTurn', 'importFromPictures', 'importFromLink', 'upsertListing', 'deleteListing', 'upsertBundle', 'startPriceDrop', 'endPriceDrop', 'myListingQuestions', 'answerQuestion', 'suggestAnswer', 'hideQuestion', 'staffShop',
    'staffOrders', 'staffAcceptOrder', 'staffChat', 'staffChatSend']),
  SHIPPING: new Set(['staffOrders', 'staffShop']),
};
/** Delivery steps a shipping staff member may take for a shop order, as the seller. */
export const STAFF_DELIVERY_ACTIONS: ReadonlySet<string> = new Set([
  'get', 'quotes', 'paidCourierOptions', 'bookCourier', 'assignRider', 'registerBus', 'attachDomesticTracking', 'attachInternationalTracking', 'ownCourierAddress',
  'markPickedUp', 'confirmCode', 'callRider', 'shareRiderLink', 'meetupCheckin', 'meetupLate',
  // Where the rider collects, and the parcel a rider brought back: both are about the parcel in the shop's hands.
  'setRiderPickup', 'itemReturned',
]);
/** What staff are told when their role can't take a step. */
export const STAFF_ROLE_REFUSAL = 'You don’t have access to this as staff. Ask the shop owner.';
/** The activity a staff invite makes points here, so the app can offer Business tools, where invites are answered. */
export const STAFF_INVITE_TARGET = 'staff-invite';
const roleWord = (role: string) => role === 'LISTINGS' ? 'as a Manager (products, orders and buyer chat)' : 'as a Packer (marking orders as sent)';
const firstOf = (u: any) => String(u?.legalFirstName ?? u?.firstName ?? '').trim().split(/\s+/)[0] || 'Cleer user';
/** Full name on the team list (the owner invited them and needs to tell people apart); initial elsewhere. */
const fullName = (u: any) => [u?.legalFirstName ?? u?.firstName, u?.legalLastName ?? u?.lastName].filter(Boolean).join(' ') || 'Cleer user';
const nameOf = (u: any) => [u?.legalFirstName ?? u?.firstName, (u?.legalLastName ?? u?.lastName ?? '').slice(0, 1)].filter(Boolean).join(' ') || 'Cleer user';
const fold = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z]/g, '');
/**
 * The name the owner typed must be the account's first or last name, so a mistyped number doesn't hand a stranger
 * access to the shop. Only a yes or no: the account's name is never shown.
 */
function nameFits(typed: string, u: any) {
  const words = typed.split(/\s+/).map(fold).filter(Boolean);
  const names = [u?.legalFirstName, u?.firstName, u?.legalLastName, u?.lastName].map(n => fold(String(n ?? ''))).filter(Boolean);
  return words.length > 0 && words.some(w => names.includes(w));
}

/**
 * The caller's active staff record for a shop, or null. A staff member whose own Cleer account is restricted or closed
 * can't act for a shop either.
 */
export async function activeStaff(client: any, staffUserId: string, storefrontId: string) {
  const { data } = await client.models.StoreStaff.staffByUser({ staffUserId });
  const row = (data ?? []).find((s: any) => s.storefrontId === storefrontId && s.status === 'ACTIVE') ?? null;
  if (!row) return null;
  const { data: u } = await client.models.User.get({ id: staffUserId });
  return !u || ['FROZEN', 'CLOSED'].includes(u.accountStatus ?? '') ? null : row;
}

/** Whether the caller was ever invited to this shop (so a refusal can say they are no longer on the team). */
export async function formerStaff(client: any, staffUserId: string, storefrontId: string) {
  const { data } = await client.models.StoreStaff.staffByUser({ staffUserId });
  return (data ?? []).some((s: any) => s.storefrontId === storefrontId);
}

/** Only the parts of a shop staff need to work on it: never its pickup address, map position or numbers. */
export function shopForStaff(store: any) {
  const { id, handle, name, bio, logo, city, status, deliveryInfo, returnsInfo, hours, courierReady } = store ?? {};
  return { id, handle, name, bio, logo, city, status, deliveryInfo, returnsInfo, hours, courierReady };
}

export async function staffList(client: any, store: any) {
  if (!store) fail('NOT_FOUND');
  const rows = await listAll<any>(nextToken => client.models.StoreStaff.staffByStore({ storefrontId: store.id }, { nextToken }));
  // The staff and the owner are read together, a few at a time, not one after another.
  const [out, { data: owner }] = await Promise.all([
    mapLimit(rows.filter(r => r.status !== 'REMOVED'), 8, async s => {
      const { data: u } = await client.models.User.get({ id: s.staffUserId });
      return { id: s.id, name: fullName(u), role: s.role, roleName: STAFF_ROLE_NAMES[s.role as StaffRole] ?? 'Packer', status: s.status,
        invitedAt: s.invitedAt, acceptedAt: s.acceptedAt ?? null };
    }),
    client.models.User.get({ id: store.ownerId }),
  ]);
  return { owner: { name: fullName(owner) }, staff: out, max: STAFF_LIMIT };
}

export async function staffInvite(client: any, owner: string, store: any, p: any, now: string) {
  if (!store) fail('NOT_FOUND', 'Open your storefront first.');
  const role = staffRoleOf(p.role) ?? fail('INVALID_ROLE', 'Choose what they can do.');
  const typedName = String(p.name ?? '').trim();
  if (!/^[\p{L}][\p{L}' .-]{0,59}$/u.test(typedName)) fail('INVALID_NAME', 'Enter their name.');
  const digits = String(p.phone ?? '').replace(/\D/g, '');
  const national = digits.startsWith('234') ? digits.slice(3) : digits.replace(/^0/, '');
  if (national.length !== 10) fail('INVALID_PHONE', 'Enter a 10-digit Nigerian number.');
  const { data: users } = await client.models.User.userByPhone({ phoneNumber: `+234${national}` });
  const u = (users ?? []).find((x: any) => !['FROZEN', 'CLOSED'].includes(x.accountStatus ?? ''));
  if (!u) fail('NOT_ON_CLEER', 'Ask them to join Cleer with this number first.');
  if (u.id === owner) fail('SELF', 'That’s your own number.');
  if (!nameFits(typedName, u)) fail('NAME_MISMATCH', 'That name doesn’t match the Cleer account on this number. Check the number and their name.');
  const rows = await listAll<any>(nextToken => client.models.StoreStaff.staffByStore({ storefrontId: store.id }, { nextToken }));
  const current = rows.filter(r => r.status !== 'REMOVED');
  if (current.some(r => r.staffUserId === u.id)) fail('ALREADY_STAFF', 'They’re already on your team.');
  if (current.length >= STAFF_LIMIT) fail('TOO_MANY_STAFF', `A shop can have up to ${STAFF_LIMIT} team members.`);
  const { data: s } = await client.models.StoreStaff.create({ storefrontId: store.id, ownerId: owner, staffUserId: u.id, role, status: 'INVITED', invitedAt: now });
  await createActivityRecord(client, u.id, 'AGREEMENT', 'Shop team invite', `${store.name} invited you to their team ${roleWord(role)}. Open Business tools to accept.`, STAFF_INVITE_TARGET).catch(() => undefined);
  return { id: s?.id };
}

export async function staffRemove(client: any, owner: string, p: any) {
  const { data: s } = await client.models.StoreStaff.get({ id: String(p.id ?? '') });
  if (!s || s.ownerId !== owner || s.status === 'REMOVED') fail('NOT_FOUND', 'This person is no longer on your team.');
  await client.models.StoreStaff.update({ id: s.id, status: 'REMOVED' });
  if (s.status === 'ACTIVE') {
    const { data: store } = await client.models.Storefront.get({ id: s.storefrontId });
    await createActivityRecord(client, s.staffUserId, 'AGREEMENT', 'Removed from a shop team', `${store?.name ?? 'A shop'} removed you from its team. You can no longer act for the shop.`).catch(() => undefined);
  }
  return { ok: true };
}

/** The owner moves someone to the other role. It takes effect on their next step. */
export async function staffSetRole(client: any, owner: string, p: any) {
  const role = staffRoleOf(p.role) ?? fail('INVALID_ROLE', 'Choose Manager or Packer.');
  const { data: s } = await client.models.StoreStaff.get({ id: String(p.id ?? '') });
  if (!s || s.ownerId !== owner || s.status === 'REMOVED') fail('NOT_FOUND', 'This person is no longer on your team.');
  if (s.role === role) return { ok: true };
  await client.models.StoreStaff.update({ id: s.id, role });
  if (s.status === 'ACTIVE') {
    const { data: store } = await client.models.Storefront.get({ id: s.storefrontId });
    await createActivityRecord(client, s.staffUserId, 'AGREEMENT', 'Your shop role changed', `${store?.name ?? 'A shop'} now has you on the team ${roleWord(role)}.`).catch(() => undefined);
  }
  return { ok: true };
}

/** Invites and shops for the signed-in person as staff. */
export async function myStaffShops(client: any, sub: string) {
  const { data } = await client.models.StoreStaff.staffByUser({ staffUserId: sub });
  const shops = await mapLimit((data ?? []).filter((r: any) => r.status !== 'REMOVED'), 8, async (s: any) => {
    const { data: store } = await client.models.Storefront.get({ id: s.storefrontId });
    return store ? { id: s.id, storefrontId: store.id, shopName: store.name, handle: store.handle, role: s.role, roleName: STAFF_ROLE_NAMES[s.role as StaffRole] ?? 'Packer', status: s.status } : null;
  });
  return { shops: shops.filter(Boolean) };
}

export async function staffRespond(client: any, sub: string, p: any, now: string) {
  const { data: s } = await client.models.StoreStaff.get({ id: String(p.id ?? '') });
  if (!s || s.staffUserId !== sub || s.status !== 'INVITED') fail('NOT_FOUND', 'This invite is no longer open. The shop owner may have withdrawn it.');
  const accept = p.accept === true;
  await client.models.StoreStaff.update({ id: s.id, ...(accept ? { status: 'ACTIVE', acceptedAt: now } : { status: 'REMOVED' }) });
  // The owner is told either way, so an invite never just sits there.
  const { data: u } = await client.models.User.get({ id: sub });
  await createActivityRecord(client, s.ownerId, 'AGREEMENT', accept ? 'Staff invite accepted' : 'Staff invite declined',
    `${nameOf(u)} ${accept ? `joined your team ${roleWord(s.role)}` : 'declined your invite to join your team'}.`).catch(() => undefined);
  return { ok: true };
}

/** A staff member leaves a shop's team themselves. The owner is told. */
export async function staffLeave(client: any, sub: string, p: any) {
  const { data: s } = await client.models.StoreStaff.get({ id: String(p.id ?? '') });
  if (!s || s.staffUserId !== sub || s.status !== 'ACTIVE') fail('NOT_FOUND', 'You’re no longer on this shop’s team.');
  await client.models.StoreStaff.update({ id: s.id, status: 'REMOVED' });
  const { data: u } = await client.models.User.get({ id: sub });
  await createActivityRecord(client, s.ownerId, 'AGREEMENT', 'Staff left your team', `${nameOf(u)} left your team.`).catch(() => undefined);
  return { ok: true };
}

/** A shop order: from one of the owner's shop listings or payment links. */
const isShopOrder = (a: any, ownerId: string) => a?.recipientId === ownerId && !!(a.storefrontListingId || a.paymentLinkId);
const SHIP_STATUSES = new Set(['FUNDED', 'IN_PROGRESS']);
/** An order a Manager may accept for the owner: waiting for the seller, with the owner's payout already on it. */
const staffCanAccept = (a: any) => a.status === 'AWAITING_RECIPIENT' && !a.payoutLocked && !!a.recipientAccountNumber && a.recipientAccountNumber !== PENDING_PAYOUT;

/**
 * The shop's orders for its team: item and buyer first name, never amounts, addresses or bank details.
 * Packers see paid orders to send. Managers also see orders waiting to be accepted or paid.
 */
export async function staffOrders(client: any, ownerId: string, role: StaffRole = 'SHIPPING') {
  const since = new Date(Date.now() - RULES.shopTeam.ordersDays * 86_400_000).toISOString();
  const rows = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate({ recipientId: ownerId, createdAt: { ge: since } }, { nextToken }));
  const wanted = role === 'LISTINGS' ? new Set([...SHIP_STATUSES, 'AWAITING_RECIPIENT', 'AWAITING_FUNDING']) : SHIP_STATUSES;
  const open = rows.filter(a => isShopOrder(a, ownerId) && wanted.has(a.status)).sort((a, b) => String(b.createdAt).localeCompare(String(a.createdAt)));
  // Each buyer read once, a few at a time: a busy shop has many open orders, often from the same buyer.
  const buyers = new Map<string, any>();
  await mapLimit([...new Set(open.map(a => a.senderId).filter(Boolean))], 8, async (id: string) => { buyers.set(id, (await client.models.User.get({ id })).data); });
  const out = [];
  for (const a of open) {
    const buyer = buyers.get(a.senderId);
    out.push({ id: a.id, code: a.shortCode, item: String(a.description ?? '').split('\n')[0].slice(0, 80), status: a.status,
      buyer: String(buyer?.legalFirstName ?? buyer?.firstName ?? 'Buyer').split(' ')[0], createdAt: a.createdAt, shipped: !!a.activeShipmentId,
      ...(role === 'LISTINGS' ? { canAccept: staffCanAccept(a), canChat: true } : {}) });
  }
  return { orders: out };
}

async function shopOrder(client: any, ownerId: string, id: unknown) {
  const { data: a } = await client.models.Agreement.get({ id: String(id ?? '') });
  if (!a || !isShopOrder(a, ownerId)) fail('NOT_FOUND', 'This order isn’t one of the shop’s.');
  return a;
}

/**
 * A Manager accepts an order for the owner, through the app's own acceptAsSeller run as the owner, so every rule is the
 * app's. Never one that still needs the owner's bank (choosing or matching a payout account is owner only).
 */
export async function staffAcceptOrder(client: any, ownerId: string, staffUserId: string, store: any, p: any) {
  const a = await shopOrder(client, ownerId, p.agreementId);
  if (a.status !== 'AWAITING_RECIPIENT') fail('CHANGED', 'This order has already been answered.');
  if (!staffCanAccept(a)) fail('OWNER_ONLY', 'Only the shop owner can accept this order, because it needs their bank account.');
  await cancelAction(client, ownerId, 'acceptAsSeller', { agreementId: a.id });
  const { data: u } = await client.models.User.get({ id: staffUserId });
  await createActivityRecord(client, ownerId, 'AGREEMENT', 'Order accepted by your team', `${nameOf(u)} accepted order ${a.shortCode} for ${store?.name ?? 'your shop'}.`, a.id).catch(() => undefined);
  return { ok: true };
}

const hidden = (body: string) => body
  .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, '[email hidden]')
  .replace(/(?<![\w])\+?\d[\d ()-]{8,}\d(?![\w])/g, '[number hidden]');
/** The deal chat of a shop order, for a Manager: who wrote (buyer, shop, Cleer) and the words, numbers hidden. */
export async function staffChat(client: any, ownerId: string, p: any) {
  const a = await shopOrder(client, ownerId, p.agreementId);
  const rows = await listAll<any>(nextToken => client.models.AgreementMessage.messagesByAgreement({ agreementId: a.id }, { nextToken }));
  const messages = rows.sort((x, y) => String(x.createdAt).localeCompare(String(y.createdAt))).map(m => ({
    id: m.id, at: m.createdAt, kind: m.kind,
    from: m.senderId === ownerId ? 'SHOP' : m.senderId === a.senderId ? 'BUYER' : 'CLEER',
    body: m.kind === 'PHOTO' ? '[photo]' : hidden(String(m.body ?? '')),
  }));
  return { code: a.shortCode, item: String(a.description ?? '').split('\n')[0].slice(0, 80), messages };
}

const CHAT_CLOSED = new Set(['CANCELLED', 'RELEASED', 'REFUNDED']);
/**
 * A Manager replies to the buyer as the shop. The message is the owner's (so it reads as the shop's on both sides) and
 * says which team member wrote it. The usual chat scan (scan-chat-message) checks it like any other.
 */
export async function staffChatSend(client: any, ownerId: string, staffUserId: string, store: any, p: any, now: string,
  limit: (name: string, subject: string, max: number, windowSec: number) => Promise<boolean>) {
  const a = await shopOrder(client, ownerId, p.agreementId);
  if (CHAT_CLOSED.has(a.status)) fail('CHAT_CLOSED', 'This order is finished, so its chat is closed.');
  const text = String(p.body ?? '').trim();
  if (!text || text.length > RULES.shopTeam.chatMaxChars) fail('INVALID_MESSAGE', `Write a message of up to ${RULES.shopTeam.chatMaxChars} characters.`);
  if (!(await limit('staffChat', staffUserId, RULES.shopTeam.chatPerHour, 3600))) fail('LIMITED', 'You’ve sent a lot of messages. Try again in a while.');
  const { data: u } = await client.models.User.get({ id: staffUserId });
  const body = `${firstOf(u)} (${store?.name ?? 'Shop'} team): ${text}`;
  const { data: m } = await client.models.AgreementMessage.create({ agreementId: a.id, senderId: ownerId, kind: 'TEXT', body,
    participants: a.participants ?? [a.senderId, ownerId], createdAt: now });
  return { id: m?.id, body };
}
