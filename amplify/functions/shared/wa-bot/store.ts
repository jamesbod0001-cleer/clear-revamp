import { createHash, randomBytes, randomInt } from 'node:crypto';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DeleteCommand, DynamoDBDocumentClient, GetCommand, PutCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { RULES } from '../rules';

/**
 * WhatsApp assistant records, kept in the small key-value table that link codes and rate limits already use.
 *   WALINK#NUM#<+number>  → which Cleer account a WhatsApp number acts for. Ends after RULES.whatsapp.linkIdleMs with no
 *                           message from the number, or when the account's phone changes or it is closed (linkHolds)
 *   WALINK#USER#<userId>  → the number linked to an account, so it can be shown and disconnected
 *   WATOKEN#<sha256>      → a one-time "connect" link, 15 minutes, single use
 *   WASESSION#<+number>   → where the conversation is (current step, draft deal), 30 minutes
 *   WABOT#<messageId>     → claim, so a webhook retry never runs an action twice
 *   WAPIN#<sha256>        → a one-time link to the secure PIN page for one money step on one deal, 10 minutes
 *   WASIGNUP#<userId>     → this account was created in WhatsApp (it has no password the customer knows)
 *   WAPINCODE#<userId>    → the texted code that must come with a first PIN set from a PIN-page link, 10 minutes, 5 tries
 *   WADAILY#<userId>      → this seller asked for the 8pm summary (DAILY ON); WADAILY#ALL lists them
 *   WAOFFER#<ref>         → a buyer's offer on a shop item made in chat, 48 hours; WAOFFERLAST#<userId> its latest
 *   WASHOPSET#<shopId>    → how Ava sells for a shop: may buyers bargain, the biggest discount (no expiry)
 *   WAOFFERS#<sellerId>#<day> / WADEALS#<sellerId>#<day> → the offers and chat deals of a seller's day (the app's lists)
 *   WACHATS#<sellerId>#<day>, WACHAT#<sellerId>#<threadId>, WATAKE#<threadId> → buyer chats about a shop (shop-desk.ts)
 */
type Db = { send(command: any): Promise<any> };
const sha = (s: string) => createHash('sha256').update(s).digest('hex');
export const LINK_TOKEN_TTL_SEC = 15 * 60;
export const SESSION_TTL_SEC = 30 * 60;
export const PIN_TOKEN_TTL_SEC = 10 * 60;
export const PIN_TOKEN_TRIES = 5;
export const PIN_CODE_TTL_SEC = 10 * 60;
export const PIN_CODE_TRIES = 5;
/** release: the PIN page for a payment. identity: the ID page (id-page.ts), not tied to a deal. */
export type PinAction = 'release' | 'identity' | 'bank';
/** An ID link lasts longer than a PIN link: finding the NIN and taking a good selfie takes a few minutes. */
export const ID_TOKEN_TTL_SEC = 30 * 60;
export type PinToken = { number: string; userId: string; action: PinAction; dealId: string; tries: number; /** What the link is for, when it is not a deal (the bank account being added). */ data?: Record<string, string> };

/** `dealId`: the deal the last message was about, so a typed PROBLEM reaches the right deal. */
export type WaSession = { step: string; draft?: Record<string, any>; options?: string[]; dealIds?: string[]; dealId?: string };
/**
 * `lastActiveAt`: the number's last message to Cleer. `phone`: the account's phone when the number was linked; the link
 * ends if it changes. Links made before it was recorded have none, and get it the next time the number messages Cleer.
 */
export type WaLink = { userId: string; linkedAt: string; lastActiveAt?: string; phone?: string };
export type LinkOpts = { phone?: string };
/** The account a link acts for, as far as the link cares (a User row). */
export type LinkAccount = { phoneNumber?: string | null; accountStatus?: string | null } | null | undefined;
/** Whether a link still acts for this account: it exists, isn't closed, and still has the phone it had when linked. */
export function linkHolds(link: Pick<WaLink, 'phone'>, account: LinkAccount) {
  if (!account || account.accountStatus === 'CLOSED') return false;
  return link.phone === undefined || (account.phoneNumber ?? '') === link.phone;
}
/** Activity is written at most this often, so a busy chat isn't a write per message. */
const TOUCH_EVERY_MS = 6 * 3600_000;

