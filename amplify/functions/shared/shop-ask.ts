import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DeleteCommand, DynamoDBDocumentClient, GetCommand, PutCommand } from '@aws-sdk/lib-dynamodb';
import { RULES } from './rules';

/**
 * Cleer asks a shop for the buyer (owner decision, 14 Dec 2026). A shop found on Google, not on Cleer, gets one
 * WhatsApp message from Cleer's number: "A customer near <area> is looking for <item>. Do you have it?" Its reply is
 * read here and shown to the buyer under "Your requests".
 *
 * The message goes to people who never asked to hear from Cleer, so it is held tightly:
 *   - Off until an approved template is saved for this environment (CONFIG#shopAsk; scripts/shop-ask-switch.py).
 *   - Only to a number Google gave for that shop in a search (SHOPPHONE#<place id>), never one the app sends.
 *   - Never to a number that said STOP (SHOPSTOP#<+number>, kept for good).
 *   - Daily limits per buyer, per shop and in all (RULES.shopAsk).
 *   - The item is the only part a buyer writes; it is stripped of numbers, links and handles before it is sent.
 *
 * Records, in the small key-value table (AI_BUDGET_TABLE):
 *   CONFIG#shopAsk          → { template } the approved template's id. Missing or empty: the feature is off.
 *   SHOPPHONE#<place id>    → { phone, name } from a Google search, kept phoneDays
 *   SHOPASK#<+number>       → { asks: [...] } questions this shop has not answered yet, oldest first, kept askHours
 *   SHOPSTOP#<+number>      → this number must never be messaged again
 */
type Db = { send(command: any): Promise<any> };
export type PendingAsk = { requestId: string; ownerId: string; shopKey: string; item: string; at: string; tries?: number };
export type ShopVerdict = 'HAS_IT' | 'NO';

const MOBILE = /^\+234[789]\d{9}$/;
/** A Nigerian mobile number: the only kind WhatsApp can reach. Landlines from Google are left for a phone call. */
export const whatsAppNumber = (v: unknown) => typeof v === 'string' && MOBILE.test(v) ? v : null;
const placeId = (v: unknown) => typeof v === 'string' && /^[A-Za-z0-9_-]{10,200}$/.test(v) ? v : null;

