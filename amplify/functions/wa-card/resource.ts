import { deploymentPublicWebBase } from '../shared/public-web-base';
import { defineFunction, secret } from '@aws-amplify/backend';

/**
 * WhatsApp deal cards: serves <site>/wa/card/<signed name>.png (through a hosting rewrite), the deal message's branded
 * card with the deal's own amount. Needs the WA_CARD_KEY secret, set only when WHATSAPP_DEAL_CARDS is 'true', so a
 * deploy without it still works (the messages then use the cards without an amount).
 */
export const waCard = defineFunction({
  name: 'wa-card',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 10,
  memoryMB: 512,
  environment: {
    PUBLIC_WEB_BASE: deploymentPublicWebBase(),
    WA_CARD_KEY: process.env.WHATSAPP_DEAL_CARDS === 'true' ? secret('WA_CARD_KEY') : '',
  },
});
