import { fail } from './auth.utils';
import { listAll } from './list-all';

export const NAME_REFRESH = 'Legal name refresh requested';

/**
 * Profile → legal name → "I've updated my NIN · refresh my name". A name from an ID check can't be edited in the app,
 * and the identity provider is not asked again on its own (each check is paid and a fresh one needs the person's
 * consent and a selfie), so the request is a case for staff: they re-check the record with NIMC or NIBSS and, if the
 * name there has changed, correct it with the four-eyes "Change name" action (admin user.changeName). Asking twice
 * while a request is open does not open a second case.
 */
export async function requestNameRefresh(client: any, sub: string, nowIso = new Date().toISOString()) {
  const { data: me } = await client.models.User.get({ id: sub });
  if (!me) fail('NOT_FOUND');
  if (!['NIN', 'BUSINESS'].includes(me.kycTier ?? '') || !me.legalFirstName) fail('NOT_VERIFIED', 'Verify your ID first. Your name comes from that check.');
  const open = await listAll<any>((nextToken) => client.models.ExceptionCase.list({ filter: { userId: { eq: sub } }, nextToken }));
  if (open.some(c => c.userId === sub && c.status !== 'RESOLVED' && String(c.summary ?? '').startsWith(NAME_REFRESH))) return { ok: true, alreadyRequested: true };
  const source = me.idType === 'BVN' ? 'BVN (NIBSS)' : 'NIN (NIMC)';
  const made = await client.models.ExceptionCase.create({
    kind: 'NAME_MISMATCH', severity: 'LOW', status: 'OPEN', userId: sub, createdAt: nowIso,
    summary: `${NAME_REFRESH}: the customer says the name on their ${source} record has changed`,
    suggestedAction: `Re-check the ${source} record. If the name there differs from the one on Cleer, correct it with Change name (a second admin approves).`,
  });
  if (made?.errors?.length) fail('REQUEST_FAILED', 'We couldn’t send your request. Try again.');
  return { ok: true, alreadyRequested: false };
}
