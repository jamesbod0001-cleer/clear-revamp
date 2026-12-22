const ADMIN_ONLY = new Set(['RiskAssessment', 'RiskLabel', 'RiskLabelReview', 'StaffMember', 'ApprovalRequest', 'StaffAccessGrant', 'StaffSecurityPolicy', 'ExceptionCase', 'OpsSwitch']);

/** No amounts, addresses, proof, messages, tokens, phone numbers or other record contents in events. */
export async function liveChange(client: any, kind: string, row: any, previous: any, eventId: string, now = Date.now()) {
  const ids = new Set<string>();
  const add = (value: unknown) => { if (typeof value === 'string' && value.length && value.length <= 128) ids.add(value); };
  const entityId = row.id ?? previous?.id;
  if (!entityId || !eventId) throw new Error('Missing change identity');
  let agreementId = row.agreementId ?? previous?.agreementId;
  const resolve = async (model: string, id: string) => {
    const r = await client.models[model].get({ id });
    if (r.errors?.length) throw new Error('Change scope lookup failed');
    return r.data;
  };
  const externalSupport = ['SupportThread', 'SupportMessage'].includes(kind) && (row.channel === 'WHATSAPP' || previous?.channel === 'WHATSAPP');
  if (!ADMIN_ONLY.has(kind) && !externalSupport) {
    for (const r of [row, previous]) {
      for (const id of Array.isArray(r?.participants) ? r.participants : []) add(id);
      if (kind === 'User') add(r?.id);
      for (const field of ['userId', 'owner', 'sellerId', 'buyerId']) add(r?.[field]);
    }
    if (!agreementId && row.disputeId) agreementId = (await resolve('Dispute', row.disputeId))?.agreementId;
    if (!ids.size && row.threadId) add((await resolve('SupportThread', row.threadId))?.userId);
    if (agreementId) {
      const agreement = await resolve('Agreement', agreementId);
      for (const id of agreement?.participants ?? []) add(id);
    }
  }
  return { id: `${kind}:${eventId}`, kind, entityId, agreementId: agreementId ?? null, participants: [...ids],
    createdAt: new Date(now).toISOString(), expiresAt: Math.floor(now / 1000) + 86400 };
}

export async function publishChange(client: any, change: any) {
  const result = await client.models.LiveChange.create(change);
  if (!result.errors?.length && result.data) return;
  // A retried DynamoDB stream record has the same ID, so it cannot generate duplicate notices.
  const old = await client.models.LiveChange.get({ id: change.id });
  if (old.errors?.length || !old.data) throw new Error('Live change publication failed');
}
