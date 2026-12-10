import { InvokeCommand, LambdaClient } from '@aws-sdk/client-lambda';
import { guestUserId } from './guest-deal';

/**
 * A rider price for a guest (PayBtn-6 "Rider to Ikeja · today ₦2,000"). Courier pricing lives in the delivery service,
 * which only serves signed-in people, so the server asks it on the guest's behalf, as the guest's own buyer record:
 * the price it returns is bound to that buyer, this link and this address, exactly as for a signed-in buyer, and
 * createGuestDeal commits it with the same check. Only a guest whose BVN check passed gets here (public-lookup).
 * The delivery service's own limits apply (30 price checks an hour per buyer).
 */
export type Invoke = (functionName: string, payload: unknown) => Promise<unknown>;

const lambdaInvoke: Invoke = async (functionName, payload) => {
  const r = await new LambdaClient({}).send(new InvokeCommand({ FunctionName: functionName, Payload: Buffer.from(JSON.stringify(payload)) }));
  const text = r.Payload ? Buffer.from(r.Payload).toString() : '';
  if (r.FunctionError) {
    let message = 'QUOTE_FAILED';
    try { message = String(JSON.parse(text)?.errorMessage ?? message); } catch { /* keep the plain code */ }
    throw new Error(message);
  }
  return text ? JSON.parse(text) : null;
};

export async function guestQuote(phone: string, linkId: unknown, dropoff: unknown, opts: { fn?: string; invoke?: Invoke } = {}) {
  const fn = opts.fn ?? process.env.DELIVERY_ACTION_FUNCTION;
  if (!fn) throw new Error('UNAVAILABLE|Rider prices aren’t available right now. You can collect it yourself.');
  const result = await (opts.invoke ?? lambdaInvoke)(fn, {
    identity: { sub: guestUserId(phone) },
    arguments: { action: 'prequote', agreementId: null, payload: JSON.stringify({ linkId: String(linkId ?? ''), dropoff }) },
  });
  return typeof result === 'string' ? JSON.parse(result) : result;
}
