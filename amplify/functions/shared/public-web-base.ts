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
