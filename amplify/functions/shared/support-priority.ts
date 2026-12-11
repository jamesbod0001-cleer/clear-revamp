import { RULES } from './rules';
import { computeLevel } from './seller-level';

/** Whether this person's level puts their support chats first in the staff queue (a Gold and Platinum perk). */
export const hasPrioritySupport = (user: any): boolean => !!user && RULES.support.priorityLevels.includes(String(computeLevel(user) ?? ''));

type Thread = { userId?: string | null; updatedAt?: string | null; createdAt?: string | null };

/**
 * The staff support queue: priority customers first, then the order staff already know (latest activity first).
 * Each row says the customer's level and whether it is a priority chat, so staff can see why it is at the top.
 */
export function supportQueue<T extends Thread>(threads: T[], users: Map<string, any>): (T & { level: string | null; priority: boolean })[] {
  const at = (t: Thread) => t.updatedAt ?? t.createdAt ?? '';
  return threads
    .map(t => { const u = t.userId ? users.get(t.userId) : null; return { ...t, level: u ? computeLevel(u) : null, priority: hasPrioritySupport(u) }; })
    .sort((a, b) => Number(b.priority) - Number(a.priority) || at(b).localeCompare(at(a)));
}
