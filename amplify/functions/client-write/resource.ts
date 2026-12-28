import { deploymentPublicWebBase, deploymentCheckoutHosts } from '../shared/public-web-base';
import { hostedCardsEnabled } from '../shared/payment-capabilities';
import { defineFunction, secret } from '@aws-amplify/backend';
import { resolveBusinessEnv, idRequiredFromDayOne } from '../shared/business-env';
import { messagingProvider, notificationFromEmail, termiiSmsEnv } from '../../config';

export const clientWrite = defineFunction({
  name: 'client-write',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 20,
  resourceGroupName: 'data',
  environment: {
    NUMBER_RECOVERY_ENABLED: process.env.NUMBER_RECOVERY_ENABLED ?? 'false',
    // The account lock (shared/takeover-lock.ts). Off until it has been rehearsed on the testing deploy.
    TAKEOVER_LOCK_ENABLED: process.env.TAKEOVER_LOCK_ENABLED ?? 'false',
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    FLW_PAYMENTS_READY: process.env.FLW_PAYMENTS_READY ?? 'false',
    // Checks the courier price a buyer chose, so it goes on the deal in the same write that creates it.
    HANDOVER_CODE_KEY: secret('HANDOVER_CODE_KEY'),
    // Leave this off: neither app has a screen to set or enter a Cleer PIN yet (setPin / pinStatus have no caller),
    // so turning it on would refuse every release and split payout with PIN_NOT_SET.
    PIN_ENFORCED: process.env.PIN_ENFORCED ?? 'false',
    FLW_PROD_CLIENT_ID: secret('FLW_PROD_CLIENT_ID'),
    FLW_PROD_CLIENT_SECRET: secret('FLW_PROD_CLIENT_SECRET'),
    FLW_SANDBOX_CLIENT_ID: secret('FLW_SANDBOX_CLIENT_ID'),
    FLW_SANDBOX_CLIENT_SECRET: secret('FLW_SANDBOX_CLIENT_SECRET'),
    ...(hostedCardsEnabled() ? { FLW_V3_SECRET_KEY: secret(resolveBusinessEnv() === 'prod' ? 'FLW_V3_LIVE_SECRET_KEY' : 'FLW_V3_SECRET_KEY') } : {}),
    FLW_HOSTED_CARDS_ENABLED: String(hostedCardsEnabled()),
    // A card from outside Nigeria (the buyer pays the higher card fee). Read when a card payment starts.
    FLW_INTERNATIONAL_CARDS_ENABLED: process.env.FLW_INTERNATIONAL_CARDS_ENABLED ?? 'false',
    CHECKOUT_REDIRECT_HOSTS: deploymentCheckoutHosts(),
    CHECKOUT_NO_EMAIL_DOMAIN: process.env.CHECKOUT_NO_EMAIL_DOMAIN ?? 'cleerpayments.com',
    AMPLIFY_DATA_BUSINESS_ENV: resolveBusinessEnv(),
    PUBLIC_WEB_BASE: deploymentPublicWebBase(),
    // A changed phone or email is told to the old number and the old email (shared/contact-change.ts). Termii's
    // settings only, and only when it is the provider: this function is near Lambda's 4 KB settings cap.
    ...(messagingProvider() === 'termii' ? { MESSAGING_PROVIDER: 'termii', ...termiiSmsEnv(secret) } : {}),
    ...(notificationFromEmail() ? { NOTIFICATION_FROM_EMAIL: notificationFromEmail() } : {}),
  },
});
