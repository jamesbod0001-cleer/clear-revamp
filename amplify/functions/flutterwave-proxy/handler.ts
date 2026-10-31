// amplify/functions/flutterwave-proxy/handler.ts — v5 full replacement (adds the account-limit funding guard)

import type { Schema } from "../../data/resource";
import { env } from '$amplify/env/flutterwave-proxy';
import { Logger } from "@aws-lambda-powertools/logger";
import { getBaseUrl, getAccessToken as fetchNewToken } from "../shared/flutterwave.client";
import { guardFunding } from './limit-guard';

const logger = new Logger({ logLevel: "INFO", serviceName: "flutterwave-proxy" });

let cachedToken: string | null = null;
let tokenExpiryTime = 0;

export const handler: Schema["flutterwaveProxy"]["functionHandler"] = async (event) => {
  const { method, endpoint, payload, headers } = event.arguments;
  logger.info("--- PROXY INVOCATION START ---", { method, endpoint, environment: env.AMPLIFY_DATA_BUSINESS_ENV || 'sandbox', payload_preview: sanitizePayloadForLog(payload) });

  // v5: money-in calls must reference an agreement whose parties are within their account limits.
  // Throws "LIMIT_EXCEEDED|…" / "AGREEMENT_REQUIRED|…" — passed straight to the app.
  const cleanHeaders = await guardFunding(method, endpoint, headers, event.identity, payload);

  try {
    const responseData = await executeWithTokenRetry(method, endpoint, payload, cleanHeaders);
    logger.info("Proxy request successful", { endpoint });
    return JSON.stringify(responseData);
  } catch (error: any) {
    logger.error(`[Proxy Error] Code: ${error.name || 'UNKNOWN'}`, { error_message: error.message, validation_errors: error.validationErrors, endpoint, stack: error.stack });
    if (error.name && error.name !== 'Error') throw error;
    const fallbackError = new Error('Payment gateway error.');
    fallbackError.name = '500';
    throw fallbackError;
  }
};

function sanitizePayloadForLog(payloadStr?: string | null): string | null {
  if (!payloadStr) return null;
  try {
    const parsed = JSON.parse(payloadStr);
    if (parsed.card) parsed.card = { ...parsed.card, encrypted_card_number: '***', encrypted_cvv: '***' };
    return JSON.stringify(parsed);
  } catch {
    return '[Unparseable Payload]';
  }
}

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
  const environment = env.AMPLIFY_DATA_BUSINESS_ENV || 'sandbox';
  const token = await fetchNewToken({
    clientId: environment === 'prod' ? env.FLW_PROD_CLIENT_ID! : env.FLW_SANDBOX_CLIENT_ID!,
    clientSecret: environment === 'prod' ? env.FLW_PROD_CLIENT_SECRET! : env.FLW_SANDBOX_CLIENT_SECRET!,
    businessEnv: environment,
  });
  cachedToken = token;
  tokenExpiryTime = now + 15 * 60 * 1000 - 60 * 1000;
  return cachedToken;
}

async function proxyRequest(method: string, endpoint: string, token: string, payload?: string | null, customHeadersStr?: string | null) {
  const environment = env.AMPLIFY_DATA_BUSINESS_ENV || 'sandbox';
  const url = `${getBaseUrl(environment)}${endpoint}`;
  logger.info(`Sending ${method} request to Flutterwave: ${url}`, { environment, payload: sanitizePayloadForLog(payload) });

  const requestHeaders: Record<string, string> = { 'Authorization': `Bearer ${token}`, 'Content-Type': 'application/json' };
  if (customHeadersStr) {
    try { Object.assign(requestHeaders, JSON.parse(customHeadersStr)); }
    catch { logger.warn("Failed to parse custom headers", { customHeadersStr }); }
  }
  const options: RequestInit = { method, headers: requestHeaders };
  if (payload && (method === 'POST' || method === 'PUT')) options.body = payload;

  const response = await fetch(url, options);
  const textData = await response.text();
  let data: any = {};
  try { data = JSON.parse(textData); }
  catch {
    logger.error("Non-JSON response from Flutterwave", { status: response.status, raw_response: textData });
    const parseError = new Error(`Flutterwave returned non-JSON response (HTTP ${response.status})`);
    parseError.name = response.status.toString();
    throw parseError;
  }

  if (!response.ok || data.status === 'failed') {
    const fwCode = String(data?.error?.code || data?.code || response.status || 'FW_UNKNOWN_ERROR');
    const fwMessage = data?.error?.message || data?.message || 'Flutterwave transaction failed';
    logger.warn("Flutterwave returned an error response", { http_status: response.status, fw_code: fwCode, fw_message: fwMessage, response_body: data, endpoint, sanitized_payload: sanitizePayloadForLog(payload) });
    const error = new Error(fwMessage);
    error.name = fwCode;
    if (data?.errors) (error as any).validationErrors = JSON.stringify(data.errors);
    throw error;
  }
  logger.info("Flutterwave responded successfully", { http_status: response.status, endpoint });
  return data;
}
