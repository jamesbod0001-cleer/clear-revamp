import { fail } from './auth.utils';
import { blockedEitherWay } from './blocks';
import { callBridgeWaiting, keepCallBridge, takeCallBridge } from './call-script';
import { canSendChat } from './chat-policy';
import { callsReady, getMessaging, type MessagingProvider } from './providers/messaging-provider';
import { withinRateLimit } from './rate-limit';

/**
 * Call the other person on a deal through Cleer (deal chat's phone button). Cleer rings the caller from its own voice
 * number; when they answer they hear [say] and are connected to the other person, who also sees Cleer's number. Neither
 * learns the other's number, and the call is recorded by the voice provider (Africa's Talking <Dial record="true">).
 *
 * Available only where the voice provider can connect two calls (Africa's Talking; Termii can't), so the app shows
 * the button only when the server says so (callCheck).
 */
export const DEAL_CALL = {
  perHour: 5,
  say: 'This is Cleer. Connecting you to the other person on your deal. This call is recorded.',
};

export type DealCallDeps = {
  messaging?: () => MessagingProvider;
  ready?: () => boolean;
  limit?: (sub: string) => Promise<boolean>;
};

/** Whether this deployment can connect two people through Cleer's number. */
export function dealCallsReady(deps: DealCallDeps = {}): boolean {
  if (!(deps.ready ?? callsReady)()) return false;
  try { return typeof (deps.messaging ?? getMessaging)().voiceDial === 'function'; } catch { return false; }
}

const isParty = (a: any, sub: string) => !!sub && (a?.senderId === sub || a?.recipientId === sub);

/** What the app asks when the chat opens: may this person call the other one now? Never throws. */
export function dealCallCheck(agreement: any, sub: string, deps: DealCallDeps = {}): { available: boolean } {
  return { available: isParty(agreement, sub) && canSendChat(agreement) && dealCallsReady(deps) };
}

async function phoneOf(client: any, id: string): Promise<string | null> {
  const { data: u } = await client.models.User.get({ id });
  if (!u?.phoneNumber || u.isPhoneVerified === false || ['FROZEN', 'CLOSED'].includes(u.accountStatus ?? '')) return null;
  return u.phoneNumber;
}

/** Rings the caller, then connects them to the other person when they answer (rider-gateway, takeDealCall). */
export async function startDealCall(client: any, agreement: any, sub: string, key: string, deps: DealCallDeps = {}): Promise<{ calling: true }> {
  if (!isParty(agreement, sub)) fail('NOT_FOUND');
  if (!dealCallsReady(deps)) fail('CALLS_UNAVAILABLE', 'Calls through Cleer aren’t available yet. Send a message instead.');
  if (!canSendChat(agreement)) fail('CALL_CLOSED', 'You can call once the deal is accepted, until it ends.');
  const other = agreement.senderId === sub ? agreement.recipientId : agreement.senderId;
  if (await blockedEitherWay(client, sub, other)) fail('BLOCKED', 'You can’t call this person on Cleer.');
  const limit = deps.limit ?? ((s: string) => withinRateLimit('deal-call', s, DEAL_CALL.perHour, 3600));
  if (!await limit(sub)) fail('RATE_LIMITED', 'Too many calls. Try again in a little while.');
  const [mine, theirs] = await Promise.all([phoneOf(client, sub), phoneOf(client, other)]);
  if (!mine) fail('NO_PHONE', 'Add and verify your phone number to call through Cleer.');
  if (!theirs) fail('OTHER_NO_PHONE', 'This person can’t take calls through Cleer yet. Send a message instead.');
  // A second tap while Cleer is already ringing the caller doesn't ring them twice.
  if (await callBridgeWaiting(client, mine)) return { calling: true };
  const m = (deps.messaging ?? getMessaging)();
  await keepCallBridge(client, mine, theirs, key);
  try {
    await m.callWithMessage(mine, DEAL_CALL.say);
  } catch (e) {
    await takeCallBridge(client, mine, key).catch(() => null);
    console.warn(JSON.stringify({ msg: 'deal call not placed', error: (e as Error)?.message?.slice(0, 120) }));
    fail('CALL_FAILED', 'We couldn’t place the call. Try again, or send a message.');
  }
  return { calling: true };
}

/**
 * The gateway's side: a call answered at [phone] that Cleer placed for a deal call. The provider's answer (say, then
 * connect, recorded), or null when this call isn't one.
 */
export async function takeDealCall(client: any, m: MessagingProvider, phone: string, key: string) {
  if (!m.voiceDial) return null;
  const to = await takeCallBridge(client, phone, key);
  return to ? m.voiceDial(DEAL_CALL.say, to) : null;
}
