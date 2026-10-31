import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/storefront-action';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

export const STORE_RULES = { minCompleted: 5, minTrust: 60, maxLostDisputes: 0 };
const HANDLE = /^[a-z0-9](?:[a-z0-9-]{1,22}[a-z0-9])$/;
const RESERVED = new Set(['admin', 'cleer', 'support', 'help', 'api', 'app', 'www', 'pay', 'store', 'login']);

async function eligibility(sub: string) {
  const { data: u } = await client.models.User.get({ id: sub });
  if (!u) fail('USER_NOT_FOUND');
  const ninVerified = u.kycTier === 'NIN' || u.kycTier === 'BUSINESS';
  const completedCount = u.completedCount ?? 0, trustScore = u.trustScore ?? 0, lostDisputes = u.lostDisputes ?? 0;
  const missing: string[] = [];
  if (!ninVerified) missing.push('Verify your NIN');
  if (completedCount < STORE_RULES.minCompleted) missing.push(`Complete ${STORE_RULES.minCompleted - completedCount} more transaction${STORE_RULES.minCompleted - completedCount === 1 ? '' : 's'}`);
  if (trustScore < STORE_RULES.minTrust) missing.push(`Reach a trust score of ${STORE_RULES.minTrust} (now ${trustScore})`);
  if (lostDisputes > STORE_RULES.maxLostDisputes) missing.push('No lost disputes');
  if (u.accountStatus === 'FROZEN') missing.push('Account is restricted');
  return { user: u, r: { eligible: missing.length === 0, ninVerified, completedCount, trustScore, lostDisputes, missing } };
}

/** getStorefrontEligibility (query) + storefrontAction(action, payload) (mutation). */
export const handler = async (event: any) => {
  const { sub } = caller(event);
  const { user, r } = await eligibility(sub);
  if (event.fieldName === 'getStorefrontEligibility') return r;

  const p = typeof event.arguments.payload === 'string' ? JSON.parse(event.arguments.payload) : (event.arguments.payload ?? {});
  const { data: [store] } = await client.models.Storefront.storefrontByOwner({ ownerId: sub });
  const now = new Date().toISOString();
  const mustOwnListing = async (id: string) => { const { data: l } = await client.models.Listing.get({ id }); if (!l || l.ownerId !== sub) fail('NOT_FOUND'); return l; };

  switch (event.arguments.action) {
    case 'create': {
      if (!r.eligible) fail('NOT_ELIGIBLE', r.missing.join(' · '));
      if (store) fail('EXISTS');
      const handle = String(p.handle ?? '').toLowerCase();
      if (!HANDLE.test(handle) || RESERVED.has(handle)) fail('INVALID_HANDLE', '3–24 letters, numbers or dashes.');
      const { data: taken } = await client.models.Storefront.storefrontByHandle({ handle });
      if (taken.length) fail('HANDLE_TAKEN');
      const { data } = await client.models.Storefront.create({ ownerId: sub, handle, name: p.name ?? `${user.legalFirstName}'s store`, bio: p.bio, city: p.city, whatsapp: p.whatsapp, instagram: p.instagram, status: 'LIVE', isRegisteredBusiness: user.kycTier === 'BUSINESS', createdAt: now });
      return JSON.stringify(data);
    }
    case 'update': {
      if (!store) fail('NOT_FOUND');
      const allowed = ['name', 'bio', 'city', 'whatsapp', 'instagram', 'logo'];
      const patch = Object.fromEntries(Object.entries(p).filter(([k]) => allowed.includes(k)));
      const { data } = await client.models.Storefront.update({ id: store.id, ...patch });
      return JSON.stringify(data);
    }
    case 'setStatus': {
      if (!store) fail('NOT_FOUND');
      if (store.status === 'SUSPENDED') fail('SUSPENDED', 'Your storefront was suspended by Cleer. Contact support.');
      if (p.status === 'LIVE' && !r.eligible) fail('NOT_ELIGIBLE', r.missing.join(' · '));
      const { data } = await client.models.Storefront.update({ id: store.id, status: p.status === 'LIVE' ? 'LIVE' : 'PAUSED' });
      return JSON.stringify(data);
    }
    case 'upsertListing': {
      if (!store) fail('NOT_FOUND');
      if (!p.title || !(p.price >= 100)) fail('INVALID_LISTING', 'Add a title and a price of at least ₦100.');
      const fields = { title: p.title, description: p.description, price: p.price, category: p.category ?? 'physical_goods', photos: p.photos, stock: p.stock, deliveryMethods: p.deliveryMethods ?? ['COURIER', 'MEETUP'], active: p.active ?? true };
      if (p.id) { await mustOwnListing(p.id); const { data } = await client.models.Listing.update({ id: p.id, ...fields }); return JSON.stringify(data); }
      const { data } = await client.models.Listing.create({ storefrontId: store.id, ownerId: sub, ...fields, soldCount: 0, createdAt: now });
      return JSON.stringify(data);
    }
    case 'deleteListing': {
      await mustOwnListing(p.id);
      await client.models.Listing.update({ id: p.id, active: false });
      return JSON.stringify({ ok: true });
    }
    /** Buyer taps "Buy safely" on a listing → AWAITING_FUNDING agreement. Price is read from the DB, never the client. */
    case 'buyListing': {
      const { data: l } = await client.models.Listing.get({ id: p.listingId });
      if (!l || !l.active) fail('UNAVAILABLE');
      if (l.ownerId === sub) fail('OWN_LISTING');
      const { data: s } = await client.models.Storefront.get({ id: l.storefrontId });
      if (!s || s.status !== 'LIVE') fail('UNAVAILABLE');
      const { data: dest } = await client.models.PayoutDestination.list({ filter: { userId: { eq: l.ownerId } }, limit: 1 });
      if (!dest.length) fail('SELLER_NO_PAYOUT');
      const code = crypto.randomUUID().replace(/-/g, '').slice(0, 12).toUpperCase();
      const { data: a } = await client.models.Agreement.create({
        shortCode: `${code.slice(0, 4)}-${code.slice(4, 8)}-${code.slice(8)}`, amount: l.price * (p.quantity ?? 1), currency: 'NGN', disbursementType: 'ONE_TIME',
        category: l.category, description: l.title, participants: [sub, l.ownerId], initiatorId: sub, initiatorRole: 'SENDER',
        senderId: sub, recipientId: l.ownerId, recipientAccountNumber: dest[0].accountNumber, recipientBankCode: dest[0].bankCode,
        status: 'AWAITING_FUNDING', storefrontListingId: l.id, lastUpdatedBy: sub, createdAt: now,
      });
      return JSON.stringify(a);
    }
    default: fail('UNKNOWN_ACTION');
  }
};
