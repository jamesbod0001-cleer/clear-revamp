import { listAll } from './list-all';

let fellBack = false;

/**
 * Every stage of one deal, all pages, in no particular order (callers sort by `order` as before).
 *
 * Read through the Milestone `agreementId` index (milestonesByAgreement): one query per page, not a scan of the whole
 * table. If the index can't be queried (it is still being built just after the deploy that adds it, or this client
 * doesn't know it yet), it says so once in the log and reads the old way, a filtered scan of every page, so one deploy
 * is safe without sequencing.
 *
 * Both reads are eventually consistent, as the scan always was. A caller that has just written a stage should lay its
 * own copy over the rows read (see payment-settlement and sync-milestone-to-agreement).
 */
export async function milestonesOf<T = any>(client: any, agreementId: string, filter?: Record<string, unknown>): Promise<T[]> {
  try {
    const model = client.models.Milestone;
    if (typeof model.milestonesByAgreement !== 'function') throw new Error('milestonesByAgreement is not on this client');
    return await listAll<T>(nextToken => model.milestonesByAgreement({ agreementId }, { nextToken, ...(filter ? { filter } : {}) }));
  } catch (error) {
    if (!fellBack) {
      fellBack = true;
      console.warn(JSON.stringify({ level: 'WARN', message: 'MILESTONE_INDEX_UNAVAILABLE', reason: String((error as Error)?.message ?? error).slice(0, 300) }));
    }
    return listAll<T>(nextToken => client.models.Milestone.list({ filter: { agreementId: { eq: agreementId }, ...filter }, nextToken }));
  }
}

/** For tests: lets the "said so once" log be checked again. */
export const resetMilestoneFallbackNotice = () => { fellBack = false; };