export class ShopAskStore {
  constructor(private db: Db = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions: { removeUndefinedValues: true } }),
    private table = process.env.AI_BUDGET_TABLE, private clock = () => Date.now()) {}
  private name() { if (!this.table) throw new Error('SHOP_ASK_NOT_READY'); return this.table; }
  private now() { return Math.floor(this.clock() / 1000); }
  private async get(id: string) { return (await this.db.send(new GetCommand({ TableName: this.name(), Key: { id }, ConsistentRead: true }))).Item; }
  private fresh(row: any) { return row && (row.expiresAt === undefined || Number(row.expiresAt) > this.now()) ? row : undefined; }

  /** The approved template's id, or null while Cleer asking for buyers is off here. Never throws: no answer means off. */
  async template(): Promise<string | null> {
    try {
      const t = (await this.get('CONFIG#shopAsk'))?.template;
      return typeof t === 'string' && /^[A-Za-z0-9-]{4,64}$/.test(t) ? t : null;
    } catch { return null; }
  }

  /** Keeps the mobile numbers Google gave for these shops, so a later "ask for me" can only reach a real shop. */
  async rememberShops(businesses: unknown) {
    if (!this.table || !Array.isArray(businesses)) return;
    await Promise.all(businesses.slice(0, 10).map(async (b: any) => {
      const id = placeId(b?.id), phone = whatsAppNumber(b?.phone);
      if (!id || !phone || typeof b?.name !== 'string') return;
      try {
        await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `SHOPPHONE#${id}`, phone, name: b.name.slice(0, 80),
          expiresAt: this.now() + RULES.shopAsk.phoneDays * 86400 } }));
      } catch { /* The buyer can still ask from their own WhatsApp. */ }
    }));
  }
  async shop(id: unknown): Promise<{ phone: string; name: string } | null> {
    const key = placeId(id);
    if (!key) return null;
    const row = this.fresh(await this.get(`SHOPPHONE#${key}`));
    const phone = whatsAppNumber(row?.phone);
    return phone && typeof row.name === 'string' ? { phone, name: row.name } : null;
  }

  async stopped(number: string) { return !!(await this.get(`SHOPSTOP#${number}`)); }
  /** STOP from a shop: no more questions, and the ones waiting are dropped. Returns them so the buyers can be told. */
  async stop(number: string): Promise<PendingAsk[]> {
    const waiting = await this.pending(number);
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `SHOPSTOP#${number}`, at: new Date(this.clock()).toISOString() } }));
    await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id: `SHOPASK#${number}` } }));
    return waiting;
  }

  /** Questions this shop has not answered, oldest first. Ones older than askHours are forgotten. */
  async pending(number: string): Promise<PendingAsk[]> {
    const row = this.fresh(await this.get(`SHOPASK#${number}`));
    const oldest = this.clock() - RULES.shopAsk.askHours * 3_600_000;
    return (Array.isArray(row?.asks) ? row.asks as PendingAsk[] : []).filter(a => Date.parse(a.at) > oldest);
  }
  async savePending(number: string, asks: PendingAsk[]) {
    if (!asks.length) { await this.db.send(new DeleteCommand({ TableName: this.name(), Key: { id: `SHOPASK#${number}` } })); return; }
    await this.db.send(new PutCommand({ TableName: this.name(), Item: { id: `SHOPASK#${number}`, asks: asks.slice(-RULES.shopAsk.maxWaiting),
      expiresAt: this.now() + RULES.shopAsk.askHours * 3600 } }));
  }
}

