import { defineFunction } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const scanChatMessage = defineFunction({
  name: 'scan-chat-message',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 15,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
  },
});
