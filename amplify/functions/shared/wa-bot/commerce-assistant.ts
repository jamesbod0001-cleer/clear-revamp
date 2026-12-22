import { sellerMayAcceptOrders, publicSeller } from '../public-seller';
import { payCodeOpen } from '../pay-code-guard';
import { cleanUserText } from '../product-requests';
import { roleOf, STATUS_WORDS } from './deals';
import type { WaSession } from './store';
import type { WhatsAppInteractive } from '../termii-whatsapp';
import { RULES } from '../rules';
import { inviteSellerOption } from './seller-promise';
import { parseAmount } from './create-flow';
import { applyShopEdit, parseShopEdit, proposeShopEdit, type ShopEdit } from './shop-edit';

type Row = Record<string, any>;
type Page = { data?: Row[] | null; errors?: unknown[]; nextToken?: string | null };
type Query = (token?: string) => Promise<Page>;
export type CommerceRequest =
  | { kind: 'shop'; handle: string; query: string; budget?: number; invalidBudget?: boolean; faq?: 'delivery' | 'returns' | 'hours'; greet?: boolean }
  | { kind: 'status' | 'track' | 'followup'; code: string }
  | { kind: 'mine' | 'links' | 'stock' | 'help' | 'setup' | 'shopMenu' | 'avaPause' | 'avaResume' }
  | { kind: 'edit'; edit: ShopEdit }
  | { kind: 'editAnswer'; yes: boolean; draft?: Record<string, unknown> }
  | { kind: 'report'; period?: 'today' | 'month' }
  | { kind: 'promo'; query: string };
