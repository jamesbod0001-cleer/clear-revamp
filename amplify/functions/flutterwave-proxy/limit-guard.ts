import { claimAvaRequest } from '../shared/ava-usage';
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/flutterwave-proxy';
import type { Schema } from '../../data/resource';

/**
 * v5 — account-limit guard for money-in calls (used by handler.ts).
 * The app already sends meta.cleer_agreement_id on /charges and /virtual-accounts
 * (AmplifyFlutterwaveRepositoryImpl.createCharge + FlutterwaveUseCase.initiatePayWithBankTransfer),
 * so no client change is needed. An X-Cleer-Agreement-Id header is also accepted and stripped.
 */
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

import { beginCollection, bindCollectionResponse } from '../shared/collection-attempt';
import { createHash } from 'node:crypto';
import { listAll } from '../shared/list-all';
import { assertPayable } from '../shared/payment-eligibility';
import { collectTotal } from '../shared/level-perks';
import { settleFeeOffer } from '../shared/proposals';

const FUNDING = /^\/(charges|virtual-accounts)(\?|$)/;
const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };

export async function guardFunding(method: string, endpoint: string, headersStr: string | null | undefined, identity: any, payloadStr?: string | null) {
  if (!identity?.sub) fail('UNAUTHENTICATED', 'Sign in to continue.');
  const headers: Record<string, string> = headersStr ? JSON.parse(headersStr) : {};
  const headerKey = Object.keys(headers).find((k) => k.toLowerCase() === 'x-cleer-agreement-id');
  const headerId = headerKey ? headers[headerKey] : undefined;
  if (headerKey) delete headers[headerKey];
  if (method === 'POST' && FUNDING.test(endpoint)) {
    let metaId: string | undefined;
    try { metaId = JSON.parse(payloadStr ?? '{}')?.meta?.cleer_agreement_id; } catch { /* unparseable → handled below */ }
    if (headerId && metaId && headerId !== metaId) fail('AGREEMENT_REQUIRED', 'Agreement reference mismatch.');
    const agreementId = headerId ?? metaId;
    if (!agreementId) fail('AGREEMENT_REQUIRED', 'Missing agreement reference.');
    const { data: found, errors } = await client.models.Agreement.get({ id: agreementId! });
    if (errors?.length) fail('LOOKUP_FAILED', 'Payment details could not be checked.');
    // A waiver left on an unpaid deal by a retired fee-free promo comes off first: the buyer pays the fee like anyone.
    const a = found ? await settleFeeOffer(client, found).catch(() => fail('LOOKUP_FAILED', 'Payment details could not be checked.')) : found;
    const body = JSON.parse(payloadStr ?? '{}');
    if (!a || !Number.isFinite(body.amount) || (body.currency && body.currency !== a.currency) || (endpoint === '/virtual-accounts' && body.account_type !== 'dynamic')) fail('INVALID_PAYMENT', 'Payment amount, currency or account type does not match the agreement.');
    // The buyer pays the deal amount plus their share of the payment fee, the same total as by card.
    if (Math.round(body.amount * 100) !== Math.round(collectTotal(a!) * 100)) fail('PRICE_CHANGED', 'The total to pay has changed. Check the new total before paying.');
    if (endpoint === '/charges' && (typeof body.payment_method_id !== 'string' || !/^[A-Za-z0-9_-]{1,150}$/.test(body.payment_method_id))) fail('INVALID_PAYMENT', 'A valid payment method is required.');
    await assertCustomer(identity.sub, body.customer_id);
    await assertPayable(client, a, identity?.sub);
    if (typeof body.reference !== 'string' || !/^[A-Za-z0-9_-]{8,100}$/.test(body.reference)) fail('INVALID_PAYMENT', 'A valid payment reference is required.');
    for (const key of Object.keys(headers)) if (key.toLowerCase() === 'x-idempotency-key') delete headers[key];
    headers['X-Idempotency-Key'] = createHash('sha256').update(`${env.AMPLIFY_DATA_BUSINESS_ENV}:${endpoint}:${a!.id}:${body.reference}`).digest('hex');
  }
  if (method === 'POST' && endpoint === '/payment-methods') await assertCustomer(identity.sub, JSON.parse(payloadStr ?? '{}').customer_id);
  if ((method === 'GET' || method === 'PUT') && endpoint.startsWith('/charges')) {
    const id = /^\/charges\/([A-Za-z0-9_-]+)$/.exec(endpoint)?.[1];
    const params = new URLSearchParams(endpoint.split('?')[1] ?? '');
    const van = params.get('virtual_account_id');
    // After settlement flutterwaveId holds the charge ID; the virtual account stays in virtualAccountId.
    // By index: the charge id, the reference, or a virtual account, which may sit in either of two fields.
    const reference = params.get('reference') ?? '';
    const byChargeId = (flutterwaveId: string) => listAll<any>(nextToken => client.models.Transaction.transactionsByFlutterwaveId({ flutterwaveId }, { nextToken }));
    const rows = id ? await byChargeId(id)
      : van ? [...new Map([...await byChargeId(van),
          ...await listAll<any>(nextToken => client.models.Transaction.transactionsByVirtualAccount({ virtualAccountId: van }, { nextToken }))].map(t => [t.id, t])).values()]
      : reference ? await listAll<any>(nextToken => client.models.Transaction.transactionsByReference({ reference }, { nextToken })) : [];
    if (!rows.length || rows.some(t => t.owner !== identity.sub)) fail('NOT_FOUND', 'Payment not found.');
  }
  return Object.keys(headers).length ? JSON.stringify(headers) : null;
}

