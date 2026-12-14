// Hosted branches must state their environment; inferring it from the branch name lets a
// production deploy on another branch run with sandbox behaviour.
export function resolveBusinessEnv(source: NodeJS.ProcessEnv = process.env): 'prod' | 'sandbox' {
    const value = source.AMPLIFY_DATA_BUSINESS_ENV;
    if (value === 'prod' || value === 'sandbox') return value;
    if (value) throw new Error(`AMPLIFY_DATA_BUSINESS_ENV must be 'prod' or 'sandbox', got '${value}'`);
    if (source.AWS_BRANCH || source.BRANCH_NAME) {
        throw new Error('AMPLIFY_DATA_BUSINESS_ENV must be set for hosted Amplify branches');
    }
    return 'sandbox'; // Local `ampx sandbox`
}

/**
 * Identity checks against Dojah's sandbox while payments keep their own mode (testing runs live rails, payments held).
 * Build-time only, and only for a deploy to the `testing` branch that asks for it: production can never verify real
 * users against sandbox data, whatever its settings say.
 */
export function identitySandbox(source: NodeJS.ProcessEnv = process.env): 'true' | 'false' {
    return source.AWS_BRANCH === 'testing' && source.IDENTITY_SANDBOX === 'true' ? 'true' : 'false';
}

/**
 * The opposite case: real identity checks (Dojah's live key) on testing while payments stay in the sandbox, to rehearse
 * ID verification before production. Build-time only, and only for a deploy to the `testing` branch that asks for it.
 * Each check is billed by Dojah and stores a real person's verification on testing.
 */
export function identityLiveOnTesting(source: NodeJS.ProcessEnv = process.env): boolean {
    return source.AWS_BRANCH === 'testing' && source.IDENTITY_LIVE_ON_TESTING === 'true' && source.IDENTITY_SANDBOX !== 'true';
}

/**
 * Whether an account must pass the ID check before its first transaction. The phone-only allowance exists so the
 * `testing` branch and local sandboxes can be exercised without a real NIN; production has none, and no setting
 * can give it one. A testing or sandbox deploy can rehearse the production rule with ID_REQUIRED_FROM_DAY_ONE=true.
 * Build-time only: the answer is written into every function's environment by backend.ts.
 */
export function idRequiredFromDayOne(source: NodeJS.ProcessEnv = process.env): 'true' | 'false' {
    const production = resolveBusinessEnv(source) === 'prod' && source.AWS_BRANCH !== 'testing';
    return production || source.ID_REQUIRED_FROM_DAY_ONE === 'true' ? 'true' : 'false';
}

/**
 * Which kind of courier key this deploy must hold: 'live' only on production (business env prod, not the testing
 * branch, which can run live payment rails). Build-time only: written into the courier functions' environment as
 * SHIPBUBBLE_KEY_MODE, and checked against the key's prefix when the courier starts.
 */
export function courierKeyMode(source: NodeJS.ProcessEnv = process.env): 'live' | 'sandbox' {
    return resolveBusinessEnv(source) === 'prod' && source.AWS_BRANCH !== 'testing' ? 'live' : 'sandbox';
}

/**
 * Dellyman's address for this deploy, checked at build time. Its test and live keys look alike, so the address is what
 * keeps them apart: only production may use the live one, and production may not use the test one (it would book
 * deliveries no rider comes for). Unset, a deploy uses the address that fits it. The secret also names its own
 * environment, which the adapter checks against this address when it runs.
 */
export function dellymanBaseUrl(source: NodeJS.ProcessEnv = process.env): string {
    const test = 'https://dev.dellyman.com/api/v3.0', live = 'https://dellyman.com/api/v3.0';
    const expected = courierKeyMode(source) === 'live' ? live : test;
    const given = (source.DELLYMAN_BASE_URL ?? '').trim().replace(/\/+$/, '');
    if (given && given !== expected) throw new Error(`DELLYMAN_BASE_URL must be ${expected} for this deploy`);
    return expected;
}

/**
 * The practice courier (made-up prices, delivers by itself) while real payments are on. Allowed only on the `testing`
 * branch and only when the deploy asks for it (owner, 14 Dec 2026: keep it until the real couriers are set up).
 * Production can never have it, whatever its settings say. Build-time only: written into the courier functions'
 * environment under the same name, so the next deploy's settings capture carries it forward.
 */
export function practiceCourierOnLive(source: NodeJS.ProcessEnv = process.env): 'true' | undefined {
    return source.AWS_BRANCH === 'testing' && source.PRACTICE_COURIER_ON_LIVE === 'true' ? 'true' : undefined;
}
