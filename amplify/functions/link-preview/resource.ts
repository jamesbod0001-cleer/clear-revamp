import { deploymentPublicWebBase } from '../shared/public-web-base';
import { defineFunction } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

/**
 * WA-Share: serves /a/<code> (through a hosting rewrite) with a preview naming the deal's creator by first name, and
 * /a/<code>.png (through the same rewrite), the deal's business-card picture that preview shows (shared/link-card.ts).
 */
export const linkPreview = defineFunction({
  name: 'link-preview',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 10,
  memoryMB: 256,
  resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    PUBLIC_WEB_BASE: deploymentPublicWebBase(),
  },
});
