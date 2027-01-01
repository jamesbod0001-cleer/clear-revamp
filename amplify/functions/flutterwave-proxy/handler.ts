// amplify/functions/flutterwave-proxy/handler.ts — v5 full replacement (adds the account-limit funding guard)

import type { Schema } from "../../data/resource";
import { env } from '$amplify/env/flutterwave-proxy';
import { Logger } from "@aws-lambda-powertools/logger";
import { getBaseUrl, getAccessToken as fetchNewToken } from "../shared/flutterwave.client";
import { guardAccountResolve, guardFunding, recordPaymentCustomer, guardPaymentMethodResponse, prepareCollection, saveCollectionResponse } from './limit-guard';
import { authorizeProxyRequest } from './proxy-policy';
import { isTimeout } from '../shared/fetch-timeout';

const logger = new Logger({ logLevel: "INFO", serviceName: "flutterwave-proxy" });

let cachedToken: string | null = null;
let tokenExpiryTime = 0;

/**
 * The Lambda has 25 s. Provider calls must all finish within 20 s of the invocation starting, so a hung provider still
 * leaves time to record the answer and tell the app clearly. A single call waits at most 15 s.
 */
export const PROVIDER_BUDGET_MS = 20_000;
const PER_CALL_MS = 15_000;
let deadline = 0;
/** Money-in calls: after a timeout the charge may exist (it is bound to its reference and idempotency key). */
const MONEY_IN = (method: string, endpoint: string) => (method === 'POST' && (endpoint === '/charges' || endpoint === '/virtual-accounts')) || (method === 'PUT' && endpoint.startsWith('/charges/'));

export const handler: Schema["flutterwaveProxy"]["functionHandler"] = async (event) => {
  const { method: rawMethod, endpoint: rawEndpoint, payload, headers } = event.arguments;
  const route = String(rawEndpoint).split('?')[0];
  deadline = Date.now() + PROVIDER_BUDGET_MS;
  logger.info("--- PROXY INVOCATION START ---", { method: rawMethod, endpoint: route, environment: env.AMPLIFY_DATA_BUSINESS_ENV });

  let request;
  try {
    request = authorizeProxyRequest(rawMethod, rawEndpoint, payload, headers);
  } catch (error: any) {
    logger.error('PROXY_FORBIDDEN', { method: rawMethod, route });
    throw error;
  }
  const { method, endpoint } = request;
  if (method === 'POST' && endpoint === '/customers' && (!event.identity || JSON.parse(payload ?? '{}')?.meta?.cleer_id !== (event.identity as any).sub)) throw new Error('CUSTOMER_MUST_BE_CALLER');

  // v5: money-in calls must reference an agreement whose parties are within their account limits.
  // Throws "LIMIT_EXCEEDED|…" / "AGREEMENT_REQUIRED|…" — passed straight to the app.
  await guardAccountResolve(method, endpoint, (event.identity as any)?.sub);
  const cleanHeaders = await guardFunding(method, endpoint, JSON.stringify(request.headers), event.identity, payload);

  try {
    if (method === 'POST' && endpoint === '/charges') {
      const body = JSON.parse(payload ?? '{}');
      const paymentMethod = await executeWithTokenRetry('GET', `/payment-methods/${body.payment_method_id}`);
      await guardPaymentMethodResponse((event.identity as any).sub, paymentMethod);
    }
    const intent = await prepareCollection(method, endpoint, payload, (event.identity as any).sub);
    const responseData = await executeWithTokenRetry(method, endpoint, payload, cleanHeaders);
    if (intent) await saveCollectionResponse(intent.id, responseData);
    if (method === 'GET' && endpoint.startsWith('/payment-methods/')) await guardPaymentMethodResponse((event.identity as any).sub, responseData);
    if (method === 'POST' && endpoint === '/customers') await recordPaymentCustomer((event.identity as any).sub, responseData?.data?.id);
    logger.info("Proxy request successful", { route });
    return JSON.stringify(responseData);
  } catch (error: any) {
    logger.error(`[Proxy Error] Code: ${error.name || 'UNKNOWN'}`, { error_message: error.message, route });
    if (isTimeout(error) || error?.name === 'BUDGET_USED') {
      if (isTimeout(error) && MONEY_IN(method, endpoint)) {
        // Not a failure: the provider may have taken the payment. The intent row and the reference (the app sends the
        // same one again on its next tap) mean a retry can't charge twice, and the webhook / reconciliation settles it.
        logger.error('PAYMENT_OUTCOME_UNKNOWN', { route });
        const pending = new Error('PAYMENT_PENDING|The payment service didn’t answer in time. Your payment may still go through: check this deal before you pay again.');
        pending.name = 'PAYMENT_PENDING';
        throw pending;
      }
      const down = new Error('PAYMENT_SERVICE_UNAVAILABLE|We can’t reach the payment service right now. Try again in a few minutes.');
      down.name = 'PAYMENT_SERVICE_UNAVAILABLE';
      throw down;
    }
    // The provider turned down Cleer's own access, not the customer's sign-in. The app reads these two codes as
    // "log in again", which the customer cannot fix.
    if (error.name === '10401' || error.name === '10403') {
      const down = new Error('PAYMENT_SERVICE_UNAVAILABLE|We can’t reach the payment service right now. Try again in a few minutes.');
      down.name = 'PAYMENT_SERVICE_UNAVAILABLE';
      throw down;
    }
    if (error.name && error.name !== 'Error') {
      // The app reads a refusal as "CODE|message": put the provider's code where it can be read.
      if (/^\d+$/.test(error.name) && !String(error.message).includes('|')) error.message = `${error.name}|${error.message}`;
      throw error;
    }
    const fallbackError = new Error('We can’t reach the payment service right now. Try again in a few minutes.');
    fallbackError.name = '500';
    throw fallbackError;
  }
};

