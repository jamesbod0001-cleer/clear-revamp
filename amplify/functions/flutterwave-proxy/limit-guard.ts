import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/flutterwave-proxy';
import type { Schema } from '../../data/resource';
import { assertAgreementWithinLimits } from '../shared/limits';

/**
 * v5 — account-limit guard for money-in calls (used by handler.ts).
 * The app already sends meta.cleer_agreement_id on /charges and /virtual-accounts
 * (AmplifyFlutterwaveRepositoryImpl.createCharge + FlutterwaveUseCase.initiatePayWithBankTransfer),
 * so no client change is needed. An X-Cleer-Agreement-Id header is also accepted and stripped.
 */
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const FUNDING = /^\/(charges|virtual-accounts)(\?|$)/;
const fail = (code: string, msg: string): never => { const e = new Error(`${code}|${msg}`); e.name = code; throw e; };

export async function guardFunding(method: string, endpoint: string, headersStr: string | null | undefined, identity: any, payloadStr?: string | null) {
  const headers: Record<string, string> = headersStr ? JSON.parse(headersStr) : {};
  const headerKey = Object.keys(headers).find((k) => k.toLowerCase() === 'x-cleer-agreement-id');
  const headerId = headerKey ? headers[headerKey] : undefined;
  if (headerKey) delete headers[headerKey];
  if (method === 'POST' && FUNDING.test(endpoint)) {
    let metaId: string | undefined;
    try { metaId = JSON.parse(payloadStr ?? '{}')?.meta?.cleer_agreement_id; } catch { /* unparseable → handled below */ }
    if (headerId && metaId && headerId !== metaId) fail('AGREEMENT_REQUIRED', 'Agreement reference mismatch.');
    const agreementId = headerId ?? metaId;
    if (!agreementId) fail('AGREEMENT_REQUIRED', 'Missing agreement reference.');
    const { data: a } = await client.models.Agreement.get({ id: agreementId! });
    if (!a || !(a.participants ?? []).includes(identity?.sub)) fail('NOT_FOUND', 'Agreement not found.');
    if (a!.status !== 'AWAITING_FUNDING') fail('NOT_PAYABLE', 'This agreement is not waiting for payment.');
    // v7: buyer-created agreements can only be paid after the seller accepts, and within 48h of that.
    if (a!.initiatorRole === 'SENDER' && !a!.acceptedAt) fail('NOT_ACCEPTED', 'The seller hasn’t accepted yet. You’ll pay once they do.');
    if (a!.payBy && Date.parse(a!.payBy) < Date.now()) fail('PAY_EXPIRED', 'The time to pay has passed. Start a new agreement.');
    await assertAgreementWithinLimits(client, a!); // LIMIT_EXCEEDED|… → app shows the verify-NIN sheet
  }
  return Object.keys(headers).length ? JSON.stringify(headers) : null;
}
