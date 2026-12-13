import { randomUUID } from 'node:crypto';
import { RULES } from './rules';
import { isNigerianWorkingDay } from './ng-holidays';

/**
 * A complaint about Cleer itself (Profile → Make a complaint), not a problem with a deal, which is reported from the
 * deal so its money stays held. Each complaint becomes a staff case the team answers, with a number the person keeps.
 */
export const COMPLAINT_TOPICS = ['DISPUTE_DECISION', 'FEE_OR_REFUND', 'STAFF', 'ACCOUNT', 'OTHER'] as const;
export type ComplaintTopic = typeof COMPLAINT_TOPICS[number];

const topicText: Record<ComplaintTopic, string> = {
  DISPUTE_DECISION: 'a decision on a dispute',
  FEE_OR_REFUND: 'a fee or refund',
  STAFF: 'a staff member',
  ACCOUNT: 'their account',
  OTHER: 'something else',
};

export type ComplaintInput = { topic: ComplaintTopic; text: string; dealCode: string | null };

/** Checks what the app sent. Throws a code the app shows as a plain message. */
export function readComplaint(p: any): ComplaintInput {
  const topic = String(p?.topic ?? '') as ComplaintTopic;
  if (!COMPLAINT_TOPICS.includes(topic)) throw new Error('INVALID_TOPIC');
  const text = typeof p?.text === 'string' ? p.text.trim() : '';
  if (text.length < 10 || text.length > 4000) throw new Error('INVALID_TEXT');
  const code = typeof p?.dealCode === 'string' ? p.dealCode.trim().replace(/^#/, '').toUpperCase() : '';
  if (code && !/^(?:[A-Z0-9]{4,10}|[A-Z0-9]{4}(?:-[A-Z0-9]{4}){2})$/.test(code)) throw new Error('INVALID_DEAL_CODE');
  return { topic, text, dealCode: code || null };
}

/** Lagos working days after `from`: Monday to Friday, less Nigerian public holidays (ng-holidays.ts). */
export function addWorkingDays(from: Date, days: number): Date {
  const lagos = 3_600_000; // UTC+1, no daylight saving
  const d = new Date(from.getTime() + lagos);
  let left = days;
  while (left > 0) {
    d.setUTCDate(d.getUTCDate() + 1);
    if (isNigerianWorkingDay(d.toISOString().slice(0, 10))) left--;
  }
  return new Date(d.getTime() - lagos);
}

/** When a person must have replied, and when the complaint must be resolved. */
export function complaintDeadlines(now: Date) {
  return {
    replyBy: addWorkingDays(now, RULES.complaints.replyWorkingDays),
    resolveBy: new Date(now.getTime() + RULES.complaints.resolveDays * 24 * 3_600_000),
  };
}

const lagosDay = (d: Date) => d.toLocaleString('en-GB', { timeZone: 'Africa/Lagos', weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });

/** "CMP-7F3K2Q": short enough to read out on a call, from the case id. */
export const complaintReference = (id: string) => `CMP-${id.replace(/[^a-z0-9]/gi, '').slice(0, 6).toUpperCase()}`;

/**
 * Files the complaint: one staff case (kind OTHER, so no schema change), tied to the deal only when the person is on
 * it. Returns the number to show. Staff see who it is about in the case text; a complaint about a staff member is
 * marked HIGH so a different person picks it up.
 */
export async function fileComplaint(client: any, sub: string, input: ComplaintInput, now = new Date()) {
  let agreementId: string | null = null;
  if (input.dealCode) {
    const { data } = await client.models.Agreement.listAgreementByShortCode({ shortCode: input.dealCode });
    const deal = (data ?? []).find((a: any) => [a.senderId, a.recipientId].includes(sub));
    agreementId = deal?.id ?? null;
  }
  const id = `COMPLAINT-${randomUUID()}`;
  const due = complaintDeadlines(now);
  const reference = complaintReference(id.slice('COMPLAINT-'.length));
  const { errors } = await client.models.ExceptionCase.create({
    id, kind: 'OTHER', severity: input.topic === 'STAFF' ? 'HIGH' : 'MEDIUM', status: 'OPEN', userId: sub, agreementId,
    summary: `Complaint ${reference} about ${topicText[input.topic]}${input.dealCode ? ` (deal #${input.dealCode}${agreementId ? '' : ', not one of theirs'})` : ''}: ${input.text}`,
    suggestedAction: `${input.topic === 'STAFF' || input.topic === 'DISPUTE_DECISION'
      ? 'Have someone other than the staff member who made the first decision reply to this person.'
      : 'Reply to this person in their support chat with the complaint number.'} Reply by ${lagosDay(due.replyBy)} (${RULES.complaints.replyWorkingDays} working day). Resolve by ${lagosDay(due.resolveBy)} (${RULES.complaints.resolveDays} days); if it can't be, tell them they can take it to the FCCPC.`,
    createdAt: now.toISOString(),
  });
  if (errors?.length) throw new Error('COMPLAINT_NOT_SAVED');
  return { reference, agreementId, ...due };
}

/**
 * What the person is told, straight away by text and email as well as in the app (the dispatcher sends a `complaint-`
 * notice on every channel the person has verified, whatever their notification choices).
 */
export function complaintNotice(reference: string) {
  const days = RULES.complaints.replyWorkingDays;
  return {
    id: `complaint-${reference}`,
    heading: `Complaint ${reference} received`,
    text: `Keep this number. A person at Cleer replies in your support chat within ${days === 1 ? '1 working day' : `${days} working days`}, and we aim to resolve it within ${RULES.complaints.resolveDays} days. If we can't, or you don't agree, we'll tell you how to take it to the FCCPC.`,
  };
}
