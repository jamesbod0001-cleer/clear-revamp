// The generated client's model.update ignores conditions, so this calls the mutation directly.
const UPDATE_IF = /* GraphQL */ `mutation UpdateAgreementIf($input: UpdateAgreementInput!, $condition: ModelAgreementConditionInput) {
  updateAgreement(input: $input, condition: $condition) { id status }
}`;

/** Writes only if the stored status still matches. Returns false when another write got there first. */
export async function updateAgreementIfStatus(client: any, input: Record<string, unknown>, expectedStatus: string): Promise<boolean> {
    try {
        const result = await client.graphql({ query: UPDATE_IF, variables: { input, condition: { status: { eq: expectedStatus } } } });
        return !result.errors?.length;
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
        return !result.errors?.length;
    } catch {
        return false;
    }
}
