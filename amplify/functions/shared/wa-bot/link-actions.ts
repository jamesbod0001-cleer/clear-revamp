import { LambdaClient, InvokeCommand } from '@aws-sdk/client-lambda';
import { fail } from '../auth.utils';
import { withinRateLimit } from '../rate-limit';
import { writeAudit } from '../admin-audit';
import { sendNoticeEmail } from '../contact-change';
import { sendCodeSms } from '../otp-sms';
import { maskNumber, WaStore } from './store';

/**
 * Connecting a WhatsApp number to a Cleer account. The customer opens a one-time link that the assistant sent to that
 * number, while signed in to Cleer, and taps Connect. A matching phone number alone never links.
 *
 * A link can be forwarded: a scammer messages Cleer, gets a link for their own WhatsApp and sends it to a victim, who
 * opens it signed in to their account. So a tap alone only connects the account's own verified number. Any other number
 * (a second line, or an account with no verified phone) needs the owner to type that WhatsApp number in full: the masked
 * number on screen hides digits, so only someone who knows it can. A wrong number spends the link, so it can't be guessed.
 * Other numbers are not refused outright: many customers keep WhatsApp on a different line from the SIM they signed up with.
 * When one is connected, the owner is told at once by text to the account's verified phone and by email to its verified
 * address (alertOtherNumberLinked), which whoever opened the link can't read or silence.
 */
export async function whatsAppLinkAction(client: any, me: any, sub: string, action: string, p: any,
  store = new WaStore(), limit = withinRateLimit, welcome: (number: string, userId: string) => Promise<void> = sendWelcome,
  alert: OwnerAlert = { sms: sendCodeSms, email: sendNoticeEmail }) {
  const token = typeof p?.token === 'string' ? p.token : '';
  switch (action) {
    case 'whatsAppLinkPreview': {
      if (!(await limit('waLinkPreview', sub, 30, 3600))) fail('TOO_MANY', 'Too many tries. Please wait a little.');
      const number = await store.peekLinkToken(token);
      if (!number) fail('NOT_AVAILABLE', 'This link has expired. Send any message to Cleer on WhatsApp to get a new one.');
      const current = await store.link(number!);
      const own = ownVerifiedNumber(me) === number;
      return { maskedNumber: maskNumber(number!), matchesVerifiedPhone: own, confirmNumberNeeded: !own,
        alreadyLinkedToYou: current?.userId === sub };
    }
    case 'linkWhatsApp': {
      if (!(await limit('waLink', sub, 10, 3600))) fail('TOO_MANY', 'Too many tries. Please wait a little.');
      const sentTo = await store.peekLinkToken(token);
      if (!sentTo) fail('NOT_AVAILABLE', 'This link has expired. Send any message to Cleer on WhatsApp to get a new one.');
      const own = ownVerifiedNumber(me) === sentTo;
      if (!own) {
        const typed = typedNumber(p?.confirmNumber);
        if (!typed) fail('CONFIRM_NUMBER', 'Type the WhatsApp number you are connecting. Only connect a number that is yours.');
        if (typed !== sentTo) {
          await store.burnLinkToken(token, sub);
          fail('NUMBER_MISMATCH', 'That isn’t the number this link was sent to, so nothing was connected. If someone sent you this link, don’t connect it: '
            + 'they could use your Cleer account. To connect your own WhatsApp, message Cleer from it for a new link.');
        }
      }
      const number = await store.useLinkToken(token, sub, { phone: accountPhone(me) });
      if (!number) fail('NOT_AVAILABLE', 'This link has expired. Send any message to Cleer on WhatsApp to get a new one.');
      await writeAudit(client, { actorId: sub, action: 'whatsapp.link', targetType: 'User', targetId: sub,
        after: JSON.stringify({ number: maskNumber(number!), otherNumber: !own }), createdAt: new Date().toISOString() });
      if (!own) await alertOtherNumberLinked(me, number!, alert);
      await welcome(number!, sub).catch(() => console.warn('WhatsApp welcome not sent.'));
      return { linked: true, maskedNumber: maskNumber(number!) };
    }
    case 'whatsAppStatus': {
      const number = await store.linkedNumber(sub, me ?? null);
      // The number the app's "Open WhatsApp" button starts a chat with. Left out where it isn't set, so the button hides.
      const chat = process.env.WHATSAPP_CHAT_NUMBER ?? '';
      const extra = /^[1-9]\d{9,14}$/.test(chat) ? { chatNumber: chat } : {};
      return number ? { linked: true, maskedNumber: maskNumber(number), ...extra } : { linked: false, ...extra };
    }
    case 'unlinkWhatsApp': {
      await store.unlinkUser(sub);
      await writeAudit(client, { actorId: sub, action: 'whatsapp.unlink', targetType: 'User', targetId: sub,
        createdAt: new Date().toISOString() });
      return { linked: false };
    }
  }
  return fail('UNKNOWN_ACTION');
}

