import { LambdaClient, InvokeCommand } from '@aws-sdk/client-lambda';
import { fail } from '../auth.utils';
import { withinRateLimit } from '../rate-limit';
import { maskNumber, WaStore } from './store';

/**
 * Connecting a WhatsApp number to a Cleer account. The customer opens a one-time link that the assistant sent to that
 * number, while signed in to Cleer, and taps Connect: that proves they hold both. A matching phone number alone never links.
 */
export async function whatsAppLinkAction(client: any, me: any, sub: string, action: string, p: any,
  store = new WaStore(), limit = withinRateLimit, welcome: (number: string, userId: string) => Promise<void> = sendWelcome) {
  const token = typeof p?.token === 'string' ? p.token : '';
  switch (action) {
    case 'whatsAppLinkPreview': {
      if (!(await limit('waLinkPreview', sub, 30, 3600))) fail('TOO_MANY', 'Too many tries. Please wait a little.');
      const number = await store.peekLinkToken(token);
      if (!number) fail('NOT_AVAILABLE', 'This link has expired. Send any message to Cleer on WhatsApp to get a new one.');
      const current = await store.link(number!);
      return { maskedNumber: maskNumber(number!), matchesVerifiedPhone: !!me?.isPhoneVerified && me?.phoneNumber === number,
        alreadyLinkedToYou: current?.userId === sub };
    }
    case 'linkWhatsApp': {
      if (!(await limit('waLink', sub, 10, 3600))) fail('TOO_MANY', 'Too many tries. Please wait a little.');
      const number = await store.useLinkToken(token, sub);
      if (!number) fail('NOT_AVAILABLE', 'This link has expired. Send any message to Cleer on WhatsApp to get a new one.');
      await client.models.AdminAuditLog.create({ actorId: sub, action: 'whatsapp.link', targetType: 'User', targetId: sub,
        after: JSON.stringify({ number: maskNumber(number!) }), createdAt: new Date().toISOString() }).catch(() => undefined);
      await welcome(number!, sub).catch(() => console.warn('WhatsApp welcome not sent.'));
      return { linked: true, maskedNumber: maskNumber(number!) };
    }
    case 'whatsAppStatus': {
      const number = await store.linkedNumber(sub);
      // The number the app's "Open WhatsApp" button starts a chat with. Left out where it isn't set, so the button hides.
      const chat = process.env.WHATSAPP_CHAT_NUMBER ?? '';
      const extra = /^[1-9]\d{9,14}$/.test(chat) ? { chatNumber: chat } : {};
      return number ? { linked: true, maskedNumber: maskNumber(number), ...extra } : { linked: false, ...extra };
    }
    case 'unlinkWhatsApp': {
      await store.unlinkUser(sub);
      await client.models.AdminAuditLog.create({ actorId: sub, action: 'whatsapp.unlink', targetType: 'User', targetId: sub,
        createdAt: new Date().toISOString() }).catch(() => undefined);
      return { linked: false };
    }
  }
  return fail('UNKNOWN_ACTION');
}

/** Asks the assistant to greet the newly linked number with the main menu. */
async function sendWelcome(number: string, userId: string) {
  const fn = process.env.WHATSAPP_ASSISTANT_FUNCTION;
  if (!fn) return;
  await new LambdaClient({}).send(new InvokeCommand({ FunctionName: fn, InvocationType: 'Event',
    Payload: Buffer.from(JSON.stringify({ kind: 'linked', number, userId })) }));
}
