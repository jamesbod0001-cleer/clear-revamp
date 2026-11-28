import { fail } from './auth.utils';
import { hashHandoverCode, handoverCodeMatches } from './proof-chain';

export const MAX_CODE_ATTEMPTS = 5;
const CODE_LOCK_MS = 30 * 60_000;
export const handoverExpiry = (now = Date.now()) => new Date(now + 72 * 3_600_000).toISOString();

const sameField = (field: string, value: unknown) => value == null
  ? { or: [{ [field]: { attributeExists: false } }, { [field]: { attributeType: '_null' } }] }
  : { [field]: { eq: value } };

async function writeCode(client: any, row: any, patch: any) {
  const result = await client.graphql({
    query: 'mutation ChangeHandoverCode($input: UpdateHandoverCodeInput!, $condition: ModelHandoverCodeConditionInput) { updateHandoverCode(input: $input, condition: $condition) { id } }',
    variables: {
      input: { id: row.id, ...patch },
      condition: { and: [{ hash: { eq: row.hash } }, sameField('attempts', row.attempts), sameField('lockedUntil', row.lockedUntil)] },
    },
  });
  return !result.errors?.length && !!result.data?.updateHandoverCode?.id;
}

export async function setHandoverCode(client: any, shipmentId: string, code: string, key: string, expiresAt = handoverExpiry()) {
  const result = await client.models.HandoverCode.get({ id: shipmentId });
  if (result.errors?.length) throw new Error('Could not check the handover code');
  const row = result.data;
  if (row?.lockedUntil && Date.parse(row.lockedUntil) > Date.now()) {
    fail('CODE_LOCKED', 'This code is locked for 30 minutes after five wrong tries.');
  }
  const patch = { hash: hashHandoverCode(code, key), attempts: 0, lockedUntil: null, expiresAt };
  if (row) {
    if (!await writeCode(client, row, patch)) fail('CODE_CHANGED', 'The code changed. Try again.');
  } else {
    const created = await client.models.HandoverCode.create({ id: shipmentId, ...patch });
    if (created.errors?.length || !created.data?.id) throw new Error('Could not store handover code');
  }
}

export type CodeCheck = 'OK' | 'WRONG' | 'LOCKED' | 'EXPIRED';

async function reportLock(client: any, shipment: { id: string; agreementId?: string | null }, until: string) {
  if (!shipment.agreementId) return;
  const id = `HANDOVER-LOCK-${shipment.id}-${Date.parse(until)}`;
  const created = await client.models.ExceptionCase.create({
    id, kind: 'OTHER', severity: 'HIGH', status: 'OPEN', agreementId: shipment.agreementId,
    summary: 'Five incorrect handover-code attempts',
    suggestedAction: 'Check the delivery proof and contact the buyer if needed. The code is locked for 30 minutes.',
    createdAt: new Date().toISOString(),
  });
  if (created.errors?.length || !created.data) {
    const existing = await client.models.ExceptionCase.get({ id });
    if (existing.errors?.length || !existing.data) throw new Error('Handover lock alert could not be saved');
  }
}

/** A conditional count prevents parallel guesses or a code rotation from bypassing the lock. */
export async function checkHandoverCode(client: any, shipment: {
  id: string; agreementId?: string | null; handoverCodeHash?: string | null; handoverCodeExpiresAt?: string | null;
}, input: string, key: string, now = Date.now()): Promise<CodeCheck> {
  for (let retry = 0; retry < MAX_CODE_ATTEMPTS + 2; retry++) {
    const result = await client.models.HandoverCode.get({ id: shipment.id });
    if (result.errors?.length) throw new Error('Could not read handover code');
    const row = result.data;
    const expiry = row?.expiresAt ?? shipment.handoverCodeExpiresAt;
    if (expiry && Date.parse(expiry) <= now) return 'EXPIRED';
    if (!row) {
      if (!shipment.handoverCodeHash) return 'LOCKED';
      await client.models.HandoverCode.create({ id: shipment.id, hash: shipment.handoverCodeHash, attempts: 0 });
      continue;
    }
    const attempts = row.attempts ?? 0;
    if (attempts >= MAX_CODE_ATTEMPTS) {
      if (!row.lockedUntil || Date.parse(row.lockedUntil) > now) {
        if (row.lockedUntil) await reportLock(client, shipment, row.lockedUntil);
        return 'LOCKED';
      }
      if (await writeCode(client, row, { attempts: 0, lockedUntil: null })) continue;
      continue;
    }
    if (handoverCodeMatches(input, row.hash, key)) return 'OK';
    const lockedUntil = attempts + 1 === MAX_CODE_ATTEMPTS ? new Date(now + CODE_LOCK_MS).toISOString() : null;
    if (await writeCode(client, row, { attempts: attempts + 1, ...(lockedUntil ? { lockedUntil } : {}) })) {
      if (lockedUntil) await reportLock(client, shipment, lockedUntil);
      return 'WRONG';
    }
  }
  return 'LOCKED';
}
