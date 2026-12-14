import { withSponsored } from './listing-boost';
import { sellerPayoutDestination } from './seller-checkout';
import { isNewSeller } from './shop-rules';
import { fail } from './auth.utils';
import { publicSeller } from './public-seller';
import { placeIn } from './shop-area';

export const clean = (value: string) => value.normalize('NFKD').replace(/\p{M}/gu, '')
  .toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();

// Split letters and digits consistently so "iPhone13" and "iPhone 13" match,
// while a request for model 13 cannot match model 130.
const productWords = (value: string) => clean(value)
  .replace(/(\p{L})(\p{N})/gu, '$1 $2').replace(/(\p{N})(\p{L})/gu, '$1 $2').split(' ');

/** Words that say how a thing is packed, not what it is. They are left out only when the buyer also gave a size
 * or a count ("50kg bag of rice"), so "leather bag" still looks for a bag. */
const PACK_WORDS = new Set(['bag', 'bags', 'pack', 'packs', 'of', 'x', 'pcs', 'piece', 'pieces']);
const isNumber = (word: string) => /^\p{N}+$/u.test(word);

/** Words that give a number its meaning as a size or a count. A number without one is a model ("iPhone 13"). */
const UNIT_WORDS = new Set(['kg', 'g', 'l', 'ml', 'cl', 'litre', 'litres', 'liter', 'liters', 'yard', 'yards', 'm', 'cm', 'mm', 'inch', 'inches',
  'ft', 'gb', 'tb', 'kva', 'w', 'pcs', 'pack', 'packs', 'carton', 'cartons', 'dozen', 'crate', 'crates', 'bag', 'bags', 'piece', 'pieces', 'pair', 'pairs']);

/** What a listing must say: the words for the thing itself, its model numbers, and its sizes or counts. */
export function wantedWords(query: string[]) {
  const sizes = query.filter((word, i) => isNumber(word) && UNIT_WORDS.has(query[i + 1] ?? ''));
  const kept = query.some(isNumber) ? query.filter(word => !PACK_WORDS.has(word)) : query;
  const all = kept.some(word => !isNumber(word)) ? kept : query;
  return { all, text: all.filter(word => !isNumber(word)), models: all.filter(word => isNumber(word) && !sizes.includes(word)), sizes };
}

/**
 * How a listing answers what the buyer asked for (Nearby: "Exact match", "Close match").
 *   exact: the title has every wanted word.
 *   close: it is the same thing in another size or count ("Rice, 25kg × 2 bags" for a 50kg bag). A different
 *          model is a different thing: a request for iPhone 13 never brings up iPhone 12.
 * Null when it is something else.
 */
export function listingMatch(title: string, query: string[], more = ''): { relevance: number; match: 'exact' | 'close' } | null {
  const words = productWords(title);
  const wanted = wantedWords(query);
  if (wanted.all.every(word => words.includes(word))) {
    const text = words.join(' ');
    const phrase = query.join(' ');
    return { relevance: text === phrase ? 3 : (` ${text} `).includes(` ${phrase} `) ? 2 : 1, match: 'exact' };
  }
  // The same words said another way: a plural, another name for the thing, or one wrong letter in a long word
  // ("wigs" for wig, "handset" for phone, "samsumg"). Numbers are never loosened: a model or a size must be written.
  const inTitle = (word: string) => says(words, word);
  if (wanted.all.every(inTitle)) return { relevance: 0.9, match: 'exact' };
  // What the title leaves out may be in the seller's description, shelf or tag ("UK used", "Phones"). The thing
  // itself must still be named in the title: at least one wanted word, and every model number.
  const rest = productWords(more);
  const anywhere = (word: string) => inTitle(word) || says(rest, word);
  if (rest.length > 0 && wanted.text.some(inTitle) && wanted.models.every(inTitle) && wanted.all.every(anywhere)) return { relevance: 0.7, match: 'exact' };
  const sameThing = wanted.text.length > 0 && [...wanted.text, ...wanted.models].every(inTitle);
  if (sameThing && wanted.sizes.length > 0 && words.some(isNumber)) return { relevance: 0.5, match: 'close' };
  return null;
}