export type OwnerAlert = {
  sms: (phone: string, text: string) => Promise<unknown>;
  email: (to: string, subject: string, text: string) => Promise<unknown>;
  now?: () => number;
};

const lagosTime = (ms: number) => new Intl.DateTimeFormat('en-GB', { timeZone: 'Africa/Lagos', day: 'numeric', month: 'short', year: 'numeric',
  hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(ms);

/** The words the owner gets when a WhatsApp number other than the account's own is connected. */
export function otherNumberLinkedText(number: string, atMs: number) {
  return {
    heading: 'A WhatsApp number was connected to your Cleer account',
    body: `The WhatsApp number ${maskNumber(number)} was connected to your Cleer account on ${lagosTime(atMs)} (Lagos time). `
      + 'That number can now use your account through Cleer on WhatsApp. If this wasn’t you, open the Cleer app, go to Profile, '
      + 'tap Start a deal on WhatsApp and tap Disconnect, then change your password. Cleer will never ask for your PIN or a code.',
    // Shorter for a text, which is paid by length.
    sms: `Cleer: WhatsApp number ${maskNumber(number)} was connected to your account on ${lagosTime(atMs)} (Lagos time). `
      + 'Not you? In the Cleer app go to Profile > Start a deal on WhatsApp > Disconnect, and change your password.',
  };
}

/**
 * Tells the owner, by text to the verified phone and email to the verified address, that another number was connected.
 * Only verified contacts: an unverified one may be the linker's own. A failed message never undoes the connection.
 */
async function alertOtherNumberLinked(me: any, number: string, alert: OwnerAlert) {
  const { heading, body, sms } = otherNumberLinkedText(number, (alert.now ?? Date.now)());
  const phone = ownVerifiedNumber(me);
  const email = me?.isEmailVerified === true && typeof me?.email === 'string' && me.email.includes('@') ? me.email : null;
  if (!phone && !email) console.warn('WHATSAPP_OTHER_NUMBER_NO_CONTACT', { userId: me?.id ?? null });
  await Promise.all([
    phone ? alert.sms(phone, sms).catch(e => console.warn('WhatsApp link alert text failed', String(e?.message ?? e).slice(0, 60))) : null,
    email ? alert.email(email, heading, body).catch(e => console.warn('WhatsApp link alert email failed', String(e?.name ?? e).slice(0, 60))) : null,
  ]);
}

/** The account's phone, if it has been verified: the only number a single tap may connect. */
const ownVerifiedNumber = (me: any) => me?.isPhoneVerified === true && typeof me?.phoneNumber === 'string' ? me.phoneNumber : null;
/** The account's phone as the link records it (store.ts): the link ends if this changes. */
export const accountPhone = (me: any) => typeof me?.phoneNumber === 'string' ? me.phoneNumber : '';

/** A typed phone number in the forms people write it (0803…, 234 803…, +234-803…), as +<digits>; null if it isn't one. */
export function typedNumber(raw: unknown): string | null {
  if (typeof raw !== 'string' || raw.length > 40 || /[^\d\s+().-]/.test(raw)) return null;
  let digits = raw.replace(/\D/g, '');
  if (/^0\d{10}$/.test(digits)) digits = `234${digits.slice(1)}`;
  return /^[1-9]\d{7,14}$/.test(digits) ? `+${digits}` : null;
}

/** Asks the assistant to greet the newly linked number with the main menu. */
async function sendWelcome(number: string, userId: string) {
  const fn = process.env.WHATSAPP_ASSISTANT_FUNCTION;
  if (!fn) return;
  await new LambdaClient({}).send(new InvokeCommand({ FunctionName: fn, InvocationType: 'Event',
    Payload: Buffer.from(JSON.stringify({ kind: 'linked', number, userId })) }));
}
