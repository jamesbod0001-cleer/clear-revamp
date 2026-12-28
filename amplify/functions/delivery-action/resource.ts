import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne, courierKeyMode, practiceCourierOnLive } from '../shared/business-env';
import { notificationFromEmail, smsEnv, smsReplyEnv } from '../../config';

/**
 * A function's settings may total 4 KB at most, and this one sits close to that: a deploy over the limit fails.
 * So a setting is stored only when it differs from what the code assumes without it (empty, or the default named here).
 */
const only = (name: string, value: string | undefined, assumed = ''): Record<string, string> =>
  value && value !== assumed ? { [name]: value } : {};

export const deliveryAction = defineFunction({
  name: 'delivery-action',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 25,
  resourceGroupName: 'data',
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    HANDOVER_CODE_KEY: secret('HANDOVER_CODE_KEY'),
    // "I received it" refuses while the account is locked (shared/takeover-lock.ts), wherever the lock is switched on.
    ...only('TAKEOVER_LOCK_ENABLED', process.env.TAKEOVER_LOCK_ENABLED, 'false'),
    ...only('SHIPBUBBLE_CONTACT_DOMAIN', process.env.SHIPBUBBLE_CONTACT_DOMAIN, 'cleerpayments.com'),
    ...only('SHIPBUBBLE_BASE_URL', process.env.SHIPBUBBLE_BASE_URL, 'https://api.shipbubble.com'),
    SHIPBUBBLE_API_KEY: secret('SHIPBUBBLE_API_KEY'),
    // Stored only on production ('live'); without it the code treats the key as a test key.
    ...only('SHIPBUBBLE_KEY_MODE', courierKeyMode(), 'sandbox'),
    ...only('SHIPBUBBLE_CATEGORY_ID', process.env.SHIPBUBBLE_CATEGORY_ID, '0'),
    ...only('SHIPBUBBLE_SERVICE_CODES', process.env.SHIPBUBBLE_SERVICE_CODES),
    ...only('CLEER_SUPPORT_PHONE', process.env.CLEER_SUPPORT_PHONE),
    COURIER_PROVIDERS: process.env.COURIER_PROVIDERS || 'mock',
    ...(practiceCourierOnLive() ? { PRACTICE_COURIER_ON_LIVE: 'true' } : {}),
    // The receiver of a parcel sent abroad gets a link to this site, and an email when they gave one.
    ...only('PUBLIC_WEB_BASE', process.env.PUBLIC_WEB_BASE),
    ...only('NOTIFICATION_FROM_EMAIL', notificationFromEmail()),
    // Decisions 25 Nov 2026: no delivery markup at launch; cover rules use each courier's written figure.
    ...only('DELIVERY_FEE_MARKUP_NGN', process.env.DELIVERY_FEE_MARKUP_NGN, '0'),
    ...only('COURIER_UNKNOWN_CAP_NGN', process.env.COURIER_UNKNOWN_CAP_NGN),
    ...only('SHIPBUBBLE_LIABILITY_CAP_NGN', process.env.SHIPBUBBLE_LIABILITY_CAP_NGN),
    // Dellyman's key and address are added in backend.ts (a Secrets Manager secret needs a grant there).
    ...only('DELLYMAN_LIABILITY_CAP_NGN', process.env.DELLYMAN_LIABILITY_CAP_NGN),
    ...only('FEZ_BASE_URL', process.env.FEZ_BASE_URL, 'https://apisandbox.fezdelivery.co/v1'),
    // Fez secrets are only required once Fez is switched on, so a deploy without them still succeeds.
    ...((process.env.COURIER_PROVIDERS ?? '').split(',').map(s => s.trim()).includes('fez')
      ? { FEZ_USER_ID: secret('FEZ_USER_ID'), FEZ_PASSWORD: secret('FEZ_PASSWORD'), FEZ_SECRET_KEY: secret('FEZ_SECRET_KEY') } : {}),
    COURIER_MOCK_SECRET: secret('COURIER_MOCK_SECRET'),
    // The rider's link also goes out on WhatsApp when Cleer's WhatsApp line is on with Termii (same template as deal
    // updates). A template id being present is what switches it on here, which saves two more settings.
    ...(process.env.WHATSAPP_NOTIFICATIONS_ENABLED === 'true' && process.env.WHATSAPP_PROVIDER === 'termii' && process.env.WA_TPL_UPDATE ? {
      WA_TPL_UPDATE: process.env.WA_TPL_UPDATE, WHATSAPP_TERMII_BASE_URL: process.env.WHATSAPP_TERMII_BASE_URL ?? '',
      WHATSAPP_PHONE_NUMBER_ID: process.env.WHATSAPP_PHONE_NUMBER_ID ?? '', WHATSAPP_API_KEY: secret('WHATSAPP_API_KEY'),
    } : {}),
    // Texts to riders and buyers: Termii's settings only when it is the provider (config.ts smsEnv, 4 KB cap).
    ...smsEnv(secret, () => ({
      ...only('MESSAGING_PROVIDER', process.env.MESSAGING_PROVIDER, 'mock'),
      ...only('MESSAGING_SMS_URL', process.env.MESSAGING_SMS_URL),
      ...only('MESSAGING_VOICE_URL', process.env.MESSAGING_VOICE_URL),
      MESSAGING_API_KEY: secret('MESSAGING_API_KEY'),
      ...only('MESSAGING_USERNAME', process.env.MESSAGING_USERNAME),
      ...only('MESSAGING_VOICE_NUMBER', process.env.MESSAGING_VOICE_NUMBER),
      ...only('MESSAGING_SENDER_ID', process.env.MESSAGING_SENDER_ID, 'Cleer'),
      MESSAGING_INBOUND_SECRET: secret('MESSAGING_INBOUND_SECRET'),
    }), { calls: true }),
    ...only('USSD_CODE', process.env.USSD_CODE),
    ...smsReplyEnv(),
  },
});