/** Names buyers and sellers use for the same thing. Each group is one thing; the first word stands for the group. */
const SAME_THING = [
  ['phone', 'handset', 'mobile', 'smartphone', 'cellphone'], ['laptop', 'notebook'], ['tv', 'television'],
  ['fridge', 'refrigerator'], ['generator', 'gen'], ['ac', 'aircon', 'airconditioner'], ['sneaker', 'trainer', 'canvas'],
  ['earphone', 'earpiece', 'earbud'], ['headphone', 'headset'], ['charger', 'adapter', 'adaptor'], 
  ['bag', 'handbag'], ['trouser', 'pant'], ['slipper', 'slide', 'sandal'], ['cooker', 'stove'],
  ['perfume', 'fragrance'], ['sofa', 'couch'], ['tyre', 'tire'], ['tablet', 'tab'],
];
const GROUP = new Map(SAME_THING.flatMap(group => group.map(word => [word, group[0]] as const)));
/** One word as it is compared: singular, and the group's own name when it has one. Numbers are left as they are. */
export function plainWord(word: string): string {
  if (isNumber(word)) return word;
  let base = word;
  if (base.length > 4 && base.endsWith('ies')) base = `${base.slice(0, -3)}y`;
  else if (base.length > 4 && /(?:s|x|z|ch|sh)es$/.test(base)) base = base.slice(0, -2);
  else if (base.length > 3 && base.endsWith('s') && !base.endsWith('ss') && !base.endsWith('us')) base = base.slice(0, -1);
  return GROUP.get(base) ?? base;
}
/** One letter wrong, missing or extra, in words long enough that this is a slip and not another word (shirt/skirt). */
function oneLetterOff(a: string, b: string): boolean {
  if (a.length < 7 || b.length < 7 || Math.abs(a.length - b.length) > 1 || isNumber(a) || isNumber(b) || a[0] !== b[0]) return false;
  let i = 0, j = 0, slips = 0;
  while (i < a.length && j < b.length) {
    if (a[i] === b[j]) { i++; j++; continue; }
    if (++slips > 1) return false;
    if (a.length > b.length) i++; else if (b.length > a.length) j++; else { i++; j++; }
  }
  return slips + (a.length - i) + (b.length - j) <= 1;
}
/** Whether these words say `word`, allowing a plural, another name for it, or a one-letter slip. */
function says(words: string[], word: string): boolean {
  if (words.includes(word)) return true;
  if (isNumber(word)) return false;
  const plain = plainWord(word);
  return words.some(other => !isNumber(other) && (plainWord(other) === plain || oneLetterOff(other, word)));
}

/** Words that join a request together and say nothing about the thing. */
const FILLER = new Set(['a', 'an', 'the', 'for', 'and', 'with', 'of', 'in', 'to', 'my', 'some', 'any', 'new', 'good', 'original', 'quality']);

/**
 * "Similar items near you": a listing that does not name what the buyer typed, but is the same kind of thing.
 *   0.4: the listing's hidden search words (shared/listing-labels.ts), title or details name the thing asked for
 *        ("wig" for a listing titled "Bone straight 22 inches").
 *   0.3: the listing names another name for it that the search AI gave ("human hair" for wig).
 * The thing asked for is the last word of the request ("phone charger" is a charger, "leather bag" a bag).
 * A model number is never loosened: a request for iPhone 13 never brings up an iPhone 12, even as similar.
 * Null when it is something else. Never called for a listing that already matched.
 */
export function similarMatch(listing: { title: string; more?: string; searchWords?: string | null }, query: string[], names: string[] = []): number | null {
  const title = productWords(listing.title);
  const wanted = wantedWords(query);
  if (!wanted.models.every(word => title.includes(word))) return null;
  const labels = productWords(listing.searchWords ?? '');
  const all = [...title, ...productWords(listing.more ?? ''), ...labels];
  const text = wanted.text.filter(word => !FILLER.has(word));
  const thing = text.at(-1);
  if (thing && says(all, thing)) return 0.4;
  // The whole request, said as one of the listing's own names ("canvas shoes" for a listing labelled "canvas shoes").
  if (text.length > 1 && text.every(word => says(all, word))) return 0.4;
  const named = [...title, ...labels];
  for (const name of names) {
    const words = productWords(name).filter(word => !FILLER.has(word));
    if (words.length && words.every(word => says(named, word))) return 0.3;
  }
  return null;
}

