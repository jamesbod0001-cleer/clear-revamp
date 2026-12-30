import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv } from '../shared/business-env';

export const whatsappWebhook = defineFunction({
  name: 'whatsapp-webhook', entry: './handler.ts', runtime: 24, timeoutSeconds: 60, resourceGroupName: 'data',
  environment: {
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    WHATSAPP_WEBHOOK_ENABLED: process.env.WHATSAPP_WEBHOOK_ENABLED ?? 'false',
    WHATSAPP_PROVIDER: process.env.WHATSAPP_PROVIDER ?? 'meta',
    WHATSAPP_TERMII_BASE_URL: process.env.WHATSAPP_TERMII_BASE_URL ?? '',
    WHATSAPP_BUSINESS_ACCOUNT_ID: process.env.WHATSAPP_BUSINESS_ACCOUNT_ID ?? '',
    WHATSAPP_PHONE_NUMBER_ID: process.env.WHATSAPP_PHONE_NUMBER_ID ?? '',
    WHATSAPP_SEND_FUNDS_ENABLED: process.env.WHATSAPP_SEND_FUNDS_ENABLED ?? 'false',
    WHATSAPP_ASSISTANT_ENABLED: process.env.WHATSAPP_ASSISTANT_ENABLED ?? 'false',
    WHATSAPP_SUPPORT_ENABLED: process.env.WHATSAPP_SEND_FUNDS_ENABLED === 'true' ? 'true' : 'false',
    WHATSAPP_OTP_URL: process.env.WHATSAPP_OTP_URL ?? '',
    WHATSAPP_API_KEY: process.env.WHATSAPP_SEND_FUNDS_ENABLED === 'true' ? secret('WHATSAPP_API_KEY') : '',
    PUBLIC_WEB_BASE: process.env.PUBLIC_WEB_BASE ?? '',
    // Disabled deployments do not require new secrets or disrupt existing signup.
    // Termii checks a token in the URL instead of Meta's signature, so it needs no Meta App secret.
    WHATSAPP_META_APP_SECRET: process.env.WHATSAPP_WEBHOOK_ENABLED === 'true' && process.env.WHATSAPP_PROVIDER !== 'termii' ? secret('WHATSAPP_META_APP_SECRET') : '',
    WHATSAPP_WEBHOOK_VERIFY_TOKEN: process.env.WHATSAPP_WEBHOOK_ENABLED === 'true' ? secret('WHATSAPP_WEBHOOK_VERIFY_TOKEN') : '',
    // Termii: the token secret may hold "new,previous" while it is being changed. Termii's signed events
    // (X-Termii-Signature, HMAC-SHA512 with the account's secret key) are required once WHATSAPP_TERMII_SIGNED is on and
    // that key is saved as this secret; confirm on testing that Termii sends the header for WhatsApp events first.
    WHATSAPP_TERMII_SIGNING_SECRET: process.env.WHATSAPP_WEBHOOK_ENABLED === 'true' && process.env.WHATSAPP_PROVIDER === 'termii' &&
      process.env.WHATSAPP_TERMII_SIGNED === 'true' ? secret('WHATSAPP_TERMII_SIGNING_SECRET') : '',
    // Optional: Termii's sending addresses (IPv4 or a.b.c.d/n, comma separated). Unset allows any address.
    WHATSAPP_TERMII_SOURCE_IPS: process.env.WHATSAPP_TERMII_SOURCE_IPS ?? '',
  },
});
