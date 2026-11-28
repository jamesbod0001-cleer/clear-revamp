type Invitation = Record<string, any>;
export function counterpartyField(item: Invitation) { return item.initiatorRole === 'SENDER' ? 'recipientId' : 'senderId'; }
/** A preassigned account is not evidence that anyone accepted the invitation. */
export function invitationAssignmentError(item: Invitation, callerId: string): string | null {
  const assigned = item[counterpartyField(item)];
  if (!assigned || assigned === callerId) return null;
  return item.acceptedAt ? 'LINK_ALREADY_USED' : 'LINK_ASSIGNED_TO_OTHER_ACCOUNT';
}
const snapshot = (field: string, value: any) => value == null
  ? { or: [{ [field]: { attributeExists: false } }, { [field]: { attributeType: '_null' } }] }
  : { [field]: { eq: value } };
export function invitationClaimCondition(item: Invitation) {
  return { and: [
    { status: { eq: item.status } },
    { participants: { size: { eq: (item.participants ?? []).length } } },
    ...[counterpartyField(item), 'shortCode', 'amount', 'currency', 'description', 'disbursementType', 'acceptedAt', 'linkRevokedAt', 'linkExpiresAt', 'linkLocked', 'invitedPhone']
      .map(field => snapshot(field, item[field])),
  ] };
}
export async function claimInvitation(client: any, item: Invitation, callerId: string): Promise<void> {
  const field = counterpartyField(item);
  try {
    const r = await client.graphql({
      query: 'mutation ClaimInvitation($input: UpdateAgreementInput!, $condition: ModelAgreementConditionInput) { updateAgreement(input: $input, condition: $condition) { id } }',
      variables: { input: { id: item.id, participants: [...new Set([...(item.participants ?? []), callerId])], [field]: callerId, lastUpdatedBy: callerId }, condition: invitationClaimCondition(item) },
    });
    if (!r.errors?.length && r.data?.updateAgreement?.id) return;
  } catch { /* A failed or ambiguous response is not evidence of another acceptance. */ }
  const fresh = await client.models.Agreement.get({ id: item.id }).catch(() => null);
  if (!fresh?.errors?.length && fresh?.data) {
    const current = fresh.data;
    if (current[field] === callerId && current.participants?.includes(callerId)) return;
    const reason = invitationAssignmentError(current, callerId);
    if (reason) throw new Error(`${reason}|This invitation belongs to another Cleer account.`);
  }
  throw new Error('JOIN_RETRY_REQUIRED|We could not join this agreement. Refresh the link and try again.');
}
