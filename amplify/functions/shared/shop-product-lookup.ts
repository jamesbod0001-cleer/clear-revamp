import { lookup } from 'node:dns/promises';
import { isIP } from 'node:net';
import { createHash } from 'node:crypto';
import { GetSecretValueCommand, SecretsManagerClient } from '@aws-sdk/client-secrets-manager';
import { cacheGet, cachePut } from './small-cache';
import { withinRateLimit } from './rate-limit';

/**
 * Ava looks for the exact product at a shop that is not on Cleer: on the shop's own website, and (once Meta has
 * approved Cleer's app, see META_LOOKUP_ENABLED) in its public Instagram and Facebook posts, read through Meta's
 * official API only. WhatsApp offers no way to read another business's catalogue, so the app links to it instead.
 *
 * Everything shown comes from the page itself: a product is picked by matching the buyer's words, never written by a
 * model, so nothing can be invented and text on a page can't steer anything.
 */
export type FoundProduct = { source: 'website' | 'instagram' | 'facebook'; title: string; price: number | null; imageUrl: string | null; link: string };
export type ShopLinks = { website?: string; instagram?: string; facebook?: string };
type Candidate = { title: string; price: number | null; imageUrl: string | null; link: string };
type Fetcher = typeof fetch;
type Resolver = (host: string) => Promise<string[]>;

export const SHOP_LOOKUP = { maxShops: 5, totalMs: 8000, pageMs: 3000, maxBytes: 300_000, maxPages: 3, perUserDay: 60, globalPerDay: 3000, keepSec: 86_400 } as const;
const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };

/** Where a shop's Google "website" really points: many Nigerian shops list their Instagram or Facebook page there. */
export function classifyLink(raw: unknown): ShopLinks {
  if (typeof raw !== 'string') return {};
  let u: URL;
  try { u = new URL(raw.trim()); } catch { return {}; }
  if (u.protocol !== 'https:' && u.protocol !== 'http:') return {};
  const host = u.hostname.toLowerCase().replace(/^www\./, ''), first = u.pathname.split('/').filter(Boolean)[0] ?? '';
  if (host === 'instagram.com' || host.endsWith('.instagram.com')) return /^[A-Za-z0-9._]{1,30}$/.test(first) && !['p', 'reel', 'explore', 'stories'].includes(first) ? { instagram: first } : {};
  if (host === 'facebook.com' || host.endsWith('.facebook.com') || host === 'fb.com') return /^[A-Za-z0-9.-]{2,80}$/.test(first) && !['profile.php', 'groups', 'people', 'share', 'pages'].includes(first) ? { facebook: first } : {};
  // Chat and link-in-bio pages hold no products.
  if (/(^|\.)(wa\.me|whatsapp\.com|linktr\.ee|bit\.ly|tiktok\.com|x\.com|twitter\.com|youtube\.com|google\.com|jiji\.ng|jumia\.com\.ng)$/.test(host)) return {};
  return { website: `https://${u.host}${u.pathname === '/' ? '' : u.pathname}`.slice(0, 300) };
}

const PRIVATE_V4 = [/^0\./, /^10\./, /^127\./, /^169\.254\./, /^172\.(1[6-9]|2\d|3[01])\./, /^192\.168\./, /^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\./, /^192\.0\.0\./, /^198\.1[89]\./, /^(22[4-9]|2[3-5]\d)\./];
/** True for an address on the public internet. Anything private, local, link-local or odd is refused. */
export function publicAddress(ip: string): boolean {
  const kind = isIP(ip);
  if (kind === 4) return !PRIVATE_V4.some(r => r.test(ip));
  if (kind === 6) {
    const v = ip.toLowerCase();
    if (v.startsWith('::ffff:')) return publicAddress(v.slice(7));
    return !(v === '::' || v === '::1' || v.startsWith('fc') || v.startsWith('fd') || v.startsWith('fe8') || v.startsWith('fe9') || v.startsWith('fea') || v.startsWith('feb') || v.startsWith('ff'));
  }
  return false;
}
const resolveAll: Resolver = async host => (await lookup(host, { all: true })).map(a => a.address);

/**
 * Reads one public web page. https on the usual port only, never an address inside a network, redirects followed by
 * hand (each one checked the same way), a time limit and a size cap. Null when anything is off.
 */
