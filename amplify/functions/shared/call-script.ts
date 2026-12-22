import { openCode, sealCode } from './handover-code';

/**
 * What Cleer says when it calls a buyer. Africa's Talking places a call with no words: when the phone is answered it
 * asks the rider gateway what to say. A rider is found by their phone; for anyone else the words are kept here first,
 * against the number called, sealed (they carry the rider's number) and for a few minutes only. Read once.
 */
const row = (phone: string) => `call:${phone}`;
const KEEP_MS = 10 * 60_000;

export async function keepCallScript(client: any, phone: string, text: string, key: string, now = Date.now()) {
  const item = { id: row(phone), hash: 'call', sealed: sealCode(key, text), attempts: 0, expiresAt: new Date(now + KEEP_MS).toISOString() };
  const done = await client.models.HandoverCode.update(item).catch(() => null);
  if (!done?.data) await client.models.HandoverCode.create(item);
}

/** The words for a call answered at `phone`, once; null when there are none or they are too old. */
export async function takeCallScript(client: any, phone: string, key: string, now = Date.now()): Promise<string | null> {
  const { data } = await client.models.HandoverCode.get({ id: row(phone) }).catch(() => ({ data: null }));
  if (!data || data.hash !== 'call') return null;
  await client.models.HandoverCode.delete({ id: row(phone) }).catch(() => undefined);
  if (!data.expiresAt || Date.parse(data.expiresAt) < now) return null;
  return openCode(key, data.sealed);
}

/**
 * A call between the two people on a deal (shared/deal-call.ts). Cleer rings the caller first; when they answer, the
 * gateway connects them to the other person. Neither sees the other's number: both see Cleer's. The other person's
 * number is kept here against the caller's, sealed and for a few minutes only, and read once.
 */
const bridgeRow = (phone: string) => `bridge:${phone}`;

export async function keepCallBridge(client: any, callerPhone: string, otherPhone: string, key: string, now = Date.now()) {
  const item = { id: bridgeRow(callerPhone), hash: 'bridge', sealed: sealCode(key, otherPhone), attempts: 0, expiresAt: new Date(now + KEEP_MS).toISOString() };
  const done = await client.models.HandoverCode.update(item).catch(() => null);
  if (!done?.data) await client.models.HandoverCode.create(item);
}

/** True while a deal call to `callerPhone` is waiting to be answered (so a second tap doesn't ring them twice). */
export async function callBridgeWaiting(client: any, callerPhone: string, now = Date.now()): Promise<boolean> {
  const { data } = await client.models.HandoverCode.get({ id: bridgeRow(callerPhone) }).catch(() => ({ data: null }));
  return !!data && data.hash === 'bridge' && !!data.expiresAt && Date.parse(data.expiresAt) >= now;
}

/** The number to connect a deal call answered at `phone` to, once; null when there is none or it is too old. */
export async function takeCallBridge(client: any, phone: string, key: string, now = Date.now()): Promise<string | null> {
  const { data } = await client.models.HandoverCode.get({ id: bridgeRow(phone) }).catch(() => ({ data: null }));
  if (!data || data.hash !== 'bridge') return null;
  await client.models.HandoverCode.delete({ id: bridgeRow(phone) }).catch(() => undefined);
  if (!data.expiresAt || Date.parse(data.expiresAt) < now) return null;
  return openCode(key, data.sealed);
}
