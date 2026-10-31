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
