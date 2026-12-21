import { deploymentPublicWebBase, deploymentCheckoutHosts } from '../shared/public-web-base';
import { hostedCardsEnabled } from '../shared/payment-capabilities';
import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, identitySandbox, identityLiveOnTesting, idRequiredFromDayOne } from '../shared/business-env';
import { smsEnv } from '../../config';

/**
 * Lambda allows 4 KB of settings per function and this one is at the limit, so a setting that is empty is left out:
 * the code reads a missing setting the same as an empty one.
 */
const only = (name: string, value: string | undefined): Record<string, string> => (value ? { [name]: value } : {});

export const publicLookup = defineFunction({
  name: 'public-lookup',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 30,
  resourceGroupName: 'data',
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    NUMBER_RECOVERY_ENABLED: process.env.NUMBER_RECOVERY_ENABLED ?? 'false', TAKEOVER_LOCK_ENABLED: process.env.TAKEOVER_LOCK_ENABLED ?? 'false', EMAIL_SIGNUP_ENABLED: process.env.EMAIL_SIGNUP_ENABLED ?? 'false', EMAIL_SIGNUP_DAILY_CAP: process.env.EMAIL_SIGNUP_DAILY_CAP ?? '40', WHATSAPP_OTP_ENABLED: process.env.WHATSAPP_OTP_ENABLED ?? 'false', VOICE_OTP_ENABLED: process.env.VOICE_OTP_ENABLED ?? 'false', NANP_SMS_READY: process.env.NANP_SMS_READY ?? 'false', FLW_PAYMENTS_READY: process.env.FLW_PAYMENTS_READY ?? 'false', FLW_HOSTED_CARDS_ENABLED: String(hostedCardsEnabled()), FLW_INTERNATIONAL_CARDS_ENABLED: process.env.FLW_INTERNATIONAL_CARDS_ENABLED ?? 'false', PUBLIC_WEB_BASE: deploymentPublicWebBase(), MIN_APP_BUILD: process.env.MIN_APP_BUILD ?? '0', AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    // Texting the in-page code that unlocks a shared link (link-otp.ts).
    // Guest checkout codes by SMS: Termii's settings only when it is the provider (config.ts smsEnv, 4 KB cap).
    ...smsEnv(secret, () => ({ MESSAGING_PROVIDER: process.env.MESSAGING_PROVIDER || 'mock', ...only('MESSAGING_USERNAME', process.env.MESSAGING_USERNAME), MESSAGING_SENDER_ID: process.env.MESSAGING_SENDER_ID || 'Cleer', ...only('MESSAGING_SMS_URL', process.env.MESSAGING_SMS_URL), MESSAGING_API_KEY: secret('MESSAGING_API_KEY'), })),
    // Pay without an account (shared/guest-session.ts): dark until the checkout steps ship. Signed with the existing
    // HANDOVER_CODE_KEY (set below) under its own label ("guest-session:"), so no new secret has to be set before a deploy.
    // The key is not repeated here as GUEST_SESSION_KEY: a second copy took about 220 bytes of the 4 KB settings limit.
    GUEST_CHECKOUT_ENABLED: process.env.GUEST_CHECKOUT_ENABLED ?? 'false',
    // SIM-swap provider (guest-risk.ts). Until both are set every guest code is refused. Move the key to a secret
    // (secret('SIM_SWAP_KEY')) once the account exists, so it isn't kept in the build settings.
    ...only('SIM_SWAP_URL', process.env.SIM_SWAP_URL), ...only('SIM_SWAP_KEY', process.env.SIM_SWAP_KEY),
    // A guest's BVN check (guest-identity.ts, CBN Tier 1): the same identity provider and ID fingerprint key as ID checks.
    IDENTITY_PROVIDER: process.env.IDENTITY_PROVIDER || 'mock', IDENTITY_SANDBOX: identitySandbox(), ...(identityLiveOnTesting() ? { IDENTITY_LIVE_ON_TESTING: 'true' } : {}),
    ...only('IDENTITY_BASE_URL', process.env.IDENTITY_BASE_URL), DOJAH_BASE_URL: process.env.DOJAH_BASE_URL || '', DOJAH_APP_ID: process.env.DOJAH_APP_ID || '',
    ...(process.env.IDENTITY_PROVIDER === 'dojah' && process.env.DOJAH_SECRET_ID
      ? { DOJAH_SECRET_ID: process.env.DOJAH_SECRET_ID }
      : { IDENTITY_API_KEY: secret('IDENTITY_API_KEY'), IDENTITY_APP_ID: secret('IDENTITY_APP_ID') }),
    NIN_PEPPER: secret('NIN_PEPPER'),
    // PayBtn-5: Cleer's WhatsApp chat number for "send the code to Cleer", only while the assistant is on.
    WHATSAPP_CHAT_NUMBER: process.env.WHATSAPP_ASSISTANT_ENABLED === 'true' ? (process.env.WHATSAPP_CHAT_NUMBER ?? '') : '',
    // A guest's deal and payment page (guest-deal.ts): addresses are sealed with HANDOVER_CODE_KEY; Flutterwave's page.
    HANDOVER_CODE_KEY: secret('HANDOVER_CODE_KEY'),
    ...(hostedCardsEnabled() ? { FLW_V3_SECRET_KEY: secret(`FLW_V3${resolveBusinessEnv() === 'prod' ? '_LIVE' : ''}_SECRET_KEY`) } : {}),
    CHECKOUT_REDIRECT_HOSTS: deploymentCheckoutHosts(),
    CHECKOUT_NO_EMAIL_DOMAIN: process.env.CHECKOUT_NO_EMAIL_DOMAIN ?? 'cleerpayments.com',
    // Ava's voice (ava-voice.ts): Azure Speech. Set the secret to "none" to keep the phone's voice.
    AZURE_SPEECH_KEY: secret('AZURE_SPEECH_KEY'), ...only('AZURE_SPEECH_REGION', process.env.AZURE_SPEECH_REGION), ...only('AVA_VOICE_NAME', process.env.AVA_VOICE_NAME) },
});
