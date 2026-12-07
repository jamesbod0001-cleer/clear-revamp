import { createActivityRecord } from './activity.utils';
import { listAll } from './list-all';

/**
 * Shop staff. Roles and what they may do through storefront-action (asStoreId) or delivery-action.
 * Staff never release, refund or withdraw money, see bank details or buyer leads, or change shop settings.
 */
const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };
export const STAFF_LIMIT = 5;
export type StaffRole = 'LISTINGS' | 'SHIPPING';

export const STAFF_STORE_ACTIONS: Record<StaffRole, ReadonlySet<string>> = {
  LISTINGS: new Set(['draftListingFromVoice', 'upsertListing', 'deleteListing', 'upsertBundle', 'startPriceDrop', 'endPriceDrop', 'myListingQuestions', 'answerQuestion', 'hideQuestion', 'staffShop']),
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
const roleWord = (role: string) => role === 'LISTINGS' ? 'products' : 'shipping';
const nameOf = (u: any) => [u?.legalFirstName ?? u?.firstName, (u?.legalLastName ?? u?.lastName ?? '').slice(0, 1)].filter(Boolean).join(' ') || 'Cleer user';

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
  const out = [];
  for (const s of rows.filter(r => r.status !== 'REMOVED')) {
    const { data: u } = await client.models.User.get({ id: s.staffUserId });
    out.push({ id: s.id, name: nameOf(u), role: s.role, status: s.status, invitedAt: s.invitedAt, acceptedAt: s.acceptedAt ?? null });
  }
  return { staff: out };
}

export async function staffInvite(client: any, owner: string, store: any, p: any, now: string) {
  if (!store) fail('NOT_FOUND', 'Open your storefront first.');
  const role = p.role === 'SHIPPING' ? 'SHIPPING' : p.role === 'LISTINGS' ? 'LISTINGS' : fail('INVALID_ROLE', 'Choose Products or Shipping.');
  const digits = String(p.phone ?? '').replace(/\D/g, '');
  const national = digits.startsWith('234') ? digits.slice(3) : digits.replace(/^0/, '');
  if (national.length !== 10) fail('INVALID_PHONE', 'Enter a 10-digit Nigerian number.');
  const { data: users } = await client.models.User.userByPhone({ phoneNumber: `+234${national}` });
  const u = (users ?? []).find((x: any) => !['FROZEN', 'CLOSED'].includes(x.accountStatus ?? ''));
  if (!u) fail('NOT_ON_CLEER', 'Ask them to join Cleer with this number first.');
  if (u.id === owner) fail('SELF', 'That’s your own number.');
  const rows = await listAll<any>(nextToken => client.models.StoreStaff.staffByStore({ storefrontId: store.id }, { nextToken }));
  const current = rows.filter(r => r.status !== 'REMOVED');
  if (current.some(r => r.staffUserId === u.id)) fail('ALREADY_STAFF', 'They’re already on your team.');
  if (current.length >= STAFF_LIMIT) fail('TOO_MANY_STAFF', `A shop can have up to ${STAFF_LIMIT} staff.`);
  const { data: s } = await client.models.StoreStaff.create({ storefrontId: store.id, ownerId: owner, staffUserId: u.id, role, status: 'INVITED', invitedAt: now });
  await createActivityRecord(client, u.id, 'AGREEMENT', 'Shop team invite', `${store.name} invited you to help with ${roleWord(role)}. Open Business tools to accept.`, STAFF_INVITE_TARGET).catch(() => undefined);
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
  const role = p.role === 'SHIPPING' ? 'SHIPPING' : p.role === 'LISTINGS' ? 'LISTINGS' : fail('INVALID_ROLE', 'Choose Products or Shipping.');
  const { data: s } = await client.models.StoreStaff.get({ id: String(p.id ?? '') });
  if (!s || s.ownerId !== owner || s.status === 'REMOVED') fail('NOT_FOUND', 'This person is no longer on your team.');
  if (s.role === role) return { ok: true };
  await client.models.StoreStaff.update({ id: s.id, role });
  if (s.status === 'ACTIVE') {
    const { data: store } = await client.models.Storefront.get({ id: s.storefrontId });
    await createActivityRecord(client, s.staffUserId, 'AGREEMENT', 'Your shop role changed', `${store?.name ?? 'A shop'} moved you to ${roleWord(role)}.`).catch(() => undefined);
  }
  return { ok: true };
}

/** Invites and shops for the signed-in person as staff. */
export async function myStaffShops(client: any, sub: string) {
  const { data } = await client.models.StoreStaff.staffByUser({ staffUserId: sub });
  const out = [];
  for (const s of (data ?? []).filter((r: any) => r.status !== 'REMOVED')) {
    const { data: store } = await client.models.Storefront.get({ id: s.storefrontId });
    if (store) out.push({ id: s.id, storefrontId: store.id, shopName: store.name, handle: store.handle, role: s.role, status: s.status });
  }
  return { shops: out };
}

export async function staffRespond(client: any, sub: string, p: any, now: string) {
  const { data: s } = await client.models.StoreStaff.get({ id: String(p.id ?? '') });
  if (!s || s.staffUserId !== sub || s.status !== 'INVITED') fail('NOT_FOUND', 'This invite is no longer open. The shop owner may have withdrawn it.');
  const accept = p.accept === true;
  await client.models.StoreStaff.update({ id: s.id, ...(accept ? { status: 'ACTIVE', acceptedAt: now } : { status: 'REMOVED' }) });
  // The owner is told either way, so an invite never just sits there.
  const { data: u } = await client.models.User.get({ id: sub });
  await createActivityRecord(client, s.ownerId, 'AGREEMENT', accept ? 'Staff invite accepted' : 'Staff invite declined',
    `${nameOf(u)} ${accept ? `joined your team for ${roleWord(s.role)}` : 'declined your invite to join your team'}.`).catch(() => undefined);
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

/** Shipping staff: the shop's paid orders that need delivering. Item and buyer first name only, no amounts. */
export async function staffOrders(client: any, ownerId: string) {
  const since = new Date(Date.now() - 60 * 86_400_000).toISOString();
  const rows = await listAll<any>(nextToken => client.models.Agreement.agreementsBySellerAndDate(
    { recipientId: ownerId, createdAt: { ge: since } }, { filter: { storefrontListingId: { attributeExists: true } }, nextToken }));
  const open = rows.filter(a => ['FUNDED', 'IN_PROGRESS'].includes(a.status) && a.storefrontListingId)
    .sort((a, b) => String(b.createdAt).localeCompare(String(a.createdAt)));
  const out = [];
  for (const a of open) {
    const { data: buyer } = await client.models.User.get({ id: a.senderId });
    out.push({ id: a.id, code: a.shortCode, item: String(a.description ?? '').split('\n')[0].slice(0, 80), status: a.status,
      buyer: String(buyer?.legalFirstName ?? buyer?.firstName ?? 'Buyer').split(' ')[0], createdAt: a.createdAt, shipped: !!a.activeShipmentId });
  }
  return { orders: out };
}
