type Agreement = { senderId?: string | null; recipientId?: string | null; initiatorRole?: string | null; status?: string | null; acceptedAt?: string | null };
export function chatAccepted(a: Agreement | null | undefined): boolean {
  if (!a?.senderId || !a.recipientId || a.senderId === a.recipientId) return false;
  if (['DRAFT', 'AWAITING_RECIPIENT', 'REJECTED'].includes(a.status ?? '')) return false;
  // Funding alone does not prove the invited seller accepted a buyer-created agreement.
  return !!a.acceptedAt || (a.initiatorRole === 'RECIPIENT' && ['AWAITING_FUNDING', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'DISPUTED', 'RELEASED'].includes(a.status ?? ''));
}
export function canSendChat(a: Agreement | null | undefined): boolean {
  return chatAccepted(a) && !['CANCELLED', 'REJECTED', 'RELEASED'].includes(a?.status ?? '');
}
