import { getBaseUrl } from './flutterwave.client';

/**
 * Accounts created before the per-environment fields stored their Flutterwave customer in `flutterwaveCustomerId`.
 * The current code reads only paymentCustomerSandboxId / paymentCustomerLiveId, so those accounts looked customer-less,
 * the app tried to create a second customer, and Flutterwave refused ("Customer already exists"): the user could not pay.
 *
 * The legacy field was once writable from the app, so it is never trusted on its own. It is adopted only when
 * Flutterwave confirms that customer exists in THIS environment and carries this account's own address
 * (`<sub>@cleerpayments.com`, the address the app always creates customers with). Anything else fails closed.
 */
export const customerAddressFor = (sub: string) => `${sub}@cleerpayments.com`.toLowerCase();
export const customerField = (businessEnv: string) => businessEnv === 'prod' ? 'paymentCustomerLiveId' : 'paymentCustomerSandboxId';
const SAFE_ID = /^[A-Za-z0-9_-]{1,100}$/;

export async function adoptLegacyCustomer(deps: {
  client: any; sub: string; legacyId: unknown; businessEnv: string;
  accessToken: () => Promise<string>; fetchImpl?: typeof fetch;
}): Promise<string | null> {
  const { client, sub, legacyId, businessEnv } = deps;
  if (typeof legacyId !== 'string' || !SAFE_ID.test(legacyId)) return null;
  let body: any;
  try {
    const res = await (deps.fetchImpl ?? fetch)(`${getBaseUrl(businessEnv)}/customers/${encodeURIComponent(legacyId)}`, {
      method: 'GET', redirect: 'error', signal: AbortSignal.timeout(8000),
      headers: { Accept: 'application/json', Authorization: `Bearer ${await deps.accessToken()}` },
    });
    if (!res.ok) return null; // e.g. the customer belongs to the other environment
    body = await res.json();
  } catch {
    return null;
  }
  const c = body?.data;
  if (c?.id !== legacyId || typeof c?.email !== 'string' || c.email.trim().toLowerCase() !== customerAddressFor(sub)) return null;
  const saved = await client.models.User.update({ id: sub, [customerField(businessEnv)]: legacyId });
  return saved.errors?.length ? null : legacyId;
}
