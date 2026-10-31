import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/verify-business';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';
import { nameMatchScore, NAME_MATCH_AUTO } from '../shared/name-match';
import { getIdentityProvider } from '../shared/providers/identity-provider';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

/** Handles lookupBusiness (query) and submitBusinessVerification (mutation). Requires NIN tier first. */
export const handler = async (event: any) => {
  const { sub } = caller(event);
  const { data: user } = await client.models.User.get({ id: sub });
  if (!user) fail('USER_NOT_FOUND');
  if (user.kycTier !== 'NIN' && user.kycTier !== 'BUSINESS') fail('NIN_REQUIRED', 'Verify your NIN before adding a business.');

  const type = String(event.arguments.type).toUpperCase() as 'BN' | 'RC';
  const number = String(event.arguments.number).replace(/\D/g, '');
  if (!['BN', 'RC'].includes(type) || !/^\d{4,8}$/.test(number)) fail('INVALID_NUMBER', 'Enter a valid BN or RC number.');

  const cac = await getIdentityProvider().lookupCac(type, number);
  const legal = `${user.legalFirstName} ${user.legalLastName}`;
  const onRecord = !!cac.people?.some(p => nameMatchScore(legal, p.name) >= NAME_MATCH_AUTO);

  if (event.fieldName === 'lookupBusiness') {
    return { found: cac.found, registeredName: cac.name, registryStatus: cac.status, type, number, nameOnRecord: onRecord };
  }

  // submitBusinessVerification
  if (!cac.found) fail('NOT_FOUND', 'No CAC record for that number.');
  if (cac.status && !/active/i.test(cac.status)) fail('INACTIVE', 'This business is not active on the CAC register.');
  const docs: string[] = event.arguments.documentKeys ?? [];
  if (!docs.length || docs.some(k => !k.startsWith(`kyb/${user.identityId}/`))) fail('DOCS_REQUIRED', 'Upload your CAC certificate.');

  const { data: existing } = await client.models.BusinessVerification.businessVerificationsByUser({ userId: sub });
  if (existing.some(b => b.status === 'SUBMITTED' || b.status === 'UNDER_REVIEW')) fail('ALREADY_SUBMITTED', 'You already have a business under review.');

  const { data } = await client.models.BusinessVerification.create({
    userId: sub, type, number, registeredName: cac.name, registryStatus: cac.status, role: event.arguments.role,
    documentKeys: docs, status: onRecord ? 'UNDER_REVIEW' : 'SUBMITTED', participants: [sub], createdAt: new Date().toISOString(),
  });
  // Approval (kycTier → BUSINESS, limit ₦20m) happens in admin-action 'kyb.approve' after document review.
  return data;
};
