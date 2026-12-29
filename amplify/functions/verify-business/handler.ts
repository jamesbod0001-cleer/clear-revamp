import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { Logger } from '@aws-lambda-powertools/logger';
import { env } from '$amplify/env/verify-business';
import type { Schema } from '../../data/resource';
import { caller, fail } from '../shared/auth.utils';
import { listAll } from '../shared/list-all';
import { cleanTin } from '../shared/tin';
import { businessNamesMatch, identityNamesMatch } from '../shared/name-match';
import { getIdentityProvider, type IdentityProvider, type CacResult } from '../shared/providers/identity-provider';
import { identityProviderFailure } from '../shared/identity-verification-flow';
import { withinRateLimit } from '../shared/rate-limit';
import { cachedCac, saveCac } from '../shared/cac-cache';

const logger = new Logger({ serviceName: 'verify-business' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

// Every CAC check is a paid provider call, so each person gets a daily allowance (counted in the shared rate table).
// Lookups reuse a recent answer for the same number for free; only real provider calls use the allowance.
const CAC_LOOKUPS_PER_DAY = 20;
const CAC_SUBMITS_PER_DAY = 10;
async function allowCacCall(name: string, sub: string, limit: number) {
  if (!(await withinRateLimit(name, sub, limit, 86_400))) fail('TOO_MANY', 'Too many business checks today. Try again tomorrow.');
}

async function checkProvider<T>(operation: (provider: IdentityProvider) => Promise<T>) {
  try { return await operation(await getIdentityProvider()); }
  catch (error) { identityProviderFailure(error, (code, status, detail) => logger.error(code, { status, detail })); }
}

/** Handles CAC lookup/submission and a non-money-moving Dojah sandbox bank-name check. */
export const handler = async (event: any) => {
  const { sub } = caller(event);
  const { data: user, errors } = await client.models.User.get({ id: sub });
  if (errors?.length || !user) fail('USER_NOT_FOUND');
  if (user.kycTier !== 'NIN' && user.kycTier !== 'BUSINESS') fail('NIN_REQUIRED', 'Verify your NIN before adding a business.');

  if (event.fieldName === 'lookupDojahSandboxBank') {
    if (env.AMPLIFY_DATA_BUSINESS_ENV === 'prod' || process.env.IDENTITY_PROVIDER !== 'dojah') fail('NOT_AVAILABLE');
    const accountNumber = String(event.arguments.accountNumber ?? '');
    const bankCode = String(event.arguments.bankCode ?? '');
    if (!/^\d{10}$/.test(accountNumber) || !/^\d{3,6}$/.test(bankCode)) fail('INVALID_BANK_ACCOUNT');
    await allowCacCall('dojahSandboxBank', sub, CAC_LOOKUPS_PER_DAY);
    const name = await checkProvider(async provider => {
      if (!provider.resolveAccountName) fail('NOT_AVAILABLE');
      return provider.resolveAccountName(accountNumber, bankCode);
    });
    const matches = !!name && (identityNamesMatch(name, user.legalFirstName ?? '', user.legalLastName ?? '') ||
      (user.kycTier === 'BUSINESS' && !!user.businessName && businessNamesMatch(user.businessName, name)));
    return { found: !!name, accountName: name, matchesVerifiedName: matches };
  }

  const type = String(event.arguments.type).toUpperCase() as 'BN' | 'RC';
  const number = String(event.arguments.number).trim();
  if (!['BN', 'RC'].includes(type) || !/^\d{4,8}$/.test(number)) fail('INVALID_NUMBER', 'Enter a valid BN or RC number.');
  if (event.fieldName === 'lookupBusiness') {
    let cac = await cachedCac(type, number);
    if (!cac) {
      await allowCacCall('cacLookup', sub, CAC_LOOKUPS_PER_DAY);
      cac = await checkProvider(provider => provider.lookupCac(type, number));
      await saveCac(type, number, cac);
    }
    if (cac.found && cac.status?.trim().toUpperCase() !== 'ACTIVE') fail('INACTIVE', 'This business is not active on the CAC register.');
    return { found: cac.found, registeredName: cac.name, registryStatus: cac.status, type, number };
  }

  const name = typeof event.arguments.businessName === 'string' ? event.arguments.businessName.trim() : '';
  if (name.length < 2 || name.length > 200) fail('BUSINESS_NAME_REQUIRED', 'Enter the registered name on your CAC certificate.');
  const role = event.arguments.role;
  if (!(type === 'BN' ? ['proprietor', 'partner'] : ['director', 'shareholder']).includes(role)) fail('INVALID_ROLE', 'Choose your role in the business.');
  const docs: string[] = event.arguments.documentKeys ?? [];
  if (!user.identityId || !docs.length || docs.length > 5 ||
      docs.some(k => typeof k !== 'string' || !k.startsWith(`kyb/${user.identityId}/`))) fail('DOCS_REQUIRED', 'Upload your CAC certificate.');
  // Optional Tax ID (TIN): kept for staff and receipts, never checked here.
  const tin = cleanTin((event.arguments as any).tin);
  const existing = await listAll<any>(nextToken => client.models.BusinessVerification.businessVerificationsByUser({ userId: sub }, { nextToken }));
  if (existing.some(b => b.status === 'SUBMITTED' || b.status === 'UNDER_REVIEW')) fail('ALREADY_SUBMITTED', 'You already have a business under review.');

  // Submitting needs the directors list, which is never cached, so it is a fresh paid call each time.
  await allowCacCall('cacSubmit', sub, CAC_SUBMITS_PER_DAY);
  const cac: CacResult = await checkProvider(provider => provider.lookupCac(type, number, role === 'director' || role === 'proprietor'));
  if (!cac.found) fail('NOT_FOUND', 'No CAC record for that number.');
  if (cac.status?.trim().toUpperCase() !== 'ACTIVE') fail('INACTIVE', 'This business is not active on the CAC register.');
  if (!businessNamesMatch(name, cac.name ?? '')) fail('BUSINESS_NAME_MISMATCH', 'Enter the business name exactly as it appears on the CAC register.');
  const onRecord = !!cac.people?.some(p => identityNamesMatch(p.name, user.legalFirstName ?? '', user.legalLastName ?? ''));
  const saved = await client.models.BusinessVerification.create({
    userId: sub, type, number, registeredName: cac.name, registryStatus: cac.status, role,
    documentKeys: docs, ...(tin ? { tin } : {}), status: onRecord ? 'UNDER_REVIEW' : 'SUBMITTED', participants: [sub], createdAt: new Date().toISOString(),
  });
  if (saved.errors?.length || !saved.data) fail('BUSINESS_SAVE_FAILED', 'We could not save your business check. Try again.');
  return saved.data;
};
