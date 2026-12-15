import { nearbySearch } from './nearby-search';
import { withinRateLimit } from './rate-limit';

/**
 * Ava's product search (the `search_products` tool in shared/support-llm.ts): the same catalogue search as Find a
 * product, read-only. Ava gets a short list to answer from, and the chat gets a button that opens the full results,
 * where the buyer taps Buy safely. Ava never starts an order or a payment.
 */
type Search = (input: { product: string; city: string }) => Promise<any>;
const HOW: Record<string, string> = { COURIER: 'courier, price shown at checkout', RIDER: 'the shop’s own rider', BUS: 'bus park', MEETUP: 'meet up' };
const tidy = (value: unknown, max: number) => String(value ?? '').replace(/\s+/g, ' ').trim().slice(0, max);

/** The button under Ava's reply: `find:<item>:<area>`, both URL-encoded. The app opens Find a product with them. */
export const findAction = (item: string, area: string) => `find:${encodeURIComponent(item)}:${encodeURIComponent(area)}`;

export async function avaProductSearch(client: any, userId: string, input: any,
  search: Search = p => nearbySearch(client, p, false), limit = withinRateLimit): Promise<{ text: string; action?: string }> {
  const product = tidy(input?.item, 100), city = tidy(input?.area, 60);
  if (product.length < 2) return { text: 'Ask what they are looking for.' };
  if (city.length < 2) return { text: 'Ask which area or city to look in, then search again.' };
  // The same hourly allowance as searching in the app.
  if (!(await limit('nearbySearch', userId, 120, 3600))) return { text: 'Too many searches for now. Ask them to try again in a little while.' };
  let found: any;
  try { found = await search({ product, city }); }
  catch (e: any) {
    const [code, message] = String(e?.message ?? '').split('|');
    return { text: code === 'INVALID_SEARCH' && message ? message : 'The search could not run right now. Say you could not check, and that they can try Find a product in the app.' };
  }
  const items = (found?.sellers ?? []).filter((s: any) => typeof s?.listingId === 'string' && s.product).slice(0, 5).map((s: any) => ({
    item: tidy(s.product, 80), priceNaira: s.salePrice ?? s.price ?? null, shop: tidy(s.name, 60), area: s.city ?? null,
    sameThing: s.match !== 'similar',
    waysToGetIt: [...(Array.isArray(s.delivery) ? s.delivery.flatMap((m: string) => HOW[m] ? [HOW[m]] : []) : []), ...(s.pickup ? ['pick up from the shop'] : [])],
    shopRiderFeeNaira: s.ownDeliveryFee ?? null,
  }));
  const action = findAction(product, city);
  if (!items.length) {
    return { action, text: JSON.stringify({ items: [], note: 'No shop on Cleer near there lists it. Say so plainly. The button under your reply opens Find a product, which also shows shops outside Cleer they can ask. Do not add another button.' }) };
  }
  // Only say what is true of these items: for a meet-up-only item Ava once said courier "isn't offered" and, in the
  // same breath, that courier prices show at checkout.
  const courier = items.some((i: any) => i.waysToGetIt.some((w: string) => w.startsWith('courier')));
  const ways = courier
    ? 'Courier prices are shown at checkout once the address is in, for the items that list courier.'
    : 'Each item can be got only the ways listed for it: do not mention courier or any other way.';
  return { action, text: JSON.stringify({ items, note: `Name up to three of these with price and shop. Use only what is here. ${ways} The button under your reply opens the results, where they tap Buy safely. Do not add another button.` }) };
}
