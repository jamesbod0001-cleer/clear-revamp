import { GetSecretValueCommand, SecretsManagerClient } from '@aws-sdk/client-secrets-manager';

/** A place the buyer can pick as a meetup venue: what they see, and where it is. */
export type Place = { name: string; address: string; lat: number; lng: number };
export type PlaceSearchResult = { status: 'ready' | 'disabled' | 'unavailable'; places: Place[] };

const MAX_PLACES = 6;
// Nigeria's bounding box, with a little room: a result outside it is never a sensible meetup venue.
const inNigeriaBox = (lat: number, lng: number) => lat >= 3.5 && lat <= 14.5 && lng >= 2.5 && lng <= 15;
let credential: { id: string; value: string; expires: number } | undefined;

async function stadiaKey(id: string) {
  if (credential?.id === id && credential.expires > Date.now()) return credential.value;
  const response = await new SecretsManagerClient({ maxAttempts: 1 })
    .send(new GetSecretValueCommand({ SecretId: id }), { abortSignal: AbortSignal.timeout(2000) });
  const value = response.SecretString?.trim();
  if (!value) throw new Error('Map search credentials are unavailable');
  credential = { id, value, expires: Date.now() + 60_000 };
  return value;
}

/** The query as typed, trimmed and cut to a sensible length; null when too short to search. */
export function cleanQuery(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const q = raw.replace(/\s+/g, ' ').trim().slice(0, 80);
  return q.length >= 3 ? q : null;
}

/**
 * Searches Stadia Maps (server side only: the key never reaches a browser) for places in Nigeria, nearest the
 * buyer first when their rough position is known. Any failure returns no places; the buyer can still type the
 * name or drop a pin.
 */
export async function searchPlaces(q: string, key: (() => Promise<string>) | undefined,
  near: { lat: number; lng: number } | null = null, request: typeof fetch = fetch): Promise<PlaceSearchResult> {
  if (!key) return { status: 'disabled', places: [] };
  try {
    const url = new URL('https://api.stadiamaps.com/geocoding/v1/autocomplete');
    const params: Record<string, string> = { text: q, 'boundary.country': 'NG', size: String(MAX_PLACES), lang: 'en' };
    if (near && inNigeriaBox(near.lat, near.lng)) Object.assign(params, { 'focus.point.lat': String(near.lat), 'focus.point.lon': String(near.lng) });
    url.search = new URLSearchParams({ ...params, api_key: await key() }).toString();
    const response = await request(url.toString(), { redirect: 'error', signal: AbortSignal.timeout(3500) });
    if (!response.ok) return { status: 'unavailable', places: [] };
    const payload: any = await response.json();
    const places: Place[] = [];
    const seen = new Set<string>();
    for (const f of Array.isArray(payload?.features) ? payload.features : []) {
      const [lng, lat] = Array.isArray(f?.geometry?.coordinates) ? f.geometry.coordinates : [];
      const name = typeof f?.properties?.name === 'string' ? f.properties.name.trim() : '';
      const label = typeof f?.properties?.label === 'string' ? f.properties.label.trim() : name;
      if (!name || typeof lat !== 'number' || typeof lng !== 'number' || !Number.isFinite(lat) || !Number.isFinite(lng) || !inNigeriaBox(lat, lng)) continue;
      const key = label.toLowerCase();
      if (seen.has(key)) continue;
      seen.add(key);
      places.push({ name: name.slice(0, 120), address: label.slice(0, 200), lat: Math.round(lat * 1e6) / 1e6, lng: Math.round(lng * 1e6) / 1e6 });
      if (places.length >= MAX_PLACES) break;
    }
    return { status: 'ready', places };
  } catch {
    return { status: 'unavailable', places: [] };
  }
}

export function configuredPlaceSearch(q: string, near: { lat: number; lng: number } | null = null) {
  const secretId = process.env.STADIA_SECRET_ID;
  return searchPlaces(q, secretId ? () => stadiaKey(secretId) : undefined, near);
}

/** A meetup venue position the app sent: kept only when it is a real point in Nigeria. */
export function venuePoint(lat: unknown, lng: unknown): { lat: number; lng: number } | null {
  const la = Number(lat), ln = Number(lng);
  return typeof lat === 'number' && typeof lng === 'number' && Number.isFinite(la) && Number.isFinite(ln) && inNigeriaBox(la, ln) ? { lat: la, lng: ln } : null;
}
