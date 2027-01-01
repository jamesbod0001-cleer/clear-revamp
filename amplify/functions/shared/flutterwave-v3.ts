// Hosted card checkout. Flutterwave's documented hosted link is on v3, so cards use v3 and everything else stays on v4.
import type { ProviderCharge } from './funding-check';

const BASE = 'https://api.flutterwave.com/v3';

const secretKey = () => {
    const key = process.env.FLW_V3_SECRET_KEY;
    if (!key) throw new Error('FLW_V3_SECRET_KEY is not set');
    return key;
};

const headers = () => ({ Authorization: `Bearer ${secretKey()}`, 'Content-Type': 'application/json' });

export const HOSTED_PREFIX = 'hosted_';
export const V3_PREFIX = 'v3_';
export const isV3Id = (id: string) => id.startsWith(HOSTED_PREFIX) || id.startsWith(V3_PREFIX);

export function toProviderCharge(data: any): ProviderCharge | null {
    if (!data?.id) return null;
    return { id: `${V3_PREFIX}${data.id}`, status: data.status, amount: data.amount, currency: data.currency, reference: data.tx_ref, meta: data.meta ?? null,
        ...(typeof data.card?.country === 'string' ? { card: { country: data.card.country } } : {}) };
}

export interface HostedLinkRequest {
    reference: string; amount: number; currency: string; redirectUrl: string; agreementId: string;
    customer: { email: string; name: string; phone?: string | null };
}

export async function createHostedLink(r: HostedLinkRequest): Promise<string> {
    const response = await fetch(`${BASE}/payments`, {
        method: 'POST',
        redirect: 'error', signal: AbortSignal.timeout(12000),
        headers: headers(),
        body: JSON.stringify({
            tx_ref: r.reference, amount: r.amount, currency: r.currency, redirect_url: r.redirectUrl, payment_options: 'card',
            customer: { email: r.customer.email, name: r.customer.name, phonenumber: r.customer.phone ?? undefined },
            meta: { cleer_agreement_id: r.agreementId },
        }),
    });
    const body: any = await response.json().catch(() => null);
    const link = body?.data?.link;
    if (!response.ok || typeof link !== 'string') throw new Error(`Hosted checkout failed (HTTP ${response.status})`);
    return link;
}

/** Looks a charge up by our id. Returns null if Flutterwave has no such transaction. Outages throw, so callers retry. */
export async function fetchV3Charge(id: string): Promise<ProviderCharge | null> {
    const path = id.startsWith(HOSTED_PREFIX)
        ? `/transactions/verify_by_reference?tx_ref=${encodeURIComponent(id.slice(HOSTED_PREFIX.length))}`
        : `/transactions/${encodeURIComponent(id.slice(V3_PREFIX.length))}/verify`;
    const response = await fetch(`${BASE}${path}`, { headers: headers(), signal: AbortSignal.timeout(10000) });
    if (response.status === 400 || response.status === 404) return null;
    if (!response.ok) throw new Error(`Verification failed with status ${response.status}`);
    return toProviderCharge((await response.json())?.data);
}

/**
 * The verified transaction as Flutterwave holds it, card object included (saved cards read the token from it). Never
 * pass this on to anything that stores or returns charges: use fetchV3Charge for that.
 */
export async function fetchV3Transaction(id: string): Promise<any | null> {
    if (!id.startsWith(V3_PREFIX)) return null;
    const response = await fetch(`${BASE}/transactions/${encodeURIComponent(id.slice(V3_PREFIX.length))}/verify`, { headers: headers(), signal: AbortSignal.timeout(12000) });
    if (response.status === 400 || response.status === 404) return null;
    if (!response.ok) throw new Error(`Verification failed with status ${response.status}`);
    return (await response.json())?.data ?? null;
}

export interface TokenizedChargeRequest { token: string; amount: number; currency: string; email: string; reference: string; agreementId: string; }
/** What Flutterwave answered to a saved-card charge. This never marks anything paid: the verify path does that. */
export interface TokenizedChargeAnswer { httpStatus: number; status: string | null; chargeStatus: string | null; message: string | null; needsAuth: boolean; }

/** Charges a saved card (Flutterwave's tokenized charge). The answer is only a hint; callers verify by reference. */
export async function chargeV3Token(r: TokenizedChargeRequest): Promise<TokenizedChargeAnswer> {
    const response = await fetch(`${BASE}/tokenized-charges`, {
        method: 'POST', redirect: 'error', signal: AbortSignal.timeout(20000), headers: headers(),
        body: JSON.stringify({ token: r.token, amount: r.amount, currency: r.currency, country: 'NG', email: r.email, tx_ref: r.reference,
            narration: 'Cleer payment', meta: { cleer_agreement_id: r.agreementId, cleer_saved_card: true } }),
    });
    const body: any = await response.json().catch(() => null);
    const data = body?.data ?? {};
    const auth = data?.meta?.authorization ?? body?.meta?.authorization;
    const message = typeof body?.message === 'string' ? body.message.slice(0, 200) : null;
    return {
        httpStatus: response.status,
        status: typeof body?.status === 'string' ? body.status.toLowerCase() : null,
        chargeStatus: typeof data?.status === 'string' ? data.status.toLowerCase() : null,
        message,
        needsAuth: !!auth?.mode || !!data?.auth_url || /authori[sz]|otp|redirect|pin/i.test(message ?? ''),
    };
}

export async function refundV3Charge(id: string, amount: number): Promise<any> {
    const response = await fetch(`${BASE}/transactions/${encodeURIComponent(id.slice(V3_PREFIX.length))}/refund`, { method: 'POST', headers: headers(), body: JSON.stringify({ amount }), signal: AbortSignal.timeout(20000) });
    if (!response.ok) throw new Error(`Refund failed with status ${response.status}`);
    return response.json();
}


export async function fetchV3Refund(id: string) {
    if (!/^\d{1,20}$/.test(id)) throw new Error('Invalid legacy refund ID');
    const response = await fetch(`${BASE}/refunds/${id}`, { headers: headers(), signal: AbortSignal.timeout(15000) });
    const body = await response.json().catch(() => null);
    const refund = body?.data ?? body;
    if (!response.ok || String(refund?.id) !== id || !/^\d+$/.test(String(refund.transaction_id))) {
        throw new Error('Legacy refund could not be verified');
    }
    return { ...refund, charge_id: `${V3_PREFIX}${refund.transaction_id}` };
}
