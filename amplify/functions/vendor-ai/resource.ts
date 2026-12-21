import { defineFunction, secret } from '@aws-amplify/backend';
import { idRequiredFromDayOne } from '../shared/business-env';

const enabled = process.env.VENDOR_AI_ENABLED === 'true';
export const vendorAi = defineFunction({
  name: 'vendor-ai', entry: './handler.ts', runtime: 24, timeoutSeconds: 120, memoryMB: 512, resourceGroupName: 'data',
  environment: {
    // The shared business assistant it answers with can reach the ID limits, so the setting is declared here too.
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    VENDOR_AI_ENABLED: enabled ? 'true' : 'false',
    VENDOR_AI_VOICE_ENABLED: enabled && process.env.VENDOR_AI_VOICE_ENABLED==='true'?'true':'false',
    VENDOR_AI_APP_SECRET: enabled ? secret('VENDOR_AI_APP_SECRET') : '',
    VENDOR_AI_VERIFY_TOKEN: enabled ? secret('VENDOR_AI_VERIFY_TOKEN') : '',
    VENDOR_AI_ACCESS_TOKEN: enabled ? secret('VENDOR_AI_ACCESS_TOKEN') : '',
    VENDOR_AI_GRAPH_VERSION: process.env.VENDOR_AI_GRAPH_VERSION ?? '',
    VENDOR_AI_CENTRAL_PHONE_ID: process.env.WHATSAPP_PHONE_NUMBER_ID ?? '',
    PUBLIC_WEB_BASE: process.env.PUBLIC_WEB_BASE ?? '',
  },
});
