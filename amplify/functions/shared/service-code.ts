// Svc-6 · the customer's 4-digit service code. It works like the delivery handover code (shared/handover-code.ts):
// made on the server, kept only hashed and sealed in HandoverCode (which no app user can read), shown only to the
// customer, typed by the seller when the work is done, five wrong tries lock it, and every step is logged.
// The right code does what a handover code does for goods: the work counts as done and the customer's short check
// starts (startInspection with codeUsed). It moves no money of its own: release follows the usual rules.
import { randomInt } from 'node:crypto';
import { fail } from './auth.utils';
import { RULES } from './rules';
import { currentHandoverCode, setHandoverCode } from './handover-code';
import { handoverCodeMatches } from './proof-chain';
import { startInspection } from './inspection';
import { createActivityRecord } from './activity.utils';
import { writeAudit } from './admin-audit';

export const serviceCodeRow = (agreementId: string) => `${agreementId}:service`;
export const fourDigitCode = () => String(randomInt(0, 10_000)).padStart(4, '0');

const PHYSICAL = ['physical_goods', 'PHYSICAL_GOODS'];

/** A one-off service the customer has paid for: no parcel, no stages, not a delivery or top-up deal. */
export function takesServiceCode(a: any): boolean {
  return !!a && a.disbursementType === 'ONE_TIME' && a.currency === 'NGN' && !PHYSICAL.includes(a.category) &&
    !a.activeShipmentId && !a.serviceKind && !!a.senderId && !!a.recipientId && a.senderId !== a.recipientId;
}

async function loadDeal(client: any, agreementId: unknown, sub: string) {
  if (typeof agreementId !== 'string' || !agreementId) fail('NOT_FOUND');
  const { data: a, errors } = await client.models.Agreement.get({ id: agreementId });
  if (errors?.length) throw new Error('Could not read the deal');
  if (!a || !(a.participants ?? []).includes(sub)) fail('NOT_FOUND');
  if (!takesServiceCode(a)) fail('NO_SERVICE_CODE', 'This deal does not use a service code.');
  return a;
}

/** Written after each step: a failed write raises the AUDIT_WRITE_FAILED alarm and never undoes the step (admin-audit.ts). */
async function audit(client: any, actorId: string, action: string, agreementId: string, after?: Record<string, unknown>) {
  await writeAudit(client, { actorId, action, targetType: 'Agreement', targetId: agreementId,
    ...(after ? { after: JSON.stringify(after) } : {}), createdAt: new Date().toISOString() });
}

/**
 * The customer's code, made the first time they open it and the same one until it expires or is used. Only the
 * customer gets it, and only while the job is paid and not yet marked done.
 */
export async function showServiceCode(client: any, sub: string, agreementId: unknown, key: string, now = Date.now()) {
  const a = await loadDeal(client, agreementId, sub);
  if (a.senderId !== sub) fail('FORBIDDEN', 'Only the customer sees the service code.');
  if (a.status !== 'IN_PROGRESS') fail('CODE_NOT_AVAILABLE', 'The service code is for a paid job that is not finished yet.');
  const id = serviceCodeRow(a.id);
  const current = await currentHandoverCode(client, { id }, key, now);
  if (current) return { code: current.code, expiresAt: current.expiresAt };
  const code = fourDigitCode(), expiresAt = new Date(now + RULES.orders.serviceCodeValidMs).toISOString();
  await setHandoverCode(client, id, code, key, expiresAt);
  await audit(client, sub, 'serviceCode.issued', a.id, { expiresAt });
  return { code, expiresAt };
}

const sameField = (field: string, value: unknown) => value == null
  ? { or: [{ [field]: { attributeExists: false } }, { [field]: { attributeType: '_null' } }] }
  : { [field]: { eq: value } };

/** Changes the code's row only if nobody else changed it first, so parallel guesses can't slip past the count. */
async function writeRow(client: any, row: any, patch: Record<string, unknown>) {
  const result = await client.graphql({
    query: 'mutation ChangeServiceCode($input: UpdateHandoverCodeInput!, $condition: ModelHandoverCodeConditionInput) { updateHandoverCode(input: $input, condition: $condition) { id } }',
    variables: { input: { id: row.id, ...patch }, condition: { and: [{ hash: { eq: row.hash } }, sameField('attempts', row.attempts), sameField('lockedUntil', row.lockedUntil), sameField('expiresAt', row.expiresAt)] } },
  });
  return !result.errors?.length && !!result.data?.updateHandoverCode?.id;
}

type Check = 'OK' | 'WRONG' | 'LOCKED' | 'EXPIRED' | 'NONE';

