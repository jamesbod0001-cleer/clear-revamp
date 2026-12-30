import { GetSecretValueCommand, SecretsManagerClient } from '@aws-sdk/client-secrets-manager';
import { distanceKm } from './nearby-storefronts';
import { classifyLink, rememberShopLinks } from './shop-product-lookup';

/** A shop outside Cleer. Only what the buyer needs to call, find or invite it. */
export type Business = {
  name: string; address: string; mapUrl: string;
  /** Google's id for the shop, and whether it lists a website or social page Ava can check for the product. */
  id: string; online: boolean;
  phone: string | null; rating: number | null; ratingCount: number | null; openNow: boolean | null; distanceKm: number | null;
};
type PlacesResult = { externalStatus: 'ready' | 'unavailable' | 'disabled' | 'unneeded'; businesses: Business[] };
export type PlacesOptions = { location?: { latitude: number; longitude: number } | null; radiusKm?: number | null };
/** The prototype shows shops outside Cleer when fewer than three Cleer sellers have the item. */
export const CLEER_SELLERS_ENOUGH = 3;
// One request to Google costs the same however many shops it returns, so show the buyer a useful number.
const MAX_BUSINESSES = 10;
let credential: { id: string; value: string; expires: number } | undefined;

async function placesKey(id: string) {
  if (credential?.id === id && credential.expires > Date.now()) return credential.value;
  const response = await new SecretsManagerClient({ maxAttempts: 1 })
    .send(new GetSecretValueCommand({ SecretId: id }), { abortSignal: AbortSignal.timeout(2000) });
  const value = response.SecretString?.trim();
  if (!value) throw new Error('Places credentials are unavailable');
  credential = { id, value, expires: Date.now() + 60_000 };
  return value;
}

// Google writes Nigerian addresses as "..., Ikeja, Lagos" or "..., Lagos 101233, Ogun State", not always ending in "Nigeria".
const NIGERIAN_STATES = new Set(['abia', 'adamawa', 'akwa ibom', 'anambra', 'bauchi', 'bayelsa', 'benue', 'borno', 'cross river', 'delta', 'ebonyi', 'edo', 'ekiti', 'enugu', 'gombe', 'imo', 'jigawa', 'kaduna', 'kano', 'katsina', 'kebbi', 'kogi', 'kwara', 'lagos', 'nasarawa', 'niger', 'ogun', 'ondo', 'osun', 'oyo', 'plateau', 'rivers', 'sokoto', 'taraba', 'yobe', 'zamfara', 'fct', 'abuja', 'abuja fct', 'federal capital territory']);
export const inNigeria = (address: string) => {
  const last = address.split(',').pop()?.replace(/\d+/g, '').replace(/\bstate\b/gi, '').trim().toLowerCase() ?? '';
  return last === 'nigeria' || NIGERIAN_STATES.has(last);
};

/**
 * Why Google refused, for the logs: the HTTP status and Google's own status and reason (for example 403
 * PERMISSION_DENIED / ACCESS_DENIED when billing or the API is off for the key's project). Never the key or the search.
 */
async function placesRefusal(response: Response) {
  let status: string | null = null, reason: string | null = null;
  try {
    const error = (await response.json())?.error;
    status = typeof error?.status === 'string' ? error.status.slice(0, 60) : null;
    const info = Array.isArray(error?.details) ? error.details.find((d: any) => typeof d?.reason === 'string') : null;
    reason = info ? String(info.reason).slice(0, 60) : null;
  } catch { /* no readable body */ }
  return { http: response.status, status, reason };
}

const finite = (value: unknown) => typeof value === 'number' && Number.isFinite(value) ? value : null;
// Nigerian numbers only, so a tel: or WhatsApp link from the app can never dial a premium or foreign line.
const phoneOf = (value: unknown) => {
  if (typeof value !== 'string') return null;
  const digits = value.replace(/[^\d+]/g, '');
  const e164 = digits.startsWith('+') ? digits : digits.startsWith('0') ? `+234${digits.slice(1)}` : `+${digits}`;
  return /^\+234[1-9]\d{6,9}$/.test(e164) ? e164 : null;
};

