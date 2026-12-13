/**
 * Back-4-Notifications: "Your rider is 5 minutes away. Have your delivery code ready. Check the item before you share it."
 * Said once per delivery, when a fresh location after pickup puts the rider within the distance a rider covers in
 * RULES.delivery.riderNearMinutes at RULES.delivery.riderCitySpeedKmh, and not yet at the door.
 */
import { RULES } from './rules';
import { DOOR_RADIUS_M, distanceMeters } from './door-check';

const MOVING = ['PICKED_UP', 'IN_TRANSIT', 'OUT_FOR_DELIVERY'];
const MAX_ACCURACY_M = 500;

export function riderNearRadiusM() {
  return RULES.delivery.riderCitySpeedKmh * 1000 * RULES.delivery.riderNearMinutes / 60;
}

type Point = { lat?: number | null; lng?: number | null };
const ok = (p: Point | null | undefined): p is { lat: number; lng: number } =>
  !!p && typeof p.lat === 'number' && typeof p.lng === 'number' && Number.isFinite(p.lat) && Number.isFinite(p.lng);

/** Minutes away (at least 1) when the rider is close enough to tell the buyer, else null. */
export function riderMinutesAway(status: string | null | undefined, dropoff: Point | null | undefined,
  rider: Point & { accuracyM?: number | null }): number | null {
  const accuracy = rider.accuracyM;
  if (typeof accuracy === 'number' && accuracy > MAX_ACCURACY_M) return null;
  if (!MOVING.includes(String(status)) || !ok(dropoff) || !ok(rider)) return null;
  const m = distanceMeters(dropoff, rider);
  if (m <= DOOR_RADIUS_M || m > riderNearRadiusM()) return null;
  return Math.max(1, Math.ceil(m / (RULES.delivery.riderCitySpeedKmh * 1000 / 60)));
}

export function riderNearNotice(riderName: string | null | undefined, minutes: number) {
  const who = String(riderName ?? '').trim();
  return {
    heading: `${who ? `${who} is` : 'Your rider is'} ${minutes === 1 ? '1 minute' : `${minutes} minutes`} away`,
    text: 'Have your delivery code ready. Check the item before you share it.',
  };
}
