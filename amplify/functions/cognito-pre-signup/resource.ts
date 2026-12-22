import { defineFunction } from '@aws-amplify/backend';

/**
 * Runs before Cognito creates any account. Turns away a sign-up on a phone number that an account in use already
 * signs in with (shared/number-guard.ts), so nobody can start a second account on it and later move the number
 * there. Attached in auth/resource.ts; its sign-in service permissions are added in backend.ts.
 */
export const cognitoPreSignup = defineFunction({
  name: 'cognito-pre-signup',
  entry: './handler.ts',
  runtime: 24,
  // Cognito waits five seconds for this and tries again if it hears nothing.
  timeoutSeconds: 5,
  resourceGroupName: 'auth',
});
