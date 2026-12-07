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
