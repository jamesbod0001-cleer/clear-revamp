/**
 * The public Cleer site for this environment, from PUBLIC_WEB_BASE, as a bare https origin ("https://host").
 * Anything else (missing, http, a path, a query, credentials) gives '' so no link is ever built from it: callers that
 * need a link refuse, and everything that needs no link (a greeting, the menu) still answers.
 */
export function publicWebBase(source: Record<string, string | undefined> = process.env): string {
  const raw = source.PUBLIC_WEB_BASE?.trim() ?? '';
  let url: URL;
  try { url = new URL(raw); } catch { return ''; }
  if (url.protocol !== 'https:' || url.username || url.password || url.search || url.hash || !/^\/?$/.test(url.pathname)) return '';
  return url.origin;
}

/**
 * Where the branded WhatsApp cards (the picture at the top of the welcome, pay, release and deal-created messages) are
 * served: always this environment's own site, under /wa. WHATSAPP_MEDIA_BASE may be left unset (the cards are then
 * taken from PUBLIC_WEB_BASE, so a deployment that forgets the setting still sends messages as designed), set to that
 * same address, or set to "off" to send words only. Any other address is refused: pictures never come from elsewhere.
 */
export function cardBase(env: Record<string, string | undefined> = process.env): string {
  const site = publicWebBase(env);
  if (!site) return '';
  const own = `${site}/wa`, set = env.WHATSAPP_MEDIA_BASE?.trim().replace(/\/+$/, '') ?? '';
  return set === '' || set === own ? own : '';
}