export async function recordPaymentCustomer(sub: string, id: string) {
  if (!sub || !id) throw new Error('INVALID_CUSTOMER');
  const field = env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' ? 'paymentCustomerLiveId' : 'paymentCustomerSandboxId';
  const result = await client.models.User.update({ id: sub, [field]: id });
  if (result.errors?.length) throw new Error('CUSTOMER_SAVE_FAILED');
}

async function assertCustomer(sub: string, customerId: unknown) {
  const r = await client.models.User.get({ id: sub });
  const expected = env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' ? r.data?.paymentCustomerLiveId : r.data?.paymentCustomerSandboxId;
  if (r.errors?.length) fail('LOOKUP_FAILED', 'Payment profile could not be checked.');
  if (typeof customerId !== 'string' || !expected || customerId !== expected) fail('CUSTOMER_MUST_BE_CALLER', 'Use your own payment profile.');
}
export async function guardPaymentMethodResponse(sub: string, body: any) {
  await assertCustomer(sub, body?.data?.customer_id);
}

export async function prepareCollection(method: string, endpoint: string, payload: string | null | undefined, sub: string) {
  if (method !== 'POST' || !['/charges', '/virtual-accounts'].includes(endpoint)) return null;
  return beginCollection(client, sub, endpoint, JSON.parse(payload ?? '{}'), env.AMPLIFY_DATA_BUSINESS_ENV!);
}
export async function saveCollectionResponse(id: string, body: any) { return bindCollectionResponse(client, id, body?.data?.id); }

/** Bank-name lookups reveal the account holder's name, so each account gets a daily budget. Without it any
 * signed-in user could harvest names behind account numbers. Adding a payout or paying by bank needs a handful. */
export const RESOLVE_DAILY_LIMIT = 30;
export async function guardAccountResolve(method: string, endpoint: string, sub: string | undefined) {
  if (method !== 'POST' || endpoint !== '/banks/account-resolve') return;
  if (!sub) throw new Error('UNAUTHENTICATED|Sign in to check a bank account.');
  try { await claimAvaRequest(client, `bank-resolve:${sub}`, new Date(), RESOLVE_DAILY_LIMIT); }
  catch (e: any) {
    if (String(e?.message ?? '').startsWith('AI_LIMIT')) throw new Error('RESOLVE_LIMIT|You’ve checked a lot of bank accounts today. Try again tomorrow or contact support.');
    throw new Error('RESOLVE_UNAVAILABLE|We couldn’t check this account right now. Please try again.');
  }
}