export async function safeGet(raw: string, request: Fetcher = fetch, resolve: Resolver = resolveAll, timeoutMs: number = SHOP_LOOKUP.pageMs): Promise<{ url: string; type: string; body: string } | null> {
  let url = raw;
  const signal = AbortSignal.timeout(timeoutMs);
  try {
    for (let hop = 0; hop < 4; hop++) {
      const u = new URL(url);
      if (u.protocol !== 'https:' || (u.port && u.port !== '443') || u.username || u.password || isIP(u.hostname.replace(/^\[|\]$/g, ''))) return null;
      const addresses = await resolve(u.hostname);
      if (!addresses.length || !addresses.every(publicAddress)) return null;
      const r = await request(u, { redirect: 'manual', signal, headers: { 'User-Agent': 'Mozilla/5.0 (compatible; ShopProductCheck/1.0)', Accept: 'text/html,application/json;q=0.9', 'Accept-Language': 'en' } });
      if (r.status >= 300 && r.status < 400) {
        const next = r.headers.get('location');
        if (!next) return null;
        url = new URL(next, u).toString();
        continue;
      }
      if (!r.ok) return null;
      const type = (r.headers.get('content-type') ?? '').toLowerCase();
      if (!/text\/html|application\/(json|xhtml)|text\/plain/.test(type)) return null;
      const reader = r.body?.getReader();
      if (!reader) return null;
      const chunks: Uint8Array[] = [];
      let size = 0;
      while (size < SHOP_LOOKUP.maxBytes) {
        const { done, value } = await reader.read();
        if (done) break;
        chunks.push(value);
        size += value.length;
      }
      await reader.cancel().catch(() => undefined);
      return { url: u.toString(), type, body: Buffer.concat(chunks).subarray(0, SHOP_LOOKUP.maxBytes).toString('utf8') };
    }
  } catch { /* Slow, down or refused: nothing found there. */ }
  return null;
}

