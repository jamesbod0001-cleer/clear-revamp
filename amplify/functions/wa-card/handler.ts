import type { LambdaFunctionURLHandler, LambdaFunctionURLResult } from 'aws-lambda';
import { cardKey, parseCardPath, renderCard, type CardStage } from '../shared/wa-card';

// Each stage's blank card, fetched from the site once per instance (a web release ships new ones with a new version).
const blanks = new Map<CardStage, Buffer>();
const MAX_BLANK = 2_000_000;
async function blank(stage: CardStage): Promise<Buffer> {
  const have = blanks.get(stage);
  if (have) return have;
  const url = new URL(`/wa/base/${stage}.png`, process.env.PUBLIC_WEB_BASE).href;
  const r = await fetch(url, { signal: AbortSignal.timeout(4000), redirect: 'error' });
  if (!r.ok || !(r.headers.get('content-type') ?? '').startsWith('image/png')) throw new Error(`WA_CARD_BASE ${r.status}`);
  const body = Buffer.from(await r.arrayBuffer());
  if (body.length > MAX_BLANK) throw new Error('WA_CARD_BASE_SIZE');
  blanks.set(stage, body);
  return body;
}

const site = () => (process.env.PUBLIC_WEB_BASE ?? '').replace(/\/+$/, '');

/**
 * GET /wa/card/<version>-<stage>-<amount>-<sig>.png: the stage's card with the amount drawn in. An address Cleer didn't sign
 * gets a 404. If the card can't be drawn, WhatsApp is sent to the same card without the amount, so the message still
 * goes out with its picture.
 */
export const handler: LambdaFunctionURLHandler = async (event): Promise<LambdaFunctionURLResult> => {
  if ((event.requestContext?.http?.method ?? 'GET') !== 'GET') return { statusCode: 405, body: '' };
  const card = parseCardPath(event.rawPath ?? '', cardKey());
  if (!card) return { statusCode: 404, headers: { 'cache-control': 'no-store' }, body: '' };
  try {
    const png = renderCard(await blank(card.stage), card.amount);
    return {
      statusCode: 200,
      isBase64Encoded: true,
      headers: { 'content-type': 'image/png', 'cache-control': 'public, max-age=31536000, immutable' },
      body: png.toString('base64'),
    };
  } catch (e) {
    console.error('wa-card', card.stage, e instanceof Error ? e.message : e);
    return { statusCode: 302, headers: { location: `${site()}/wa/wa-${card.stage}.png`, 'cache-control': 'no-store' }, body: '' };
  }
};
