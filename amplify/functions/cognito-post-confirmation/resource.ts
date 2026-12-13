import { defineFunction } from '@aws-amplify/backend';

/**
 * Runs when Cognito confirms a sign-up or a forgotten-password reset. It only notes the time of a reset, for the
 * rule in shared/password-reset-guard.ts. Attached in auth/resource.ts; ACCOUNT_SECURITY_TABLE is added in backend.ts.
 */
export const cognitoPostConfirmation = defineFunction({
  name: 'cognito-post-confirmation',
  entry: './handler.ts',
  runtime: 24,
  // Cognito waits five seconds for this and tries again if it hears nothing.
  timeoutSeconds: 5,
  resourceGroupName: 'auth',
});