const decode = (v: string) => v.replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#0?39;|&apos;/g, '\'').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&#8211;|&ndash;/g, '–').replace(/&nbsp;/g, ' ');
const plain = (v: unknown, max: number) => typeof v === 'string' ? decode(v.replace(/<[^>]*>/g, ' ')).replace(/[\u0000-\u001f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, max) : '';
const priceOf = (v: unknown): number | null => {
  const n = typeof v === 'number' ? v : typeof v === 'string' ? Number(v.replace(/[^\d.]/g, '')) : NaN;
  return Number.isFinite(n) && n >= 50 && n < 1_000_000_000 ? Math.round(n) : null;
};
/** A link or picture address from a page, made absolute. https only; anything else is dropped. */
function absolute(v: unknown, base: string): string | null {
  if (typeof v !== 'string' || !v.trim()) return null;
  try {
    const u = new URL(decode(v.trim()), base);
    return u.protocol === 'https:' && !u.username ? u.toString().slice(0, 500) : null;
  } catch { return null; }
}

/** Products named on a page: its structured product data first, then the page's own title card, then product links. */
export function candidatesFromHtml(html: string, pageUrl: string): Candidate[] {
  const out: Candidate[] = [];
  const add = (title: unknown, price: unknown, image: unknown, link: unknown) => {
    const t = plain(title, 140), l = absolute(link, pageUrl) ?? pageUrl;
    if (t.length >= 3 && out.length < 80) out.push({ title: t, price: priceOf(price), imageUrl: absolute(image, pageUrl), link: l });
  };
  for (const m of html.matchAll(/<script[^>]+type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi)) {
    let data: any;
    try { data = JSON.parse(m[1]); } catch { continue; }
    const walk = (node: any, depth: number) => {
      if (!node || depth > 4) return;
      if (Array.isArray(node)) return node.slice(0, 60).forEach(n => walk(n, depth + 1));
      if (typeof node !== 'object') return;
      const type = [node['@type']].flat().join(' ');
      if (/Product/i.test(type)) {
        const offer = [node.offers].flat()[0] ?? {};
        add(node.name, offer?.price ?? offer?.lowPrice, [node.image].flat()[0]?.url ?? [node.image].flat()[0], node.url ?? offer?.url);
      }
      walk(node['@graph'], depth + 1);
      walk(node.itemListElement, depth + 1);
      walk(node.item, depth + 1);
    };
    walk(data, 0);
  }
  const meta = (name: string) => new RegExp(`<meta[^>]+(?:property|name)=["']${name}["'][^>]*content=["']([^"']*)["']`, 'i').exec(html)?.[1]
    ?? new RegExp(`<meta[^>]+content=["']([^"']*)["'][^>]*(?:property|name)=["']${name}["']`, 'i').exec(html)?.[1];
  if (/product/i.test(meta('og:type') ?? '')) add(meta('og:title'), meta('product:price:amount') ?? meta('og:price:amount'), meta('og:image'), meta('og:url'));
  // Product tiles: a link around a picture whose description names the item.
  for (const m of html.matchAll(/<a\b[^>]*href=["']([^"'#]+)["'][^>]*>([\s\S]{0,1200}?)<\/a>/gi)) {
    const img = /<img\b[^>]*>/i.exec(m[2])?.[0];
    if (!img) continue;
    const alt = /\balt=["']([^"']{3,140})["']/i.exec(img)?.[1], src = /\b(?:data-src|src)=["']([^"']+)["']/i.exec(img)?.[1];
    const price = /(?:₦|&#8358;|NGN)\s*([\d,]+(?:\.\d+)?)/i.exec(m[2])?.[1];
    if (alt) add(alt, price, src, m[1]);
  }
  return out;
}
/** Products in a Shopify shop's own search answer. */
export function candidatesFromShopify(json: string, pageUrl: string): Candidate[] {
  try {
    const products = JSON.parse(json)?.resources?.results?.products;
    return (Array.isArray(products) ? products : []).slice(0, 20).map((p: any) => ({
      title: plain(p?.title, 140), price: priceOf(p?.price), imageUrl: absolute(p?.image ?? p?.featured_image?.url, pageUrl), link: absolute(p?.url, pageUrl) ?? pageUrl,
    })).filter(c => c.title.length >= 3);
  } catch { return []; }
}

const wordsOf = (v: string) => v.normalize('NFKC').toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? [];
const STOP = new Set(['a', 'an', 'the', 'for', 'and', 'of', 'in', 'with', 'to', 'new', 'used', 'original', 'brand']);
/**
 * The candidate that is the product asked for, or null. Every model number or size in the request ("13", "128gb",
 * "3.5kva") must be in the title, and most of the other words: a shop that sells iPhone 12 is not shown for iPhone 13.
 */
export function bestMatch(candidates: Candidate[], wants: string): Candidate | null {
  const asked = [...new Set(wordsOf(wants).filter(w => !STOP.has(w)))];
  if (!asked.length) return null;
  const codes = asked.filter(w => /\d/.test(w)), names = asked.filter(w => !/\d/.test(w));
  let best: { c: Candidate; score: number } | null = null;
  for (const c of candidates) {
    const title = new Set(wordsOf(c.title));
    const has = (w: string) => title.has(w) || (w.length > 3 && (title.has(`${w}s`) || title.has(w.replace(/s$/, ''))));
    if (!codes.every(has)) continue;
    const hit = names.filter(has).length;
    if (names.length && hit / names.length < 0.6) continue;
    if (!names.length && !codes.length) continue;
    // A title that is mostly the product ranks above a long one that only mentions it; a price and a picture help.
    const score = hit + codes.length + asked.length / (title.size + 4) + (c.price ? 0.2 : 0) + (c.imageUrl ? 0.2 : 0);
    if (!best || score > best.score) best = { c, score };
  }
  return best?.c ?? null;
}

/** True when the site asks every robot to stay out. */
export function robotsRefuse(text: string): boolean {
  let forAll = false;
  for (const line of text.split(/\r?\n/)) {
    const [k, ...rest] = line.split('#')[0].split(':');
    const key = k.trim().toLowerCase(), value = rest.join(':').trim();
    if (key === 'user-agent') forAll = value === '*';
    else if (forAll && key === 'disallow' && value === '/') return true;
  }
  return false;
}

/** Looks on the shop's own website: its shop search first (one small request), then its front page. */
export async function findOnWebsite(site: string, wants: string, get: typeof safeGet = safeGet): Promise<FoundProduct | null> {
  let origin: string;
  try { origin = new URL(site).origin; } catch { return null; }
  const robots = await get(`${origin}/robots.txt`);
  if (robots && robotsRefuse(robots.body)) return null;
  const q = encodeURIComponent(wants.slice(0, 80));
  const pages: [string, 'shopify' | 'html'][] = [
    [`${origin}/search/suggest.json?q=${q}&resources[type]=product&resources[limit]=10`, 'shopify'],
    [`${origin}/?s=${q}&post_type=product`, 'html'],
    [site, 'html'],
  ];
  for (const [url, kind] of pages.slice(0, SHOP_LOOKUP.maxPages)) {
    const page = await get(url);
    if (!page) continue;
    // A search page that lands on the product itself still counts; its address is the link.
    const found = bestMatch(kind === 'shopify' && page.type.includes('json') ? candidatesFromShopify(page.body, page.url) : page.type.includes('json') ? [] : candidatesFromHtml(page.body, page.url), wants);
    if (found) return { source: 'website', ...found };
  }
  return null;
}

/**
 * Meta's official API, used only once Meta has approved Cleer's app for reading public business content.
 * Off unless META_LOOKUP_ENABLED is 'true' and the token's secret is set.
 */
const META_API = 'https://graph.facebook.com/v21.0';
let metaToken: { value: string; expires: number } | undefined;
export const metaLookupOn = () => process.env.META_LOOKUP_ENABLED === 'true' && !!process.env.META_GRAPH_SECRET_ID && !!process.env.META_IG_USER_ID;
async function metaSecret(): Promise<string> {
  if (metaToken && metaToken.expires > Date.now()) return metaToken.value;
  const r = await new SecretsManagerClient({ maxAttempts: 1 }).send(new GetSecretValueCommand({ SecretId: process.env.META_GRAPH_SECRET_ID }), { abortSignal: AbortSignal.timeout(2000) });
  const value = r.SecretString?.trim();
  if (!value) throw new Error('Meta credentials are unavailable');
  metaToken = { value, expires: Date.now() + 300_000 };
  return value;
}
const firstLine = (caption: unknown) => plain(String(caption ?? '').split('\n')[0], 140);
const captionPrice = (caption: unknown) => priceOf(/(?:₦|NGN|N)\s?([\d,]{3,}(?:\.\d+)?)\s*(k)?/i.exec(String(caption ?? ''))?.[1]);

export async function findOnInstagram(username: string, wants: string, request: Fetcher = fetch, token: () => Promise<string> = metaSecret, on = metaLookupOn()): Promise<FoundProduct | null> {
  if (!on || !/^[A-Za-z0-9._]{1,30}$/.test(username)) return null;
  try {
    const url = new URL(`${META_API}/${process.env.META_IG_USER_ID}`);
    url.searchParams.set('fields', `business_discovery.username(${username}){media.limit(25){caption,media_url,thumbnail_url,permalink,media_type}}`);
    const r = await request(url, { headers: { Authorization: `Bearer ${await token()}` }, signal: AbortSignal.timeout(SHOP_LOOKUP.pageMs), redirect: 'error' });
    if (!r.ok) return null;
    const media = (await r.json())?.business_discovery?.media?.data;
    const posts: Candidate[] = (Array.isArray(media) ? media : []).map((m: any) => ({
      // The whole caption is matched, the first line is shown.
      title: plain(m?.caption, 600), price: captionPrice(m?.caption), imageUrl: absolute(m?.media_type === 'VIDEO' ? m?.thumbnail_url : m?.media_url, 'https://www.instagram.com/'), link: absolute(m?.permalink, 'https://www.instagram.com/') ?? '',
    })).filter(c => c.title && c.link.startsWith('https://www.instagram.com/'));
    const found = bestMatch(posts, wants);
    const post = found && (media as any[]).find(m => absolute(m?.permalink, 'https://www.instagram.com/') === found.link);
    return found ? { source: 'instagram', ...found, title: firstLine(post?.caption) || plain(found.title, 140) } : null;
  } catch { return null; }
}

export async function findOnFacebook(page: string, wants: string, request: Fetcher = fetch, token: () => Promise<string> = metaSecret, on = metaLookupOn()): Promise<FoundProduct | null> {
  if (!on || !/^[A-Za-z0-9.-]{2,80}$/.test(page)) return null;
  try {
    const url = new URL(`${META_API}/${page}/posts`);
    url.searchParams.set('fields', 'message,full_picture,permalink_url');
    url.searchParams.set('limit', '25');
    const r = await request(url, { headers: { Authorization: `Bearer ${await token()}` }, signal: AbortSignal.timeout(SHOP_LOOKUP.pageMs), redirect: 'error' });
    if (!r.ok) return null;
    const data = (await r.json())?.data;
    const posts: Candidate[] = (Array.isArray(data) ? data : []).map((m: any) => ({
      title: plain(m?.message, 600), price: captionPrice(m?.message), imageUrl: absolute(m?.full_picture, 'https://www.facebook.com/'), link: absolute(m?.permalink_url, 'https://www.facebook.com/') ?? '',
    })).filter(c => c.title && /^https:\/\/(www\.|m\.)?facebook\.com\//.test(c.link));
    const found = bestMatch(posts, wants);
    const post = found && (data as any[]).find(m => absolute(m?.permalink_url, 'https://www.facebook.com/') === found.link);
    return found ? { source: 'facebook', ...found, title: firstLine(post?.message) || plain(found.title, 140) } : null;
  } catch { return null; }
}

const linkKey = (placeId: string) => `SHOPLINK#${placeId}`;
/** Kept when a search returns the shop, so a later product check is given a shop id and never a web address to fetch. */
export const rememberShopLinks = (placeId: string, links: ShopLinks) => Object.keys(links).length ? cachePut(linkKey(placeId), links, SHOP_LOOKUP.keepSec) : Promise.resolve();

type Finders = { website: typeof findOnWebsite; instagram: typeof findOnInstagram; facebook: typeof findOnFacebook };
const FINDERS: Finders = { website: findOnWebsite, instagram: findOnInstagram, facebook: findOnFacebook };

/**
 * The exact product at up to five shops from the buyer's last search. Each answer (found or not) is kept for a day.
 * Shops are checked side by side inside one time limit; whatever is ready by then is returned.
 */
export async function shopProducts(sub: string, p: any, finders: Finders = FINDERS, limit = withinRateLimit): Promise<{ found: Record<string, FoundProduct>; checked: string[] }> {
  const wants = String(p?.product ?? '').replace(/\s+/g, ' ').trim().slice(0, 100);
  const ids = [...new Set((Array.isArray(p?.shops) ? p.shops : []).filter((v: unknown): v is string => typeof v === 'string' && /^[A-Za-z0-9_-]{10,200}$/.test(v)))].slice(0, SHOP_LOOKUP.maxShops) as string[];
  if (wants.length < 2) fail('INVALID_TEXT', 'Say what you’re looking for in a few words.');
  const found: Record<string, FoundProduct> = {}, checked: string[] = [];
  if (!ids.length) return { found, checked };
  const asked = createHash('sha256').update(wordsOf(wants).join(' ')).digest('hex').slice(0, 24);
  const one = async (id: string) => {
    const links = await cacheGet<ShopLinks>(linkKey(id));
    if (!links) return;
    const key = `SHOPFIND#${id}#${asked}`;
    const kept = await cacheGet<{ product: FoundProduct | null }>(key);
    if (kept) {
      checked.push(id);
      if (kept.product) found[id] = kept.product;
      return;
    }
    // Only fresh work counts against the limits.
    if (!(await limit('shopProductUser', sub, SHOP_LOOKUP.perUserDay, 86_400)) || !(await limit('shopProductAll', 'all', SHOP_LOOKUP.globalPerDay, 86_400))) return;
    const product = (links.website ? await finders.website(links.website, wants) : null)
      ?? (links.instagram ? await finders.instagram(links.instagram, wants) : null)
      ?? (links.facebook ? await finders.facebook(links.facebook, wants) : null);
    await cachePut(key, { product }, SHOP_LOOKUP.keepSec);
    checked.push(id);
    if (product) found[id] = product;
  };
  await Promise.race([
    Promise.allSettled(ids.map(one)),
    new Promise(resolve => setTimeout(resolve, SHOP_LOOKUP.totalMs)),
  ]);
  return { found: { ...found }, checked: [...checked] };
}