/**
 * Whether a search names this shop ("Zainab Hair" for "Zainab's Hair Palace"): every word of the search is in the
 * shop's name, allowing a plural or one wrong letter in a long word. The search needs a word of three letters or more.
 */
export function shopNameMatch(name: string, query: string[]): boolean {
  const words = productWords(name.replace(/[’']s\b/gi, '')).filter(Boolean);
  const asked = query.filter(word => !FILLER.has(word));
  return asked.length > 0 && asked.some(word => word.length >= 3) && asked.every(word => says(words, word));
}

/** Shop links a search could be naming: "zainab hair" may be zainab-hair or zainabhair. */
export const handlesFor = (query: string[]) => {
  const words = query.filter(word => /^[a-z0-9]+$/.test(word));
  return words.length && words.length === query.length
    ? [...new Set([words.join('-'), words.join('')])].filter(handle => /^[a-z0-9](?:[a-z0-9-]{1,22}[a-z0-9])$/.test(handle)) : [];
};

export function approximateNearbyLocation(latitude: unknown, longitude: unknown) {
  if (typeof latitude !== 'number' || typeof longitude !== 'number' ||
      !Number.isFinite(latitude) || !Number.isFinite(longitude) ||
      latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) return null;
  return { latitude: Math.round(latitude * 100) / 100, longitude: Math.round(longitude * 100) / 100 };
}

/** Map cells are 0.25° squares (about 27 km a side in Nigeria). A 25 km radius never reaches past the eight cells
 * around the buyer's; each further 27 km of radius needs one more ring of cells (50 km: two rings, 100 km: four). */
const CELL = 0.25;
const CELL_KM = 27;
export const geoCellOf = (latitude: number, longitude: number) => `${Math.floor(latitude / CELL)}:${Math.floor(longitude / CELL)}`;
export function geoCellsAround(latitude: number, longitude: number, radiusKm: number | null = null): string[] {
  const rings = Math.max(1, Math.ceil((radiusKm ?? 25) / CELL_KM));
  const cells: string[] = [];
  for (let dLat = -rings; dLat <= rings; dLat++) for (let dLng = -rings; dLng <= rings; dLng++) {
    cells.push(geoCellOf(latitude + dLat * CELL, longitude + dLng * CELL));
  }
  return [...new Set(cells)];
}

/** The radius chips in the app. Anything else means "no radius" so an old app keeps working. */
export const NEARBY_RADII_KM = [5, 10, 25, 50, 100] as const;
export const nearbyRadius = (value: unknown) =>
  (NEARBY_RADII_KM as readonly number[]).includes(value as number) ? (value as number) : null;

export function distanceKm(from: { latitude: number; longitude: number }, to: typeof from) {
  const rad = Math.PI / 180;
  const arc = Math.sin((to.latitude - from.latitude) * rad / 2) ** 2 +
    Math.cos(from.latitude * rad) * Math.cos(to.latitude * rad) *
    Math.sin((to.longitude - from.longitude) * rad / 2) ** 2;
  return 12742 * Math.asin(Math.sqrt(Math.min(1, arc)));
}

async function readSearchPages(query: (nextToken?: string) => Promise<{ data: any[]; errors?: unknown[]; nextToken?: string | null }>, maxPages = 2) {
  const rows: any[] = [];
  let nextToken: string | undefined;
  for (let page = 0; page < maxPages; page++) {
    const result = await query(nextToken);
    if (result.errors?.length) fail('SEARCH_UNAVAILABLE', 'We could not search right now. Try again.');
    rows.push(...result.data);
    if (!result.nextToken) break;
    nextToken = result.nextToken;
  }
  return rows;
}

export type NearbySearchInput = { city?: unknown; state?: unknown; product?: unknown; latitude?: unknown; longitude?: unknown; radiusKm?: unknown; kind?: unknown };

/** Find's Product / Service switch. A service is a listing in category service_work; anything else is a product.
 * No kind (an older app) searches both. */
export type FindKind = 'product' | 'service';
export const findKind = (value: unknown): FindKind | null => value === 'product' || value === 'service' ? value : null;
export const listingMatchesKind = (category: unknown, kind: FindKind | null) =>
  kind == null || (kind === 'service') === (category === 'service_work');
export const DELIVERY_METHODS = ['COURIER', 'RIDER', 'BUS', 'MEETUP'];

const titled = (key: string) => key.replace(/\b\p{L}/gu, letter => letter.toUpperCase());
/** Every way a seller may have typed a place the buyer named: as typed, "Ikeja", "ikeja" and "IKEJA". */
export const cityVariants = (raw: string) => {
  const key = clean(raw);
  if (!key) return [];
  // "Lekki Phase 1, Lagos" is also looked up as "Lekki Phase 1" and as "Lagos", so a comma never hides a shop.
  const parts = raw.includes(',') ? raw.split(',').map(part => part.trim()).filter(part => clean(part)) : [];
  return [...new Set([raw, ...parts].flatMap(text => { const k = clean(text); return [text, titled(k), k, k.toUpperCase()]; }))];
};

export async function searchNearbyStorefronts(client: any, input: NearbySearchInput, extra: { names?: string[] } = {}) {
  const city = typeof input?.city === 'string' ? input.city.trim() : '';
  const product = typeof input?.product === 'string' ? input.product.trim() : '';
  // The state or city the buyer's area sits in ("Lagos" for Ikeja), so a shop that only says "Lagos" is still found.
  const state = typeof input?.state === 'string' && input.state.trim().length <= 60 ? input.state.trim().replace(/^FCT\s+/i, '') : '';
  if (city.length > 60 || product.length > 100) fail('INVALID_SEARCH', 'Enter a shorter city or product name.');
  const cityKey = clean(city);
  const productKey = clean(product).replace(/^(?:i (?:dey|de|day|they) find|i am looking for|i m looking for|looking for|i want to buy)\s+/, '');
  const shared = approximateNearbyLocation(input?.latitude, input?.longitude);
  // A buyer who only typed an area is placed at its centre, so shops around it are found even when the shop wrote
  // its area another way. That centre finds and orders shops; distances are only shown from a shared location.
  const named = shared ? null : placeIn(city);
  const location = shared ?? (named ? approximateNearbyLocation(named.latitude, named.longitude) : null);
  const kind = findKind(input?.kind);
  // A shared location is enough on its own; without one, the buyer names a city or area.
  if (!productKey) fail('INVALID_SEARCH', 'Say or type what you’re looking for.');
  if (!cityKey && !shared) fail('INVALID_SEARCH', 'Turn on location or enter your city or area.');
  const words = productWords(productKey);
  const now = Date.now();
  // A radius only means something once the buyer shares a location.
  const radiusKm = shared ? nearbyRadius(input?.radiusKm) : null;
  // Paused and draft shops share these lists with live ones, so enough is read that they cannot crowd live shops out.
  const lookups = await Promise.allSettled([
    ...(cityKey ? [...new Set([...cityVariants(city), ...cityVariants(state)])].map(value =>
      readSearchPages(nextToken =>
        client.models.Storefront.storefrontsByCity({ city: value }, { limit: 50, nextToken }), 4)) : []),
    // Shops that shared their area, in the map cells around the buyer.
    ...(location ? geoCellsAround(location.latitude, location.longitude, radiusKm).map(cell =>
      readSearchPages(nextToken =>
        client.models.Storefront.storefrontsByGeoCell({ geoCell: cell }, { limit: 50, nextToken }), 4)) : []),
  ]);
  // One list that could not be read leaves out its shops; the search still answers with the rest. Only when none
  // could be read is the buyer told to try again.
  const pages = lookups.flatMap(result => result.status === 'fulfilled' ? [result.value] : []);
  if (!pages.length) fail('SEARCH_UNAVAILABLE', 'We could not search right now. Try again.');
  const shops = new Map<string, any>();
  for (const row of pages.flat()) {
    if (row.status === 'LIVE' && /^[a-z0-9-]{3,24}$/.test(row.handle)) shops.set(row.id, row);
  }
  // A search may be a shop's own name. A shop whose link says the same words is found wherever it is.
  const byLink = new Set<string>();
  await Promise.all(handlesFor(words).map(async handle => {
    try {
      const { data } = await client.models.Storefront.storefrontByHandle({ handle });
      for (const row of data ?? []) if (row.status === 'LIVE') { if (!shops.has(row.id)) byLink.add(row.id); shops.set(row.id, row); }
    } catch { /* the shop is simply not found by its link */ }
  }));
  const names = extra.names ?? [];
  const found = await Promise.all([...shops.values()].map(async shop => {
    const shopLocation = approximateNearbyLocation(shop.nearbyLatitude, shop.nearbyLongitude);
    const away = location && shopLocation ? distanceKm(location, shopLocation) : null;
    // Measured from where the buyer really is; from a typed area it only orders the results.
    const distance = shared ? away : null;
    const namedShop = typeof shop.name === 'string' && shopNameMatch(shop.name, words);
    // A shop found only by its link is shown as the shop itself; its items are not offered as near the buyer.
    const outOfArea = byLink.has(shop.id);
    // Shops that shared an area outside the chosen radius are left out; shops without one still match by city.
    if (!outOfArea && radiusKm != null && distance != null && distance > radiusKm) return null;
    // The seller's own choice (Store-Location): a shop that shows its items within 5 or 10 km is left out further away.
    if (!outOfArea && Number.isFinite(shop.reachKm) && shop.reachKm > 0 && distance != null && distance > shop.reachKm) return null;
    const { data: owner, errors } = await client.models.User.get({ id: shop.ownerId });
    if (errors?.length) fail('SEARCH_UNAVAILABLE', 'We could not search right now. Try again.');
    const seller = publicSeller(owner);
    if (!seller?.verified || owner.privacyStorefrontSearch === false || (owner.lostDisputes ?? 0) > 0) return null;
    const listings = await readSearchPages(nextToken =>
      client.models.Listing.listingsByStorefront({ storefrontId: shop.id }, { limit: 100, nextToken }), 3);
    const open = listings.filter((row: any) => row.active === true && (row.stock == null || row.stock > 0));
    const best = outOfArea ? undefined : open
      .filter((row: any) => listingMatchesKind(row.category, kind))
      .map((row: any) => {
        const more = [row.description, row.collection, row.tag].filter(value => typeof value === 'string').join(' ');
        const said = listingMatch(row.title ?? '', words, more);
        if (said) return { listing: row, relevance: said.relevance, match: said.match as 'exact' | 'close' | 'similar' };
        // Not named in the listing: the same kind of thing, by its hidden search words or another name for it.
        const similar = similarMatch({ title: row.title ?? '', more, searchWords: row.searchWords }, words, names);
        return similar == null ? null : { listing: row, relevance: similar, match: 'similar' as const };
      })
      .flatMap((result: { listing: any; relevance: number; match: 'exact' | 'close' | 'similar' } | null) => result ? [result] : [])
      .sort((a: { relevance: number }, b: { relevance: number }) => b.relevance - a.relevance)[0];
    const listing = best?.listing;
    if (!listing && !(namedShop && open.length > 0)) return null;
    // A shop with no payout bank cannot take an order (buyListing refuses it), so it is not shown as somewhere to buy.
    // Looked up only for shops that have the item. If it can't be read, the shop is left out rather than failing the search.
    const payout = await sellerPayoutDestination(client, shop.ownerId).catch(() => null);
    if (!payout) return null;
    const logo = typeof shop.logo?.key === 'string' ? shop.logo.key : null;
    // The search named this shop and none of its items: it is shown as the shop itself.
    if (!listing) {
      return { shop: { handle: shop.handle, name: shop.name, city: shop.city ?? null, logo, items: open.length,
        distanceKm: distance == null ? null : Math.round(distance), business: seller.level === 'BUSINESS', completed: seller.completed, newSeller: isNewSeller(seller.completed), awayKm: away ?? Infinity } };
    }
    const price = Number.isFinite(listing.price) && listing.price > 0 ? listing.price : null;
    // Star rating from completed deals, shown on the result card.
    // The rating is decoration on the card: a failed lookup must not hide a seller who has the item.
    let rating: number | null = null;
    try {
      const rated = await client.models.Rating.ratingsByRatee({ rateeId: shop.ownerId }, { limit: 100 });
      const stars = (rated.data ?? []).map((r: any) => r.stars).filter((n: any) => Number.isInteger(n) && n >= 1 && n <= 5);
      rating = stars.length ? Math.round(stars.reduce((t: number, n: number) => t + n, 0) / stars.length * 10) / 10 : null;
    } catch { /* no rating shown */ }
    const saleEnds = Date.parse(listing.priceDropEndsAt ?? '');
    const saleActive = price != null && saleEnds > now &&
      Number.isFinite(listing.priceDropAmount) && listing.priceDropAmount >= 100 &&
      listing.priceDropAmount < price;
    return { handle: shop.handle, name: shop.name, city: shop.city, logo, product: listing.title,
      listingId: typeof listing.id === 'string' ? listing.id : null,
      price, salePrice: saleActive ? listing.priceDropAmount : null,
      saleEndsAt: saleActive ? listing.priceDropEndsAt : null,
      // How the buyer can get it, so Find can show the delivery line and what the buyer pays in total.
      category: listing.category === 'service_work' ? 'service_work' : 'physical_goods',
      delivery: Array.isArray(listing.deliveryMethods) ? DELIVERY_METHODS.filter(m => listing.deliveryMethods.includes(m)) : [],
      pickup: shop.offerPickup === true, courierReady: shop.courierReady === true,
      // The shop's own rider (shared/listing-terms.ts): its fee and how many days it takes, when it delivers this way.
      ownDeliveryFee: listing.category !== 'service_work' && Array.isArray(listing.deliveryMethods) && listing.deliveryMethods.includes('RIDER') && Number.isFinite(listing.ownDeliveryFee) ? listing.ownDeliveryFee : null,
      ownDeliveryDays: Number.isInteger(listing.ownDeliveryDays) ? listing.ownDeliveryDays : null,
      // A service: call-out fee, parts in the price, and fixed or priced after a look.
      callOutFee: listing.category === 'service_work' && Number.isFinite(listing.callOutFee) ? listing.callOutFee : null,
      partsIncluded: listing.category === 'service_work' && typeof listing.partsIncluded === 'boolean' ? listing.partsIncluded : null,
      priceKind: listing.category === 'service_work' && listing.priceKind === 'QUOTE' ? 'QUOTE' : listing.category === 'service_work' ? 'FIXED' : null,
      // A service's next open time (Soonest), only when it is still ahead.
      startsAt: typeof listing.bookingStartsAt === 'string' && Date.parse(listing.bookingStartsAt) > now ? listing.bookingStartsAt : null,
      stock: Number.isInteger(listing.stock) && listing.stock > 0 ? listing.stock : null,
      rating,
      // A shop still under the new-seller order cap (shared/shop-rules.ts), so the card can say so.
      newSeller: isNewSeller(seller.completed),
      // "Exact match" or "Close match" on the result; "similar" rows go under "Similar items near you".
      match: best!.match,
      relevance: best!.relevance, distanceKm: distance == null ? null : Math.round(distance), awayKm: away ?? Infinity, business: seller.level === 'BUSINESS', completed: seller.completed, trust: seller.trust ?? 0,
      boostedUntil: typeof listing.boostedUntil === 'string' ? listing.boostedUntil : null };
  }));
  const matches = found.filter((row): row is Exclude<typeof row, null | { shop: any }> => row !== null && !('shop' in row));
  // What the buyer asked for by name, then the same kind of thing: an item that is only similar never goes above one
  // that was named, however near it is.
  const tier = (match: string) => match === 'exact' ? 2 : match === 'close' ? 1 : 0;
  return {
    city,
    product,
    searchTerm: productKey,
    radiusKm,
    // Shops the search named, shown as shops: nearest first, at most three.
    shops: found.flatMap(row => row !== null && 'shop' in row && row.shop ? [row.shop] : [])
      .sort((a, b) => a.awayKm - b.awayKm || b.completed - a.completed || a.handle.localeCompare(b.handle))
      .slice(0, 3).map(({ awayKm, ...shop }) => shop),
    // Boosted shops that already matched go first (labelled Sponsored), at most two; ranking rules still choose who matches.
    sellers: withSponsored(matches
      // What the buyer asked for comes first: the exact item, then how well the title says it, then the nearest, then
      // the lowest price. Trust and history settle what is left.
      .sort((a, b) => tier(b.match) - tier(a.match) || b.relevance - a.relevance
        || a.awayKm - b.awayKm || (a.salePrice ?? a.price ?? Infinity) - (b.salePrice ?? b.price ?? Infinity)
        || Number(b.business) - Number(a.business) || b.trust - a.trust || b.completed - a.completed || a.handle.localeCompare(b.handle)), now)
      .slice(0, 10)
      .map(({ trust, relevance, boostedUntil, awayKm, ...row }) => row),
  };
}
