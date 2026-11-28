// The generated client's model.update ignores conditions, so this calls the mutation directly.
const UPDATE_IF = /* GraphQL */ `mutation UpdateAgreementIf($input: UpdateAgreementInput!, $condition: ModelAgreementConditionInput) {
  updateAgreement(input: $input, condition: $condition) { id status participants updatedAt }
}`;

/** Writes only if the stored status still matches. Returns false when another write got there first. */
export async function updateAgreementIfStatus(client: any, input: Record<string, unknown>, expectedStatus: string): Promise<boolean> {
    try {
        const result = await client.graphql({ query: UPDATE_IF, variables: { input, condition: { status: { eq: expectedStatus } } } });
        return !result.errors?.length && !!result.data?.updateAgreement;
    } catch {
        return false;
    }
}

const UPDATE_USER_IF = /* GraphQL */ `mutation UpdateUserIf($input: UpdateUserInput!, $condition: ModelUserConditionInput) {
  updateUser(input: $input, condition: $condition) { id }
}`;

/** Empties the referral balance only if it still holds this amount, so a double tap can't pay twice. */
export async function debitReferralBalance(client: any, userId: string, amount: number): Promise<boolean> {
    try {
        const result = await client.graphql({ query: UPDATE_USER_IF, variables: { input: { id: userId, referralBalance: 0 }, condition: { referralBalance: { eq: amount } } } });
        return !result.errors?.length && !!result.data?.updateUser;
    } catch {
        return false;
    }
}

/** Writes only if `condition` holds. Returns false when it doesn't. */
export async function updateAgreementIf(client: any, input: Record<string, unknown>, condition: Record<string, unknown>): Promise<boolean> {
    try {
        const result = await client.graphql({ query: UPDATE_IF, variables: { input, condition } });
        return !result.errors?.length && !!result.data?.updateAgreement;
    } catch {
        return false;
    }
}

const UPDATE_REFERRAL_IF = /* GraphQL */ `mutation UpdateReferralIf($input: UpdateReferralInput!, $condition: ModelReferralConditionInput) {
  updateReferral(input: $input, condition: $condition) { id }
}`;

/** Moves a referral on only if it is still in `expectedStatus`, so it can be rewarded once. */
export async function updateReferralIfStatus(client: any, input: Record<string, unknown>, expectedStatus: string): Promise<boolean> {
    try {
        const result = await client.graphql({ query: UPDATE_REFERRAL_IF, variables: { input, condition: { status: { eq: expectedStatus } } } });
        return !result.errors?.length && !!result.data?.updateReferral;
    } catch {
        return false;
    }
}

/** Adds to a referral balance, retrying if another write changed it first. */
export async function creditReferralBalance(client: any, userId: string, amount: number): Promise<boolean> {
    for (let attempt = 0; attempt < 5; attempt++) {
        const { data: user } = await client.models.User.get({ id: userId });
        if (!user) return false;
        const balance = user.referralBalance ?? null;
        const condition = balance === null ? { referralBalance: { attributeExists: false } } : { referralBalance: { eq: balance } };
        try {
            const result = await client.graphql({ query: UPDATE_USER_IF, variables: { input: { id: userId, referralBalance: (balance ?? 0) + amount }, condition } });
            if (!result.errors?.length && result.data?.updateUser) return true;
        } catch { /* lost the race: read again */ }
    }
    return false;
}
