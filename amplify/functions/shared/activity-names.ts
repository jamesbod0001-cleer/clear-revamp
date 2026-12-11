/**
 * Activity text names the other person in a deal ("Ngozi accepted your request") instead of a role word
 * ("The buyer", "The sender", "The other side"). Texts are written once with role words; this swaps in the first
 * name when the activity is saved, so every message gets it and one written later does too.
 */
const BUYER_WORDS = /\b([Tt])he (buyer|sender|client)\b/g;
const SELLER_WORDS = /\b([Tt])he (seller|provider|vendor)\b/g;
const OTHER_WORDS = /\b([Tt])he other (side|person|party)\b/g;

/** True when [text] has a role word that could be a name. Checked first, so most activities cost no extra reads. */
export const hasRoleWord = (text: string) => [BUYER_WORDS, SELLER_WORDS, OTHER_WORDS].some(r => { r.lastIndex = 0; return r.test(text); });

/**
 * [text] for the [viewer] of a deal, with the other person's role word replaced by [otherFirst].
 * A seller reads the buyer's name and a buyer reads the seller's; a role word for the viewer's own side stays.
 */
export function nameRoles(text: string, viewer: 'buyer' | 'seller', otherFirst: string | null | undefined): string {
  const name = (otherFirst ?? '').trim();
  if (!name) return text;
  return text.replace(viewer === 'seller' ? BUYER_WORDS : SELLER_WORDS, name).replace(OTHER_WORDS, name);
}

/** A person's first name as saved, with a capital first letter; null while it is still the sign-up placeholder. */
export function firstNameOf(u: { firstName?: string | null; legalFirstName?: string | null } | null | undefined): string | null {
  const first = (u?.legalFirstName || u?.firstName || '').trim().split(/\s+/)[0] ?? '';
  if (!first || first === 'Pending') return null;
  return first[0].toUpperCase() + first.slice(1);
}

/**
 * [text] with the other person named, for an activity about the deal [agreementId] shown to [userId].
 * Anything missing (not a deal, the reader is not its buyer or seller, no name yet, a failed read) leaves the text as it is:
 * naming is a nicety and must never stop an activity being saved.
 */
export async function namedActivityText(client: any, userId: string, agreementId: string | undefined, text: string): Promise<string> {
  try {
    if (!agreementId || !hasRoleWord(text) || !client?.models?.Agreement?.get || !client?.models?.User?.get) return text;
    const { data: a } = await client.models.Agreement.get({ id: agreementId });
    if (!a) return text;
    const viewer = a.senderId === userId ? 'buyer' : a.recipientId === userId ? 'seller' : null;
    const otherId = viewer === 'buyer' ? a.recipientId : viewer === 'seller' ? a.senderId : null;
    if (!viewer || !otherId) return text;
    const { data: other } = await client.models.User.get({ id: otherId });
    return nameRoles(text, viewer, firstNameOf(other));
  } catch {
    return text;
  }
}
