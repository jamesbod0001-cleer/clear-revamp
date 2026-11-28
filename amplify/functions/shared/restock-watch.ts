import { createHash, randomUUID } from 'node:crypto';
import { fail } from './auth.utils';
import { listAll } from './list-all';

const makeId = (parts: string[]) => createHash('sha256').update(JSON.stringify(parts)).digest('hex');
const terminal = ['SENT', 'CANCELLED'];
const active = ['WAITING', 'SENDING'];
const targetPrefix = 'storefront:';

export const restockStorefrontHandle = (target: unknown) => typeof target === 'string'
  ? /^storefront:([a-z0-9][a-z0-9-]{1,22}[a-z0-9])$/.exec(target)?.[1] ?? null : null;

async function get(client: any, model: string, id: string) {
  const result = await client.models[model].get({ id });
  if (result.errors?.length) throw new Error(`${model} lookup failed`);
  return result.data;
}

function eligible(listing: any) {
  return listing?.active === true && listing.category === 'physical_goods' &&
    !listing.preOrderDeliveryDate && !listing.bookingStartsAt && Number.isInteger(listing.stock);
}

async function transition(client: any, row: any, input: any) {
  const result = await client.graphql({
    query: 'mutation RestockState($input: UpdateRestockWatchInput!, $condition: ModelRestockWatchConditionInput) { updateRestockWatch(input: $input, condition: $condition) { id } }',
    variables: { input: { id: row.id, ...input }, condition: { state: { eq: row.state }, requestId: { eq: row.requestId } } },
  });
  if (result.data?.updateRestockWatch?.id && !result.errors?.length) return true;
  // A lost response or condition failure is safe only when the expected row has changed.
  const latest = await get(client, 'RestockWatch', row.id);
  if (latest?.state === row.state && latest?.requestId === row.requestId) throw new Error('Could not save restock state');
  return false;
}

export async function restockWatchAction(client: any, sub: string, action: string, listingId: unknown) {
  if (typeof listingId !== 'string' || !/^[a-zA-Z0-9-]{1,100}$/.test(listingId)) fail('INVALID_LISTING');
  const id = makeId([listingId, sub]);
  const watch = await get(client, 'RestockWatch', id);
  if (action === 'restockWatchStatus') return { watching: active.includes(watch?.state) };
  if (action === 'stopRestockWatch') {
    if (watch?.state === 'SENDING') fail('RESTOCK_ALREADY_SENDING', 'Your restock alert is already on its way.');
    if (watch?.state === 'WAITING' && !await transition(client, watch, { state: 'CANCELLED' })) {
      fail('RESTOCK_CHANGED', 'This alert changed. Refresh the shop and try again.');
    }
    return { watching: false };
  }
  if (active.includes(watch?.state)) return { watching: true };
  const listing = await get(client, 'Listing', listingId);
  if (!eligible(listing) || listing.ownerId === sub || listing.stock !== 0) {
    fail('RESTOCK_NOT_AVAILABLE', 'You can ask for an alert when a shop item is sold out.');
  }
  const store = await get(client, 'Storefront', listing.storefrontId);
  if (store?.status !== 'LIVE') fail('RESTOCK_NOT_AVAILABLE', 'This shop is not taking orders right now.');
  const now = new Date().toISOString();
  const next = { state: 'WAITING', requestId: randomUUID(), requestedAt: now };
  if (watch && terminal.includes(watch.state)) {
    if (await transition(client, watch, next)) return { watching: true };
  } else if (!watch) {
    const result = await client.models.RestockWatch.create({ id, listingId, buyerId: sub, ...next });
    if (result.data?.id && !result.errors?.length) return { watching: true };
  }
  if (active.includes((await get(client, 'RestockWatch', id))?.state)) return { watching: true };
  fail('RESTOCK_UNAVAILABLE', 'We could not save your alert. Try again.');
}

export async function restockDemand(client: any, sellerId: string, listingId: string) {
  const listing = await get(client, 'Listing', listingId);
  if (listing?.ownerId !== sellerId) fail('NOT_FOUND');
  const rows = await listAll<any>(nextToken => client.models.RestockWatch.restockWatchesByListing({ listingId }, {
    filter: { state: { eq: 'WAITING' } }, nextToken,
  }));
  return { count: rows.filter(r => r.state === 'WAITING').length };
}

export async function runRestockAlerts(client: any) {
  const failures: unknown[] = [];
  for (const state of ['SENDING', 'WAITING']) {
    let nextToken: string | null | undefined;
    do {
      const page = await client.models.RestockWatch.restockWatchesByState({ state }, { limit: 100, nextToken });
      if (page.errors?.length) throw new Error('Restock alerts could not be listed');
      nextToken = page.nextToken;
      const eligibleShops = new Map<string, Promise<any>>();
      const listings = new Map<string, Promise<any>>();
      function cached(cache: Map<string, Promise<any>>, model: string, id: string) {
        if (!cache.has(id)) cache.set(id, get(client, model, id));
        return cache.get(id)!;
      }
      for (const row of page.data ?? []) {
        try {
          const watch = await get(client, 'RestockWatch', row.id);
          if (!watch || watch.state !== state || row.requestId !== watch.requestId) continue;
          const id = 'restock-' + makeId([watch.id, watch.requestId]);
          if (state === 'SENDING' && await get(client, 'Activity', id)) {
            await transition(client, watch, { state: 'SENT' });
            continue;
          }
          const listing = await cached(listings, 'Listing', watch.listingId);
          const store = listing && await cached(eligibleShops, 'Storefront', listing.storefrontId);
          const target = `${targetPrefix}${store?.handle ?? ''}`;
          const now = Date.now();
          if (!listing || !eligible(listing) || now - Date.parse(watch.requestedAt) > 90 * 86_400_000) {
            await transition(client, watch, { state: 'CANCELLED' });
            continue;
          }
          if (listing.stock <= 0 || store?.status !== 'LIVE' || !restockStorefrontHandle(target)) {
            if (state === 'SENDING') await transition(client, watch, { state: 'WAITING' });
            continue;
          }
          const buyer = await get(client, 'User', watch.buyerId);
          if (!buyer || ['FROZEN', 'CLOSED'].includes(buyer.accountStatus)) {
            await transition(client, watch, { state: 'CANCELLED' });
            continue;
          }
          if (state === 'WAITING' && !await transition(client, watch, { state: 'SENDING' })) continue;
          const r = await client.models.Activity.create({
            id, userId: watch.buyerId, type: 'AGREEMENT', heading: 'Back in stock',
            supportingText: `${String(listing.title).slice(0, 100)} is back in stock. Open the shop to check what’s available.`,
            entityId: target, isRead: false, createdAt: new Date(now).toISOString(),
          });
          if ((r.errors?.length || !r.data?.id) && !await get(client, 'Activity', id)) {
            throw new Error('Restock alert could not be saved');
          }
          await transition(client, { ...watch, state: 'SENDING' }, { state: 'SENT' });
        } catch (error) {
          failures.push(error);
        }
      }
    } while (nextToken);
  }
  if (failures.length) throw new AggregateError(failures, 'Some restock alerts failed');
}
