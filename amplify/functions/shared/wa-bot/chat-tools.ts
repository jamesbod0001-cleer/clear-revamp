import type { WaSession } from './store';

/**
 * Short keyword tools for a connected (linked) customer, each a thin door onto a service the app already has:
 *   ALL (or MENU ALL, COMMANDS, "wetin I fit do") — every thing the chat can do, grouped, with the word to send
 *   PICKUP — the seller's 4-digit rider pickup code, exactly as the app's delivery screen shows it (delivery-action get)
 *   DAILY ON / DAILY OFF — the seller's 8pm summary (daily-summary.ts)
 *   AVA OFF / AVA ON — pause or resume the seller's own WhatsApp assistant line (vendorAiAction pause / resume)
 *   POSTS, APPROVE <n>, SKIP <n> — the growth agent's drafted posts (vendor-ai campaigns). Cleer staff still review
 *     every post before it is sent: APPROVE only records the seller's yes.
 * Nothing here moves money. English replies; Pidgin keywords are understood where people use them.
 */
export type ToolsRequest =
  | { kind: 'index' } | { kind: 'pickup' } | { kind: 'daily'; on: boolean } | { kind: 'ava'; on: boolean }
  | { kind: 'posts' } | { kind: 'post'; approve: boolean; n: number };

export interface ToolsDeps {
  /** Pickup codes for the seller's deals with a booked rider, read through the app's own delivery screen (as the seller). */
  pickupCodes?(userId: string): Promise<{ shortCode: string; item: string; code: string }[]>;
  daily?(userId: string, on: boolean): Promise<void>;
  /** vendorAiAction, as this seller (the owner always comes from the account, never from the chat). */
  vendor?(userId: string, action: string, payload?: Record<string, unknown>): Promise<any>;
}
/** What else the chat can do in this environment, so the index only lists what works. */
export type Features = { sell: boolean; bank: boolean; find: boolean; commerce: boolean; pay: boolean; rider: boolean; photo: boolean; offers: boolean; tools: ToolsDeps };

export function toolsRequest(text: string): ToolsRequest | null {
  const t = text.normalize('NFKC').trim().replace(/[.!?]+$/, '').replace(/\s+/g, ' ').toLowerCase();
  if (t.length > 40) return null;
  if (/^(all|menu all|all commands|commands|keywords|help all|everything|wetin i fit do|wetin i go fit do|wetin una dey do)$/.test(t)) return { kind: 'index' };
  if (/^(pickup|pick up|pickup code|pick up code|my pickup code|rider code|code for rider|wetin be pickup code)$/.test(t)) return { kind: 'pickup' };
  const daily = /^daily (on|off)$/.exec(t);
  if (daily) return { kind: 'daily', on: daily[1] === 'on' };
  const ava = /^(?:ava (on|off)|(pause|stop|resume|start) ava)$/.exec(t);
  if (ava) return { kind: 'ava', on: ava[1] ? ava[1] === 'on' : ['resume', 'start'].includes(ava[2]) };
  if (/^(posts|my posts|drafts|growth posts)$/.test(t)) return { kind: 'posts' };
  const post = /^(approve|skip) (\d{1,2})$/.exec(t);
  if (post) return { kind: 'post', approve: post[1] === 'approve', n: Number(post[2]) };
  return null;
}

const line = (word: string, what: string) => `• *${word}* — ${what}`;

