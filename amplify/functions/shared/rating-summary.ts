/**
 * A person's star rating as others see it (like a rider's rating on Uber).
 *
 * - Only ratings already revealed count: the person has rated that deal back, or the seven-day rating window is over.
 *   So nobody can watch their score move to guess who rated them low and retaliate.
 * - One rating per rater: the most recent from each person, so a friend who trades with you many times cannot pump
 *   your average.
 * - Shown (and used in the Trust Score) only from MIN_RATINGS on, so one early rating does not define anyone.
 */
import { listAll } from './list-all';
import { findDealRating } from './completed-deal-followup';

const DAY = 86_400_000;
export const RATING_RULES = { minRatings: 3, window: 7 * DAY, recentLimit: 200 };

export type RatingSummary = { avg: number | null; count: number };

export async function ratingSummary(client: any, userId: string, now = Date.now()): Promise<RatingSummary> {
  const rows = (await listAll<any>(nextToken => client.models.Rating.ratingsByRatee({ rateeId: userId }, { sortDirection: 'DESC', nextToken })))
    .sort((a, b) => String(b.createdAt ?? '').localeCompare(String(a.createdAt ?? '')))
    .slice(0, RATING_RULES.recentLimit);
  const latestByRater = new Map<string, any>();
  for (const r of rows) {
    if (!r?.raterId || r.raterId === userId || !(r.stars >= 1 && r.stars <= 5)) continue;
    if (latestByRater.has(r.raterId)) continue;
    const old = now - Date.parse(r.createdAt ?? '') >= RATING_RULES.window;
    if (!old && !await findDealRating(client, r.agreementId, userId)) continue;
    latestByRater.set(r.raterId, r);
  }
  const stars = [...latestByRater.values()].map(r => r.stars as number);
  if (!stars.length) return { avg: null, count: 0 };
  return { avg: Math.round((stars.reduce((s, n) => s + n, 0) / stars.length) * 10) / 10, count: stars.length };
}

/** What others are shown: nothing until there are enough ratings. */
export function shownRating(u: { ratingAvg?: number | null; ratingCount?: number | null } | null | undefined) {
  const count = u?.ratingCount ?? 0;
  return count >= RATING_RULES.minRatings && u?.ratingAvg != null ? { rating: u.ratingAvg, ratings: count } : { rating: null, ratings: count };
}

/** Trust Score points from ratings: +5 at a 5.0 average, 0 at 4.0, down to -15 at 1.0. None below the minimum count. */
export function ratingTrustPoints(u: { ratingAvg?: number | null; ratingCount?: number | null }) {
  if ((u.ratingCount ?? 0) < RATING_RULES.minRatings || u.ratingAvg == null) return 0;
  return Math.max(-15, Math.min(5, Math.round((u.ratingAvg - 4) * 5)));
}
