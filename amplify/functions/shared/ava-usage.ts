import { RULES } from './rules';
import { createHash } from 'node:crypto';
import { fail } from './auth.utils';

/** Unique slot IDs enforce an account-wide daily budget even across concurrent requests/threads. */
export async function claimAvaRequest(client: any, actor: string, now = new Date(), limit: number = RULES.support.maxMessagesPerDay) {
  if (!actor) fail('UNAUTHENTICATED');
  const userDay = createHash('sha256').update(`${actor}:${now.toISOString().slice(0, 10)}`).digest('hex');
  const result = await client.models.AvaRequest.avaRequestsByUserDay({ userDay }, { limit: 100 });
  if (result.errors?.length || !Array.isArray(result.data)) fail('AI_UNAVAILABLE', 'Ava is temporarily unavailable. Please try again.');
  const occupied = new Set(result.data.map((r: any) => r.id));
  for (let slot = 0; slot < limit; slot++) {
    const id = `${userDay}:${slot}`;
    if (occupied.has(id)) continue;
    const created = await client.models.AvaRequest.create({ id, userDay, createdAt: now.toISOString(), expiresAt: Math.floor(now.getTime() / 1000) + 172800 });
    if (created.data && !created.errors?.length) return;
    // A concurrent caller may have claimed the same slot. Other failures fail closed.
    const collision = await client.models.AvaRequest.get({ id });
    if (!collision.data || collision.errors?.length) fail('AI_UNAVAILABLE', 'Ava is temporarily unavailable. Please try again.');
  }
  fail('AI_LIMIT', 'You have reached today’s Ava limit. Try again tomorrow or contact support.');
}
