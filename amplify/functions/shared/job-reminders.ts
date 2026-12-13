// Svc-7: a job in stages with a ready date (a tailor's dress, aso-ebi). "We remind you 3 days before, and tell the
// customer if you're late." The seller is reminded once, jobReminderDaysBefore days before the ready date; once the
// ready date has passed (Lagos) with the last stage not yet asked for, both are told once. Deterministic Activity ids
// make every message once-only, however often the sweep runs.
import { createHash } from 'node:crypto';
import { RULES } from './rules';
import { listAll } from './list-all';

const O = RULES.orders;
const OPEN = ['FUNDED', 'IN_PROGRESS'];
const DONE = new Set(['READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED', 'DISPUTED']);
const LAGOS_OFFSET_MS = 3_600_000;
/** The Lagos calendar day of an instant. */
export const lagosDay = (ms: number) => new Date(ms + LAGOS_OFFSET_MS).toISOString().slice(0, 10);
const addDays = (day: string, n: number) => new Date(Date.parse(`${day}T00:00:00Z`) + n * 86_400_000).toISOString().slice(0, 10);
const prettyDay = (day: string) => new Date(`${day}T12:00:00Z`).toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric', month: 'short', timeZone: 'UTC' });

function readyDateOf(a: any): string | null {
  let t: any = a?.orderTerms;
  try { if (typeof t === 'string') t = JSON.parse(t); } catch { return null; }
  return t?.kind === 'STAGED' && /^\d{4}-\d{2}-\d{2}$/.test(String(t.readyDate ?? '')) ? t.readyDate : null;
}
const idFor = (kind: string, a: any, day: string) => `job-${kind}-` + createHash('sha256').update(JSON.stringify([a.id, day, kind])).digest('hex').slice(0, 40);

/** What is due for one deal today: nothing, the seller's reminder, or the late notice. */
export function jobReminderDue(a: any, today: string): 'REMIND' | 'LATE' | null {
  const ready = readyDateOf(a);
  if (!ready || !OPEN.includes(a.status)) return null;
  if (today > ready) return 'LATE';
  if (today >= addDays(ready, -O.jobReminderDaysBefore)) return 'REMIND';
  return null;
}

async function once(client: any, id: string, row: Record<string, unknown>) {
  const { data } = await client.models.Activity.get({ id });
  if (data) return false;
  await client.models.Activity.create({ id, type: 'AGREEMENT', isRead: false, ...row });
  return true;
}

export async function sweepJobReminders(client: any, now = Date.now()) {
  const today = lagosDay(now), at = new Date(now).toISOString();
  const failures: unknown[] = [];
  for (const status of OPEN) {
    const rows = await listAll<any>(nextToken => client.models.Agreement.agreementsByStatus({ status }, { nextToken }));
    for (const a of rows) {
      try {
        const due = jobReminderDue(a, today);
        if (!due || !a.recipientId || !a.senderId) continue;
        const ready = readyDateOf(a)!;
        const item = String(a.description ?? 'The job').split('\n')[0].slice(0, 60);
        if (due === 'REMIND') {
          await once(client, idFor('remind', a, ready), { userId: a.recipientId, entityId: a.id, createdAt: at,
            heading: `${item} is due ${prettyDay(ready)}`,
            supportingText: `Deal ${a.shortCode} should be ready by ${prettyDay(ready)}. If it will be late, tell the customer in the chat now.` });
          continue;
        }
        // Late: the last stage hasn't been asked for (or paid) yet.
        const stages = await listAll<any>(nextToken => client.models.Milestone.list({ filter: { agreementId: { eq: a.id } }, nextToken }));
        const last = stages.sort((x, y) => Number(x.order ?? 0) - Number(y.order ?? 0)).at(-1);
        if (!last || DONE.has(last.status)) continue;
        await once(client, idFor('late-buyer', a, ready), { userId: a.senderId, entityId: a.id, createdAt: at,
          heading: `${item} is late`,
          supportingText: `It was due ${prettyDay(ready)}. Your money for the rest of the job stays held by Cleer until you confirm. Message the seller in Cleer, or report a problem if you need help.` });
        await once(client, idFor('late-seller', a, ready), { userId: a.recipientId, entityId: a.id, createdAt: at,
          heading: `${item} is past its ready date`,
          supportingText: `It was due ${prettyDay(ready)}, and we’ve told the customer. Message them with a new date in the chat.` });
      } catch (e) { failures.push(e); }
    }
  }
  if (failures.length) throw new AggregateError(failures, `${failures.length} jobs could not be checked`);
}