/** The ALL index: every keyword this chat answers here, grouped. Only what is switched on in this environment. */
export function indexText(f: Features) {
  const selling = [
    ...(f.sell ? [line('SELL', 'sell something: item and price in one message'), line('I sold shoes for 35k to 0803…', 'a sale in your own words')] : []),
    ...(f.photo ? [line('a photo + caption', 'add a shop item: send a photo with “Ankara dress 25000 5”')] : []),
    ...(f.tools.pickupCodes ? [line('PICKUP', 'your 4-digit code to show the rider')] : []),
    ...(f.offers ? [line('ACCEPT / COUNTER 20000 / DECLINE', 'answer a buyer’s offer on your item')] : []),
  ];
  const buying = [
    line('MENU → My deals', 'see your deals, pay, confirm delivery'),
    line('a deal code', 'like ABCD-1234: see that deal and what to do next'),
    ...(f.find ? [line('find iPhone 13 in Ikeja', 'search shops on Cleer')] : []),
    ...(f.commerce ? [line('SHOP <handle>', 'see one shop’s items'), ...(f.offers ? [line('ORDER 2 / OFFER 2 15000', 'after SHOP: order item 2, or offer a price')] : [])] : []),
    line('RATE 5', 'rate your last finished deal'),
  ];
  const shop = [
    ...(f.commerce ? [line('SHOP', 'your shop menu: change a price or how many are left'), line('MY SHOP / MY LINKS / LOW STOCK', 'your page, payment links, items running out'),
      line('SALES REPORT', 'this month, or SALES REPORT TODAY')] : []),
    ...(f.tools.daily ? [line('DAILY ON / DAILY OFF', 'a summary at 8pm on days you sell')] : []),
    ...(f.tools.vendor ? [line('AVA OFF / AVA ON', 'pause or resume your own shop assistant line'), line('POSTS', 'posts Ava drafted; APPROVE 1 or SKIP 1')] : []),
    ...(f.bank ? [line('BANK', 'where Cleer pays you')] : []),
    line('ID', 'confirm who you are (secure page)'),
  ];
  const rider = f.rider ? [line('RIDER', 'your delivery job, if a seller gave you one')] : [];
  const help = [line('PROBLEM', 'something wrong with a deal: we pause the payment'), line('AGENT', 'a person at Cleer replies here'),
    line('STOP / START', 'offers and reminders off or on'), line('DISCONNECT', 'unlink this number'), line('MENU', 'the main buttons')];
  const group = (title: string, rows: string[]) => rows.length ? [`*${title}*`, ...rows, ''] : [];
  return ['*Everything you can do here*', '',
    ...group('Selling', selling), ...group('Buying', buying), ...group('Your shop', shop), ...group('Riders', rider), ...group('Help', help),
    '_Cleer never asks for your PIN, card or a code in chat._'].join('\n');
}

const SELLER_ONLY = 'This is for sellers with a Cleer shop. Reply *SETUP SHOP* to start, or *ALL* to see what you can do.';
const failText = (e: any, fallback: string) => {
  const m = /^[A-Z_]+\|(.{1,200})$/s.exec(String(e?.message ?? ''));
  return m && !/^[A-Z_]+$/.test(m[1]) ? m[1] : fallback;
};
const VENDOR_WORDS: Record<string, string> = {
  NO_CONNECTION: 'You don’t have your own shop assistant line yet. Set it up in Cleer: My shop → WhatsApp business assistant.',
  CONNECTION_NOT_ACTIVE: 'Your shop assistant line is not switched on. Cleer switches it on after checking your number.',
  NOT_PAUSED_BY_YOU: 'Cleer paused your shop assistant line, so only Cleer can switch it back on. Reply *AGENT* to ask why.',
  CAMPAIGN_NOT_FOUND: 'That post is no longer waiting. Send *POSTS* to see the list again.',
  CAMPAIGN_NOT_PENDING: 'That post is no longer waiting. Send *POSTS* to see the list again.',
  SELLER_NOT_ELIGIBLE: 'Your shop must be live and your ID verified for this. Reply *SETUP SHOP*.',
};
const vendorFail = (e: any) => VENDOR_WORDS[String(e?.message ?? '').split('|')[0]] ?? failText(e, 'That didn’t go through. Try again in a minute, or reply *AGENT*.');