/** items: a shop's products this person may buy in the chat (prototype v2, chat 13). interactive: buttons or a list. */
export type CommerceReply = { text: string; session: WaSession | null; interactive?: WhatsAppInteractive; items?: { id: string; title: string; price: number }[] };
export type PromoTone = 'friendly' | 'concise' | 'professional';
/** paused / setPaused: PAUSE AVA and RESUME, kept per shop (store.ts). Without them the shop is always answered. */
export type CommerceDeps = { /** Shows "Invite a seller" in the shop menu (the chat then needs inviteCode). */ inviteSeller?: boolean; paused?: (storefrontId: string) => Promise<boolean>; setPaused?: (storefrontId: string, on: boolean) => Promise<void>; client: any; base: string; /** ORDER <n> / OFFER <n> <price> answer in this chat (shop-orders.ts). */ orders?: boolean; chatNumber?: string; now?: () => number; tone?: (title: string) => Promise<PromoTone>; rank?: (query: string, choices: { index: number; title: string; price: number | null }[]) => Promise<number[]> };
const HANDLE = /^[a-z0-9-]{3,24}$/;
const CODE = '[A-Z0-9]{4}-[A-Z0-9]{4}(?:-[A-Z0-9]{4})?';
const ID = /^[A-Za-z0-9-]{1,100}$/;
const MONEY = (n: number) => '₦' + n.toLocaleString('en-NG', { maximumFractionDigits: 2 });
const safe = (v: unknown, max = 100) => cleanUserText(v, max).replace(/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069*_~`]/g, '').trim();
const normalized = (s: string) => s.normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{N}\s]/gu, ' ').replace(/\s+/g, ' ').trim();
const path = (base: string, route: string) => {
  const u = new URL(base);
  if (u.protocol !== 'https:' || u.username || u.password || u.search || u.hash || !/^\/?$/.test(u.pathname)) throw new Error('BASE_NOT_READY');
  return new URL(route, u.origin).href;
};
/** sellerId: whose shop the buyer is talking about, so the chat shows in that seller's inbox (shop-desk.ts). */
const scope = (handle: string, sellerId?: string): WaSession => ({ step: 'shop_scope', draft: { handle, ...(sellerId ? { sellerId } : {}) } });
const reply = (text: string, session: WaSession | null = null, extra: Partial<CommerceReply> = {}): CommerceReply => ({ text, session, ...extra });
/** The message a shop's chat link fills in, so the buyer lands in that shop with Cleer. */
export const shopChatText = (name: string, handle: string) => `Hi ${name.slice(0, 40)} · shop ${handle}`;
const FOOTER = RULES.whatsapp.footer;
const unavailable = 'We couldn’t check this right now. Please try again or reply AGENT.';

/** Explicit seller handle, or a product/FAQ follow-up in the existing public seller context.
 * A bare shopping request never searches all Cleer vendors. */
export function commerceRequest(text: string, session: WaSession | null): CommerceRequest | null {
  if (text.length > 300) return null;
  const t = text.normalize('NFKC').trim();
  if (session?.step === 'shop_edit') {
    if (/^(yes|y|yes please|ok|okay|confirm|change it|oya)[.!]*$/i.test(t)) return { kind: 'editAnswer', yes: true, draft: session.draft };
    if (/^(no|n|cancel|leave it|stop it)[.!]*$/i.test(t)) return { kind: 'editAnswer', yes: false };
  }
  if (/^(shop|shop menu|my shop menu)[?.!]*$/i.test(t)) return { kind: 'shopMenu' };
  if (/^pause ava[.!]*$/i.test(t)) return { kind: 'avaPause' };
  if (/^resume( ava)?[.!]*$/i.test(t)) return { kind: 'avaResume' };
  // The ready-made message on a shop's chat link (shopChatText): "Hi Tunde’s Kicks · shop tundes-kicks".
  const hello = /^(?:hi|hello|hey|good (?:morning|afternoon|evening))\b[^\n]{0,60}?\bshop\s+([a-z0-9-]{3,24})[.!?]*$/i.exec(t);
  if (hello) return { kind: 'shop', handle: hello[1].toLowerCase(), query: '', greet: true };
  const match = /^shop\s+([a-z0-9-]{3,24})(?:\s+(.+))?$/i.exec(t);
  if (match) return shopQuery(match[1].toLowerCase(), match[2] ?? '');
  // After "SHOP <seller>": a buyer's words about another seller's shop are never read as a change.
  const edit = session?.step === 'shop_scope' ? null : parseShopEdit(t);
  if (edit) return { kind: 'edit', edit };
  const deal = new RegExp(`^(track|status|follow[ -]?up)\\s+(${CODE})[?.!]*$`, 'i').exec(t);
  if (deal) return { kind: /^follow/i.test(deal[1]) ? 'followup' : deal[1].toLowerCase() as 'track'|'status', code: deal[2].toUpperCase() };
  const promo = /^(?:draft\s+promo|post)\s+(.+)$/i.exec(t);
  if (promo) return { kind: 'promo', query: promo[1] };
  const command = t.toLowerCase().replace(/[?.!]+$/, '').trim();
  const commands: Record<string, 'mine'|'links'|'stock'|'report'|'help'|'setup'> = { 'my shop': 'mine', 'setup shop':'setup', 'set up my shop':'setup', 'how to sell':'setup', 'i wan sell':'setup', 'my payment links': 'links', 'my links': 'links', 'low stock': 'stock', 'sales report': 'report', 'business report': 'report', 'business assistant': 'help' };
  if (command === 'sales report today' || command === 'business report today') return { kind: 'report', period: 'today' };
  if (Object.hasOwn(commands, command)) return { kind: commands[command] };
  const handle = session?.step === 'shop_scope' ? session.draft?.handle : null;
  if (typeof handle === 'string' && HANDLE.test(handle)) {
    const follow = /^(?:product|products|find|i need|i want|i dey find|i wan buy|i wan|una get|you get|show me|looking for|do you have|price of|how much is|how much be)\b\s*(.*)$/i.exec(t);
    if (/^(delivery(?: cost| fee)?|shipping|how much is delivery|how much be delivery|delivery na how much)[?.!]*$/i.test(t)) return shopQuery(handle, 'delivery');
    if (/^(returns|return policy|refund policy)[?.!]*$/i.test(t)) return shopQuery(handle, 'returns');
    if (/^(hours|opening hours|when do you open)[?.!]*$/i.test(t)) return shopQuery(handle, 'hours');
    if (/^(?:my )?budget\b/i.test(t)) return shopQuery(handle, t);
    if (follow) return shopQuery(handle, follow[1].replace(/[?.!]+$/, ''));
  }
  return null;
}

function shopQuery(handle: string, words: string): CommerceRequest {
  const q = words.trim();
  const faq = /^(delivery|returns|hours)$/i.exec(q);
  if (faq) return { kind: 'shop', handle, query: '', faq: faq[1].toLowerCase() as 'delivery'|'returns'|'hours' };
  const b = /(?:^|[,.\s])(?:under|below|(?:my\s+)?budget(?:\s+(?:is|na|of))?)\s+(.+)$/i.exec(q);
  const budget = b ? parseAmount(b[1]) : null;
  return { kind: 'shop', handle, query: b && budget != null ? q.slice(0, b.index).replace(/[,. ]+$/, '').trim() : q, ...(budget != null ? { budget } : b ? { invalidBudget: true } : {}) };
}

/** At most 500 rows, never a table scan. Partial datasets are explicitly labelled. */
async function bounded(query: Query, pages = 5) {
  let token: string | undefined;
  const seen = new Set<string>();
  const rows: Row[] = [];
  for (let i = 0; i < pages; i++) {
    const p = await query(token);
    if (p.errors?.length || !Array.isArray(p.data)) throw new Error('READ_FAILED');
    rows.push(...p.data);
    if (!p.nextToken) return { rows, partial: false };
    if (seen.has(p.nextToken)) throw new Error('PAGINATION_FAILED');
    seen.add(p.nextToken);
    token = p.nextToken;
  }
  return { rows, partial: true };
}
const one = async (query: Query) => {
  const result = await bounded(query, 1);
  return !result.partial && result.rows.length === 1 ? result.rows[0] : null;
};
async function get(model: any, id: string) {
  const p = await model.get({ id });
  if (p.errors?.length) throw new Error('READ_FAILED');
  return p.data ?? null;
}
async function shopByHandle(c: any, handle: string) {
  if (!HANDLE.test(handle)) return null;
  const s = await one(t => c.models.Storefront.storefrontByHandle({ handle }, { limit: 100, nextToken: t }));
  if (!s || s.handle !== handle || s.status !== 'LIVE' || typeof s.ownerId !== 'string' || !s.ownerId) return null;
  const owner = await get(c.models.User, s.ownerId);
  return publicSeller(owner)?.verified && sellerMayAcceptOrders(owner) ? s : null;
}
async function ownShop(c: any, uid: string) {
  const s = await one(t => c.models.Storefront.storefrontByOwner({ ownerId: uid }, { limit: 100, nextToken: t }));
  return s && s.ownerId === uid && HANDLE.test(s.handle) ? s : null;
}
async function items(c: any, s: Row) {
  const result = await bounded(t => c.models.Listing.listingsByStorefront({ storefrontId: s.id }, { limit: 100, nextToken: t }));
  return { ...result, rows: result.rows.filter(l => l.ownerId === s.ownerId && l.storefrontId === s.id && ID.test(l.id)) };
}
function price(l: Row, now: number): number | null {
  if (l.priceKind === 'QUOTE' || typeof l.price !== 'number' || !Number.isFinite(l.price) || l.price <= 0) return null;
  if (typeof l.priceDropAmount === 'number' && Number.isFinite(l.priceDropAmount) && l.priceDropAmount >= 100 &&
      l.priceDropAmount < l.price && Date.parse(l.priceDropEndsAt) > now) return l.priceDropAmount;
  return l.price;
}
function available(l: Row, all: Row[]) {
  if (l.active !== true || (l.stock != null && (!Number.isInteger(l.stock) || l.stock <= 0))) return false;
  if (!Array.isArray(l.bundleItems) || !l.bundleItems.length) return true;
  return l.bundleItems.length <= 20 && l.bundleItems.every((p: Row) => Number.isInteger(p.quantity) && p.quantity > 0 &&
    all.some(x => x.id === p.listingId && x.active === true && (!Array.isArray(x.bundleItems) || x.bundleItems.length === 0) &&
      (x.stock == null || Number.isInteger(x.stock) && x.stock >= p.quantity)));
}
function matching(l: Row, query: string) {
  const words = normalized(query).split(' ').filter(Boolean);
  const hay = normalized([l.title, l.description, l.collection, l.tag].filter(Boolean).join(' '));
  return words.every(w => hay.includes(w));
}
function listingLink(d: CommerceDeps, shop: Row, l: Row) {
  return path(d.base, `/s/${encodeURIComponent(shop.handle)}?${new URLSearchParams({ listing: l.id })}`);
}
async function scopedDeal(c: any, code: string, uid: string) {
  if (!new RegExp(`^${CODE}$`).test(code)) return null;
  const deal = await one(t => c.models.Agreement.listAgreementByShortCode({ shortCode: code }, { limit: 100, nextToken: t }));
  return deal && deal.shortCode === code && roleOf(deal, uid) && deal.status !== 'DRAFT' && ID.test(deal.id) ? deal : null;
}
const SHIPMENT: Record<string, string> = { CREATED:'Awaiting booking', BOOKED:'Delivery booked', PICKED_UP:'Picked up', IN_TRANSIT:'In transit', AT_PARK:'At bus park', OUT_FOR_DELIVERY:'Out for delivery', DELIVERED:'Reported delivered', CONFIRMED:'Delivery confirmed', ISSUE:'Delivery issue', FAILED:'Delivery failed', CANCELLED:'Delivery cancelled', RETURNING:'Returning to seller', RETURNED:'Returned to seller' };
const NOT_FOUND = 'We couldn’t find that deal on your account. Check the code or sign in to the account that owns it.';
const PRIVATE = 'Connect your Cleer account before asking for private transaction or business details. Reply MENU to connect.';
const HELP = '*Cleer business assistant*\nSHOP <seller handle> — view only that seller’s products\nPRODUCT <item> / DELIVERY / RETURNS / HOURS — in a selected shop\nTRACK <deal code> / STATUS <deal code> — your deal only\nSETUP SHOP — get help with seller setup\nOPEN A SHOP / ADD PRODUCT — your shop, here in the chat\nSHOP — your shop menu: change a price or the number left by saying it\nMY SHOP / MY LINKS / LOW STOCK / SALES REPORT (or SALES REPORT TODAY) — your business\nDRAFT PROMO <item> / FOLLOW UP <deal code> — drafts to review and share yourself\nAGENT — human support.';

const SHOP_MENU = (name: string) => [`*${name} · shop menu*`, 'Say what changed and I’ll ask before changing it:',
  '• *white sneakers sold out*', '• *white sneakers 5 left*', '• *canvas bag now 17000*', '',
  '*MY SHOP* — your page and its status', '*LOW STOCK* — items with 0 to 3 left', '*SALES REPORT* — this month, or *SALES REPORT TODAY*',
  '*POST* <item> — a post for your Status, you approve it', '*ADD PRODUCT* — a new item (photos are added in the app)', '*PAUSE AVA* / *RESUME* — you answer buyers yourself, or Ava does'].join('\n');

const promoCard = (post: string) => `*Your post · draft*\n“${post}”\n\nUse it? Nothing is posted until you share it yourself.`;
/** The draft with Approve / Other wording / No. Shared with the chat's answer to "Other wording". */
export const promoButtons = (post: string): WhatsAppInteractive => ({ kind: 'buttons', body: promoCard(post), footer: FOOTER, options: [
  { id: 'wa_pr_ok', title: 'Approve' }, { id: 'wa_pr_alt', title: 'Other wording' }, { id: 'wa_pr_no', title: 'No' }] });

export async function commerceTurn(request: CommerceRequest, uid: string | null, d: CommerceDeps): Promise<CommerceReply> {
  const c = d.client, now = (d.now ?? Date.now)();
  try {
    if (request.kind === 'help') return reply(HELP);
    if (request.kind === 'shop') {
      const s = await shopByHandle(c, request.handle);
      if (!s) return reply('This seller’s shop is not available. Ask the seller for their current Cleer link.');
      const name = safe(s.name) || 'Selected seller';
      const scoped = scope(s.handle, uid === s.ownerId ? undefined : s.ownerId);
      if (uid !== s.ownerId && await d.paused?.(s.id).catch(() => false)) {
        const own = /^\+[1-9]\d{9,14}$/.test(String(s.whatsapp ?? '')) ? `https://wa.me/${String(s.whatsapp).slice(1)}` : '';
        return reply([`*${name}* is answering buyers themselves right now.`, own ? `Message them on WhatsApp: ${own}` : 'They’ll reply soon.',
          `Shop page: ${path(d.base, '/s/' + s.handle)}`, 'Pay only through Cleer, so your money is held safely until you get your order.'].join('\n'), null);
      }
      if (request.faq) {
        const field = { delivery:'deliveryInfo', returns:'returnsInfo', hours:'hours' }[request.faq];
        return reply(`*${name} · ${request.faq}*\n${safe(s[field], 400) || 'The seller has not published this information. Ask them to confirm.'}\n${path(d.base, '/s/' + s.handle)}`, scoped);
      }
      if (request.invalidBudget) return reply('Please enter a valid budget in naira, for example PRODUCT shoes under 35k.', scoped);
      const all = await items(c, s);
      const eligible = all.rows.filter(l => safe(l.title) && available(l, all.rows) &&
        (request.budget == null || (price(l, now) != null && price(l, now)! <= request.budget)));
      let chosen = eligible.filter(l => matching(l, request.query));
      let suggested = false;
      // Semantic suggestions are restricted to up to 30 currently eligible items from this exact seller.
      // The model returns positions only; the backend owns all displayed links, prices and facts.
      const query = safe(request.query, 160);
      if (!chosen.length && query && eligible.length && d.rank) {
        const candidates = eligible.slice(0, 30);
        const picks = await d.rank(query, candidates.map((l,index) => ({ index, title: safe(l.title), price: price(l,now) }))).catch(() => []);
        if (Array.isArray(picks)) chosen = [...new Set(picks.filter(i => Number.isInteger(i) && i >= 0 && i < candidates.length))].slice(0,3).map(i => candidates[i]);
        suggested = chosen.length > 0;
      }
      // Bought in the chat: a fixed price, not an appointment or a pre-order batch (those need the page), not their own.
      const buyable = uid && uid !== s.ownerId ? chosen.slice(0, 5).filter(l => price(l, now) != null && !l.bookingStartsAt && !l.preOrderDeliveryDate)
        .map(l => ({ id: String(l.id), title: safe(l.title, 60), price: price(l, now)! })) : [];
      if (request.greet) {
        return reply([`Hi, I’m Ava, Cleer’s automated assistant for *${name}*. What are you looking for? Tell me the item, and your budget if you have one.`,
          ...(chosen.length ? ['', 'Some of what they have:', ...chosen.slice(0, 5).map(l => `• ${safe(l.title)} — ${price(l, now) == null ? 'ask for a quote' : MONEY(price(l, now)!)}${Number.isInteger(l.stock) && l.stock <= 5 ? ` (${l.stock} left)` : ''}`)] : []),
          '', `Shop page: ${path(d.base, '/s/' + s.handle)}`, 'Your money is held safely until you get your order. Send *AGENT* for a person at Cleer.'].join('\n'), scoped, buyable.length ? { items: buyable } : {});
      }
      const lines = chosen.slice(0, 5).map((l, i) => {
        const amount = price(l, now);
        return `${i + 1}. ${safe(l.title)} — ${amount == null ? 'Ask seller for a quote' : MONEY(amount)}\n${listingLink(d, s, l)}`;
      });
      // The numbers shown are remembered, so ORDER 2 or OFFER 2 15000 (shop-orders.ts) reach the item the buyer saw.
      const shown = chosen.slice(0, 5).map(l => l.id);
      return reply([`*${name} · seller’s own catalog*`, ...(suggested ? ['Possible suggestions from this seller; check details with them.'] : []), ...(lines.length ? lines : ['No matching available items in the records checked.']),
        all.partial || chosen.length > 5 ? 'More items may be available on the seller’s page.' : '',
        path(d.base, '/s/' + s.handle), 'Prices are item prices; delivery and Cleer fees are confirmed at checkout. Availability can change. Reply PRODUCT <item> to search this seller only.',
        d.orders && shown.length ? 'Reply *ORDER 1* (the item’s number) to buy safely here, or *OFFER 1 <your price>* to make the seller an offer.' : ''].filter(Boolean).join('\n\n'),
        shown.length ? { ...scoped, draft: { ...scoped.draft, items: shown } } : scoped, buyable.length ? { items: buyable } : {});
    }
    if (!uid) return reply(PRIVATE);
    if (request.kind === 'track' || request.kind === 'status' || request.kind === 'followup') {
      const a = await scopedDeal(c, request.code, uid);
      if (!a || (request.kind === 'followup' && a.recipientId !== uid)) return reply(NOT_FOUND);
      const url = path(d.base, '/agreements/details/' + a.id);
      if (request.kind === 'followup') {
        if (!['AWAITING_RECIPIENT','AWAITING_FUNDING'].includes(a.status)) return reply('This deal is not waiting for acceptance or payment. Check the deal before contacting the buyer.');
        return reply(`*Follow-up draft — not sent*\nHello! Just checking whether you still want to proceed with our Cleer deal ${a.shortCode}. Please review your deal here: ${url}\n\nReview and share only with the intended buyer if they expect the message. No automatic message was sent.`);
      }
      const status = Object.hasOwn(STATUS_WORDS,a.status) ? STATUS_WORDS[a.status] : 'Check the deal in Cleer';
      if (request.kind === 'status') return reply(`*Deal ${a.shortCode}*\n${status}\n${url}\nPayment is only confirmed through Cleer, not by a screenshot or chat message.`);
      if (!a.activeShipmentId) return reply(`*Delivery ${a.shortCode}*\nNo active delivery is recorded. Deal: ${status}.\n${url}?tab=delivery`);
      const s = await get(c.models.Shipment, a.activeShipmentId);
      if (!s || s.id !== a.activeShipmentId || s.agreementId !== a.id || s.buyerId !== a.senderId || s.sellerId !== a.recipientId || s.returnForDisputeId) return reply(unavailable);
      const at = [s.updatedAt, s.lastPolledAt, s.createdAt].map(Date.parse).filter(Number.isFinite).sort((a,b) => b-a)[0];
      return reply(`*Delivery ${a.shortCode}*\n${Object.hasOwn(SHIPMENT,s.status) ? SHIPMENT[s.status] : 'Check current delivery details'}${Number.isFinite(at) ? '\nRecord updated: '+new Date(at).toISOString() : ''}\n${s.issueOpenAt ? 'A delivery issue is open. Reply AGENT for help.\n' : ''}${url}?tab=delivery\nThis is Cleer’s recorded status, not a live location or guaranteed delivery time.`);
    }
    if (request.kind === 'report') {
      const date = new Date(now + 3600000);
      const from = new Date((request.period === 'today' ? Date.UTC(date.getUTCFullYear(),date.getUTCMonth(),date.getUTCDate()) : Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), 1)) - 3600000).toISOString();
      const until = new Date((request.period === 'today' ? Date.UTC(date.getUTCFullYear(),date.getUTCMonth(),date.getUTCDate()+1) : Date.UTC(date.getUTCFullYear(), date.getUTCMonth()+1, 1)) - 3600000).toISOString();
      const result = await bounded(t => c.models.Agreement.agreementsBySellerAndDate({ recipientId: uid, createdAt: { between: [from, until] } }, { limit: 100, nextToken: t }));
      const rows = [...new Map(result.rows.filter(a => a.recipientId === uid && a.status !== 'DRAFT' && a.createdAt >= from && a.createdAt < until && ID.test(a.id)).map(a => [a.id,a])).values()];
      const count = (...states: string[]) => rows.filter(a => states.includes(a.status)).length;
      const waiting = count('AWAITING_RECIPIENT','AWAITING_FUNDING'), held = count('FUNDED','IN_PROGRESS','READY_FOR_RELEASE'), complete = count('RELEASED'), problems = count('DISPUTED');
      const kobo = rows.filter(a => a.currency === 'NGN' && typeof a.amount === 'number' && a.amount > 0)
        .map(a => Math.round(a.amount*100)).filter(Number.isSafeInteger).reduce((sum,n)=>sum+n,0);
      const pendingRows = rows.filter(a => ['AWAITING_RECIPIENT','AWAITING_FUNDING'].includes(a.status) && typeof a.shortCode === 'string' && new RegExp(`^${CODE}$`).test(a.shortCode));
      const tips = [waiting ? 'Review outstanding deals and share a follow-up only when expected.' : '', held ? 'Review delivery progress for funded deals.' : '', problems ? 'Prioritize open disputes with Cleer support.' : ''].filter(Boolean);
      return reply([`*Your sales activity · ${date.toISOString().slice(0, request.period === 'today' ? 10 : 7)} (Lagos)*`, result.partial ? 'Partial report: first 500 indexed records only.' : request.period === 'today' ? 'Recorded deals created today.' : 'Recorded deals created this month.',
        `Deals: ${rows.length}\nAwaiting acceptance/payment: ${waiting}\nFunded/in progress: ${held}\nCompleted: ${complete}\nDisputed: ${problems}\nOther statuses: ${rows.length-waiting-held-complete-problems}`,
        Number.isSafeInteger(kobo) ? `Gross NGN deal value (including unpaid/cancelled deals): ${MONEY(kobo/100)}` : 'Gross value unavailable.',
        'These are deal counts, not bank balances, cash received, revenue or profit.', ...(pendingRows.length ? [`Outstanding codes (up to 5): ${pendingRows.slice(0,5).map(a=>a.shortCode).join(', ')}. Reply FOLLOW UP <code> to draft a reminder.`] : []), ...tips].join('\n'));
    }
    const user = await get(c.models.User, uid);
    if (request.kind === 'links') {
      if (!sellerMayAcceptOrders(user)) return reply('Payment links are unavailable. Contact Cleer support.');
      const result = await bounded(t => c.models.PaymentLink.paymentLinksByOwner({ ownerId: uid }, { sortDirection:'DESC',limit:100,nextToken:t }));
      const links = result.rows.filter(l => l.ownerId === uid && l.active === true && payCodeOpen(l.guardState) && HANDLE.test(l.handle) && /^[a-z0-9-]{1,80}$/i.test(l.slug) && safe(l.title)).slice(0,5);
      return reply(['*Your active payment links*', ...links.map(l => `${safe(l.title)}\n${path(d.base, `/p/${l.handle}/${l.slug}`)}`), links.length ? 'Checkout verifies the current price and eligibility.' : 'No open links in the records checked. Create one in Cleer.', result.partial ? 'Partial list.' : 'Up to five links shown.'].join('\n\n'));
    }
    const s = await ownShop(c, uid);
    if (request.kind === 'setup') {
      if (!user || !sellerMayAcceptOrders(user)) return reply('Open Cleer to review your account and required identity checks. Do not send NIN, BVN, OTP or bank details in this chat. Reply AGENT for support.');
      if (!s) return reply('Your next step: open Cleer, set up your seller profile and payout account, then create a payment link for your existing buyer. A seller page is optional. No monthly subscription is required for the protected transaction flow. '+path(d.base,'/'));
      const all=await items(c,s);
      const tasks=[!publicSeller(user)?.verified?'Complete identity verification in Cleer.':'',!s.logoKey?'Add a seller photo or logo.':'',!s.city?'Add your dispatch area.':'',!all.rows.some(l=>l.active)?'Add your first product or service.':'',s.status!=='LIVE'?'Review and publish your page when eligible.':'Share your own link with your existing customers.'].filter(Boolean);
      return reply('*Your seller setup*\n'+tasks.map((t,i)=>`${i+1}. ${t}`).join('\n')+'\nOpen Cleer: '+path(d.base,'/')+'\nNo sensitive details in chat.');
    }
    if (request.kind === 'editAnswer' && !request.yes) return reply('OK, nothing was changed.');
    if (!s && request.kind === 'shopMenu') {
      const body = '*You don’t have a shop yet*\nOpen one here in the chat: a name, then your products. It takes two minutes.';
      return reply(body, null, { interactive: { kind: 'buttons', body, footer: FOOTER, options: [{ id: 'wa_o_start', title: 'Open a shop' }, { id: 'wa_menu', title: 'Main menu' }] } });
    }
    if (!s) return reply('No shop is linked to your account. Send *OPEN A SHOP* to open one here, or use your deal and payment links.');
    if (request.kind === 'shopMenu') {
      const name = safe(s.name) || s.handle;
      return reply(SHOP_MENU(name), null, { interactive: { kind: 'list', body: `*${name} · shop menu*\nChoose below, or just say what changed, like *white sneakers sold out* or *canvas bag now 17000*.`,
        button: 'Shop menu', footer: FOOTER, sections: [{ title: 'Your shop', options: [
          { id: 'wa_o_add', title: 'Add product', description: 'Name, price and how many' },
          { id: 'wa_sh_change', title: 'Change price or stock', description: 'Say it in plain words' },
          { id: 'wa_sh_share', title: 'Share shop link', description: 'For your Status and buyers' },
          ...(s.status !== 'LIVE' && s.status !== 'SUSPENDED' ? [{ id: 'wa_o_open', title: 'Open my shop', description: 'Put it live for buyers' }] : []),
          { id: 'wa_sh_low', title: 'Low stock', description: 'Items with 0 to 3 left' },
          { id: 'wa_sh_report', title: 'Sales report', description: 'This month' },
          { id: 'wa_sh_post', title: 'Write a post', description: 'For your Status, you approve it' },
          ...(d.inviteSeller ? [inviteSellerOption()] : []),
          ...(d.setPaused ? [await d.paused?.(s.id).catch(() => false) ? { id: 'wa_sh_resume', title: 'Resume Ava', description: 'Answer buyers again' } : { id: 'wa_sh_pause', title: 'Pause Ava', description: 'You answer buyers yourself' }] : [])] }] } });
    }
    if (request.kind === 'avaPause' || request.kind === 'avaResume') {
      if (!d.setPaused) return reply('Pausing isn’t available yet.');
      await d.setPaused(s.id, request.kind === 'avaPause');
      return reply(request.kind === 'avaPause'
        ? `*Ava is paused for ${safe(s.name) || s.handle}.*\nBuyers who message Cleer about your shop are told you’ll reply yourself${/^\+[1-9]\d{9,14}$/.test(String(s.whatsapp ?? '')) ? ', with your WhatsApp number from your shop' : ''}. Send *RESUME* to turn her back on.`
        : '*Ava is back on.* She answers buyers about your shop again.');
    }
    if (request.kind === 'editAnswer') return reply(await applyShopEdit(c, uid, s.id, request.draft, user?.completedCount, now));
    if (request.kind === 'mine') return reply(`*Your seller page*\n${safe(s.name) || s.handle}\nStatus: ${['LIVE','DRAFT','PAUSED','SUSPENDED'].includes(s.status) ? s.status : 'Check in Cleer'}\n${s.status === 'LIVE' && sellerMayAcceptOrders(user) && publicSeller(user)?.verified ? path(d.base,'/s/'+s.handle)+'\nTell customers to message Cleer: SHOP '+s.handle+ (/^[1-9]\d{9,14}$/.test(d.chatNumber ?? '') ? '\nShare seller assistant: https://wa.me/'+d.chatNumber+'?'+new URLSearchParams({text:'SHOP '+s.handle}) : '') : 'Publish and verify your page before sharing.'}`);
    const all = await items(c, s);
    if (request.kind === 'edit') { const r = proposeShopEdit(request.edit, all.rows, all.partial, user?.completedCount, now); return reply(r.text, r.session); }
    if (request.kind === 'stock') {
      const low = all.rows.filter(l => l.active === true && Number.isInteger(l.stock) && l.stock >= 0 && l.stock <= 3 && safe(l.title));
      return reply(['*Your low-stock listings (0–3)*', ...low.slice(0,10).map(l => `${safe(l.title)}: ${l.stock} left`), !low.length ? 'None in the records checked.' : 'Review stock in your seller dashboard.', all.partial || low.length>10 ? 'Partial list.' : ''].filter(Boolean).join('\n'));
    }
    if (request.kind !== 'promo') return reply(HELP);
    if (s.status !== 'LIVE' || !sellerMayAcceptOrders(user) || !publicSeller(user)?.verified) return reply('Your shop must be live and eligible before drafting a promotion.');
    const hits = all.rows.filter(l => safe(l.title) && available(l,all.rows) && matching(l,request.query));
    if (hits.length !== 1 || all.partial) return reply('Please use a unique item name from your own shop. No promotion has been drafted for an ambiguous or unavailable item.');
    const l = hits[0], amount = price(l,now), title = safe(l.title);
    const tone = await d.tone?.(title).catch(() => 'concise' as const);
    const at = amount == null ? '' : `, ${MONEY(amount)}`, link = listingLink(d, s, l);
    // Three wordings; the seller approves one or asks for another (prototype v2, chat 16). Nothing is posted for them:
    // a business can't post to someone's Status, so the approved post comes as a message to forward.
    const posts = [`Hi! ${title}${at} is in stock now. Order here and pay safely through Cleer: ${link}`,
      `${title}${at}. Pay safely through Cleer, your money is held until you get it: ${link}`,
      `Now available: ${title}${at}. Your payment is held safely until delivery. Order: ${link}`];
    const i = tone === 'friendly' ? 0 : tone === 'professional' ? 2 : 1;
    return reply(promoCard(posts[i]), { step: 'promo_draft', draft: { posts, i } }, { interactive: promoButtons(posts[i]) });
  } catch { return reply(unavailable); }
}
