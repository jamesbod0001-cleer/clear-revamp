import { createCipheriv, createDecipheriv, createHmac, randomBytes } from 'node:crypto';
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

/**
 * A code as it is kept so the same one can be shown again (AES-256-GCM, key only on the server). It lives only on the
 * HandoverCode row, which no app user can read; the app is given the code itself, and only by the person it is for.
 */
const codeKey = (key: string) => createHmac('sha256', key).update('handover-code-at-rest:v1').digest();
export function sealCode(key: string, code: string): string {
  const iv = randomBytes(12), c = createCipheriv('aes-256-gcm', codeKey(key), iv);
  const body = Buffer.concat([c.update(code, 'utf8'), c.final()]);
  return `enc:v1:${Buffer.concat([iv, c.getAuthTag(), body]).toString('base64url')}`;
}
export function openCode(key: string, sealed: unknown): string | null {
  if (typeof sealed !== 'string' || !sealed.startsWith('enc:v1:') || !key) return null;
  try {
    const b = Buffer.from(sealed.slice(7), 'base64url'), d = createDecipheriv('aes-256-gcm', codeKey(key), b.subarray(0, 12));
    d.setAuthTag(b.subarray(12, 28));
    return Buffer.concat([d.update(b.subarray(28)), d.final()]).toString('utf8');
  } catch { return null; }
}

/**
 * The buyer's current handover code, when it can be shown again: not expired, and kept sealed (codes made before
 * sealing existed were only hashed, so those return null and a new one is made).
 */
export async function currentHandoverCode(client: any, shipment: { id: string; handoverCodeExpiresAt?: string | null }, key: string, now = Date.now()) {
  const result = await client.models.HandoverCode.get({ id: shipment.id });
  if (result.errors?.length) throw new Error('Could not read the delivery code');
  const row = result.data;
  const expiresAt = row?.expiresAt ?? shipment.handoverCodeExpiresAt ?? null;
  if (!row || (expiresAt && Date.parse(expiresAt) <= now)) return null;
  const code = openCode(key, row.sealed);
  return code && handoverCodeMatches(code, row.hash, key) ? { code, expiresAt } : null;
}

export async function setHandoverCode(client: any, shipmentId: string, code: string, key: string, expiresAt = handoverExpiry()) {
  const result = await client.models.HandoverCode.get({ id: shipmentId });
  if (result.errors?.length) throw new Error('Could not check the delivery code');
  const row = result.data;
  if (row?.lockedUntil && Date.parse(row.lockedUntil) > Date.now()) {
    fail('CODE_LOCKED', 'This code is locked for 30 minutes after five wrong tries.');
  }
  const patch = { hash: hashHandoverCode(code, key), sealed: sealCode(key, code), attempts: 0, lockedUntil: null, expiresAt };
  if (row) {
    if (!await writeCode(client, row, patch)) fail('CODE_CHANGED', 'The code changed. Try again.');
  } else {
    const created = await client.models.HandoverCode.create({ id: shipmentId, ...patch });
    if (created.errors?.length || !created.data?.id) throw new Error('Could not store delivery code');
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
    if (result.errors?.length) throw new Error('Could not read delivery code');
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
