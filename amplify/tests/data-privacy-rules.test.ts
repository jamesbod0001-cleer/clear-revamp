import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

// Guards the read rules that keep personal and bank data private. These are schema declarations, so a source
// check is the only offline test; the testing deploy confirms them against AppSync.
const model = (name: string) => readFileSync(new URL(`../data/models/${name}.ts`, import.meta.url), 'utf8');
const line = (src: string, field: string) => src.split('\n').find(l => l.trimStart().startsWith(`${field}:`)) ?? '';

test('only the paid seller can read the full account number on a deal', () => {
  const rule = line(model('agreement'), 'recipientAccountNumber');
  assert.match(rule, /ownerDefinedIn\('recipientId'\)/);
  assert.doesNotMatch(rule, /participants|required\(\)/);
});

test('payout accounts, payment links and status history are never public', () => {
  assert.doesNotMatch(model('payout-destination'), /allow\.(authenticated|guest|publicApiKey)\(/);
  assert.doesNotMatch(model('payment-link'), /allow\.(guest|publicApiKey)\(/);
  assert.doesNotMatch(model('status-history'), /allow\.(authenticated|guest|publicApiKey)\(/);
});

test('a shop’s location and visit count stay with its owner', () => {
  const store = model('storefront');
  for (const field of ['nearbyLatitude', 'nearbyLongitude', 'badgeVisits']) {
    assert.match(line(store, field), /ownerDefinedIn\('ownerId'\)/, field);
  }
});

test('listing questions are readable only by the seller and the asker', () => {
  const src = model('storefront');
  const block = src.slice(src.indexOf('export const ListingQuestion'));
  assert.doesNotMatch(block, /allow\.(authenticated|guest|publicApiKey)\(/);
});

test('shop staff records are readable only by the owner and the staff member', () => {
  const src = model('storefront');
  const block = src.slice(src.indexOf('export const StoreStaff'));
  assert.doesNotMatch(block, /allow\.(authenticated|guest|publicApiKey)\(/);
});

// Reads the declared rules off the model itself (each rule keeps its settings under a symbol), so a rule that is
// loosened, dropped or moved is caught without a deploy.
const rulesOf = (rules: any[] = []) => rules.map(r => {
  const key = Object.getOwnPropertySymbols(r).find(s => s.description === 'data');
  return key ? r[key] : r;
});
const fieldRules = (model: any, field: string) => rulesOf(model.data.fields[field]?.data?.authorization);

test('on a payout, only the person it is paid to can read the full account number; the buyer cannot', async () => {
  const { Payout } = await import('../data/models/payout');
  const rules = fieldRules(Payout, 'recipientAccountNumber');
  assert.deepEqual(rules.map(r => [r.strategy, r.groupOrOwnerField, r.operations]), [['owner', 'payeeId', ['read']]]);
  // The model itself is still readable by both sides of the deal, so the field rule is what keeps the buyer out.
  assert.ok(rulesOf((Payout as any).data.authorization).some(r => r.groupOrOwnerField === 'participants'));
  assert.equal((Payout as any).data.fields.recipientAccountNumber.data.required, false, 'a field some readers cannot see must be nullable');
});

const STAFF_ONLY_IDENTITY = ['ninHash', 'canonicalHash', 'provider', 'providerRef', 'nameMatchScore', 'livenessScore', 'livenessPassed',
  'faceMatchScore', 'selfieKey', 'personHash', 'personVariantHash', 'possibleDuplicateOf', 'registerChecked', 'registerPhotoKey',
  'reviewedById', 'reviewNote'];
// Server-only: functions read these through IAM and staff through adminQuery; no signed-in person reads them from AppSync.
const isStaffOnly = (rules: any[]) => rules.length > 0 && rules.every(r => r.strategy === 'groups' && r.groups?.every((g: string) => g === 'SERVER_ONLY'));

test('a customer reads their own ID check, but not the scores, hashes, photos or the account flagged as their duplicate', async () => {
  const { IdentityVerification } = await import('../data/models/kyc');
  for (const field of STAFF_ONLY_IDENTITY) assert.ok(isStaffOnly(fieldRules(IdentityVerification, field)), field);
  // Every field the owner can still read is one of these: what the app shows, nothing about how Cleer judged it.
  const fields = Object.keys((IdentityVerification as any).data.fields);
  const ownerReadable = fields.filter(f => !isStaffOnly(fieldRules(IdentityVerification, f)));
  assert.deepEqual(ownerReadable.sort(), ['adultVerified', 'createdAt', 'failureReason', 'idType', 'legalFirstName', 'legalLastName',
    'ninLast4', 'participants', 'status', 'userId'].sort());
});

test('a customer reads their own business check, but not which staff member reviewed it', async () => {
  const { BusinessVerification } = await import('../data/models/kyc');
  assert.ok(isStaffOnly(fieldRules(BusinessVerification, 'reviewedById')));
  // The app shows these after a submit and in the list; they must stay readable by the owner.
  for (const field of ['type', 'number', 'registeredName', 'status', 'reviewNote']) {
    assert.ok(!isStaffOnly(fieldRules(BusinessVerification, field)), field);
  }
});

test('the user app never asks for a staff-only field on its own ID or business checks', () => {
  const client = readFileSync(new URL('../../packages/cleer_api/lib/src/services/api/amplify_v5_service_client.dart', import.meta.url), 'utf8');
  const sets = [...client.matchAll(/(?:submitBusinessVerification|businessVerificationsByUser)\([^)]*\)\s*\{([^}]*(?:\{[^}]*\})?[^}]*)\}/g)].map(m => m[1]);
  assert.ok(sets.length >= 2, 'found the business check queries');
  for (const s of sets) assert.doesNotMatch(s, /\breviewedById\b/);
  // The app reads ID checks only through verifyIdentity's own result, never the stored row.
  assert.doesNotMatch(client, /identityVerificationsBy|getIdentityVerification|listIdentityVerifications/);
});