const YES = /^(y|yes|yes o+|yeah|yep|yea|ya|sure|ok|okay|available|in stock|we have( it)?|i have( it)?|we get( am)?|i get( am)?|e dey|it dey|dey|ehen|beeni|eh|👍|✅)[.! ]*$/i;
const NO = /^(n|no|no o+|nope|nah|not available|out of stock|finished|sold out|we don'?t( have( it)?)?|i don'?t( have( it)?)?|we no get( am)?|i no get( am)?|e no dey|no dey|e don finish|rara|mba|a'?a|👎|❌)[.! ]*$/i;
/**
 * A short plain answer read without any model. Anything longer ("yes but only the 64GB") is left to the reader, so
 * a "yes" with a condition is never shown to the buyer as a plain yes.
 */
export function plainAnswer(text: string): ShopVerdict | null {
  const t = text.normalize('NFKC').replace(/[’`]/g, "'").replace(/\s+/g, ' ').trim();
  return YES.test(t) ? 'HAS_IT' : NO.test(t) ? 'NO' : null;
}

/** The only words a buyer contributes to Cleer's message: one line, no markup that would break out of the sentence. */
export const askItem = (cleaned: string) => cleaned.replace(/[*_~`]/g, '').replace(/\s+/g, ' ').trim().slice(0, 100);

export const SHOP_REPLIES = {
  thanksYes: `Thank you. We’ve told the customer.\n\nIf they want it, they’ll send you a ${RULES.whatsapp.brand} payment request on this number. The money is held safely and paid to your bank after delivery. ${RULES.whatsapp.brand} never asks you to pay anything to receive money.`,
  thanksNo: 'Thank you. We’ve told the customer.',
  next: (item: string) => `Another customer is looking for *${item}*. Do you have it? Reply *YES* or *NO*.`,
  again: (item: string) => `Sorry, we didn’t understand. Do you have *${item}*? Reply *YES* or *NO*.`,
  passedOn: 'Thank you. We’ve passed your message to the customer.',
  footer: `Reply STOP and ${RULES.whatsapp.brand} won’t send you questions again.`,
  stopped: `Okay. ${RULES.whatsapp.brand} won’t send questions to this number again.`,
};

export type ShopAskEvent = { kind: 'shopAsk'; number: string; shopName: string; item: string; area: string | null; requestId: string; ownerId: string; shopKey: string };
export type ShopAskDeps = {
  store: Pick<ShopAskStore, 'template' | 'stopped' | 'pending' | 'savePending' | 'stop'>;
  /** The approved template, sent from Cleer's number. Throws when the provider did not take it. */
  template(to: string, templateId: string, data: Record<string, string>): Promise<unknown>;
  /** Records what came of a question on the buyer's request and tells the buyer (product-requests.ts markShopAsk). */
  mark(ask: PendingAsk, result: { verdict?: ShopVerdict; reply?: string; failed?: boolean }): Promise<unknown>;
  /** Reads an answer that is not a plain yes or no. Null: could not tell. */
  read?(item: string, text: string): Promise<ShopVerdict | null>;
  now?: () => number;
};

/**
 * Sends one question. A shop with a question still unanswered is not sent another: the new one waits its turn and
 * is asked in the same chat when the shop replies, so a shop never has two unanswered Cleer messages.
 */
export async function sendShopAsk(e: ShopAskEvent, d: ShopAskDeps): Promise<'sent' | 'queued' | 'off' | 'stopped' | 'failed'> {
  const ask: PendingAsk = { requestId: e.requestId, ownerId: e.ownerId, shopKey: e.shopKey, item: askItem(e.item), at: new Date((d.now ?? Date.now)()).toISOString() };
  const number = whatsAppNumber(e.number);
  const template = await d.store.template();
  if (!number || !template || ask.item.length < 2) { await d.mark(ask, { failed: true }); return 'off'; }
  if (await d.store.stopped(number)) { await d.mark(ask, { failed: true }); return 'stopped'; }
  const waiting = await d.store.pending(number);
  if (waiting.some(a => a.requestId === ask.requestId && a.shopKey === ask.shopKey)) return 'queued';
  if (waiting.length) { await d.store.savePending(number, [...waiting, ask]); return 'queued'; }
  try {
    await d.template(number, template, { '1': e.shopName.slice(0, 60), '2': (e.area ?? '').trim() || 'you', '3': ask.item });
  } catch {
    await d.mark(ask, { failed: true });
    return 'failed';
  }
  await d.store.savePending(number, [ask]);
  return 'sent';
}

/** The shop answered. Returns what to say back; the oldest waiting question is the one being answered. */
export async function shopReplyTurn(number: string, text: string, asks: PendingAsk[], d: Pick<ShopAskDeps, 'store' | 'mark' | 'read'>): Promise<string[]> {
  const [ask, ...rest] = asks;
  const plain = plainAnswer(text);
  const verdict = plain ?? (d.read ? await d.read(ask.item, text).catch(() => null) : null);
  if (!verdict && !ask.tries) {
    await d.store.savePending(number, [{ ...ask, tries: 1 }, ...rest]);
    return [SHOP_REPLIES.again(ask.item)];
  }
  // A plain yes or no needs no quoting; anything else is shown to the buyer in the shop's words.
  await d.mark(ask, { ...(verdict ? { verdict } : {}), ...(plain ? {} : { reply: text }) });
  await d.store.savePending(number, rest);
  const out = [verdict === 'HAS_IT' ? SHOP_REPLIES.thanksYes : verdict === 'NO' ? SHOP_REPLIES.thanksNo : SHOP_REPLIES.passedOn];
  if (rest.length) out.push(SHOP_REPLIES.next(rest[0].item));
  out[out.length - 1] += `\n\n${SHOP_REPLIES.footer}`;
  return out;
}

/** STOP: nothing more is sent, and buyers still waiting on this shop are told to call instead. */
export async function shopStopTurn(number: string, d: Pick<ShopAskDeps, 'store' | 'mark'>) {
  for (const ask of await d.store.stop(number)) await d.mark(ask, { reply: 'This shop doesn’t take questions from Cleer on WhatsApp. Call them instead.' });
}