async function executeWithTokenRetry(method: string, endpoint: string, payload?: string | null, headers?: string | null) {
  let token = await getAccessToken();
  try {
    return await proxyRequest(method, endpoint, token, payload, headers);
  } catch (error: any) {
    const errCode = String(error.name || '');
    const errMsg = String(error.message || '').toLowerCase();
    if (errCode === '10401' || errCode === '1138422' || errMsg.includes('jwt expired') || errMsg.includes('unauthorized')) {
      logger.warn(`Cached token rejected (Code: ${errCode}). Refreshing and retrying…`);
      cachedToken = null;
      tokenExpiryTime = 0;
      token = await getAccessToken();
      return await proxyRequest(method, endpoint, token, payload, headers);
    }
    throw error;
  }
}

async function getAccessToken(): Promise<string> {
  const now = Date.now();
  if (cachedToken && now < tokenExpiryTime) return cachedToken;
  const environment = env.AMPLIFY_DATA_BUSINESS_ENV!;
  const token = await fetchNewToken({
    clientId: environment === 'prod' ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!,
    clientSecret: environment === 'prod' ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!,
    businessEnv: environment,
  });
  cachedToken = token;
  tokenExpiryTime = now + 9 * 60 * 1000; // v4 access tokens expire after ten minutes.
  return cachedToken;
}

async function proxyRequest(method: string, endpoint: string, token: string, payload?: string | null, customHeadersStr?: string | null) {
  const environment = env.AMPLIFY_DATA_BUSINESS_ENV!;
  const url = `${getBaseUrl(environment)}${endpoint}`;
  // Authorization is set last so caller headers can never replace it.
  const requestHeaders: Record<string, string> = { ...(customHeadersStr ? JSON.parse(customHeadersStr) : {}), 'Authorization': `Bearer ${token}`, 'Content-Type': 'application/json' };
  const remaining = Math.min(PER_CALL_MS, deadline - Date.now());
  // Nothing has been sent yet, so this is not an unknown outcome: the app is told to try again, never "may have gone".
  if (remaining < 1000) throw Object.assign(new Error('Payment service budget used up before sending'), { name: 'BUDGET_USED' });
  const options: RequestInit = { method, headers: requestHeaders, signal: AbortSignal.timeout(remaining) };
  if (payload && (method === 'POST' || method === 'PUT')) options.body = payload;

  const response = await fetch(url, options);
  const textData = await response.text();
  let data: any = {};
  try { data = JSON.parse(textData); }
  catch {
    logger.error("Non-JSON response from Flutterwave", { status: response.status });
    const parseError = new Error(`Flutterwave returned non-JSON response (HTTP ${response.status})`);
    parseError.name = response.status.toString();
    throw parseError;
  }

  if (!response.ok || data.status === 'failed') {
    const fwCode = String(data?.error?.code || data?.code || response.status || 'FW_UNKNOWN_ERROR');
    const fwMessage = data?.error?.message || data?.message || 'Flutterwave transaction failed';
    logger.warn("Flutterwave returned an error response", { http_status: response.status, fw_code: fwCode, fw_message: fwMessage });
    const error = new Error(fwMessage);
    error.name = fwCode;
    if (data?.errors) (error as any).validationErrors = JSON.stringify(data.errors);
    throw error;
  }
  logger.info("Flutterwave responded successfully", { http_status: response.status });
  return data;
}
