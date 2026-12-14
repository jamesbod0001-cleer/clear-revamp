import { NG_PLACES } from './ng-places';
import { approximateNearbyLocation, clean, geoCellOf } from './nearby-storefronts';

export type KnownPlace = { name: string; state: string; latitude: number; longitude: number };

let known: { key: string; place: KnownPlace }[] | undefined;
// Built on first use (this file and nearby-storefronts.ts use each other).
const places = () => known ??= NG_PLACES
  .map(([name, state, latitude, longitude]) => ({ key: clean(name), place: { name, state, latitude, longitude } }))
  // Longer names first, so "Lagos Island" is found before "Lagos" and "Benin City" before a shorter name inside it.
  .sort((a, b) => b.key.length - a.key.length);

/**
 * Every way a typed place can be looked up: the whole text and each part between commas, cleaned.
 * "Lekki Phase 1, Lagos" gives "lekki phase 1 lagos", "lekki phase 1" and "lagos".
 */
export function placeKeys(raw: string): string[] {
  const parts = raw.split(',').map(part => clean(part)).filter(Boolean);
  return [...new Set([clean(raw), ...parts].filter(Boolean))];
}

/**
 * The known place a typed city or area names ("Lekki Phase 1, Lagos" is Lekki; "ikeja" is Ikeja). The part before the
 * first comma is tried first, because sellers write the area and then the state. Null when nothing known is named.
 */
export function placeIn(raw: unknown): KnownPlace | null {
  if (typeof raw !== 'string') return null;
  const named = (text: string) => places().find(({ key }) => (` ${text} `).includes(` ${key} `))?.place ?? null;
  for (const part of raw.split(',').map(part => clean(part)).filter(Boolean)) {
    const place = named(part);
    if (place) return place;
  }
  return null;
}

/** The fields that put a shop on the map: its own shared point when given, otherwise the centre of the area it named. */
export function shopArea(input: { city?: unknown; latitude?: unknown; longitude?: unknown }) {
  const city = (typeof input.city === 'string' ? input.city.trim().slice(0, 60) : '') || null;
  const place = placeIn(city);
  const point = approximateNearbyLocation(input.latitude, input.longitude)
    ?? (place ? approximateNearbyLocation(place.latitude, place.longitude) : null);
  return {
    city,
    nearbyLatitude: point?.latitude ?? null,
    nearbyLongitude: point?.longitude ?? null,
    geoCell: point ? geoCellOf(point.latitude, point.longitude) : null,
  };
}

/**
 * What a change of city does to the shop's map point. A point the seller shared from their phone is kept; a point
 * that came from the old city's centre (or no point at all) follows the new city. Empty when nothing should change.
 */
export function areaAfterCityChange(store: { city?: string | null; nearbyLatitude?: number | null; nearbyLongitude?: number | null }, city: string | null) {
  const before = shopArea({ city: store.city });
  const own = store.nearbyLatitude != null && store.nearbyLongitude != null
    && (store.nearbyLatitude !== before.nearbyLatitude || store.nearbyLongitude !== before.nearbyLongitude);
  if (own) return {};
  const { nearbyLatitude, nearbyLongitude, geoCell } = shopArea({ city });
  // The map cell is an index key, and the table refuses an empty text for one: no point is stored as no cell.
  return nearbyLatitude == null ? (store.nearbyLatitude == null ? {} : { nearbyLatitude: null, nearbyLongitude: null, geoCell: null }) : { nearbyLatitude, nearbyLongitude, geoCell };
}
