import { a } from '@aws-amplify/backend';

/**
 * For rows, or fields, that only Cleer's functions read: no customer and no staff member reads them from AppSync.
 *
 * Functions reach every model through IAM (allow.resource in data/resource.ts), which model rules don't limit. Staff
 * read through adminQuery and change things through adminAction, which check the office network and the authenticator
 * app and write the audit log; a staff group rule on a model would skip all three (tests/staff-direct-reads.test.ts).
 *
 * Amplify still needs every model to have a rule, and a field customers must not see needs a rule of its own. This one
 * names a Cognito group that does not exist (auth/resource.ts), so no signed-in person passes it. Never create a
 * Cognito group with this name, and never add anyone to one.
 */
export const SERVER_ONLY_GROUP = 'SERVER_ONLY';

/** The rule builder models and fields are given (the same one for both). */
type Allow = Parameters<Parameters<ReturnType<typeof a.string>['authorization']>[0]>[0];
export const serverOnly = (allow: Allow) => [allow.groups([SERVER_ONLY_GROUP]).to(['read'])];
