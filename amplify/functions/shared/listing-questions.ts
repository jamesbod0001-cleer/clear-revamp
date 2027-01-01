import { createActivityRecord } from './activity.utils';
import { mapLimit } from './map-limit';
import { withinRateLimit } from './rate-limit';

/**
 * Public questions on a listing. Buyers ask, the seller answers, and only answered, visible questions are public.
 * Contact details are refused in both directions: a deal taken off Cleer loses escrow protection.
 */
const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };

export const QUESTION_LIMITS = { askPerDay: 5, openPerListing: 3, questionMax: 300, answerMax: 500, publicShown: 20 } as const;

const PHONE = /(?:\+?234|0)[\s.-]?[789][01]\d(?:[\s.-]?\d){7}|\d(?:[\s.-]?\d){9,}/;
const EMAIL = /[^\s@]+@[^\s@]+\.[a-z]{2,}/i;
const LINK = /\b(?:https?:\/\/|www\.)\S+|\b[a-z0-9-]+\.(?:com|ng|net|org|io|co|me|shop|store)\b/i;
const HANDLE = /(?:^|\s)@[a-z0-9_.]{3,}|\b(?:whatsapp|wa\.me|instagram|telegram|dm me|call me|text me)\b/i;

/** Why a question or answer is refused, or null when it is fine to post. */
export function contactRefusal(text: string): string | null {
  return PHONE.test(text) || EMAIL.test(text) || LINK.test(text) || HANDLE.test(text) ? 'CONTACT_NOT_ALLOWED' : null;
}

const clean = (v: unknown) => String(v ?? '').replace(/\s+/g, ' ').trim();
const firstName = (u: any) => String(u?.legalFirstName ?? u?.firstName ?? '').trim().split(' ')[0] || 'A buyer';

export async function askQuestion(client: any, sub: string, p: any, now: string, limit = withinRateLimit) {
  const question = clean(p.question);
  if (question.length < 4 || question.length > QUESTION_LIMITS.questionMax) fail('INVALID_QUESTION', `Ask in 4 to ${QUESTION_LIMITS.questionMax} characters.`);
  if (contactRefusal(question)) fail('CONTACT_NOT_ALLOWED', 'Keep phone numbers, links and handles out. Deals agreed outside Cleer aren’t protected.');
  const { data: l } = await client.models.Listing.get({ id: String(p.listingId ?? '') });
  if (!l || l.active === false) fail('NOT_FOUND');
  if (l.ownerId === sub) fail('OWN_LISTING', 'You can’t ask about your own listing.');
  const { data: store } = await client.models.Storefront.get({ id: l.storefrontId });
  if (!store || store.status !== 'LIVE') fail('UNAVAILABLE');
  const { data: mine } = await client.models.ListingQuestion.questionsByListing({ listingId: l.id }, { limit: 200 });
  if ((mine ?? []).filter((q: any) => q.askerId === sub && !q.answer && !q.hidden).length >= QUESTION_LIMITS.openPerListing) {
    fail('TOO_MANY_OPEN', 'Wait for the seller to answer your earlier questions.');
  }
  if (!(await limit('askQuestion', sub, QUESTION_LIMITS.askPerDay, 86_400))) fail('TOO_MANY', 'You’ve asked a lot of questions today. Try again tomorrow.');
  const { data: q, errors } = await client.models.ListingQuestion.create({
    listingId: l.id, storefrontId: l.storefrontId, sellerId: l.ownerId, askerId: sub, question, hidden: false, createdAt: now,
  });
  if (errors?.length || !q) fail('SAVE_FAILED', 'We couldn’t send your question. Try again.');
  await createActivityRecord(client, l.ownerId, 'AGREEMENT', 'New question', `Someone asked about ${l.title}: “${question.slice(0, 80)}”`, `storefront:${store.handle}`).catch(() => undefined);
  return { id: q.id };
}

async function ownQuestion(client: any, sub: string, id: unknown) {
  const { data: q } = await client.models.ListingQuestion.get({ id: String(id ?? '') });
  if (!q || q.sellerId !== sub) fail('NOT_FOUND');
  return q;
}

export async function answerQuestion(client: any, sub: string, p: any, now: string) {
  const answer = clean(p.answer);
  if (answer.length < 2 || answer.length > QUESTION_LIMITS.answerMax) fail('INVALID_ANSWER', `Answer in 2 to ${QUESTION_LIMITS.answerMax} characters.`);
  if (contactRefusal(answer)) fail('CONTACT_NOT_ALLOWED', 'Keep phone numbers, links and handles out. Buyers are only protected when they pay through Cleer.');
  const q = await ownQuestion(client, sub, p.id);
  await client.models.ListingQuestion.update({ id: q.id, answer, answeredAt: now });
  const [{ data: l }, { data: store }] = await Promise.all([client.models.Listing.get({ id: q.listingId }), client.models.Storefront.get({ id: q.storefrontId })]);
  if (store) await createActivityRecord(client, q.askerId, 'AGREEMENT', 'Your question was answered', `${l?.title ?? 'The seller'}: “${answer.slice(0, 80)}”`, `storefront:${store.handle}`).catch(() => undefined);
  return { ok: true };
}

export async function hideQuestion(client: any, sub: string, p: any) {
  const q = await ownQuestion(client, sub, p.id);
  await client.models.ListingQuestion.update({ id: q.id, hidden: p.hidden !== false });
  return { ok: true };
}

/** The seller's inbox: newest first, unanswered at the top. */
export async function sellerQuestions(client: any, sub: string) {
  const { data } = await client.models.ListingQuestion.questionsBySeller({ sellerId: sub }, { sortDirection: 'DESC', limit: 200 });
  const rows = (data ?? []).filter((q: any) => !q.hidden);
  const titles = new Map<string, string>();
  await mapLimit([...new Set<string>(rows.map((q: any) => q.listingId))], 8, async (id: string) => { titles.set(id, (await client.models.Listing.get({ id })).data?.title ?? ''); });
  return rows
    .sort((a: any, b: any) => Number(!!a.answer) - Number(!!b.answer) || String(b.createdAt).localeCompare(String(a.createdAt)))
    .map((q: any) => ({ id: q.id, listingId: q.listingId, listingTitle: titles.get(q.listingId) ?? '', question: q.question, answer: q.answer ?? null, createdAt: q.createdAt, answeredAt: q.answeredAt ?? null }));
}

/** Public: answered, visible questions with the asker's first name only. */
export async function publicQuestions(client: any, listingId: unknown) {
  const id = String(listingId ?? '');
  if (!/^[A-Za-z0-9-]{8,80}$/.test(id)) return [];
  const { data } = await client.models.ListingQuestion.questionsByListing({ listingId: id }, { sortDirection: 'DESC', limit: 100 });
  const shown = (data ?? []).filter((q: any) => q.answer && !q.hidden).slice(0, QUESTION_LIMITS.publicShown);
  return Promise.all(shown.map(async (q: any) => ({
    question: q.question, answer: q.answer, answeredAt: q.answeredAt ?? null,
    askedBy: firstName((await client.models.User.get({ id: q.askerId })).data),
  })));
}
