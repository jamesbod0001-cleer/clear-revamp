// amplify/functions/flutterwave-proxy/proxy-policy.ts
// Allowlist of the Flutterwave calls the app makes. Anything else is refused before a token is used.

const ID = '[A-Za-z0-9_-]+';
const ALLOWED_HEADERS = new Set(['x-idempotency-key', 'x-cleer-agreement-id']);
const CHARGE_LIST_FILTERS = ['virtual_account_id', 'reference'];
const CHARGE_LIST_KEYS = new Set([...CHARGE_LIST_FILTERS, 'status', 'to', 'from', 'page', 'size']);

const ROUTES: Array<{ method: string; path: RegExp }> = [
    { method: 'GET', path: /^\/banks\?country=[A-Za-z]{2}$/ },
    { method: 'POST', path: /^\/banks\/account-resolve$/ },
    { method: 'POST', path: /^\/customers$/ },
    { method: 'POST', path: /^\/payment-methods$/ },
    { method: 'GET', path: new RegExp(`^/payment-methods/${ID}$`) },
    { method: 'POST', path: /^\/virtual-accounts$/ },
    { method: 'POST', path: /^\/charges$/ },
    { method: 'GET', path: new RegExp(`^/charges/${ID}$`) },
    { method: 'PUT', path: new RegExp(`^/charges/${ID}$`) },
];

export interface ProxyRequest {
    method: string;
    endpoint: string;
    headers: Record<string, string>;
}

function forbidden(reason: string): Error {
    const error = new Error(`Request not allowed: ${reason}`);
    error.name = 'PROXY_FORBIDDEN';
    return error;
}

function isAllowedChargeList(method: string, endpoint: string): boolean {
    if (method !== 'GET' || !endpoint.startsWith('/charges?')) return false;
    const query = endpoint.slice('/charges?'.length);
    if (!/^[A-Za-z0-9_=&%.:+-]+$/.test(query)) return false;
    const params = new URLSearchParams(query);
    if (new Set(params.keys()).size !== [...params.keys()].length) return false;
    if ([...params.keys()].some((key) => !CHARGE_LIST_KEYS.has(key))) return false;
    // An unfiltered list would expose every customer's charges.
    return CHARGE_LIST_FILTERS.filter((key) => !!params.get(key)).length === 1;
}

function parsePayload(payload?: string | null): any {
    try {
        return payload ? JSON.parse(payload) : null;
    } catch {
        throw forbidden('invalid payload');
    }
}

function checkPayload(method: string, endpoint: string, payload?: string | null) {
    // Once installed apps have updated, card details can only be entered on the hosted page.
    if (process.env.LOCK_CLIENT_ACCESS === 'true') {
        if (method === 'PUT') throw forbidden('card authorization moved to hosted checkout');
        if (endpoint === '/payment-methods' && parsePayload(payload)?.type === 'card') throw forbidden('card entry moved to hosted checkout');
    }
    if (method === 'PUT') {
        // Charge updates only submit a PIN or OTP; meta binds a charge to its agreement and must not change.
        const body = parsePayload(payload);
        if (!body?.authorization || Object.keys(body).some((key) => key !== 'authorization')) {
            throw forbidden('charge updates may only contain authorization');
        }
    }
    if (method === 'POST' && (endpoint === '/charges' || endpoint === '/virtual-accounts')) {
        const agreementId = parsePayload(payload)?.meta?.cleer_agreement_id;
        if (typeof agreementId !== 'string' || !agreementId) {
            throw forbidden('money-in calls must reference an agreement');
        }
    }
}

function cleanHeaders(headers?: string | null): Record<string, string> {
    if (!headers) return {};
    let parsed: unknown;
    try {
        parsed = JSON.parse(headers);
    } catch {
        throw forbidden('invalid headers');
    }
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw forbidden('invalid headers');
    const clean: Record<string, string> = {};
    for (const [key, value] of Object.entries(parsed)) {
        if (!ALLOWED_HEADERS.has(key.toLowerCase()) || typeof value !== 'string') throw forbidden('header not allowed');
        clean[key] = value;
    }
    return clean;
}

export function authorizeProxyRequest(
    method: string,
    endpoint: string,
    payload?: string | null,
    headers?: string | null
): ProxyRequest {
    const verb = String(method).toUpperCase();
    const allowed = ROUTES.some((route) => route.method === verb && route.path.test(endpoint))
        || isAllowedChargeList(verb, endpoint);
    if (!allowed) throw forbidden('endpoint not allowed');
    checkPayload(verb, endpoint, payload);
    return { method: verb, endpoint, headers: cleanHeaders(headers) };
}
