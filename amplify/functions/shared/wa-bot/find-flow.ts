import type { Outgoing } from './assistant';
import { naira } from './deals';
import type { WaSession } from './store';
import { spokenPlace, splitSpokenSearch } from '../voice-search';
import { RULES } from '../rules';

/**
 * Find a product by typing in the Cleer WhatsApp chat: "find iPhone 13 in Ikeja", "I dey find bone straight wig for
 * Lekki". The same search as Find a product in the app answers, and each item comes with the link that starts its
 * checkout on Cleer. Nothing is bought or paid in chat: the buyer taps the link and pays on Cleer as usual.
 */
export const WA_FIND = RULES.whatsapp.find;

export type FoundItem = {
  name: string; handle: string; city?: string | null; product?: string | null; listingId?: string | null;
  price?: number | null; salePrice?: number | null; match?: string; delivery?: string[]; pickup?: boolean;
};
export interface FindDeps {
  /** Splits what was typed into the item and the place. Without it the plain rule (shared/voice-search.ts) is used. */
  parse?(userId: string, text: string): Promise<{ product: string; city: string | null }>;
  /** The catalogue search (shared/nearby-search.ts). `outside` is how many shops outside Cleer were also found. */
  search(userId: string, product: string, city: string): Promise<{ sellers: FoundItem[]; outside: number }>;
}

const START = /^(?:find|search(?:\s+for)?|look\s+for)\b[\s:,-]*/i;
// The same openers the spoken search understands, including speech-to-text spellings of the Pidgin "dey".
const WANT = /^(?:(?:abeg|i\s+beg|please)[,\s]+)?(?:i\s+(?:dey|de|day)\s+(?:find|look\s+for)|i\s+want(?:\s+to)?\s+buy|i\s+need\s+(?:an?\s+|some\s+)?\S|i'?m\s+looking\s+for|i\s+am\s+looking\s+for|looking\s+for|find\s+me|where\s+(?:i\s+fit|can\s+i)\s+(?:buy|get))\b/i;

const NOT_SHOPPING = /\b(help|deal|deals|refund|money|payment|paid|pay|account|agent|support|password|pin|code|receipt|delivery|rider|dispute|problem|complain|complaint)\b/i;

/** What to search for when a typed message asks to find something; '' for the bare word "find"; null when it does not. */
export function findRequest(text: string): string | null {
  const t = text.replace(/\s+/g, ' ').trim();
  if (t.length > 200) return null;
  if (START.test(t)) return t.replace(START, '').trim();
  // "I need help with my deal" is a request for help, not for something to buy.
  return WANT.test(t) && !NOT_SHOPPING.test(t) ? t : null;
}

const ASK_ITEM = '*Find a product*\nWhat are you looking for, and where?\n\nFor example: _iPhone 13 in Ikeja_';
const askArea = (product: string) => `*Where should I look for “${product}”?*\nReply with your area or city, for example _Ikeja_ or _Wuse_.`;
export const FIND_HINT = 'To find something to buy, reply *FIND* and what you want, for example _FIND iPhone 13 in Ikeja_.';

const HOW: Record<string, string> = { COURIER: 'courier', RIDER: 'shop’s rider', BUS: 'bus park', MEETUP: 'meet up' };
function getIt(item: FoundItem) {
  const ways = [...new Set([...(item.delivery ?? []).flatMap(m => HOW[m] ? [HOW[m]] : []), ...(item.pickup ? ['pick up'] : [])])];
  return ways.length ? ways.slice(0, 3).join(', ') : '';
}

/** One search answered as chat messages. `link` builds a full Cleer address from a path and throws when the site is not set. */
export function findResults(product: string, city: string, found: { sellers: FoundItem[]; outside: number }, link: (path: string) => string): string {
  const all = `/nearby?${new URLSearchParams({ q: product, area: city })}`;
  const items = found.sellers.filter(s => typeof s.listingId === 'string' && s.product);
  if (!items.length) {
    return [`*Nothing on Cleer yet for “${product}” near ${city}*`,
      found.outside > 0 ? `We found ${found.outside} ${found.outside === 1 ? 'shop' : 'shops'} outside Cleer that may have it. See them and ask each one here:` : 'Open the search in Cleer to see shops outside Cleer that may have it, and ask them:',
      link(all), '', 'Reply *FIND* and another item or area to search again.'].join('\n');
  }
  const shown = items.slice(0, WA_FIND.shown);
  const lines = [`*Found on Cleer: “${product}” near ${city}*`, ''];
  shown.forEach((s, i) => {
    const price = s.salePrice ?? s.price;
    const how = getIt(s);
    // Opens the shop with this item in front; the buyer taps Buy safely there.
    const buy = `/s/${s.handle}?${new URLSearchParams({ listing: s.listingId! })}`;
    lines.push(`${i + 1}. *${String(s.product).slice(0, 80)}*${price ? ` · ${naira(price)}` : ''}${s.match === 'similar' ? ' (similar item)' : ''}`,
      `${s.name}${s.city ? `, ${s.city}` : ''}${how ? ` · ${how}` : ''}`, `Buy safely: ${link(buy)}`, '');
  });
  if (items.length > shown.length || found.outside > 0) lines.push(`See all results: ${link(all)}`, '');
  lines.push('_Your payment is held safely until you confirm you got it. Only pay on the Cleer link._');
  return lines.join('\n');
}

/**
 * One turn of finding a product. `words` is what to search for ('' to be asked), from a typed request, the menu, or
 * an answer to "What are you looking for?" / "Where should I look?".
 */
export async function findTurn(userId: string, words: string, session: WaSession | null, d: FindDeps,
  link: (path: string) => string): Promise<{ out: Outgoing[]; session: WaSession | null }> {
  const said = words.replace(/\s+/g, ' ').trim();
  let product = '', city: string | null = null;
  if (session?.step === 'f_area' && typeof session.draft?.product === 'string') {
    product = session.draft.product;
    city = spokenPlace(said);
    if (!city) return { out: [{ text: askArea(product) }], session };
  } else {
    if (said.length < 2) return { out: [{ text: ASK_ITEM }], session: { step: 'f_item' } };
    const fallback = splitSpokenSearch(said);
    const parsed = d.parse ? await d.parse(userId, said).catch(() => fallback) : fallback;
    product = (parsed.product || '').trim().slice(0, 100);
    city = parsed.city ? parsed.city.trim().slice(0, 60) : null;
    if (product.length < 2) return { out: [{ text: ASK_ITEM }], session: { step: 'f_item' } };
    if (!city) return { out: [{ text: askArea(product) }], session: { step: 'f_area', draft: { product } } };
  }
  try {
    const found = await d.search(userId, product, city);
    return { out: [{ text: findResults(product, city, found, link) }], session: null };
  } catch (e: any) {
    const [code, message] = String(e?.message ?? '').split('|');
    if (code === 'WHATSAPP_ASSISTANT_NOT_READY') throw e;
    return { out: [{ text: message && message.length < 160 ? message : 'We couldn’t search just now. Please try again in a moment.' }], session: null };
  }
}