export async function toolsTurn(r: ToolsRequest, userId: string, session: WaSession | null, f: Features, now = Date.now())
  : Promise<{ text: string; session: WaSession | null }> {
  const keep = session;
  const d = f.tools;
  if (r.kind === 'index') return { text: indexText(f), session: keep };
  if (r.kind === 'pickup') {
    if (!d.pickupCodes) return { text: 'Open the delivery in the Cleer app to see your pickup code.', session: keep };
    let codes: Awaited<ReturnType<NonNullable<ToolsDeps['pickupCodes']>>>;
    try { codes = await d.pickupCodes(userId); } catch { return { text: 'I couldn’t check your deliveries just now. Open the delivery in Cleer, or try again in a minute.', session: keep }; }
    if (!codes.length) return { text: '*No pickup code right now.*\nA code is made once a rider is booked for one of your sales. I’ll show it here when you send *PICKUP* again.', session: keep };
    return { text: ['*Your pickup code' + (codes.length > 1 ? 's' : '') + '*', ...codes.map(c => `${c.shortCode} · ${c.item}: *${c.code}*`), '',
      'Show it to the rider only when they collect the item, never before. Nobody from Cleer will ask you for it.'].join('\n'), session: keep };
  }
  if (r.kind === 'daily') {
    if (!d.daily) return { text: 'Daily summaries aren’t available yet. Send *SALES REPORT TODAY* any time.', session: keep };
    await d.daily(userId, r.on);
    return { text: r.on ? '*Daily summary on.* On days you sell, I’ll send you a summary here at 8pm: orders, money held, money paid out and items running low. Send *DAILY OFF* to stop.'
      : '*Daily summary off.* Send *DAILY ON* to turn it back on, or *SALES REPORT TODAY* any time.', session: keep };
  }
  if (!d.vendor) return { text: SELLER_ONLY, session: keep };
  if (r.kind === 'ava') {
    try { await d.vendor(userId, r.on ? 'resume' : 'pause'); }
    catch (e) { return { text: vendorFail(e), session: keep }; }
    return { text: r.on ? '*Ava is back on* for your shop line. She answers buyers about your items again. Send *AVA OFF* to pause her.'
      : '*Ava is paused* on your shop line. Buyers’ messages wait for you, and no posts are sent. Send *AVA ON* to turn her back on.', session: keep };
  }
  if (r.kind === 'posts') {
    let rows: any[];
    try { rows = ((await d.vendor(userId, 'status'))?.campaigns ?? []) as any[]; } catch (e) { return { text: vendorFail(e), session: keep }; }
    const pending = rows.filter(c => c?.status === 'DRAFT' && typeof c.id === 'string' && Date.parse(c.dueAt) > now)
      .sort((a, b) => String(a.dueAt).localeCompare(String(b.dueAt))).slice(0, 9);
    if (!pending.length) return { text: '*No posts waiting.* When Ava drafts a post for your shop, it shows here for you to approve or skip.', session: keep };
    const when = (iso: string) => new Date(Date.parse(iso)).toLocaleString('en-NG', { timeZone: 'Africa/Lagos', dateStyle: 'medium', timeStyle: 'short' });
    return { text: ['*Posts waiting for you*', ...pending.map((c, i) => `*${i + 1}.* ${String(c.preview ?? '').slice(0, 200)}\n_${c.kind === 'OFFER' ? 'Offer' : 'Reminder'} · ${when(c.dueAt)}${c.sellerApprovedAt ? ' · you approved; waiting on Cleer review' : ''}_`), '',
      'Reply *APPROVE 1* or *SKIP 1*. Cleer checks every post before it goes out.'].join('\n\n'),
      session: { step: 'menu', options: keep?.options, draft: { posts: pending.map(c => c.id) } } };
  }
  const ids: unknown = session?.draft?.posts;
  const id = Array.isArray(ids) ? ids[r.n - 1] : undefined;
  if (typeof id !== 'string') return { text: 'Send *POSTS* first to see the list, then *APPROVE 1* or *SKIP 1*.', session: keep };
  try { await d.vendor(userId, r.approve ? 'sellerApprove' : 'cancel', { id }); }
  catch (e) { return { text: vendorFail(e), session: keep }; }
  return { text: r.approve ? `*Approved post ${r.n}.* It’s now waiting on Cleer review, and goes out at its time once Cleer approves it.`
    : `*Skipped post ${r.n}.* It won’t be sent.`, session: keep };
}
