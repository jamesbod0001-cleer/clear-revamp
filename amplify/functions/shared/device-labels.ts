import { AdminListDevicesCommand, AdminUpdateDeviceStatusCommand, ListUsersCommand } from '@aws-sdk/client-cognito-identity-provider';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { BatchGetCommand, DynamoDBDocumentClient, PutCommand } from '@aws-sdk/lib-dynamodb';
import { fail } from './auth.utils';

/**
 * Names for the phones an account signs in on ("iPhone 15 · iOS 27.2"), so the owner can tell them apart on the
 * signed-in devices page and in the new sign-in and lock alerts. The sign-in service records no name (the app's
 * sign-in library confirms devices without one, and nothing can add one later), so the app sends a label right after
 * signing in. It is filed under the device named in the sign-in token, which the app cannot choose, beside the other
 * security records (ACCOUNT_SECURITY_TABLE). The label is the phone's own description of itself: shown with the
 * device's dates, never trusted for anything.
 */
type Source = Record<string, string | undefined>;
type Sender = { send: (command: any) => Promise<any> };

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));

export type Device = { DeviceKey?: string; DeviceCreateDate?: Date | string | number; DeviceAttributes?: { Name?: string; Value?: string }[] };

/** The sign-in username of the account with this sub, or null. */
export async function usernameOf(sub: string, cognito: Sender, source: Source) {
  const found = await cognito.send(new ListUsersCommand({ UserPoolId: source.USER_POOL_ID!, Filter: `sub = "${sub}"`, Limit: 1 }));
  return (found.Users?.[0]?.Username as string | undefined) ?? null;
}

/** The devices the sign-in service lists for this account (at most 300). */
export async function devicesOf(username: string, cognito: Sender, source: Source): Promise<Device[]> {
  const out: Device[] = [];
  let token: string | undefined;
  do {
    const page = await cognito.send(new AdminListDevicesCommand({ UserPoolId: source.USER_POOL_ID!, Username: username, Limit: 60, PaginationToken: token }));
    out.push(...(page.Devices ?? []));
    token = page.PaginationToken;
  } while (token && out.length < 300);
  return out;
}
const labelKey = (sub: string, deviceKey: string) => ({ id: `DEVICE#${sub}#${deviceKey}` });

/** Letters, digits and a little punctuation, at most 40 characters; null when nothing is left. */
export function cleanDeviceLabel(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const text = raw.normalize('NFKC').replace(/[^\p{L}\p{N} .,()·'+\-]/gu, ' ').replace(/\s+/g, ' ').trim().slice(0, 40).trim();
  return text || null;
}

/** Files this sign-in's device under its label. Nothing is saved without a device key or a usable label. */
export async function saveDeviceLabel(sub: string, deviceKey: string | null, raw: unknown, deps: { store?: Sender; source?: Source; now?: number } = {}) {
  const source = deps.source ?? process.env, label = cleanDeviceLabel(raw);
  if (!sub || !deviceKey || !label || !source.ACCOUNT_SECURITY_TABLE) return false;
  await (deps.store ?? db).send(new PutCommand({ TableName: source.ACCOUNT_SECURITY_TABLE, Item: { ...labelKey(sub, deviceKey), label, savedAt: deps.now ?? Date.now() } }));
  return true;
}

/** The labels of these devices of this account, by device key. */
export async function labelsOf(sub: string, deviceKeys: string[], deps: { store?: Sender; source?: Source } = {}): Promise<Record<string, string>> {
  const source = deps.source ?? process.env, table = source.ACCOUNT_SECURITY_TABLE;
  const keys = [...new Set(deviceKeys.filter(k => typeof k === 'string' && k))].slice(0, 100);
  if (!sub || !table || !keys.length) return {};
  const out: Record<string, string> = {};
  const { Responses } = await (deps.store ?? db).send(new BatchGetCommand({ RequestItems: { [table]: { Keys: keys.map(k => labelKey(sub, k)) } } }));
  for (const item of Responses?.[table] ?? []) {
    const key = String(item.id ?? '').slice(`DEVICE#${sub}#`.length);
    const label = cleanDeviceLabel(item.label);
    if (key && label) out[key] = label;
  }
  return out;
}

/** The label of one device, or null. Never throws: a name is a nicety. */
export async function labelOf(sub: string, deviceKey: string | null, deps: { store?: Sender; source?: Source } = {}) {
  if (!deviceKey) return null;
  try {
    return (await labelsOf(sub, [deviceKey], deps))[deviceKey] ?? null;
  } catch {
    return null;
  }
}

/** The caller's own devices' labels, for the signed-in devices page. */
export async function myDeviceLabels(sub: string, deps: { cognito: Sender; store?: Sender; source?: Source }) {
  const source = deps.source ?? process.env;
  const username = await usernameOf(sub, deps.cognito, source);
  if (!username) return { labels: {} };
  const keys = (await devicesOf(username, deps.cognito, source)).map(d => d.DeviceKey).filter((k): k is string => !!k);
  return { labels: await labelsOf(sub, keys, deps) };
}

/**
 * "Remember this phone", for the device named in this sign-in's token. The app's sign-in library would use the key
 * it keeps on the phone, which can be left over from another account signed in with the same number; the token's
 * key is the one the server, the alerts and the account lock go by.
 */
export async function rememberCallerDevice(sub: string, deviceKey: string | null, deps: { cognito: Sender; source?: Source }) {
  const source = deps.source ?? process.env;
  const refuse = () => fail('DEVICE_UNKNOWN', 'We couldn’t tell which phone this is. Sign out and sign in again, then try once more.');
  if (!deviceKey) refuse();
  const username = await usernameOf(sub, deps.cognito, source);
  if (!username || !(await devicesOf(username, deps.cognito, source)).some(d => d.DeviceKey === deviceKey)) refuse();
  await deps.cognito.send(new AdminUpdateDeviceStatusCommand({ UserPoolId: source.USER_POOL_ID!, Username: username!, DeviceKey: deviceKey!, DeviceRememberedStatus: 'remembered' }));
  return { ok: true, remembered: true };
}
