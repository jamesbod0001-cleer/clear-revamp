import type { LambdaFunctionURLHandler } from 'aws-lambda';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/link-preview';
import type { Schema } from '../../data/resource';
import { publicFirstName } from '../shared/public-name';
import { dealPreview, FALLBACK_PAGE, GENERAL_PREVIEW, linkCode, withPreview } from '../shared/link-preview';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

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

/** GET /a/<code>: the app's page with this deal's preview. Never fails: a problem shows the general preview. */
export const handler: LambdaFunctionURLHandler = async (event) => {
  const html = await appPage();
  let preview = GENERAL_PREVIEW;
  const code = linkCode(event.rawPath ?? '');
  if (code) {
    try {
      const { data } = await client.models.Agreement.listAgreementByShortCode({ shortCode: code });
      const ag = data?.[0];
      // A pay-code order is private to its buyer: no name in its preview.
      if (ag && !(ag.paymentLinkId && ag.acceptBy)) {
        const { data: creator } = await client.models.User.get({ id: ag.initiatorId! });
        // A creator who has not been verified yet still carries the sign-up placeholder name: no name in the preview.
        preview = dealPreview(ag, publicFirstName(creator));
      }
    } catch (e) {
      console.warn('link preview lookup failed', String((e as Error)?.message ?? e).slice(0, 120));
    }
  }
  return {
    statusCode: 200,
    headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'public, max-age=60', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'strict-origin-when-cross-origin' },
    body: withPreview(html, preview),
  };
};
