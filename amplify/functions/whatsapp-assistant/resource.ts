import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';

/** Answers customers on WhatsApp. Invoked by whatsapp-webhook after each stored message; off unless switched on. */
export const whatsappAssistant = defineFunction({
  name: 'whatsapp-assistant', entry: './handler.ts', runtime: 24, timeoutSeconds: 60, memoryMB: 512, resourceGroupName: 'data',
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    WHATSAPP_ASSISTANT_ENABLED: process.env.WHATSAPP_ASSISTANT_ENABLED ?? 'false',
    WHATSAPP_PROVIDER: process.env.WHATSAPP_PROVIDER ?? 'meta',
    WHATSAPP_TERMII_BASE_URL: process.env.WHATSAPP_TERMII_BASE_URL ?? '',
    WHATSAPP_BUSINESS_ACCOUNT_ID: process.env.WHATSAPP_BUSINESS_ACCOUNT_ID ?? '',
    WHATSAPP_PHONE_NUMBER_ID: process.env.WHATSAPP_PHONE_NUMBER_ID ?? '',
    ...(process.env.WHATSAPP_OTP_URL ? { WHATSAPP_OTP_URL: process.env.WHATSAPP_OTP_URL } : {}),
    WHATSAPP_MEDIA_BASE: process.env.WHATSAPP_MEDIA_BASE ?? '',
    // Signs the deal cards' addresses (shared/wa-card.ts). Empty: the cards go without the deal's amount.
    WA_CARD_KEY: process.env.WHATSAPP_DEAL_CARDS === 'true' ? secret('WA_CARD_KEY') : '',
    // Creating a Cleer account in chat (shared/wa-bot/signup-flow.ts). Off unless set to true.
    WHATSAPP_SIGNUP_ENABLED: process.env.WHATSAPP_SIGNUP_ENABLED ?? 'false',
    // Agree and pay by bank transfer inside the chat (shared/wa-bot/pay-flow.ts). Off unless a deploy turns it on.
    WHATSAPP_PAY_IN_CHAT: process.env.WHATSAPP_PAY_IN_CHAT ?? 'false',
    // Money steps on the secure PIN page /w/pin/:token (shared/wa-bot/pin-page.ts). Off unless set to true.
    WHATSAPP_PIN_PAGE_ENABLED: process.env.WHATSAPP_PIN_PAGE_ENABLED ?? 'false',
    // The Cleer WhatsApp number (digits), for the PIN page's "Back to WhatsApp" button.
    WHATSAPP_CHAT_NUMBER: process.env.WHATSAPP_CHAT_NUMBER ?? '',
    // Riders working in chat (shared/wa-bot/rider-chat.ts): job, codes, problems and the bank link. Off unless set to true.
    WHATSAPP_RIDER_CHAT_ENABLED: process.env.WHATSAPP_RIDER_CHAT_ENABLED ?? 'false',
    // Svc-9: deals from voice notes (shared/wa-bot/voice-deal.ts). Off unless set to true.
    WHATSAPP_VOICE_DEALS_ENABLED: process.env.WHATSAPP_VOICE_DEALS_ENABLED ?? 'false',
    WHATSAPP_COMMERCE_ASSISTANT_ENABLED: process.env.WHATSAPP_COMMERCE_ASSISTANT_ENABLED ?? 'false',
    WHATSAPP_SELLER_TEXT_ENABLED: process.env.WHATSAPP_SELLER_TEXT_ENABLED ?? 'false',
    // The approved template that sends a chat-made deal to its customer (shared/deal-invite.ts). Empty: a text instead.
    ...(process.env.WHATSAPP_DEAL_INVITE_TEMPLATE ? { WHATSAPP_DEAL_INVITE_TEMPLATE: process.env.WHATSAPP_DEAL_INVITE_TEMPLATE } : {}),
    ...(process.env.WHATSAPP_DEAL_INVITE_LANGUAGE ? { WHATSAPP_DEAL_INVITE_LANGUAGE: process.env.WHATSAPP_DEAL_INVITE_LANGUAGE } : {}),
    ...(process.env.WHATSAPP_DEAL_INVITE_CARD_TEMPLATE ? { WHATSAPP_DEAL_INVITE_CARD_TEMPLATE: process.env.WHATSAPP_DEAL_INVITE_CARD_TEMPLATE } : {}),
    // SMS, for the code that must come with a first PIN set on the PIN page (texted, so the chat alone can't set it).
    // Sent like the sign-up codes (shared/otp-sms.ts): Termii, then AWS (sns:Publish is granted in backend.ts).
    OTP_DELIVERY: process.env.OTP_DELIVERY || '',
    TERMII_SMS_ENABLED: process.env.TERMII_SMS_ENABLED ?? 'false',
    TERMII_SMS_BASE_URL: process.env.TERMII_SMS_BASE_URL ?? '',
    // Lambda settings are capped at 4 KB, so the default sender name ('Cleer') and the other SMS provider are left out.
    TERMII_API_KEY: process.env.TERMII_SMS_ENABLED === 'true' ? secret('TERMII_API_KEY') : '',
    WHATSAPP_SUPPORT_ENABLED: process.env.WHATSAPP_ASSISTANT_ENABLED === 'true' ? 'true' : 'false',
    WHATSAPP_API_KEY: process.env.WHATSAPP_ASSISTANT_ENABLED === 'true' ? secret('WHATSAPP_API_KEY') : '',
    PUBLIC_WEB_BASE: process.env.PUBLIC_WEB_BASE ?? '',
    // Bank list and the account-name check for buyers naming a seller's account (shared/bank-recipient.ts). Only the
    // pair for this environment's mode (flutterwave.client.ts picks by AMPLIFY_DATA_BUSINESS_ENV): carrying both pushed
    // this function past Lambda's 4 KB settings cap once WA_CARD_KEY was added (11 Dec 2026).
    ...(process.env.WHATSAPP_ASSISTANT_ENABLED === 'true' ? (resolveBusinessEnv() === 'prod'
      ? { FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'), FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET') }
      : { FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'), FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET') }) : {}),
  },
});