async function checkCode(client: any, a: any, sub: string, input: string, key: string, now: number): Promise<{ result: Check; left?: number; row?: any }> {
  const max = RULES.orders.serviceCodeAttempts;
  for (let retry = 0; retry < max + 2; retry++) {
    const { data: row, errors } = await client.models.HandoverCode.get({ id: serviceCodeRow(a.id) });
    if (errors?.length) throw new Error('Could not read the service code');
    if (!row) return { result: 'NONE' };
    if (row.expiresAt && Date.parse(row.expiresAt) <= now) return { result: 'EXPIRED' };
    const attempts = row.attempts ?? 0;
    if (attempts >= max) {
      if (!row.lockedUntil || Date.parse(row.lockedUntil) > now) return { result: 'LOCKED' };
      await writeRow(client, row, { attempts: 0, lockedUntil: null });
      continue;
    }
    if (handoverCodeMatches(input, row.hash, key)) return { result: 'OK', row };
    const locking = attempts + 1 === max;
    const lockedUntil = locking ? new Date(now + RULES.orders.serviceCodeLockMs).toISOString() : null;
    if (await writeRow(client, row, { attempts: attempts + 1, ...(lockedUntil ? { lockedUntil } : {}) })) {
      await audit(client, sub, 'serviceCode.wrong', a.id, { attempt: attempts + 1 });
      if (lockedUntil) await reportLock(client, a, lockedUntil);
      return { result: 'WRONG', left: max - attempts - 1 };
    }
  }
  return { result: 'LOCKED' };
}

async function reportLock(client: any, a: any, until: string) {
  const id = `SERVICE-CODE-LOCK-${a.id}-${Date.parse(until)}`;
  const created = await client.models.ExceptionCase.create({
    id, kind: 'OTHER', severity: 'HIGH', status: 'OPEN', agreementId: a.id,
    summary: 'Five incorrect tries at the customer’s 4-digit service code',
    suggestedAction: 'The seller may be guessing the customer’s code. Check with the customer that the job was done. The code is locked for 30 minutes.',
    createdAt: new Date().toISOString(),
  });
  if (created.errors?.length || !created.data) {
    const existing = await client.models.ExceptionCase.get({ id });
    if (existing.errors?.length || !existing.data) throw new Error('Service code lock alert could not be saved');
  }
}

/**
 * The seller types the code the customer gave them. The right code marks the job done and starts the customer's
 * short check, exactly as a handover code does for a delivery; the code can't be used again.
 */
export async function enterServiceCode(client: any, sub: string, p: { agreementId?: unknown; code?: unknown }, key: string, now = Date.now()) {
  const a = await loadDeal(client, p.agreementId, sub);
  if (a.recipientId !== sub) fail('FORBIDDEN', 'Only the seller enters the service code.');
  if (['READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'RELEASED'].includes(a.status)) fail('ALREADY_DONE', 'This job is already marked as done.');
  if (a.status !== 'IN_PROGRESS') fail('CODE_NOT_AVAILABLE', 'The service code works on a paid job that is not finished yet.');
  if (a.bookingStartsAt && Date.parse(a.bookingStartsAt) > now) fail('BOOKING_NOT_STARTED', 'Enter the code after the appointment starts.');
  const input = String(p.code ?? '').trim();
  if (!/^\d{4}$/.test(input)) fail('INVALID_CODE', 'Enter the 4 numbers the customer shows you.');
  const check = await checkCode(client, a, sub, input, key, now);
  if (check.result === 'NONE') fail('NO_CODE', 'Ask the customer to open this booking in Cleer to see their code.');
  if (check.result === 'EXPIRED') fail('CODE_EXPIRED', 'This code expired. Ask the customer to open it again in Cleer for a new one.');
  if (check.result === 'LOCKED') fail('CODE_LOCKED', 'Too many wrong codes. Try again in 30 minutes.');
  if (check.result === 'WRONG') fail('WRONG_CODE', check.left ? `That code is not correct. ${check.left} ${check.left === 1 ? 'try' : 'tries'} left.` : 'That code is not correct.');
  // Used once: the row is closed before the job moves, so the same code can't be entered twice.
  if (!await writeRow(client, check.row, { expiresAt: new Date(now).toISOString() })) fail('CHANGED', 'The code changed. Try again.');
  const started = await startInspection(client, a, sub, { deliveryMethod: 'SERVICE', codeUsed: true, service: true });
  if (!started.releaseEligibleAt) fail('CHANGED', 'This job just changed. Open it again.');
  await audit(client, sub, 'serviceCode.confirmed', a.id, { releaseEligibleAt: started.releaseEligibleAt });
  await createActivityRecord(client, a.recipientId, 'PAYMENT', 'Service code accepted',
    'The customer’s code was right, so the job is marked done. Your money is released when their check time ends, unless they report a problem.', a.id);
  return { ok: true, releaseEligibleAt: started.releaseEligibleAt };
}
