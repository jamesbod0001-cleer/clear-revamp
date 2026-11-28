import { defineFunction, secret } from '@aws-amplify/backend';

export const trustedLink = defineFunction({
  name: 'trusted-link',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 20,
  resourceGroupName: 'data',
  environment: { HANDOVER_CODE_KEY: secret('HANDOVER_CODE_KEY') },
  // VAULT_BUCKET is injected in backend.ts (same as verify-identity): backend.trustedLink.addEnvironment('VAULT_BUCKET', bucketName)
});
