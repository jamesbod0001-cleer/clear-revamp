import { fail } from './auth.utils';

/**
 * Scam-Fake-Staff and Scam-Off-Platform: the person on the other side of a deal chat is reported to Cleer. It puts a
 * case in front of staff with the deal and the reason; it moves no money and changes nothing on the deal. One case
 * per deal, person reporting and reason: reporting twice does not add a second.
 */
export const REPORT_REASONS = ['FAKE_STAFF', 'PAY_DIRECT', 'ACCOUNT_NUMBER'] as const;
export type ReportReason = typeof REPORT_REASONS[number];

const SUMMARY: Record<ReportReason, string> = {
  FAKE_STAFF: 'Reported in a deal chat: said they were Cleer staff',
  PAY_DIRECT: 'Reported in a deal chat: asked to be paid outside Cleer',
  ACCOUNT_NUMBER: 'Reported in a deal chat: shared bank details to be paid outside Cleer',
};

export async function reportChatPerson(client: any, sub: string, p: { agreementId?: unknown; reason?: unknown }) {
  const reason = p.reason as ReportReason;
  if (typeof p.agreementId !== 'string' || !REPORT_REASONS.includes(reason)) fail('INVALID_REPORT');
  const { data: a, errors } = await client.models.Agreement.get({ id: p.agreementId });
  if (errors?.length) fail('LOOKUP_FAILED');
  const people: string[] = a?.participants ?? [];
  if (!a || !people.includes(sub)) fail('NOT_FOUND');
  const reported = [a.senderId, a.recipientId].find((id: string | null) => id && id !== sub);
  if (!reported) fail('NOT_FOUND');
  const id = `REPORT-${a.id}-${sub}-${reason}`;
  const seen = await client.models.ExceptionCase.get({ id });
  if (seen.errors?.length) fail('LOOKUP_FAILED');
  if (!seen.data) {
    const made = await client.models.ExceptionCase.create({ id, kind: 'USER_REPORT', severity: 'HIGH', status: 'OPEN', agreementId: a.id, userId: reported,
      summary: SUMMARY[reason], suggestedAction: 'Read the deal chat. Warn or restrict the reported person; tell the person who reported what happened.', createdAt: new Date().toISOString() });
    if (made.errors?.length && !(await client.models.ExceptionCase.get({ id })).data) fail('REPORT_FAILED', 'We couldn’t send your report. Try again.');
  }
  return { ok: true, reported: true };
}
