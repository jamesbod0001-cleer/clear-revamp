/** Spec: a rider's code only counts within about 100 m of the delivery address. */
export const DOOR_RADIUS_M = 100;
/** Check-ins at an in-person meetup count within about 50 m of the agreed place. */
export const MEETUP_RADIUS_M = 50;
const MAX_FRESH_MS = 5 * 60_000;
const MAX_ACCURACY_M = 100;

type Point = { lat?: number | null; lng?: number | null };
const valid = <T extends Point>(p: T): p is T & { lat: number; lng: number } =>
  typeof p.lat === 'number' && typeof p.lng === 'number' && Number.isFinite(p.lat) && Number.isFinite(p.lng) && Math.abs(p.lat) <= 90 && Math.abs(p.lng) <= 180;

export function distanceMeters(a: { lat: number; lng: number }, b: { lat: number; lng: number }) {
  const rad = (d: number) => d * Math.PI / 180, R = 6_371_000;
  const dLat = rad(b.lat - a.lat), dLng = rad(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

export type DoorCheck = 'AT_DOOR' | 'TOO_FAR' | 'UNKNOWN';
/**
 * UNKNOWN (no address coordinates, no recent rider location, or a very inaccurate fix) never blocks:
 * basic phones and web pages without GPS must still complete, and the event log records that location was missing.
 * TOO_FAR blocks only when a fresh, reasonably accurate fix places the rider clearly away from the address.
 */
export function checkAtDoor(dropoff: Point | null | undefined, rider: { lat?: number | null; lng?: number | null; at?: string | null; accuracyM?: number | null },
  now = Date.now(), radiusM = DOOR_RADIUS_M): DoorCheck {
  if (!dropoff || !valid(dropoff) || !valid(rider)) return 'UNKNOWN';
  const at = rider.at ? Date.parse(rider.at) : NaN;
  if (!Number.isFinite(at) || now - at > MAX_FRESH_MS || at - now > 60_000) return 'UNKNOWN';
  const accuracy = typeof rider.accuracyM === 'number' && Number.isFinite(rider.accuracyM) && rider.accuracyM >= 0 ? rider.accuracyM : 0;
  if (accuracy > MAX_ACCURACY_M) return 'UNKNOWN';
  return distanceMeters(dropoff, rider) - accuracy <= radiusM ? 'AT_DOOR' : 'TOO_FAR';
}