export async function nearbyPlaces(city: string, product: string, sellers: { name: string }[],
  key: (() => Promise<string>) | undefined, request = fetch, options: PlacesOptions = {}): Promise<PlacesResult> {
  if (sellers.length >= CLEER_SELLERS_ENOUGH) return { externalStatus: 'unneeded', businesses: [] };
  if (!key) return { externalStatus: 'disabled', businesses: [] };
  const location = options.location ?? null;
  const radiusKm = location && options.radiusKm ? options.radiusKm : null;
  // With a radius, Google may only answer from the square around the buyer; shops in its corners are dropped below.
  const dLat = (radiusKm ?? 0) / 111.2, dLng = location ? dLat / Math.cos(location.latitude * Math.PI / 180) : 0;
  const area = !location ? {}
    : radiusKm ? { locationRestriction: { rectangle: {
        low: { latitude: location.latitude - dLat, longitude: location.longitude - dLng },
        high: { latitude: location.latitude + dLat, longitude: location.longitude + dLng } } } }
    : { locationBias: { circle: { center: location, radius: 10_000 } } };
  try {
    const response = await request('https://places.googleapis.com/v1/places:searchText', {
      method: 'POST',
      redirect: 'error',
      signal: AbortSignal.timeout(3500),
      headers: {
        'Content-Type': 'application/json',
        'X-Goog-Api-Key': await key(),
        // Phone and opening hours are Enterprise-SKU fields; rating and location are Pro. See docs/HANDOFF.md.
        'X-Goog-FieldMask': 'places.id,places.displayName.text,places.formattedAddress,places.businessStatus,places.location,places.rating,places.userRatingCount,places.currentOpeningHours.openNow,places.internationalPhoneNumber,places.websiteUri',
      },
      body: JSON.stringify({
        // Around a location the place name stays out of the words: it is only the nearest place we know, and naming it
        // pulled results towards that town instead of where the buyer is.
        textQuery: location ? `${product} shops` : city ? `${product} shops in ${city}, Nigeria` : `${product} shops in Nigeria`,
        regionCode: 'NG', pageSize: 20, ...area,
      }),
    });
    if (!response.ok) {
      console.warn('NEARBY_PLACES_REFUSED', JSON.stringify(await placesRefusal(response)));
      return { externalStatus: 'unavailable', businesses: [] };
    }
    const payload = await response.json();
    const seenNames = new Set(sellers.map(seller => seller.name.trim().toLowerCase()));
    const businesses: Business[] = [];
    const linksById = new Map<string, ReturnType<typeof classifyLink>>();
    for (const place of Array.isArray(payload?.places) ? payload.places : []) {
      if (place?.businessStatus !== 'OPERATIONAL' || typeof place.id !== 'string' ||
          typeof place.displayName?.text !== 'string' || typeof place.formattedAddress !== 'string' ||
          !inNigeria(place.formattedAddress)) continue;
      const name = place.displayName.text.trim();
      const normalized = name.toLowerCase();
      if (!name || seenNames.has(normalized)) continue;
      seenNames.add(normalized);
      const maps = new URL('https://www.google.com/maps/dir/');
      maps.search = new URLSearchParams({ api: '1', destination: name, destination_place_id: place.id }).toString();
      const latitude = finite(place.location?.latitude), longitude = finite(place.location?.longitude);
      const distance = location && latitude != null && longitude != null
        ? Math.round(distanceKm(location, { latitude, longitude }) * 10) / 10 : null;
      if (radiusKm != null && (distance == null || distance > radiusKm)) continue;
      const links = classifyLink(place.websiteUri);
      linksById.set(place.id, links);
      businesses.push({
        name, address: place.formattedAddress, mapUrl: maps.toString(),
        id: place.id, online: Object.keys(links).length > 0,
        phone: phoneOf(place.internationalPhoneNumber),
        rating: finite(place.rating), ratingCount: finite(place.userRatingCount),
        openNow: typeof place.currentOpeningHours?.openNow === 'boolean' ? place.currentOpeningHours.openNow : null,
        distanceKm: distance,
      });
    }
    // Closest first, then cut: cutting first could drop a closer shop that Google listed later.
    if (location) businesses.sort((a, b) => (a.distanceKm ?? Infinity) - (b.distanceKm ?? Infinity));
    const shown = businesses.slice(0, MAX_BUSINESSES);
    // The web address stays on the server: a later product check names the shop by id, so it can't be pointed elsewhere.
    await Promise.all(shown.filter(b => b.online).map(b => rememberShopLinks(b.id, linksById.get(b.id) ?? {})));
    return { externalStatus: 'ready', businesses: shown };
  } catch (error) {
    // A timeout, a network failure or the key not readable from Secrets Manager. The error's name only.
    console.warn('NEARBY_PLACES_FAILED', String((error as Error)?.name ?? 'Error'));
    return { externalStatus: 'unavailable', businesses: [] };
  }
}

export function configuredNearbyPlaces(city: string, product: string, sellers: { name: string }[], options: PlacesOptions = {}) {
  const secretId = process.env.GOOGLE_PLACES_SECRET_ID;
  return nearbyPlaces(city, product, sellers, secretId ? () => placesKey(secretId) : undefined, fetch, options);
}
