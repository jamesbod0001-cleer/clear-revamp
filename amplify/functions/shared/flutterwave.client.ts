import { refundV3Charge, V3_PREFIX } from './flutterwave-v3';
import { Logger } from "@aws-lambda-powertools/logger";

const logger = new Logger({ serviceName: "flutterwave-client" });

export interface FlutterwaveConfig {
    clientId: string;
    clientSecret: string;
    businessEnv: string; // 'prod' or 'sandbox'
}

export function getBaseUrl(businessEnv: string): string {
    return businessEnv === 'prod'
        ? 'https://f4bexperience.flutterwave.com'
        : 'https://developersandbox-api.flutterwave.com';
}

export async function getAccessToken(config: FlutterwaveConfig): Promise<string> {
    logger.info(`Requesting access token for ${config.businessEnv} environment`);

    const response = await fetch('https://idp.flutterwave.com/realms/flutterwave/protocol/openid-connect/token', {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({
            client_id: config.clientId,
            client_secret: config.clientSecret,
            grant_type: 'client_credentials'
        })
    });

    if (!response.ok) {
        const errorText = await response.text();
        throw new Error(`Auth failed with status ${response.status}: ${errorText}`);
    }

    const data = await response.json();
    return data.access_token;
}

export async function verifyCharge(flwId: string, accessToken: string, businessEnv: string) {
    logger.info(`Verifying charge ID: ${flwId}`);
    const baseUrl = getBaseUrl(businessEnv);

    const response = await fetch(`${baseUrl}/charges/${flwId}`, {
        method: 'GET',
        headers: {
            'Accept': 'application/json',
            'Authorization': `Bearer ${accessToken}`
        }
    });

    if (!response.ok) {
        const errorText = await response.text();
        throw new Error(`Verification failed with status ${response.status}: ${errorText}`);
    }

    return await response.json();
}

export interface CreateRefundParams {
    chargeId: string;
    amount: number;
    reason: string;
    accessToken: string;
    businessEnv: string;
}

export async function createRefund(params: CreateRefundParams) {
    if (params.chargeId.startsWith(V3_PREFIX)) return normalizeV3Refund(await refundV3Charge(params.chargeId, params.amount));
    logger.info(`Initiating refund for charge ID: ${params.chargeId}, amount: ${params.amount}`);
    const baseUrl = getBaseUrl(params.businessEnv);

    const response = await fetch(`${baseUrl}/refunds`, {
        method: 'POST',
        headers: {
            'Content-Type': 'application/json',
            'Authorization': `Bearer ${params.accessToken}`
        },
        body: JSON.stringify({
            charge_id: params.chargeId,
            amount: params.amount,
            reason: params.reason
        })
    });

    if (!response.ok) {
        const errorText = await response.text();
        throw new Error(`Refund failed with status ${response.status}: ${errorText}`);
    }

    return await response.json();
}

export async function listChargesByVirtualAccount(virtualAccountId: string, accessToken: string, businessEnv: string) {
    logger.info(`Listing charges for Virtual Account ID: ${virtualAccountId}`);
    const baseUrl = getBaseUrl(businessEnv);

    const response = await fetch(`${baseUrl}/charges?virtual_account_id=${virtualAccountId}`, {
        method: 'GET',
        headers: {
            'Accept': 'application/json',
            'Authorization': `Bearer ${accessToken}`
        }
    });

    if (!response.ok) {
        const errorText = await response.text();
        throw new Error(`Failed to list charges for virtual account with status ${response.status}: ${errorText}`);
    }

    const data = await response.json();
    return data.data || [];
}

/** Token for code paths that don't hold typed env (secrets are loaded into process.env at cold start). */
export function tokenFromProcessEnv(): Promise<string> {
    const businessEnv = process.env.AMPLIFY_DATA_BUSINESS_ENV!;
    const prod = businessEnv === 'prod';
    return getAccessToken({
        clientId: (prod ? process.env.FLW_PROD_CLIENT_ID : process.env.FLW_SANDBOX_CLIENT_ID)!,
        clientSecret: (prod ? process.env.FLW_PROD_CLIENT_SECRET : process.env.FLW_SANDBOX_CLIENT_SECRET)!,
        businessEnv,
    });
}

/** The account's name as the bank reports it. Client-saved names are never trusted for payouts. */
export async function resolveAccountName(accountNumber: string, bankCode: string, accessToken: string, businessEnv: string): Promise<string> {
    const response = await fetch(`${getBaseUrl(businessEnv)}/banks/account-resolve`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ currency: 'NGN', account: { code: bankCode, number: accountNumber } }),
    });
    const body: any = await response.json().catch(() => null);
    const name = body?.data?.account_name;
    if (!response.ok || typeof name !== 'string' || !name) throw new Error(`Account name lookup failed (HTTP ${response.status})`);
    return name;
}

const normalizeV3Refund = (body: any) => ({ data: { id: body?.data?.id != null ? String(body.data.id) : undefined, status: body?.data?.status } });
