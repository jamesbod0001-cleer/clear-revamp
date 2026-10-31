const withoutApprovalId = (payload: Record<string, unknown>) => {
    const { approvalId: _ignored, ...rest } = payload;
    return rest;
};

const canonical = (value: unknown): unknown => {
    if (Array.isArray(value)) return value.map(canonical);
    if (value && typeof value === 'object') {
        return Object.fromEntries(Object.keys(value as object).sort().map((k) => [k, canonical((value as any)[k])]));
    }
    return value;
};

/** True only if the request being run is the one that was approved. */
export function samePayload(stored: unknown, request: Record<string, unknown>): boolean {
    const approved = typeof stored === 'string' ? JSON.parse(stored) : stored;
    return JSON.stringify(canonical(withoutApprovalId(approved as Record<string, unknown>))) === JSON.stringify(canonical(withoutApprovalId(request)));
}

const USE_APPROVAL = /* GraphQL */ `mutation UseApproval($input: UpdateApprovalRequestInput!, $condition: ModelApprovalRequestConditionInput) {
  updateApprovalRequest(input: $input, condition: $condition) { id }
}`;

/** Marks an approval used, only if nobody else has. */
export async function useApproval(client: any, id: string): Promise<boolean> {
    try {
        const result = await client.graphql({ query: USE_APPROVAL, variables: { input: { id, status: 'USED' }, condition: { status: { eq: 'APPROVED' } } } });
        return !result.errors?.length;
    } catch {
        return false;
    }
}
