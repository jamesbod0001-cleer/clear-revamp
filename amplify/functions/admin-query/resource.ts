import { defineFunction } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const adminQuery = defineFunction({
  name: 'admin-query',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 30,
  resourceGroupName: 'data',
  environment: {
    ADMIN_COPILOT_MODEL_ID: process.env.ADMIN_COPILOT_MODEL_ID || 'eu.anthropic.claude-sonnet-4-6',
    SUPPORT_LLM_REGION: process.env.SUPPORT_LLM_REGION || '',
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    WHATSAPP_SUPPORT_ENABLED: process.env.WHATSAPP_SUPPORT_ENABLED ?? 'false',
    WHATSAPP_BUSINESS_ACCOUNT_ID: process.env.WHATSAPP_BUSINESS_ACCOUNT_ID ?? '',
    WHATSAPP_PHONE_NUMBER_ID: process.env.WHATSAPP_PHONE_NUMBER_ID ?? '',
  },
});
