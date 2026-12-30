import type { LambdaFunctionURLHandler } from 'aws-lambda';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/link-preview';
import type { Schema } from '../../data/resource';
import { blankCardPath, FALLBACK_PAGE, serveLink, type CardBlank } from '../shared/link-preview';
import { publicWebBase } from '../shared/public-web-base';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();
const site = publicWebBase();

// The app's page, fetched from the site and kept for a few minutes, so a new web release shows within minutes.
let page: { at: number; html: string } | null = null;
async function appPage(): Promise<string> {
  if (page && Date.now() - page.at < 5 * 60_000) return page.html;
  try {
    const r = await fetch(new URL('/index.html', process.env.PUBLIC_WEB_BASE).href, { signal: AbortSignal.timeout(3000) });
    if (r.ok) { page = { at: Date.now(), html: await r.text() }; return page.html; }
  } catch { /* the last copy or the fallback */ }
  return page?.html ?? FALLBACK_PAGE;
}

// The blank cards, fetched from the site once per instance (their names carry the version, so a web release with new
// cards ships them under new names). One that can't be had is tried again after a minute; until then, no picture.
const blanks = new Map<CardBlank, Buffer>();
const missed = new Map<CardBlank, number>();
async function blank(b: CardBlank): Promise<Buffer | null> {
  const have = blanks.get(b);
  if (have) return have;
  if (!site || Date.now() - (missed.get(b) ?? 0) < 60_000) return null;
  try {
    const r = await fetch(site + blankCardPath(b), { signal: AbortSignal.timeout(3000), redirect: 'error' });
    const body = r.ok && (r.headers.get('content-type') ?? '').startsWith('image/png') ? Buffer.from(await r.arrayBuffer()) : null;
    if (body && body.length <= 2_000_000) { blanks.set(b, body); return body; }
  } catch { /* tried again later */ }
  missed.set(b, Date.now());
  return null;
}

async function lookup(code: string) {
  const { data } = await client.models.Agreement.listAgreementByShortCode({ shortCode: code });
  const ag = data?.[0];
  if (!ag) return null;
  if (ag.paymentLinkId && ag.acceptBy) return { ag, creator: null };   // a guest order: shown as nobody's, see serveLink
  const { data: creator } = ag.initiatorId ? await client.models.User.get({ id: ag.initiatorId }) : { data: null };
  return { ag, creator };
}

/** GET /a/<code> (the app's page with this deal's preview) and /a/<code>.png (its picture). Never fails. */
export const handler: LambdaFunctionURLHandler = async (event) => serveLink(event.rawPath ?? '', { site, appPage, lookup, blank });
