import { assertAgreementWithinLimits } from './limits';

const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };

/** Whether this agreement may take a payment now. Same rules for the proxy and hosted checkout. */
export async function assertPayable(client: any, a: any, callerId?: string) {
  if (!a || !(a.participants ?? []).includes(callerId)) fail('NOT_FOUND', 'Agreement not found.');
  if (a.status !== 'AWAITING_FUNDING') fail('NOT_PAYABLE', 'This agreement is not waiting for payment.');
  // v7: buyer-created agreements can only be paid after the seller accepts, and within 48h of that.
  if (a.initiatorRole === 'SENDER' && !a.acceptedAt) fail('NOT_ACCEPTED', 'The seller hasn’t accepted yet. You’ll pay once they do.');
  if (a.payBy && Date.parse(a.payBy) < Date.now()) fail('PAY_EXPIRED', 'The time to pay has passed. Start a new agreement.');
  await assertAgreementWithinLimits(client, a); // LIMIT_EXCEEDED|… → app shows the verify-NIN sheet
}