export class WaStore {
  constructor(private db: Db = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions: { removeUndefinedValues: true } }),
    private table = process.env.AI_BUDGET_TABLE, private clock = () => Date.now()) {}
  private name() { if (!this.table) throw new Error('WHATSAPP_ASSISTANT_NOT_READY'); return this.table; }
  private now() { return Math.floor(this.clock() / 1000); }
  private async get(id: string) { return (await this.db.send(new GetCommand({ TableName: this.name(), Key: { id }, ConsistentRead: true }))).Item; }

  /** True the first time a message id is seen. */
  async claim(messageId: string) {
    try {
      await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `WABOT#${sha(messageId)}`, expiresAt: this.now() + 2 * 86400 },
        ConditionExpression: 'attribute_not_exists(id)' }));
      return true;
    } catch (e: any) { if (e?.name === 'ConditionalCheckFailedException') return false; throw e; }
  }

  /** The link, live or not: `stale` once the number hasn't messaged Cleer for RULES.whatsapp.linkIdleMs (or no time is known). */
  async linkStatus(number: string): Promise<(WaLink & { stale: boolean }) | null> {
    const row = await this.get(`WALINK#NUM#${number}`);
    if (row?.status !== 'ACTIVE' || typeof row.userId !== 'string') return null;
    const last = Date.parse(String(row.lastActiveAt ?? row.linkedAt ?? ''));
    return { userId: row.userId, linkedAt: row.linkedAt, ...(typeof row.lastActiveAt === 'string' ? { lastActiveAt: row.lastActiveAt } : {}),
      ...(typeof row.phone === 'string' ? { phone: row.phone } : {}), stale: !Number.isFinite(last) || this.clock() - last > RULES.whatsapp.linkIdleMs };
  }
  /** The account a number acts for, if its link is still live. */
  async link(number: string): Promise<WaLink | null> {
    const found = await this.linkStatus(number);
    if (!found || found.stale) return null;
    const { stale: _stale, ...link } = found;
    return link;
  }
  /**
   * The number linked to an account, if the link is still live. With the account (its User row), also only while the
   * link still holds for it (linkHolds): notifications pass it, so a changed phone or a closed account gets nothing.
   */
  async linkedNumber(userId: string, account?: LinkAccount): Promise<string | null> {
    const row = await this.get(`WALINK#USER#${userId}`);
    if (typeof row?.number !== 'string') return null;
    const link = await this.link(row.number);
    if (link?.userId !== userId) return null;
    return account !== undefined && !linkHolds(link, account) ? null : row.number;
  }
  /** The number messaged Cleer: the link stays live. A link with no phone recorded yet is bound to the account's now. */
  async touchLink(number: string, link: WaLink, phone?: string) {
    const bind = link.phone === undefined && typeof phone === 'string';
    if (!bind && link.lastActiveAt && this.clock() - Date.parse(link.lastActiveAt) < TOUCH_EVERY_MS) return;
    try {
      await this.db.send(new UpdateCommand({ TableName: this.name(), Key: { id: `WALINK#NUM#${number}` },
        UpdateExpression: bind ? 'SET lastActiveAt = :at, phone = :p' : 'SET lastActiveAt = :at', ConditionExpression: 'userId = :u',
        ExpressionAttributeValues: { ':at': new Date(this.clock()).toISOString(), ':u': link.userId, ...(bind ? { ':p': phone } : {}) } }));
    } catch (e: any) { if (e?.name !== 'ConditionalCheckFailedException') throw e; }
  }

  /** A new one-time connect link for this number. Only the hash is stored. */
  async newLinkToken(number: string) {
    const token = randomBytes(16).toString('base64url');
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `WATOKEN#${sha(token)}`, number,
      expiresAt: this.now() + LINK_TOKEN_TTL_SEC } }));
    return token;
  }
  /** The number a valid, unused token was sent to, without using it up. */
  async peekLinkToken(token: string): Promise<string | null> {
    if (!/^[A-Za-z0-9_-]{20,60}$/.test(token)) return null;
    const row = await this.get(`WATOKEN#${sha(token)}`);
    return row && !row.usedAt && row.expiresAt > this.now() && typeof row.number === 'string' ? row.number : null;
  }
  /** Spends a connect link without linking anything (the wrong number was typed for it). */
  async burnLinkToken(token: string, userId: string) {
    if (!/^[A-Za-z0-9_-]{20,60}$/.test(token)) return;
    try {
      await this.db.send(new UpdateCommand({ TableName: this.name(), Key: { id: `WATOKEN#${sha(token)}` },
        UpdateExpression: 'SET usedAt = :now, usedBy = :u',
        ConditionExpression: 'attribute_exists(id) AND attribute_not_exists(usedAt) AND expiresAt > :t',
        ExpressionAttributeValues: { ':now': new Date(this.clock()).toISOString(), ':u': `refused:${userId}`, ':t': this.now() } }));
    } catch (e: any) { if (e?.name !== 'ConditionalCheckFailedException') throw e; }
  }
  /** Uses the token up (once only) and links its number to this account, replacing any earlier link of either. */
  async useLinkToken(token: string, userId: string, opts: LinkOpts = {}): Promise<string | null> {
    if (!/^[A-Za-z0-9_-]{20,60}$/.test(token)) return null;
    let number: string;
    try {
      const r = await this.db.send(new UpdateCommand({ TableName: this.name(), Key: { id: `WATOKEN#${sha(token)}` },
        UpdateExpression: 'SET usedAt = :now, usedBy = :u',
        ConditionExpression: 'attribute_exists(id) AND attribute_not_exists(usedAt) AND expiresAt > :t',
        ExpressionAttributeValues: { ':now': new Date(this.clock()).toISOString(), ':u': userId, ':t': this.now() }, ReturnValues: 'ALL_NEW' }));
      number = r.Attributes.number;
    } catch (e: any) { if (e?.name === 'ConditionalCheckFailedException') return null; throw e; }
    return this.linkNumber(number, userId, opts);
  }
  /** Links a number to an account, replacing any earlier link of either. Only after the number is proved (connect link, or sign-up code). */
  async linkNumber(number: string, userId: string, opts: LinkOpts = {}): Promise<string> {
    const previous = await this.get(`WALINK#USER#${userId}`);
    if (previous?.number && previous.number !== number) await this.unlinkNumber(previous.number);
    const linkedAt = new Date(this.clock()).toISOString();
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `WALINK#NUM#${number}`, userId, status: 'ACTIVE', linkedAt,
      lastActiveAt: linkedAt, ...(typeof opts.phone === 'string' ? { phone: opts.phone } : {}) } }));
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `WALINK#USER#${userId}`, number, linkedAt } }));
    await this.clearSession(number);
    return number;
  }
  /** Records the account's new phone on a link that stays (contact-change.ts followPhoneChange), so linkHolds keeps it. */
  async setLinkPhone(number: string, userId: string, phone: string) {
    await this.db.send(new UpdateCommand({ TableName: this.name(), Key: { id: `WALINK#NUM#${number}` },
      UpdateExpression: 'SET phone = :p', ConditionExpression: 'userId = :u', ExpressionAttributeValues: { ':p': phone, ':u': userId } }));
  }
  async unlinkNumber(number: string) {
    const row = await this.get(`WALINK#NUM#${number}`);
    await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id: `WALINK#NUM#${number}` } }));
    if (typeof row?.userId === 'string') {
      const mine = await this.get(`WALINK#USER#${row.userId}`);
      if (mine?.number === number) await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id: `WALINK#USER#${row.userId}` } }));
    }
    await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id: `WAQUIET#${number}` } }));
    await this.clearSession(number);
  }

  /**
   * STOP: offers and reminders off for this number; messages about a deal the person is in still arrive. START turns
   * them back on, and disconnecting the number clears it.
   */
  async setQuiet(number: string, on: boolean) {
    if (on) await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `WAQUIET#${number}`, at: new Date(this.clock()).toISOString() } }));
    else await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id: `WAQUIET#${number}` } }));
  }
  async quiet(number: string) { return !!(await this.get(`WAQUIET#${number}`)); }
  /** PAUSE AVA (prototype v2, chat 15): Cleer stops answering buyers about this shop until RESUME. */
  async setAvaPaused(storefrontId: string, on: boolean) {
    if (on) await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `AVAPAUSE#${storefrontId}`, at: new Date(this.clock()).toISOString() } }));
    else await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id: `AVAPAUSE#${storefrontId}` } }));
  }
  async avaPaused(storefrontId: string) { return !!(await this.get(`AVAPAUSE#${storefrontId}`)); }
  /** How Ava sells for a shop (Sell on WhatsApp → Ava settings, wa-shop.ts). No expiry; missing means the defaults. */
  async shopSettings(storefrontId: string): Promise<Record<string, any> | null> { return (await this.get(`WASHOPSET#${storefrontId}`)) ?? null; }
  async setShopSettings(storefrontId: string, settings: Record<string, unknown>) {
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { ...settings, id: `WASHOPSET#${storefrontId}`, at: new Date(this.clock()).toISOString() } }));
  }
  async unlinkUser(userId: string) {
    const number = await this.linkedNumber(userId);
    if (number) await this.unlinkNumber(number);
    else await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id: `WALINK#USER#${userId}` } }));
  }

  /** A one-time link to the secure PIN page, bound to this number, account, step and deal. Only the hash is stored. */
  async newPinToken(number: string, userId: string, action: PinAction, dealId: string, ttlSec = PIN_TOKEN_TTL_SEC, data?: Record<string, string>) {
    const token = randomBytes(18).toString('base64url');
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `WAPIN#${sha(token)}`, number, userId, action, dealId, tries: 0,
      ...(data ? { data } : {}), expiresAt: this.now() + ttlSec } }));
    return token;
  }
  /** The step a valid, unused PIN-page link is for. */
  async pinToken(token: string): Promise<PinToken | null> {
    if (!/^[A-Za-z0-9_-]{20,60}$/.test(token)) return null;
    const row = await this.get(`WAPIN#${sha(token)}`);
    if (!row || row.usedAt || !(row.expiresAt > this.now()) || (row.tries ?? 0) >= PIN_TOKEN_TRIES) return null;
    // Only while the WhatsApp link it was sent through still acts for that account.
    if ((await this.link(String(row.number ?? '')))?.userId !== row.userId) return null;
    return { number: row.number, userId: row.userId, action: row.action, dealId: row.dealId, tries: row.tries ?? 0,
      ...(row.data && typeof row.data === 'object' ? { data: row.data as Record<string, string> } : {}) };
  }
  /** Counts a refused PIN on this link, atomically; after five the link stops working (the account's own PIN lock still applies). */
  async pinTokenTry(token: string) {
    try {
      await this.db.send(new UpdateCommand({ TableName: this.name(), Key: { id: `WAPIN#${sha(token)}` },
        UpdateExpression: 'ADD tries :one', ConditionExpression: 'attribute_exists(id)', ExpressionAttributeValues: { ':one': 1 } }));
    } catch (e: any) { if (e?.name !== 'ConditionalCheckFailedException') throw e; }
  }
  /** Uses the link up once the step went through. */
  async usePinToken(token: string, userId: string) {
    try {
      await this.db.send(new UpdateCommand({ TableName: this.name(), Key: { id: `WAPIN#${sha(token)}` },
        UpdateExpression: 'SET usedAt = :now, usedBy = :u',
        ConditionExpression: 'attribute_exists(id) AND attribute_not_exists(usedAt) AND expiresAt > :t',
        ExpressionAttributeValues: { ':now': new Date(this.clock()).toISOString(), ':u': userId, ':t': this.now() } }));
      return true;
    } catch (e: any) { if (e?.name === 'ConditionalCheckFailedException') return false; throw e; }
  }
  /** A new 6-digit code for setting a first PIN, texted to the account's own phone. Replaces any earlier code. Only its hash is kept. */
  async newPinCode(userId: string) {
    const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `WAPINCODE#${userId}`, codeHash: sha(`${userId}:${code}`), attempts: 0,
      expiresAt: this.now() + PIN_CODE_TTL_SEC } }));
    return code;
  }
  /** True when the code is right; it is then used up. Each try is counted before comparing, in one conditional write,
   *  so parallel guesses can't slip under the cap; after five the code is spent and a new one must be sent. */
  async usePinCode(userId: string, code: string) {
    if (!/^\d{6}$/.test(code)) return false;
    const Key = { id: `WAPINCODE#${userId}` };
    try {
      await this.db.send(new UpdateCommand({ TableName: this.name(), Key, UpdateExpression: 'ADD attempts :one',
        ConditionExpression: 'attribute_exists(codeHash) AND attempts < :max AND expiresAt > :t',
        ExpressionAttributeValues: { ':one': 1, ':max': PIN_CODE_TRIES, ':t': this.now() } }));
    } catch (e: any) { if (e?.name === 'ConditionalCheckFailedException') return false; throw e; }
    const row = await this.get(Key.id);
    if (!row || row.codeHash !== sha(`${userId}:${code}`)) return false;
    try {
      await this.db.send(new DeleteCommand({ TableName: this.name(), Key, ConditionExpression: 'codeHash = :h', ExpressionAttributeValues: { ':h': row.codeHash } }));
    } catch (e: any) { if (e?.name === 'ConditionalCheckFailedException') return false; throw e; }
    return true;
  }
  /** Accounts made in chat set their first PIN from a WhatsApp link: they have no password to confirm with. */
  async markChatAccount(userId: string) {
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `WASIGNUP#${userId}`, createdAt: new Date(this.clock()).toISOString() } }));
  }
  async isChatAccount(userId: string) { return !!(await this.get(`WASIGNUP#${userId}`)); }

  /**
   * DAILY ON / DAILY OFF (daily-summary.ts): the seller's 8pm summary. One row per seller, and one list of everyone
   * who is in (WADAILY#ALL, a string set) so the evening run reads one item instead of scanning the table.
   */
  async setDaily(userId: string, on: boolean) {
    const all = { TableName: this.name(), Key: { id: 'WADAILY#ALL' }, ExpressionAttributeValues: { ':u': new Set([userId]) } };
    if (on) {
      await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `WADAILY#${userId}`, at: new Date(this.clock()).toISOString() } }));
      await this.db.send(new UpdateCommand({ ...all, UpdateExpression: 'ADD ids :u' }));
    } else {
      await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id: `WADAILY#${userId}` } }));
      await this.db.send(new UpdateCommand({ ...all, UpdateExpression: 'DELETE ids :u' }));
    }
  }
  async daily(userId: string) { return !!(await this.get(`WADAILY#${userId}`)); }
  /** Everyone on the list whose own row still says so (the row is the truth; the list only finds them). */
  async dailyAll(): Promise<string[]> {
    const row = await this.get('WADAILY#ALL');
    const ids = row?.ids instanceof Set ? [...row.ids] : Array.isArray(row?.ids) ? row.ids : [];
    return ids.filter((x: unknown): x is string => typeof x === 'string' && /^[A-Za-z0-9-]{8,64}$/.test(x));
  }

  /** A small chat record (a shop offer, chat-offers.ts), kept for `ttlSec`. */
  async putRecord(id: string, item: Record<string, unknown>, ttlSec: number) {
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { ...item, id, expiresAt: this.now() + ttlSec } }));
  }
  /** Like putRecord, but only when no live record has this id: false when one is already there. */
  async putNew(id: string, item: Record<string, unknown>, ttlSec: number) {
    try {
      await this.db.send(new PutCommand({ TableName: this.name(), Item: { ...item, id, expiresAt: this.now() + ttlSec },
        ConditionExpression: 'attribute_not_exists(id) OR expiresAt < :t', ExpressionAttributeValues: { ':t': this.now() } }));
      return true;
    } catch (e: any) { if (e?.name === 'ConditionalCheckFailedException') return false; throw e; }
  }
  /** Adds one value to a small list kept under `id` (a string set), and keeps the list for `ttlSec` from now. */
  async addToSet(id: string, value: string, ttlSec: number) {
    await this.db.send(new UpdateCommand({ TableName: this.name(), Key: { id }, UpdateExpression: 'ADD ids :v SET expiresAt = :e',
      ExpressionAttributeValues: { ':v': new Set([value]), ':e': this.now() + ttlSec } }));
  }
  async setMembers(id: string): Promise<string[]> {
    const row = await this.record(id);
    const ids = row?.ids instanceof Set ? [...row.ids] : Array.isArray(row?.ids) ? row.ids : [];
    return ids.filter((x: unknown): x is string => typeof x === 'string');
  }
  async deleteRecord(id: string) {
    await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id } }));
  }
  async record(id: string): Promise<Record<string, any> | null> {
    const row = await this.get(id);
    return row && (!row.expiresAt || row.expiresAt > this.now()) ? row : null;
  }
  /** Changes a record only while its `status` is still `from`: two answers to the same offer can't both win. */
  async moveRecord(id: string, from: string, patch: Record<string, unknown>) {
    const names: Record<string, string> = { '#s': 'status' }, values: Record<string, unknown> = { ':from': from };
    const sets = Object.entries(patch).map(([k, v], i) => { names[`#k${i}`] = k; values[`:v${i}`] = v; return `#k${i} = :v${i}`; });
    try {
      await this.db.send(new UpdateCommand({ TableName: this.name(), Key: { id }, UpdateExpression: `SET ${sets.join(', ')}`,
        ConditionExpression: 'attribute_exists(id) AND #s = :from', ExpressionAttributeNames: names, ExpressionAttributeValues: values }));
      return true;
    } catch (e: any) { if (e?.name === 'ConditionalCheckFailedException') return false; throw e; }
  }

  async session(number: string): Promise<WaSession | null> {
    const row = await this.get(`WASESSION#${number}`);
    return row && row.expiresAt > this.now() ? { step: row.step, draft: row.draft, options: row.options, dealIds: row.dealIds, dealId: row.dealId } : null;
  }
  async saveSession(number: string, s: WaSession) {
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `WASESSION#${number}`, ...s, expiresAt: this.now() + SESSION_TTL_SEC } }));
  }
  async clearSession(number: string) {
    await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id: `WASESSION#${number}` } }));
  }
}

export const maskNumber = (n: string) => n.length > 8 ? `${n.slice(0, n.startsWith('+234') ? 6 : 5)}•••${n.slice(-2)}` : '••••';
