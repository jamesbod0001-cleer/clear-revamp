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
