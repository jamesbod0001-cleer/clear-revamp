import { verifiedPhone } from './contact-verification';
/** Reads the caller from an AppSync Lambda resolver event. */
export function caller(event: any): { sub: string; groups: string[]; phone?: string } {
  const id = event.identity ?? {};
  const sub = id.sub ?? id.claims?.sub;
  if (!sub) { const e = new Error('UNAUTHENTICATED|Please sign in again.'); e.name = 'UNAUTHENTICATED'; throw e; }
  return { sub, groups: id.groups ?? id.claims?.['cognito:groups'] ?? [], phone: verifiedPhone(id.claims) };
}

/** Message format "CODE|Human message" — the app splits on the first | (see V5ServiceClient._check). */
export function fail(code: string, message?: string): never {
  const e = new Error(`${code}|${message ?? code}`); e.name = code; throw e;
}

export const isSeller = (a: any, sub: string) => a.recipientId === sub;
export const isBuyer = (a: any, sub: string) => a.senderId === sub;
export const isParticipant = (a: any, sub: string) => (a.participants ?? []).includes(sub);
