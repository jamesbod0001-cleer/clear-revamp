import { GetSecretValueCommand, SecretsManagerClient } from '@aws-sdk/client-secrets-manager';
import { distanceKm } from './nearby-storefronts';

/** A shop outside Cleer. Only what the buyer needs to call, find or invite it. */
export type Business = {
  name: string; address: string; mapUrl: string;
  phone: string | null; rating: number | null; ratingCount: number | null; openNow: boolean | null; distanceKm: number | null;
};
type PlacesResult = { externalStatus: 'ready' | 'unavailable' | 'disabled' | 'unneeded'; businesses: Business[] };
export type PlacesOptions = { location?: { latitude: number; longitude: number } | null; radiusKm?: number | null };
/** The prototype shows shops outside Cleer when fewer than three Cleer sellers have the item. */
export const CLEER_SELLERS_ENOUGH = 3;
const MAX_BUSINESSES = 3;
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
  const radiusM = Math.min(50_000, Math.max(1_000, (options.radiusKm ?? 10) * 1000));
  try {
    const response = await request('https://places.googleapis.com/v1/places:searchText', {
      method: 'POST',
      redirect: 'error',
      signal: AbortSignal.timeout(3500),
      headers: {
        'Content-Type': 'application/json',
        'X-Goog-Api-Key': await key(),
        // Phone and opening hours are Enterprise-SKU fields; rating and location are Pro. See docs/HANDOFF.md.
        'X-Goog-FieldMask': 'places.id,places.displayName.text,places.formattedAddress,places.businessStatus,places.location,places.rating,places.userRatingCount,places.currentOpeningHours.openNow,places.internationalPhoneNumber',
      },
      body: JSON.stringify({
        // A buyer far from any named place sends a location but no city.
        textQuery: city ? `${product} shops in ${city}, Nigeria` : `${product} shops in Nigeria`, regionCode: 'NG', pageSize: 8,
        ...(location ? { locationBias: { circle: { center: location, radius: radiusM } } } : {}),
      }),
    });
    if (!response.ok) return { externalStatus: 'unavailable', businesses: [] };
    const payload = await response.json();
    const seenNames = new Set(sellers.map(seller => seller.name.trim().toLowerCase()));
    const businesses: Business[] = [];
    for (const place of Array.isArray(payload?.places) ? payload.places : []) {
      if (place?.businessStatus !== 'OPERATIONAL' || typeof place.id !== 'string' ||
          typeof place.displayName?.text !== 'string' || typeof place.formattedAddress !== 'string' ||
          !/\bNigeria\s*$/i.test(place.formattedAddress)) continue;
      const name = place.displayName.text.trim();
      const normalized = name.toLowerCase();
      if (!name || seenNames.has(normalized)) continue;
      seenNames.add(normalized);
      const maps = new URL('https://www.google.com/maps/dir/');
      maps.search = new URLSearchParams({ api: '1', destination: name, destination_place_id: place.id }).toString();
      const latitude = finite(place.location?.latitude), longitude = finite(place.location?.longitude);
      const distance = location && latitude != null && longitude != null
        ? Math.round(distanceKm(location, { latitude, longitude }) * 10) / 10 : null;
      businesses.push({
        name, address: place.formattedAddress, mapUrl: maps.toString(),
        phone: phoneOf(place.internationalPhoneNumber),
        rating: finite(place.rating), ratingCount: finite(place.userRatingCount),
        openNow: typeof place.currentOpeningHours?.openNow === 'boolean' ? place.currentOpeningHours.openNow : null,
        distanceKm: distance,
      });
      if (businesses.length >= MAX_BUSINESSES) break;
    }
    if (location) businesses.sort((a, b) => (a.distanceKm ?? Infinity) - (b.distanceKm ?? Infinity));
    return { externalStatus: 'ready', businesses };
  } catch {
    return { externalStatus: 'unavailable', businesses: [] };
  }
}

export function configuredNearbyPlaces(city: string, product: string, sellers: { name: string }[], options: PlacesOptions = {}) {
  const secretId = process.env.GOOGLE_PLACES_SECRET_ID;
  return nearbyPlaces(city, product, sellers, secretId ? () => placesKey(secretId) : undefined, fetch, options);
}
