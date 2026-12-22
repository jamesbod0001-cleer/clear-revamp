/**
 * Emergency switches for WhatsApp selling (admin console › WhatsApp sales › Emergency switches). Each one works alone
 * and is its own OpsSwitch row: no row means ON. Turning one off never stops order tracking and never deletes or
 * changes money records: it only stops new work of that kind starting.
 *
 * - AI_REPLIES: the WhatsApp assistant stops writing replies with AI (shop chat, deals from typed words, photo
 *   listings). Menus, deal status, payments already made and "talk to a person" keep working.
 * - CAMPAIGNS: queued offers to opted-in buyers are held, not sent and not lost (vendor-ai sweep).
 * - VOICE: voice notes are not listened to; the chat asks people to type instead.
 * - NEW_PAYMENTS: no new checkouts start in WhatsApp chat (pay in chat, buy from a shop in chat). Payments already
 *   made are still confirmed and reconciled.
 */
export const OPS_SWITCHES = ['AI_REPLIES', 'CAMPAIGNS', 'VOICE', 'NEW_PAYMENTS'] as const;
export type OpsSwitchKey = typeof OPS_SWITCHES[number];
export type OpsSwitchState = Record<OpsSwitchKey, boolean>;

export const OPS_SWITCH_INFO: Record<OpsSwitchKey, { label: string; off: string }> = {
  AI_REPLIES: { label: 'AI replies (Ava)', off: 'Off: the assistant stops writing replies with AI. Menus, deal status and “talk to a person” keep working.' },
  CAMPAIGNS: { label: 'Campaign sending', off: 'Off: queued offers are held, not lost. Nothing is sent until it is on again.' },
  VOICE: { label: 'Voice notes', off: 'Off: voice notes are not listened to; people are asked to type.' },
  NEW_PAYMENTS: { label: 'New payments in WhatsApp', off: 'Off: no new checkouts start in WhatsApp chat. Existing payments are still confirmed and reconciled.' },
};

export const isOpsSwitch = (key: unknown): key is OpsSwitchKey => typeof key === 'string' && (OPS_SWITCHES as readonly string[]).includes(key);

const ALL_ON = (): OpsSwitchState => ({ AI_REPLIES: true, CAMPAIGNS: true, VOICE: true, NEW_PAYMENTS: true });
let cached: { at: number; state: OpsSwitchState } | null = null;
/** How long a function trusts what it last read. An emergency stop reaches every chat within this time. */
export const OPS_SWITCH_CACHE_MS = 20_000;

/**
 * The four switches, read at most every 20 seconds per running function. A row that cannot be read keeps the last
 * value this function saw (on, if it never saw one), so a read failure never silently turns a switch back on.
 */
export async function opsSwitches(client: any, now = Date.now()): Promise<OpsSwitchState> {
  if (cached && now - cached.at < OPS_SWITCH_CACHE_MS) return cached.state;
  const state = cached ? { ...cached.state } : ALL_ON();
  await Promise.all(OPS_SWITCHES.map(async key => {
    try {
      const r = await client.models.OpsSwitch.get({ id: key });
      if (r.errors?.length) throw new Error('read failed');
      state[key] = r.data ? r.data.enabled !== false : true;
    } catch {
      console.error('OPS_SWITCH_READ_FAILED', { key });
    }
  }));
  cached = { at: now, state };
  return state;
}
export function forgetOpsSwitches() { cached = null; }

/** The console's view: every switch with who last changed it and why. */
export async function opsSwitchRows(client: any) {
  return Promise.all(OPS_SWITCHES.map(async key => {
    const r = await client.models.OpsSwitch.get({ id: key });
    if (r.errors?.length) throw new Error('OPS_SWITCH_UNAVAILABLE');
    const row = r.data;
    return { key, label: OPS_SWITCH_INFO[key].label, off: OPS_SWITCH_INFO[key].off, enabled: row ? row.enabled !== false : true,
      updatedAt: row?.updatedAt ?? null, updatedByName: row?.updatedByName ?? null, reason: row?.reason ?? null };
  }));
}

/** Sets one switch. Returns what it was before, for the audit log. */
export async function setOpsSwitch(client: any, key: unknown, enabled: unknown, actor: { id: string; name: string }, reason: string, now = new Date().toISOString()) {
  if (!isOpsSwitch(key)) throw new Error('INVALID|Choose a switch.');
  if (typeof enabled !== 'boolean') throw new Error('INVALID|Choose on or off.');
  const old = (await client.models.OpsSwitch.get({ id: key })).data;
  const before = old ? old.enabled !== false : true;
  if (before === enabled) throw new Error(`NO_CHANGE|${OPS_SWITCH_INFO[key].label} is already ${enabled ? 'on' : 'off'}.`);
  const input = { id: key, enabled, reason: reason.slice(0, 500), updatedById: actor.id, updatedByName: actor.name, updatedAt: now };
  const saved = old ? await client.models.OpsSwitch.update(input) : await client.models.OpsSwitch.create(input);
  if (saved.errors?.length || !saved.data) throw new Error('SAVE_FAILED|The switch could not be saved. Try again.');
  forgetOpsSwitches();
  return { before, after: enabled };
}
