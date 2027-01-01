import { Secret } from 'aws-cdk-lib/aws-secretsmanager';
import { dellymanBaseUrl } from './functions/shared/business-env';
import { verificationTemplate } from './functions/shared/message-branding';
import { Key } from 'aws-cdk-lib/aws-kms';
import { AttributeType, BillingMode, TableEncryption } from 'aws-cdk-lib/aws-dynamodb';
import { paymentWebhookGateway } from './functions/payment-webhook-gateway/resource';
import { AwsCustomResource, AwsCustomResourcePolicy, PhysicalResourceId } from 'aws-cdk-lib/custom-resources';
import { Table } from 'aws-cdk-lib/aws-dynamodb';
import { publishLiveChange } from './functions/publish-live-change/resource';
import { cognitoCustomSms, otpDelivery } from './functions/cognito-custom-sms/resource';
import { cognitoPostConfirmation } from './functions/cognito-post-confirmation/resource';
import { cognitoPreSignup } from './functions/cognito-pre-signup/resource';
import { whatsappWebhook } from './functions/whatsapp-webhook/resource';
import { vendorAi } from './functions/vendor-ai/resource';
import { whatsappAssistant } from './functions/whatsapp-assistant/resource';
import { defineBackend } from '@aws-amplify/backend';
import { auth } from './auth/resource';
import { data } from './data/resource';
import { storage } from './storage/resource';
import { flutterwaveWebhook } from './functions/flutterwave-webhook/resource';
import { Queue, QueueEncryption } from 'aws-cdk-lib/aws-sqs';
import { DynamoEventSource, SqsDlq } from 'aws-cdk-lib/aws-lambda-event-sources';
import { StartingPosition, FilterCriteria, FilterRule, FunctionUrlAuthType, HttpMethod, type Function as LambdaFn } from 'aws-cdk-lib/aws-lambda';
import { StreamViewType } from 'aws-cdk-lib/aws-dynamodb';
import { PolicyStatement } from 'aws-cdk-lib/aws-iam';
import { Rule, Schedule, RuleTargetInput } from 'aws-cdk-lib/aws-events';
import { LambdaFunction } from 'aws-cdk-lib/aws-events-targets';
import { Duration, RemovalPolicy } from 'aws-cdk-lib/core';
import { previewAgreement } from './functions/preview-agreement/resource';
import { joinAgreement } from './functions/join-agreement/resource';
import { logAgreementStatus } from './functions/log-agreement-status/resource';
import { logMilestoneStatus } from './functions/log-milestone-status/resource';
import { logDisputeStatus } from './functions/log-dispute-status/resource';
import { logMoneyStatus } from './functions/log-money-status/resource';
import { backfillMoneyStatus } from './functions/backfill-money-status/resource';
import { generateAgreementActivity } from './functions/generate-agreement-activity/resource';
import { dispatchActivityNotification } from './functions/dispatch-activity-notification/resource';
import { syncMilestoneToAgreement } from './functions/sync-milestone-to-agreement/resource';
import { processPayouts } from './functions/process-payouts/resource';
import { processRefund } from './functions/process-refund/resource';
import { evaluateDeadlines } from './functions/evaluate-deadlines/resource';
import { supportAiAgent } from './functions/support-ai-agent/resource';
import { monthlyStatements } from './functions/monthly-statements/resource'; // v6 F7
// v5
import { verifyIdentity } from './functions/verify-identity/resource';
import { verifyBusiness } from './functions/verify-business/resource';
import { getAccountLimit } from './functions/get-account-limit/resource';
import { trackAccountVolume } from './functions/track-account-volume/resource';
import { deliveryAction } from './functions/delivery-action/resource';
import { courierWebhook } from './functions/courier-webhook/resource';
import { riderGateway } from './functions/rider-gateway/resource';
import { linkPreview } from './functions/link-preview/resource';
import { waCard } from './functions/wa-card/resource';
import { disputeAction } from './functions/dispute-action/resource';
import { scanChatMessage } from './functions/scan-chat-message/resource';
import { storefrontAction } from './functions/storefront-action/resource';
import { adminAction } from './functions/admin-action/resource';
import { adminQuery } from './functions/admin-query/resource';
import { accountAction } from './functions/account-action/resource';
import { growthAction } from './functions/growth-action/resource';
import { publicLookup } from './functions/public-lookup/resource';
import { flutterwaveProxy } from './functions/flutterwave-proxy/resource';
import { trustedLink } from './functions/trusted-link/resource';
import { walletAction } from './functions/wallet-action/resource';
import { clientWrite } from './functions/client-write/resource';
import { reconcileLedger } from './functions/reconcile-ledger/resource';
import { bankCheckWebhook } from './functions/bank-check-webhook/resource';
import { installWriteGuard } from './data/write-guard/wire';
import { Alarm, ComparisonOperator, TreatMissingData } from 'aws-cdk-lib/aws-cloudwatch';
import { SnsAction } from 'aws-cdk-lib/aws-cloudwatch-actions';
import { FilterPattern, MetricFilter } from 'aws-cdk-lib/aws-logs';
import { Topic } from 'aws-cdk-lib/aws-sns';
import { CfnOutput, Stack } from 'aws-cdk-lib';
import { StringParameter } from 'aws-cdk-lib/aws-ssm';
import { pinpointAppId, pushEnabled, notificationFromEmail } from './config';
import { CfnWebACL, CfnWebACLAssociation } from 'aws-cdk-lib/aws-wafv2';

const backend = defineBackend({
  auth, data, storage, publishLiveChange, paymentWebhookGateway, whatsappWebhook, whatsappAssistant, vendorAi,
  logAgreementStatus, logMilestoneStatus, logDisputeStatus, logMoneyStatus, backfillMoneyStatus, flutterwaveWebhook, previewAgreement,
  generateAgreementActivity, dispatchActivityNotification, syncMilestoneToAgreement, processPayouts, processRefund,
  evaluateDeadlines, supportAiAgent,
  verifyIdentity, verifyBusiness, getAccountLimit, trackAccountVolume, deliveryAction, courierWebhook, riderGateway, linkPreview, waCard,
  disputeAction, scanChatMessage, storefrontAction, adminAction, adminQuery, accountAction, growthAction, publicLookup,
  monthlyStatements, flutterwaveProxy, joinAgreement, trustedLink, bankCheckWebhook, reconcileLedger, clientWrite, walletAction, cognitoCustomSms, cognitoPostConfirmation, cognitoPreSignup,
});

if (process.env.IDENTITY_PROVIDER === 'dojah' && process.env.DOJAH_SECRET_ID) {
  // publicLookup: a guest's BVN check before paying without an account (shared/guest-identity.ts).
  for (const fn of [backend.verifyIdentity, backend.verifyBusiness, backend.riderGateway, backend.publicLookup]) {
    const lambda = fn.resources.lambda as LambdaFn;
    const id = process.env.DOJAH_SECRET_ID;
    const credential = id.startsWith('arn:')
      ? Secret.fromSecretCompleteArn(lambda, 'DojahCredential', id)
      : Secret.fromSecretNameV2(lambda, 'DojahCredential', id);
    credential.grantRead(lambda);
  }
}

// Talk to Ava (shared/ava-call.ts): the Azure sign-in for the voice agent sits in one Secrets Manager secret, read only
// by Ava's own function. Unset: calls are off and the app does not offer them.
if (process.env.AZURE_VOICE_AGENT_SECRET_ID) {
  const id = process.env.AZURE_VOICE_AGENT_SECRET_ID;
  const lambda = backend.supportAiAgent.resources.lambda as LambdaFn;
  const credential = id.startsWith('arn:')
    ? Secret.fromSecretCompleteArn(lambda, 'AzureVoiceAgentCredential', id)
    : Secret.fromSecretNameV2(lambda, 'AzureVoiceAgentCredential', id);
  credential.grantRead(lambda);
  lambda.addEnvironment('AZURE_VOICE_AGENT_SECRET_ID', id);
}

if (process.env.GOOGLE_PLACES_SECRET_ID) {
  const id = process.env.GOOGLE_PLACES_SECRET_ID;
  for (const fn of [backend.publicLookup, backend.growthAction]) {
    const lambda = fn.resources.lambda as LambdaFn;
    const credential = id.startsWith('arn:')
      ? Secret.fromSecretCompleteArn(lambda, 'GooglePlacesCredential', id)
      : Secret.fromSecretNameV2(lambda, 'GooglePlacesCredential', id);
    credential.grantRead(lambda);
    lambda.addEnvironment('GOOGLE_PLACES_SECRET_ID', id);
  }
}

// Dellyman's API key and webhook secret sit in one Secrets Manager secret, read when a courier call is made. Only the
// functions that price, book, follow or hear from the courier get it. Listed without DELLYMAN_SECRET_ID, Dellyman stays
// off: every call fails with a logged reason and the other couriers still price the deal.
if (process.env.COURIER_PROVIDERS?.split(',').some(name => name.trim() === 'dellyman')) {
  const id = process.env.DELLYMAN_SECRET_ID, url = dellymanBaseUrl();
  if (!id) console.warn('COURIER_PROVIDERS lists dellyman but DELLYMAN_SECRET_ID is not set: Dellyman stays off.');
  else for (const fn of [backend.deliveryAction, backend.evaluateDeadlines, backend.courierWebhook]) {
    const lambda = fn.resources.lambda as LambdaFn;
    const credential = id.startsWith('arn:')
      ? Secret.fromSecretCompleteArn(lambda, 'DellymanCredential', id)
      : Secret.fromSecretNameV2(lambda, 'DellymanCredential', id);
    credential.grantRead(lambda);
    lambda.addEnvironment('DELLYMAN_SECRET_ID', id);
    // The code assumes the test address, so only production stores one.
    if (url !== 'https://dev.dellyman.com/api/v3.0') lambda.addEnvironment('DELLYMAN_BASE_URL', url);
  }
}

// Meetup venue search uses the Stadia Maps key from Secrets Manager (never a web build). Unset: search is off and the
// buyer types the place or drops a pin.
if (process.env.STADIA_SECRET_ID) {
  const id = process.env.STADIA_SECRET_ID;
  const lambda = backend.deliveryAction.resources.lambda as LambdaFn;
  const credential = id.startsWith('arn:')
    ? Secret.fromSecretCompleteArn(lambda, 'StadiaCredential', id)
    : Secret.fromSecretNameV2(lambda, 'StadiaCredential', id);
  credential.grantRead(lambda);
  lambda.addEnvironment('STADIA_SECRET_ID', id);
}

// --- Auth overrides (unchanged) ---
const { cfnUserPool } = backend.auth.resources.cfnResources;
cfnUserPool.policies = { passwordPolicy: { minimumLength: 8, requireLowercase: true, requireNumbers: true, requireSymbols: false, requireUppercase: true } };
cfnUserPool.usernameAttributes = [];
cfnUserPool.deviceConfiguration = { challengeRequiredOnNewDevice: false, deviceOnlyRememberedOnUserPrompt: true };
// Threat protection, log only: Cognito scores every sign-in for risk and records it (device, IP, leaked password)
// in the user's sign-in history, but never blocks or challenges anyone. It needs the Plus plan. Set here, not in the
// console, because each deploy rewrites the whole user pool and would switch a console setting back off.
cfnUserPool.userPoolTier = 'PLUS';
cfnUserPool.userPoolAddOns = { advancedSecurityMode: 'AUDIT' };
backend.auth.resources.cfnResources.cfnUserPoolClient.explicitAuthFlows = ['ALLOW_USER_SRP_AUTH', 'ALLOW_USER_PASSWORD_AUTH', 'ALLOW_REFRESH_TOKEN_AUTH'];
// Phone verification uses SNS only. Email verification is a separate Cognito flow.
const otpSender = backend.cognitoCustomSms.resources.lambda as LambdaFn;
const senderKmsKey = otpSender.stack.node.findAll().find(c => c.node.id.endsWith('CustomSenderKey')) as { keyArn: string } | undefined;
if (senderKmsKey) otpSender.addEnvironment('KMS_KEY_ARN', senderKmsKey.keyArn);
// Codes go by SNS whenever no real messaging provider is set (cognito-custom-sms/resource.ts otpDelivery).
if (otpDelivery() === 'aws') otpSender.addToRolePolicy(new PolicyStatement({ actions: ['sns:Publish'], notResources: ['arn:aws:sns:*:*:*'] }));
if (process.env.OTP_DELIVERY === 'aws') {
  // The code for a first PIN on the WhatsApp PIN page goes out the same way (shared/otp-sms.ts). Direct SMS only.
  backend.whatsappAssistant.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['sns:Publish'], notResources: ['arn:aws:sns:*:*:*'] }));
}
// Codes sent are counted per number and per day (shared/otp-send-limits.ts). The counters live beside the sender
// so the auth stack needs nothing from the data stacks.
const otpLimits = new Table(otpSender.stack, 'OtpSendLimits', { partitionKey: { name: 'id', type: AttributeType.STRING }, billingMode: BillingMode.PAY_PER_REQUEST, timeToLiveAttribute: 'expiresAt', removalPolicy: RemovalPolicy.DESTROY });
otpLimits.grantReadWriteData(otpSender);
otpSender.addEnvironment('OTP_LIMIT_TABLE', otpLimits.tableName);
// "Codes when abroad" (shared/account-preferences.ts): a copy of a code to the verified email of someone who asked.
if (process.env.OTP_EMAIL_FROM) otpSender.addToRolePolicy(new PolicyStatement({ actions: ['ses:SendEmail'], resources: ['*'] }));
// The same table holds the time of a forgotten-password reset for a day (shared/password-reset-guard.ts): the
// sign-in service writes it, and the release path reads it to decide when released money is sent.
const resetRecorder = backend.cognitoPostConfirmation.resources.lambda as LambdaFn;
otpLimits.grantWriteData(resetRecorder);
resetRecorder.addEnvironment('ACCOUNT_SECURITY_TABLE', otpLimits.tableName);
otpLimits.grantReadWriteData(backend.clientWrite.resources.lambda);
// Keeping a phone number on the account using it (shared/number-guard.ts): the code sender and the sign-up check
// look up who signs in with a number and when that account was last used. The pool is named by pattern, not by its
// own ARN, because the pool already depends on these functions as its triggers.
const numberGuardPolicy = (fn: LambdaFn) => new PolicyStatement({ actions: ['cognito-idp:AdminGetUser', 'cognito-idp:AdminListDevices'],
  resources: [Stack.of(fn).formatArn({ service: 'cognito-idp', resource: 'userpool', resourceName: '*' })] });
for (const fn of [otpSender, backend.cognitoPreSignup.resources.lambda as LambdaFn]) fn.addToRolePolicy(numberGuardPolicy(fn));
// One sign-up waiting per number (cognito-pre-signup/handler.ts): the sign-up check finds earlier sign-ups on the same
// number that never proved it and removes them. It never touches a confirmed account (the handler checks the status).
{
  const preSignup = backend.cognitoPreSignup.resources.lambda as LambdaFn;
  preSignup.addToRolePolicy(new PolicyStatement({ actions: ['cognito-idp:ListUsers', 'cognito-idp:AdminDeleteUser'],
    resources: [Stack.of(preSignup).formatArn({ service: 'cognito-idp', resource: 'userpool', resourceName: '*' })] }));
}
(backend.clientWrite.resources.lambda as LambdaFn).addEnvironment('ACCOUNT_SECURITY_TABLE', otpLimits.tableName);
// Payouts use it too: a new bank account waits a day, not an hour, after a password reset, and which account was
// a person's first is remembered there (shared/new-bank-hold.ts).
otpLimits.grantReadWriteData(backend.processPayouts.resources.lambda);
(backend.processPayouts.resources.lambda as LambdaFn).addEnvironment('ACCOUNT_SECURITY_TABLE', otpLimits.tableName);
// Referral reward withdrawals apply the same new-bank wait, so they read the same records.
otpLimits.grantReadWriteData(backend.growthAction.resources.lambda);
(backend.growthAction.resources.lambda as LambdaFn).addEnvironment('ACCOUNT_SECURITY_TABLE', otpLimits.tableName);
// Joining a buyer's deal as the seller is refused while the account is locked (join-agreement, takeover-lock.ts).
otpLimits.grantReadData(backend.joinAgreement.resources.lambda);
(backend.joinAgreement.resources.lambda as LambdaFn).addEnvironment('ACCOUNT_SECURITY_TABLE', otpLimits.tableName);
// Staff ending one account's new-bank wait early is recorded there (admin action payout.releaseNewBankHold).
otpLimits.grantReadWriteData(backend.adminAction.resources.lambda);
(backend.adminAction.resources.lambda as LambdaFn).addEnvironment('ACCOUNT_SECURITY_TABLE', otpLimits.tableName);
// Sign-up, resend and reset need no sign-in, so one address is held to a few of them; everything else on the
// sign-in service gets a loose ceiling. Limits count per address over 5 minutes.
const authAcl = new CfnWebACL(otpSender.stack, 'AuthRateLimit', {
  scope: 'REGIONAL',
  defaultAction: { allow: {} },
  visibilityConfig: { cloudWatchMetricsEnabled: true, metricName: 'cleer-auth', sampledRequestsEnabled: true },
  rules: [{
    name: 'code-requests-per-ip', priority: 0, action: { block: {} },
    statement: { rateBasedStatement: { limit: 30, aggregateKeyType: 'IP', scopeDownStatement: { orStatement: { statements: ['SignUp', 'ResendConfirmationCode', 'ForgotPassword'].map(operation => ({
      byteMatchStatement: { searchString: operation, fieldToMatch: { singleHeader: { Name: 'x-amzn-cognito-operation-name' } }, positionalConstraint: 'EXACTLY', textTransformations: [{ priority: 0, type: 'NONE' }] },
    })) } } } },
    visibilityConfig: { cloudWatchMetricsEnabled: true, metricName: 'cleer-auth-codes', sampledRequestsEnabled: true },
  }, {
    name: 'per-ip-rate', priority: 1, action: { block: {} },
    statement: { rateBasedStatement: { limit: 1500, aggregateKeyType: 'IP' } },
    visibilityConfig: { cloudWatchMetricsEnabled: true, metricName: 'cleer-auth-rate', sampledRequestsEnabled: true },
  }],
});
new CfnWebACLAssociation(otpSender.stack, 'AuthRateLimitAssociation', { resourceArn: backend.auth.resources.userPool.userPoolArn, webAclArn: authAcl.attrArn });
cfnUserPool.aliasAttributes = ['phone_number', 'email'];
// Code placeholders are body-only for signup, attribute verification and password reset.
cfnUserPool.verificationMessageTemplate = verificationTemplate;
cfnUserPool.smsAuthenticationMessage = 'Cleer: Your sign-in code is {####}. Never share this code.';
cfnUserPool.adminCreateUserConfig = {
  ...cfnUserPool.adminCreateUserConfig,
  inviteMessageTemplate: {
    emailSubject: 'Cleer account invitation',
    emailMessage: '<h2>Cleer</h2><p>Your username is {username}.</p><p>Your temporary password is {####}.</p><p>Sign in to Cleer and change it. Never share it with anyone.</p>',
    smsMessage: 'Cleer: Your username is {username}. Your temporary password is {####}. Change it when you sign in.',
  },
};
// Use a custom FROM only after SES production access is approved.
// COGNITO_DEFAULT rejects a custom display-name FROM and must keep working signup delivery.
if (process.env.CLEER_AUTH_EMAIL_MODE === 'DEVELOPER' && process.env.CLEER_AUTH_FROM_EMAIL && process.env.CLEER_AUTH_EMAIL_SOURCE_ARN) {
  cfnUserPool.emailConfiguration = {
    emailSendingAccount: 'DEVELOPER',
    from: `Cleer <${process.env.CLEER_AUTH_FROM_EMAIL}>`,
    sourceArn: process.env.CLEER_AUTH_EMAIL_SOURCE_ARN,
  };
}


// Email signup uses Cognito's native email-attribute challenge, never a phone challenge sent to email.
// Pending server-only access tokens and credentials are application-encrypted and expire after 10 minutes.
const emailSignupLambda = backend.publicLookup.resources.lambda as LambdaFn;
const emailSignupKey = new Key(Stack.of(emailSignupLambda), 'EmailSignupEncryptionKey', { enableKeyRotation: true });
const emailSignupTable = new Table(Stack.of(emailSignupLambda), 'EmailSignupSessions', {
  partitionKey: { name: 'id', type: AttributeType.STRING }, billingMode: BillingMode.PAY_PER_REQUEST,
  encryption: TableEncryption.CUSTOMER_MANAGED, encryptionKey: emailSignupKey, timeToLiveAttribute: 'expiresAt', stream: StreamViewType.NEW_AND_OLD_IMAGES,
});
emailSignupTable.grantReadWriteData(emailSignupLambda);
emailSignupKey.grantEncryptDecrypt(emailSignupLambda);
emailSignupLambda.addEnvironment('EMAIL_SIGNUP_TABLE', emailSignupTable.tableName);
emailSignupLambda.addEnvironment('EMAIL_SIGNUP_KEY_ARN', emailSignupKey.keyArn);
emailSignupLambda.addEnvironment('EMAIL_SIGNUP_POOL_ID', backend.auth.resources.userPool.userPoolId);
emailSignupLambda.addEnvironment('EMAIL_SIGNUP_CLIENT_ID', backend.auth.resources.userPoolClient.userPoolClientId);
emailSignupLambda.addToRolePolicy(new PolicyStatement({
  // AdminListDevices: "start fresh" checks the number's account is unused before moving it (shared/number-guard.ts).
  actions: ['cognito-idp:AdminCreateUser', 'cognito-idp:AdminGetUser', 'cognito-idp:AdminSetUserPassword', 'cognito-idp:AdminDeleteUser', 'cognito-idp:AdminListDevices'],
  resources: [backend.auth.resources.userPool.userPoolArn],
}));
const emailSignupCleanupFailures = new Queue(Stack.of(emailSignupLambda), 'EmailSignupCleanupFailures', { enforceSSL: true, encryption: QueueEncryption.SQS_MANAGED, retentionPeriod: Duration.days(14) });
emailSignupLambda.addEventSource(new DynamoEventSource(emailSignupTable, {
  startingPosition: StartingPosition.LATEST, filters: [FilterCriteria.filter({ eventName: ['REMOVE'] })],
  bisectBatchOnError: true, retryAttempts: 3, onFailure: new SqsDlq(emailSignupCleanupFailures),
}));

// --- Public function URLs (webhooks) ---
const publicUrl = (fn: any, methods = [HttpMethod.POST]) => fn.resources.lambda.addFunctionUrl({ authType: FunctionUrlAuthType.NONE, cors: { allowedOrigins: ['*'], allowedMethods: methods, allowedHeaders: ['*'] } });
const flutterwaveUrl = publicUrl(backend.flutterwaveWebhook);
const paymentGatewayUrl = publicUrl(backend.paymentWebhookGateway);
(backend.paymentWebhookGateway.resources.lambda as LambdaFn).addEnvironment('TESTING_WEBHOOK_URL', flutterwaveUrl.url);
const courierUrl = publicUrl(backend.courierWebhook);
const riderUrl = publicUrl(backend.riderGateway, [HttpMethod.GET, HttpMethod.POST]);
(backend.deliveryAction.resources.lambda as any).addEnvironment('RIDER_GATEWAY_URL', riderUrl.url);
const bankCheckUrl = publicUrl(backend.bankCheckWebhook);
// WA-Share: the web hosting rewrites /a/<code> here (scripts/deploy-testing.sh hosting) so link previews name the deal.
const linkPreviewUrl = publicUrl(backend.linkPreview, [HttpMethod.GET]);
backend.addOutput({ custom: { linkPreviewUrl: linkPreviewUrl.url } });
// WhatsApp deal cards: the web hosting rewrites /wa/card/<name>.png here (scripts/deploy-testing.sh hosting).
const waCardUrl = publicUrl(backend.waCard, [HttpMethod.GET]);
backend.addOutput({ custom: { waCardUrl: waCardUrl.url } });
const whatsappUrl = publicUrl(backend.whatsappWebhook, [HttpMethod.GET, HttpMethod.POST]);
backend.addOutput({ custom: { whatsappWebhookUrl: whatsappUrl.url } });
// Dedicated Meta vendor endpoint, isolated from the shared Cleer transaction assistant.
const vendorAiLambda = backend.vendorAi.resources.lambda as LambdaFn;
if (process.env.VENDOR_AI_ENABLED === 'true') {
  (backend.adminAction.resources.lambda as LambdaFn).addEnvironment('VENDOR_AI_FUNCTION', vendorAiLambda.functionName);
  vendorAiLambda.grantInvoke(backend.adminAction.resources.lambda);
}
if (process.env.VENDOR_AI_ENABLED === 'true') {
  const vendorAiUrl = publicUrl(backend.vendorAi, [HttpMethod.GET, HttpMethod.POST]);
  backend.addOutput({ custom: { vendorAiWebhookUrl: vendorAiUrl.url } });
}
// The webhook hands each stored message to the assistant; growthAction asks it to greet a newly linked number.
for (const caller of [backend.whatsappWebhook, backend.growthAction]) {
  (caller.resources.lambda as LambdaFn).addEnvironment('WHATSAPP_ASSISTANT_FUNCTION', backend.whatsappAssistant.resources.lambda.functionName);
  backend.whatsappAssistant.resources.lambda.grantInvoke(caller.resources.lambda);
}
// Pay without an account (shared/guest-quote.ts): public-lookup asks the delivery service for a rider price as the
// guest's own buyer record, after the guest's BVN check.
(backend.publicLookup.resources.lambda as LambdaFn).addEnvironment('DELIVERY_ACTION_FUNCTION', backend.deliveryAction.resources.lambda.functionName);
backend.deliveryAction.resources.lambda.grantInvoke(backend.publicLookup.resources.lambda);
// The assistant creates deals through the app's own createAgreement, as the linked customer (its name: WA_PEERS below).
// Riders in WhatsApp chat: the assistant asks the rider gateway (same rules as the rider page) and sends its bank link.
// The gateway's name and web address are in WA_PEERS below (4 KB settings cap; a deploy on 21 Dec 2026 was refused at 4,242 bytes).
backend.riderGateway.resources.lambda.grantInvoke(backend.whatsappAssistant.resources.lambda);
backend.clientWrite.resources.lambda.grantInvoke(backend.whatsappAssistant.resources.lambda);
// Sign-up in chat (shared/wa-signup.ts): an unverified account whose number Cognito then proves with a texted code.
// Never sets phone/email verified administratively. The profile comes from client-write syncProfile.
(backend.whatsappAssistant.resources.lambda as LambdaFn).addEnvironment('USER_POOL_ID', backend.auth.resources.userPool.userPoolId);
(backend.whatsappAssistant.resources.lambda as LambdaFn).addEnvironment('USER_POOL_CLIENT_ID', backend.auth.resources.userPoolClient.userPoolClientId);
(backend.whatsappAssistant.resources.lambda as LambdaFn).addEnvironment('IDENTITY_POOL_ID', backend.auth.resources.cfnResources.cfnIdentityPool.ref);
backend.whatsappAssistant.resources.lambda.addToRolePolicy(new PolicyStatement({
  actions: ['cognito-idp:AdminCreateUser', 'cognito-idp:AdminGetUser', 'cognito-idp:AdminSetUserPassword', 'cognito-idp:AdminDeleteUser'],
  resources: [backend.auth.resources.userPool.userPoolArn],
}));
backend.addOutput({ custom: { paymentWebhookGatewayUrl: paymentGatewayUrl.url, courierWebhookUrl: courierUrl.url, riderGatewayUrl: riderUrl.url, bankCheckWebhookUrl: bankCheckUrl.url } });

// --- Streams ---
const { cfnResources } = backend.data.resources;
// Nobody outside needs the list of every query and action; the apps carry their own copy of the schema.
cfnResources.cfnGraphqlApi.introspectionConfig = 'DISABLED';
for (const t of ['Agreement', 'Milestone', 'Dispute', 'AgreementMessage']) {
  cfnResources.amplifyDynamoDbTables[t].streamSpecification = { streamViewType: StreamViewType.NEW_AND_OLD_IMAGES };
}
const tables = backend.data.resources.tables;
for (const [kind, model] of [['THREAD', 'SupportThread'], ['MESSAGE', 'SupportMessage']]) {
  for (const worker of [backend.whatsappWebhook, backend.adminAction, backend.whatsappAssistant]) {
    (worker.resources.lambda as LambdaFn).addEnvironment(`WHATSAPP_${kind}_TABLE`, tables[model].tableName);
    tables[model].grantReadWriteData(worker.resources.lambda);
  }
}
installWriteGuard({ apiId: backend.data.apiId, resolvers: cfnResources.cfnResolvers, tables });
// Amplify's custom-table output can retain a disabled ARN after a stream-format change.
// Resolve Activity's active ARN from DynamoDB, without rotating its existing stream.
const currentActivityStream = new AwsCustomResource(Stack.of(backend.data.resources.graphqlApi), 'CurrentActivityStream', {
  onUpdate: { service: 'DynamoDB', action: 'describeTable', parameters: { TableName: tables['Activity'].tableName }, physicalResourceId: PhysicalResourceId.of('CurrentActivityStream-v1') },
  policy: AwsCustomResourcePolicy.fromSdkCalls({ resources: [tables['Activity'].tableArn] }), installLatestAwsSdk: false,
});
const activityStreamTable = Table.fromTableAttributes(Stack.of(backend.data.resources.graphqlApi), 'CurrentActivityStreamTable', {
  tableArn: tables['Activity'].tableArn, tableStreamArn: currentActivityStream.getResponseField('Table.LatestStreamArn'),
});
// Outflow claims and their agreement revision commit atomically; no provider call precedes the claim.
for (const worker of [backend.processPayouts, backend.processRefund]) {
  for (const name of ['Agreement', 'Payout', 'Refund', 'Milestone', 'Shipment']) {
    (worker.resources.lambda as LambdaFn).addEnvironment(`MONEY_${name.toUpperCase()}_TABLE_NAME`, tables[name].tableName);
    tables[name].grantReadWriteData(worker.resources.lambda);
  }
  (worker.resources.lambda as LambdaFn).addEnvironment('MONEY_USER_TABLE_NAME', tables['User'].tableName);
  tables['User'].grantReadData(worker.resources.lambda);
}
(backend.processPayouts.resources.lambda as LambdaFn).addEnvironment('MONEY_PAYOUTDESTINATION_TABLE_NAME', tables.PayoutDestination.tableName);
tables.PayoutDestination.grantReadData(backend.processPayouts.resources.lambda);
// Paid storefront stock and the funding projection are committed together.
for (const worker of [backend.flutterwaveWebhook, backend.clientWrite, backend.reconcileLedger, backend.logAgreementStatus, backend.processRefund]) {
  for (const model of ['Agreement', 'Listing']) {
    (worker.resources.lambda as LambdaFn).addEnvironment(`STOCK_${model.toUpperCase()}_TABLE_NAME`, tables[model].tableName);
    tables[model].grantReadWriteData(worker.resources.lambda);
  }
}
for (const worker of [backend.verifyIdentity, backend.adminAction]) {
  const lambda = worker.resources.lambda as LambdaFn;
  lambda.addEnvironment('IDENTITY_VERIFICATION_TABLE_NAME', tables.IdentityVerification.tableName);
  lambda.addEnvironment('IDENTITY_CLAIM_TABLE_NAME', tables.IdentityClaim.tableName);
  tables.IdentityVerification.grantReadWriteData(lambda);
  tables.IdentityClaim.grantReadWriteData(lambda);
}
const anyModification = FilterCriteria.filter({ eventName: FilterRule.or('INSERT', 'MODIFY') });
const moneyStreamFailures = new Queue(Stack.of(backend.data.resources.graphqlApi), 'MoneyStreamFailures', { retentionPeriod: Duration.days(14), enforceSSL: true, encryption: QueueEncryption.SQS_MANAGED });
const onStream = (fn: any, table: any, filters = [anyModification]) =>
  fn.resources.lambda.addEventSource(new DynamoEventSource(table === tables['Activity'] ? activityStreamTable : table, { startingPosition: StartingPosition.LATEST, filters, bisectBatchOnError: true, retryAttempts: 5, reportBatchItemFailures: true, ...([backend.processRefund, backend.trackAccountVolume, backend.logMoneyStatus, backend.logAgreementStatus].includes(fn) ? { onFailure: new SqsDlq(moneyStreamFailures) } : {}) }));

// Publish scoped invalidations from committed table changes, including conditional/IAM writes.
const liveKinds = ['RiskAssessment', 'RiskLabel', 'RiskLabelReview', 'StatusHistory', 'Agreement', 'Milestone', 'Shipment', 'DeliveryEvent', 'Dispute', 'DisputeEvidence', 'DisputeMessage', 'AgreementMessage', 'Transaction', 'Payout', 'Refund', 'Activity', 'IdentityVerification', 'BusinessVerification', 'User', 'FeeRecovery', 'ExceptionCase', 'StaffMember', 'ApprovalRequest', 'StaffAccessGrant', 'StaffSecurityPolicy', 'SupportThread', 'SupportMessage', 'Referral', 'ReferralWithdrawal', 'CashbackCredit', 'OpsSwitch'];
const syncTables: Record<string, string> = {};
for (const kind of liveKinds) {
  cfnResources.amplifyDynamoDbTables[kind].streamSpecification = { streamViewType: kind === 'Activity' ? StreamViewType.NEW_IMAGE : StreamViewType.NEW_AND_OLD_IMAGES };
  syncTables[tables[kind].tableName] = kind;
  onStream(backend.publishLiveChange, tables[kind], [FilterCriteria.filter({ eventName: kind === 'Activity' ? FilterRule.or('INSERT', 'MODIFY') : FilterRule.or('INSERT', 'MODIFY', 'REMOVE') })]);
}
(backend.publishLiveChange.resources.lambda as LambdaFn).addEnvironment('SYNC_TABLE_KINDS', JSON.stringify(syncTables));
cfnResources.amplifyDynamoDbTables['AvaRequest'].timeToLiveAttribute = { attributeName: 'expiresAt', enabled: true };
cfnResources.amplifyDynamoDbTables['LiveChange'].timeToLiveAttribute = { attributeName: 'expiresAt', enabled: true };

onStream(backend.logAgreementStatus, tables['Agreement']);
onStream(backend.generateAgreementActivity, tables['Agreement']);
onStream(backend.processRefund, tables['Agreement']);
onStream(backend.processRefund, tables['Refund'], [FilterCriteria.filter({
  eventName: FilterRule.or('INSERT', 'MODIFY'), dynamodb: { NewImage: { status: { S: FilterRule.isEqual('SUCCESSFUL') } } },
})]);
onStream(backend.trackAccountVolume, tables['Agreement']);
onStream(backend.logMilestoneStatus, tables['Milestone']);
onStream(backend.syncMilestoneToAgreement, tables['Milestone']);
onStream(backend.logDisputeStatus, tables['Dispute']);
for (const model of ['Transaction', 'Payout', 'Refund']) onStream(backend.logMoneyStatus, tables[model]);
onStream(backend.scanChatMessage, tables['AgreementMessage'], [FilterCriteria.filter({ eventName: ['INSERT'] })]);

// track-account-volume writes User + VolumeLedger atomically (DynamoDB transaction). process-payouts does too: it
// counts a deal's over-limit part (shared/over-limit-hold.ts) against the seller's day before paying it out.
for (const fn of [backend.trackAccountVolume, backend.clientWrite, backend.flutterwaveProxy, backend.growthAction, backend.processPayouts]) {
  const vol = fn.resources.lambda as any;
  tables['User'].grantReadWriteData(vol);
  tables['VolumeLedger'].grantReadWriteData(vol);
  vol.addEnvironment('USER_TABLE_NAME', tables['User'].tableName);
  vol.addEnvironment('VOLUME_TABLE_NAME', tables['VolumeLedger'].tableName);
}

// Referral credits and withdrawal debits use atomic ledger transactions.
for (const fn of [backend.logAgreementStatus, backend.growthAction, backend.flutterwaveWebhook]) {
  for (const [key, model] of Object.entries({ USER: 'User', REFERRAL: 'Referral', CASHBACK: 'CashbackCredit', WITHDRAWAL: 'ReferralWithdrawal' })) {
    tables[model].grantReadWriteData(fn.resources.lambda);
    (fn.resources.lambda as LambdaFn).addEnvironment(`${key}_TABLE_NAME`, tables[model].tableName);
  }
}

// Boosts are paid from the rewards balance: the purchase, the debit and the listing's boost date commit together.
for (const [key, model] of Object.entries({ USER: 'User', BOOST: 'ListingBoost', LISTING: 'Listing' })) {
  tables[model].grantReadWriteData(backend.storefrontAction.resources.lambda);
  (backend.storefrontAction.resources.lambda as LambdaFn).addEnvironment(`${key}_TABLE_NAME`, tables[model].tableName);
}

// --- Activity notifications ---
const pinpointId = pinpointAppId();
const { region, account } = Stack.of(backend.data.resources.graphqlApi);
cfnResources.amplifyDynamoDbTables['Activity'].streamSpecification = { streamViewType: StreamViewType.NEW_IMAGE };
tables['User'].grantReadData(backend.dispatchActivityNotification.resources.lambda);
(backend.dispatchActivityNotification.resources.lambda as any).addEnvironment('USER_TABLE_NAME', tables['User'].tableName);
tables['NotificationDelivery'].grantReadWriteData(backend.dispatchActivityNotification.resources.lambda);
(backend.dispatchActivityNotification.resources.lambda as any).addEnvironment('DELIVERY_TABLE_NAME', tables['NotificationDelivery'].tableName);
// WhatsApp deal alerts name the deal, the other side and (for the seller only) their bank: read-only.
tables['Agreement'].grantReadData(backend.dispatchActivityNotification.resources.lambda);
(backend.dispatchActivityNotification.resources.lambda as any).addEnvironment('AGREEMENT_TABLE_NAME', tables['Agreement'].tableName);
if (notificationFromEmail()) backend.dispatchActivityNotification.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['ses:SendEmail'], resources: ['*'] }));
// The receiver of a parcel sent abroad is emailed their tracking link (delivery-action inviteAbroadRecipient).
if (notificationFromEmail()) backend.deliveryAction.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['ses:SendEmail'], resources: ['*'] }));
// The notice to the old email when someone asks to move the account to a new phone (shared/contact-change.ts).
if (notificationFromEmail()) backend.accountAction.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['ses:SendEmail'], resources: ['*'] }));
// Terms & policies → "Email me a copy" (growth-action policiesEmail).
if (notificationFromEmail()) backend.growthAction.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['ses:SendEmail'], resources: ['*'] }));
if (pushEnabled()) {
  backend.dispatchActivityNotification.resources.lambda.addToRolePolicy(new PolicyStatement({
    actions: ['mobiletargeting:SendMessages'],
    resources: [`arn:aws:mobiletargeting:${region}:${account}:apps/${pinpointId}/*`],
  }));
}
onStream(backend.dispatchActivityNotification, tables['Activity'], [FilterCriteria.filter({ eventName: ['INSERT'] })]);

if (pushEnabled()) {
backend.addOutput({ notifications: { amazon_pinpoint_app_id: pinpointId, aws_region: region, channels: ['FCM', 'APNS'] } });
const pinpoint = new PolicyStatement({
  actions: ['mobiletargeting:UpdateEndpoint', 'mobiletargeting:PutEvents'],
  resources: [`arn:aws:mobiletargeting:${region}:${account}:apps/${pinpointId}`, `arn:aws:mobiletargeting:${region}:${account}:apps/${pinpointId}/*`],
});
backend.auth.resources.authenticatedUserIamRole.addToPrincipalPolicy(pinpoint);
}

// --- S3 access for functions (IAM, not storage allow.resource → avoids data↔storage cycle) ---
const bucket = backend.storage.resources.bucket;
const s3Read = (fn: any, prefixes: string[], write = false) => {
  const l = fn.resources.lambda as any;
  l.addEnvironment('VAULT_BUCKET', bucket.bucketName);
  l.addToRolePolicy(new PolicyStatement({ actions: ['s3:GetObject', ...(write ? ['s3:PutObject'] : [])], resources: prefixes.map(p => `${bucket.bucketArn}/${p}*`) }));
};
// Write: the register's photo is saved beside the selfie when the automatic face comparison fails (for a reviewer).
s3Read(backend.verifyIdentity, ['kyc/'], true);
s3Read(backend.verifyBusiness, ['kyb/']);
// The WhatsApp ID page (shared/wa-bot/id-page.ts): the assistant saves the selfie under kyc/wa/ and asks verify-identity
// to run the app's own check as that customer. It can write there and nowhere else, and cannot read it back.
backend.whatsappAssistant.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['s3:PutObject'], resources: [`${bucket.bucketArn}/kyc/wa/*`] }));
backend.verifyIdentity.resources.lambda.grantInvoke(backend.whatsappAssistant.resources.lambda);
// Agree and pay in the chat (shared/wa-bot/pay-flow.ts): the assistant joins the deal and asks for the one-time bank
// account through the app's own two functions, as that buyer, so every payment rule stays where it is.
backend.joinAgreement.resources.lambda.grantInvoke(backend.whatsappAssistant.resources.lambda);
backend.flutterwaveProxy.resources.lambda.grantInvoke(backend.whatsappAssistant.resources.lambda);
// Delivery in the chat: courier prices and the buyer's choice go through delivery-action, as that buyer.
backend.deliveryAction.resources.lambda.grantInvoke(backend.whatsappAssistant.resources.lambda);
// Shops opened, items added and shop orders made in the chat go through the app's own shop function, as the customer.
backend.storefrontAction.resources.lambda.grantInvoke(backend.whatsappAssistant.resources.lambda);
// A function's settings are capped at 4 KB and the assistant's are full (a deploy on 20 Dec 2026 was refused at 4,326
// bytes). So the names of the functions it calls, and the vault bucket, are kept in one stored parameter that it
// reads when it starts; only the parameter's name is in its settings. Add new ones here, not as settings.
{
  const waStack = Stack.of(backend.whatsappAssistant.resources.lambda);
  const waPeers = new StringParameter(waStack, 'WhatsAppAssistantPeers', {
    description: 'Functions and bucket the WhatsApp assistant calls (kept out of its settings: Lambda 4 KB cap).',
    stringValue: waStack.toJsonString({
      verify: backend.verifyIdentity.resources.lambda.functionName, join: backend.joinAgreement.resources.lambda.functionName,
      pay: backend.flutterwaveProxy.resources.lambda.functionName, delivery: backend.deliveryAction.resources.lambda.functionName,
      shop: backend.storefrontAction.resources.lambda.functionName,
      // Deals made in chat (client-write) and riders in chat (rider gateway and its page): moved here from settings, 21 Dec 2026.
      clientWrite: backend.clientWrite.resources.lambda.functionName, riderGateway: backend.riderGateway.resources.lambda.functionName, riderUrl: riderUrl.url,
      // Not growth-action: it depends on the WhatsApp webhook, which depends on the assistant, so naming it here is a circle.
      vault: bucket.bucketName,
      // Shop items from a photo and ORDER <n> in chat run the app's own listing save and "Buy safely", as that customer.
      storefront: backend.storefrontAction.resources.lambda.functionName,
      // AVA OFF / AVA ON and the growth posts (vendorAiAction, as that seller); only where the vendor assistant is on.
      ...(process.env.VENDOR_AI_ENABLED === 'true' ? { vendor: vendorAiLambda.functionName } : {}),
      // The seller-invite template (shared/deal-invite.ts inviteSellerToDeal), once approved. Kept here: 4 KB settings cap.
      ...(process.env.WHATSAPP_SELLER_INVITE_TEMPLATE ? { sellerInviteTemplate: process.env.WHATSAPP_SELLER_INVITE_TEMPLATE } : {}),
    }),
  });
  backend.storefrontAction.resources.lambda.grantInvoke(backend.whatsappAssistant.resources.lambda);
  if (process.env.VENDOR_AI_ENABLED === 'true') vendorAiLambda.grantInvoke(backend.whatsappAssistant.resources.lambda);
  // A shop item's photo sent in chat is kept in the seller's own shop folder, as the app keeps one (photo-listing.ts).
  backend.whatsappAssistant.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['s3:PutObject'], resources: [`${bucket.bucketArn}/storefronts/*`] }));
  waPeers.grantRead(backend.whatsappAssistant.resources.lambda);
  (backend.whatsappAssistant.resources.lambda as LambdaFn).addEnvironment('WA_PEERS', waPeers.parameterName);
}
s3Read(backend.deliveryAction, ['deliveries/'], true);
s3Read(backend.disputeAction, ['disputes/', 'deliveries/']);
s3Read(backend.adminAction, ['disputes/', 'deliveries/', 'kyc/', 'kyb/', 'exports/'], true);
s3Read(backend.adminQuery, ['disputes/', 'deliveries/', 'kyc/', 'kyb/', 'agreements/']);
s3Read(backend.trustedLink, ['trusted/'], true);
s3Read(backend.storefrontAction, ['storefronts/']); // HEAD checks on listing videos
s3Read(backend.riderGateway, ['riders/'], true); // rider payee selfie evidence
s3Read(backend.clientWrite, ['agreements/', 'deliveries/', 'disputes/']);

// --- Cognito admin APIs for admin-action ---
const pool = backend.auth.resources.userPool;
(backend.adminQuery.resources.lambda as any).addEnvironment('USER_POOL_ID', pool.userPoolId);
backend.adminQuery.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['cognito-idp:ListUsers', 'cognito-idp:ListUsersInGroup', 'cognito-idp:AdminGetUser'], resources: [pool.userPoolArn] }));
(backend.clientWrite.resources.lambda as any).addEnvironment('USER_POOL_ID', pool.userPoolId);
(backend.clientWrite.resources.lambda as any).addEnvironment('USER_POOL_CLIENT_ID', backend.auth.resources.userPoolClient.userPoolClientId);
// "I received it" (delivery-action buyerConfirm) sends the money, so it asks what releaseFunds asks: the account lock
// and the buyer's PIN or password. The password check finds the user, then signs in with the app's client.
{
  const delivery = backend.deliveryAction.resources.lambda as LambdaFn;
  otpLimits.grantReadData(delivery);
  delivery.addEnvironment('ACCOUNT_SECURITY_TABLE', otpLimits.tableName);
  delivery.addEnvironment('USER_POOL_ID', pool.userPoolId);
  delivery.addEnvironment('USER_POOL_CLIENT_ID', backend.auth.resources.userPoolClient.userPoolClientId);
  delivery.addToRolePolicy(new PolicyStatement({ actions: ['cognito-idp:ListUsers'], resources: [pool.userPoolArn] }));
}
// AdminGetUser: who a phone number signs in to now, for a number that has changed hands (number-recovery.ts).
// AdminListDevices: whether a new payout bank comes from a phone new to the account (takeover-lock.ts enforceBankChange).
backend.clientWrite.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['cognito-idp:ListUsers', 'cognito-idp:AdminGetUser', 'cognito-idp:AdminListDevices'], resources: [pool.userPoolArn] }));
(backend.verifyIdentity.resources.lambda as any).addEnvironment('USER_POOL_ID', pool.userPoolId);
backend.verifyIdentity.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['cognito-idp:AdminGetUser'], resources: [pool.userPoolArn] }));
(backend.adminAction.resources.lambda as any).addEnvironment('USER_POOL_ID', pool.userPoolId);
(backend.adminAction.resources.lambda as any).addEnvironment('USER_POOL_CLIENT_ID', backend.auth.resources.userPoolClient.userPoolClientId);
backend.adminAction.resources.lambda.addToRolePolicy(new PolicyStatement({
  actions: ['cognito-idp:ListUsers', 'cognito-idp:AdminCreateUser', 'cognito-idp:AdminAddUserToGroup', 'cognito-idp:AdminRemoveUserFromGroup', 'cognito-idp:AdminUserGlobalSignOut', 'cognito-idp:AdminDisableUser', 'cognito-idp:AdminEnableUser', 'cognito-idp:AdminGetUser', 'cognito-idp:AdminResetUserPassword', 'cognito-idp:AdminSetUserMFAPreference'],
  resources: [pool.userPoolArn],
}));

(backend.accountAction.resources.lambda as any).addEnvironment('USER_POOL_ID', pool.userPoolId);
// AdminGetUser and AdminUpdateUserAttributes: recovering an account by ID onto the owner's new number.
backend.accountAction.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['cognito-idp:ListUsers', 'cognito-idp:AdminUserGlobalSignOut', 'cognito-idp:AdminDisableUser', 'cognito-idp:AdminGetUser', 'cognito-idp:AdminUpdateUserAttributes', 'cognito-idp:AdminSetUserPassword',
  // The account lock (shared/takeover-lock.ts): which devices an account has used, and forgetting one.
  // AdminUpdateDeviceStatus: "remember this phone" for the device in the caller's token (shared/device-labels.ts).
  'cognito-idp:AdminListDevices', 'cognito-idp:AdminForgetDevice', 'cognito-idp:AdminUpdateDeviceStatus'], resources: [pool.userPoolArn] }));
// The lock checks the account password the same way a release does.
(backend.accountAction.resources.lambda as any).addEnvironment('USER_POOL_CLIENT_ID', backend.auth.resources.userPoolClient.userPoolClientId);
// A recovered account waits a day before money it releases is sent, like one whose password was reset.
(backend.accountAction.resources.lambda as LambdaFn).addEnvironment('ACCOUNT_SECURITY_TABLE', otpLimits.tableName);
otpLimits.grantReadWriteData(backend.accountAction.resources.lambda);
// A selfie that matches the account's ID lifts an account lock (takeover-lock.ts proveByFace), so the ID check reads
// and clears the lock row too.
(backend.verifyIdentity.resources.lambda as LambdaFn).addEnvironment('ACCOUNT_SECURITY_TABLE', otpLimits.tableName);
otpLimits.grantReadWriteData(backend.verifyIdentity.resources.lambda);

// Compact cost-control records live separately from customer/financial source tables.
const costStack = backend.createStack('CostControlsStack');
const overviewProjection = new Table(costStack, 'OverviewProjection', { partitionKey: { name: 'id', type: AttributeType.STRING }, billingMode: BillingMode.PAY_PER_REQUEST, timeToLiveAttribute: 'expiresAt', removalPolicy: RemovalPolicy.RETAIN });
// expiresAt: only the Admin-Overview activity lines (scope FEED, 7 days) carry it; totals never expire.
const overviewAggregate = new Table(costStack, 'OverviewAggregate', { partitionKey: { name: 'scope', type: AttributeType.STRING }, sortKey: { name: 'bucket', type: AttributeType.STRING }, billingMode: BillingMode.PAY_PER_REQUEST, timeToLiveAttribute: 'expiresAt', removalPolicy: RemovalPolicy.RETAIN });
const vendorAiTable = new Table(costStack, 'VendorAiControl', { partitionKey: { name: 'pk', type: AttributeType.STRING }, sortKey: { name: 'sk', type: AttributeType.STRING }, billingMode: BillingMode.PAY_PER_REQUEST, encryption: TableEncryption.AWS_MANAGED, timeToLiveAttribute: 'expiresAt', removalPolicy: RemovalPolicy.RETAIN, pointInTimeRecovery: true });
vendorAiTable.grantReadWriteData(vendorAiLambda);
vendorAiLambda.addEnvironment('VENDOR_AI_TABLE', vendorAiTable.tableName);
new CfnOutput(Stack.of(vendorAiLambda), 'VendorAiWorkerName', { value: vendorAiLambda.functionName });
// Separate encrypted inbox; only keys travel through the stream and dead-letter queue.
const vendorInbox = new Table(costStack,'VendorAiInbox',{partitionKey:{name:'pk',type:AttributeType.STRING},sortKey:{name:'sk',type:AttributeType.STRING},billingMode:BillingMode.PAY_PER_REQUEST,encryption:TableEncryption.AWS_MANAGED,timeToLiveAttribute:'expiresAt',removalPolicy:RemovalPolicy.RETAIN,stream:StreamViewType.KEYS_ONLY});
const vendorInboxFailures = new Queue(costStack,'VendorAiInboxFailures',{enforceSSL:true,encryption:QueueEncryption.SQS_MANAGED,retentionPeriod:Duration.days(7)});
if(process.env.VENDOR_AI_ENABLED==='true'){
  vendorInbox.grantReadWriteData(vendorAiLambda);
  vendorAiLambda.addEnvironment('VENDOR_AI_INBOX_TABLE',vendorInbox.tableName);
  vendorAiLambda.addEnvironment('VENDOR_AI_INBOX_STREAM_ARN',vendorInbox.tableStreamArn!);
  vendorAiLambda.addEventSource(new DynamoEventSource(vendorInbox,{startingPosition:StartingPosition.TRIM_HORIZON,batchSize:1,parallelizationFactor:1,retryAttempts:5,maxRecordAge:Duration.hours(12),filters:[FilterCriteria.filter({eventName:FilterRule.isEqual('INSERT')})],onFailure:new SqsDlq(vendorInboxFailures)}));
}
// Isolate the vendor-line AI allowance from shared Cleer account-linking and payment-related rate records.
const vendorModelBudget = new Table(costStack, 'VendorAiModelAllowance', { partitionKey: { name: 'id', type: AttributeType.STRING }, billingMode: BillingMode.PAY_PER_REQUEST, timeToLiveAttribute: 'expiresAt', removalPolicy: RemovalPolicy.RETAIN });
vendorModelBudget.grantReadWriteData(vendorAiLambda);
vendorAiLambda.addEnvironment('AI_BUDGET_TABLE', vendorModelBudget.tableName);
vendorAiLambda.addEnvironment('AI_DAILY_BUDGET_USD', '1');
vendorAiLambda.addToRolePolicy(new PolicyStatement({actions:['bedrock:InvokeModel'], resources:['arn:aws:bedrock:*::foundation-model/anthropic.claude-haiku-4-5-20251001-v1:0', `arn:aws:bedrock:*:${costStack.account}:inference-profile/eu.anthropic.claude-haiku-4-5-20251001-v1:0`]}));
if(process.env.VENDOR_AI_ENABLED==='true'&&process.env.VENDOR_AI_VOICE_ENABLED==='true')vendorAiLambda.addToRolePolicy(new PolicyStatement({actions:['bedrock:InvokeModel'],resources:['arn:aws:bedrock:*::foundation-model/mistral.voxtral-small-24b-2507']}));
// Payment-attempt claims contain no provider URL; cached URLs separately expire after six hours.
const hostedCheckoutLocks = new Table(costStack,'HostedCheckoutLocks',{partitionKey:{name:'id',type:AttributeType.STRING},billingMode:BillingMode.PAY_PER_REQUEST,encryption:TableEncryption.AWS_MANAGED,timeToLiveAttribute:'expiresAt',removalPolicy:RemovalPolicy.RETAIN,pointInTimeRecovery:true});
for(const fn of [backend.clientWrite,backend.publicLookup]){
  const lambda=fn.resources.lambda as LambdaFn;
  hostedCheckoutLocks.grantReadWriteData(lambda);
  lambda.addEnvironment('HOSTED_CHECKOUT_TABLE',hostedCheckoutLocks.tableName);
}
// Saved cards (shared/saved-cards.ts): Flutterwave card tokens, and a buyer's "save this card" choice until the payment
// is verified. Only the payment functions below can read it: no app user or staff member reads a token.
const savedCardVault = new Table(costStack,'SavedCardVault',{partitionKey:{name:'id',type:AttributeType.STRING},billingMode:BillingMode.PAY_PER_REQUEST,encryption:TableEncryption.AWS_MANAGED,timeToLiveAttribute:'expiresAt',removalPolicy:RemovalPolicy.RETAIN,pointInTimeRecovery:true});
for(const fn of [backend.clientWrite,backend.flutterwaveWebhook,backend.reconcileLedger]){
  const lambda=fn.resources.lambda as LambdaFn;
  savedCardVault.grantReadWriteData(lambda);
  lambda.addEnvironment('SAVED_CARD_TABLE',savedCardVault.tableName);
}
// A saved card is not offered on a phone new to the account (shared/saved-cards.ts savedCardHold).
backend.clientWrite.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['cognito-idp:AdminListDevices'], resources: [pool.userPoolArn] }));
const aiBudget = new Table(costStack, 'AiAllowance', { partitionKey: { name: 'id', type: AttributeType.STRING }, billingMode: BillingMode.PAY_PER_REQUEST, timeToLiveAttribute: 'expiresAt', removalPolicy: RemovalPolicy.RETAIN });
for (const fn of [backend.publishLiveChange, backend.adminQuery]) {
  (fn.resources.lambda as LambdaFn).addEnvironment('OVERVIEW_PROJECTION_TABLE', overviewProjection.tableName);
  (fn.resources.lambda as LambdaFn).addEnvironment('OVERVIEW_AGGREGATE_TABLE', overviewAggregate.tableName);
  overviewProjection.grantReadWriteData(fn.resources.lambda);
}
overviewAggregate.grantReadWriteData(backend.publishLiveChange.resources.lambda);
overviewAggregate.grantReadData(backend.adminQuery.resources.lambda);
// Admin "WhatsApp sales": the assistant marks each deal made or joined in chat (scope WADEAL).
(backend.whatsappAssistant.resources.lambda as LambdaFn).addEnvironment('OVERVIEW_AGGREGATE_TABLE', overviewAggregate.tableName);
overviewAggregate.grantWriteData(backend.whatsappAssistant.resources.lambda);
// Public "Cleer in numbers" page reads the same totals, read-only.
(backend.publicLookup.resources.lambda as LambdaFn).addEnvironment('OVERVIEW_AGGREGATE_TABLE', overviewAggregate.tableName);
overviewAggregate.grantReadData(backend.publicLookup.resources.lambda);
// Buyers checking courier prices before paying are rate limited through the same table.
aiBudget.grantReadWriteData(backend.deliveryAction.resources.lambda);
(backend.deliveryAction.resources.lambda as LambdaFn).addEnvironment('AI_BUDGET_TABLE', aiBudget.tableName);
// Bank name checks when a seller adds a payout account are rate limited through the same table. Without it the
// check fails outright (RATE_LIMIT_UNAVAILABLE) and nobody can add a bank account.
aiBudget.grantReadWriteData(backend.clientWrite.resources.lambda);
(backend.clientWrite.resources.lambda as LambdaFn).addEnvironment('AI_BUDGET_TABLE', aiBudget.tableName);
// Perk limits (same-person deals toward levels, monthly cashback allowance) are counted in the shared rate table.
aiBudget.grantReadWriteData(backend.logAgreementStatus.resources.lambda);
(backend.logAgreementStatus.resources.lambda as LambdaFn).addEnvironment('AI_BUDGET_TABLE', aiBudget.tableName);
// Paid CAC business lookups: a daily allowance per person and a short cache per BN/RC number, both in this table.
aiBudget.grantReadWriteData(backend.verifyBusiness.resources.lambda);
(backend.verifyBusiness.resources.lambda as LambdaFn).addEnvironment('AI_BUDGET_TABLE', aiBudget.tableName);
// Upload slots for trusted-person links are counted in the shared rate table.
aiBudget.grantReadWriteData(backend.trustedLink.resources.lambda);
(backend.trustedLink.resources.lambda as LambdaFn).addEnvironment('AI_BUDGET_TABLE', aiBudget.tableName);
for (const fn of [backend.supportAiAgent, backend.adminQuery, backend.growthAction, backend.storefrontAction, backend.publicLookup, backend.previewAgreement, backend.whatsappAssistant]) {
  aiBudget.grantReadWriteData(fn.resources.lambda);
  (fn.resources.lambda as LambdaFn).addEnvironment('AI_BUDGET_TABLE', aiBudget.tableName);
  (fn.resources.lambda as LambdaFn).addEnvironment('AI_DAILY_BUDGET_USD', '5');
  (fn.resources.lambda as LambdaFn).addEnvironment('AI_SIMPLE_MODEL_ID', 'eu.anthropic.claude-haiku-4-5-20251001-v1:0');
  (fn.resources.lambda as LambdaFn).addEnvironment('AI_COMPLEX_MODEL_ID', 'eu.anthropic.claude-sonnet-4-6');
}
new CfnOutput(costStack, 'OverviewProjectionTable', { value: overviewProjection.tableName });
new CfnOutput(costStack, 'OverviewAggregateTable', { value: overviewAggregate.tableName });
new CfnOutput(costStack, 'AiAllowanceTable', { value: aiBudget.tableName });
// Notifications read which WhatsApp number a customer connected (shared/wa-bot/store.ts).
aiBudget.grantReadData(backend.dispatchActivityNotification.resources.lambda);
(backend.dispatchActivityNotification.resources.lambda as LambdaFn).addEnvironment('AI_BUDGET_TABLE', aiBudget.tableName);
// Sellers' 8pm WhatsApp summaries (shared/wa-bot/daily-summary.ts): who asked (DAILY ON), their connected number, STOP,
// and a once-a-day claim, all in the assistant's records. Runs inside the existing restock schedule.
aiBudget.grantReadWriteData(backend.evaluateDeadlines.resources.lambda);
(backend.evaluateDeadlines.resources.lambda as LambdaFn).addEnvironment('AI_BUDGET_TABLE', aiBudget.tableName);

// --- Schedules ---
const stack = backend.createStack('CustomInfrastructureStack');
if (process.env.VENDOR_AI_ENABLED === 'true') {
  new Rule(stack, 'VendorAiSweepSchedule', { schedule: Schedule.rate(Duration.minutes(5)) }).addTarget(
    new LambdaFunction(vendorAiLambda, { event: RuleTargetInput.fromObject({ mode: 'vendor-ai-sweep' }), retryAttempts: 0 }));
}

// Speech to text for the mic (shared/speech.ts): Voxtral, in this Region only.
// Voxtral hears the app's mic and (whatsappAssistant, Svc-9) WhatsApp voice notes; Converse uses the same permission.
for (const fn of [backend.growthAction, backend.storefrontAction, backend.publicLookup, backend.whatsappAssistant]) fn.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['bedrock:InvokeModel'], resources: ['arn:aws:bedrock:*::foundation-model/mistral.voxtral-small-24b-2507'] }));
for (const fn of [backend.growthAction, backend.storefrontAction, backend.whatsappAssistant]) fn.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['bedrock:InvokeModel'], resources: ['arn:aws:bedrock:*::foundation-model/anthropic.claude-haiku-4-5-20251001-v1:0', `arn:aws:bedrock:*:${stack.account}:inference-profile/eu.anthropic.claude-haiku-4-5-20251001-v1:0`] }));
new Rule(stack, 'ProcessPayoutsSweeperSchedule', { schedule: Schedule.rate(Duration.minutes(5)) }).addTarget(new LambdaFunction(backend.processPayouts.resources.lambda));
new Rule(stack, 'EvaluateDeadlinesSchedule', { schedule: Schedule.expression('cron(0 8 * * ? *)') }).addTarget(new LambdaFunction(backend.evaluateDeadlines.resources.lambda));
// v6: every 5 minutes — 2h perishable windows and the 15m reminder need fine-grained checks. evaluate-deadlines checks event.mode to skip the daily nudges.
new Rule(stack, 'SuspensionExpiryHourly', { schedule: Schedule.rate(Duration.hours(1)) }).addTarget(new LambdaFunction(backend.adminAction.resources.lambda, { event: RuleTargetInput.fromObject({ mode: 'expireSuspensions' }) }));
new Rule(stack, 'AutoReleaseHourly', { schedule: Schedule.rate(Duration.minutes(5)) }).addTarget(new LambdaFunction(backend.evaluateDeadlines.resources.lambda, { event: RuleTargetInput.fromObject({ mode: 'autoRelease' }) }));

// A paid order whose buyer already paid a courier price: that courier is booked for the seller (delivery-action autoBookPaid).
new Rule(stack, 'AutoBookCourierSchedule', { schedule: Schedule.rate(Duration.minutes(5)) }).addTarget(
  new LambdaFunction(backend.deliveryAction.resources.lambda, { event: RuleTargetInput.fromObject({ mode: 'autoBookPaid' }) }));

// Couriers Cleer polls for status (Fez sends no webhooks; Shipbubble's and Dellyman's are backed up by polling).
if (process.env.COURIER_PROVIDERS?.split(',').some(name => ['shipbubble', 'fez', 'dellyman'].includes(name.trim()))) {
  new Rule(stack, 'CourierTrackingSchedule', { schedule: Schedule.rate(Duration.minutes(15)) }).addTarget(
    new LambdaFunction(backend.evaluateDeadlines.resources.lambda, { event: RuleTargetInput.fromObject({ mode: 'courierTracking' }) }));
}

new Rule(stack, 'RetainerRemindersSchedule', { schedule: Schedule.expression('cron(0 8 * * ? *)') }).addTarget(
  new LambdaFunction(backend.evaluateDeadlines.resources.lambda, { event: RuleTargetInput.fromObject({ mode: 'retainerReminders' }) }));

new Rule(stack, 'RestockAlertsSchedule', { schedule: Schedule.rate(Duration.minutes(30)) }).addTarget(new LambdaFunction(backend.evaluateDeadlines.resources.lambda, { event: RuleTargetInput.fromObject({ mode: 'restock' }) }));

if(process.env.FAST_COLLECTION_RECONCILE_ENABLED==='true')new Rule(stack, 'ReconcilePendingCollections',{schedule:Schedule.rate(Duration.minutes(5))}).addTarget(new LambdaFunction(backend.reconcileLedger.resources.lambda,{event:RuleTargetInput.fromObject({mode:'pendingCollections'}),retryAttempts:0}));
new Rule(stack, 'ReconcileLedgerDaily', { schedule: Schedule.expression('cron(0 5 * * ? *)') }).addTarget(new LambdaFunction(backend.reconcileLedger.resources.lambda));
// A daily run that runs short of time hands the rest on to a fresh run of itself (reconcile-ledger/handler.ts). Granted on
// the function's own resource policy: the generated function name can't be matched reliably by pattern, and a grant on
// its own role would make the function depend on itself.
{ const reconcileFn = backend.reconcileLedger.resources.lambda; reconcileFn.addPermission('SelfContinue', { principal: reconcileFn.role!, action: 'lambda:InvokeFunction' }); }

// v6 F7 · monthly statement email — 07:00 Lagos (06:00 UTC) on the 1st of every month.
const ms = backend.monthlyStatements.resources.lambda;
new Rule(stack, 'MonthlyStatementsSchedule', { schedule: Schedule.expression('cron(0 6 1 * ? *)') })
  .addTarget(new LambdaFunction(ms, { event: RuleTargetInput.fromObject({ mode: 'run' }), retryAttempts: 2 }));
ms.addToRolePolicy(new PolicyStatement({ actions: ['ses:SendEmail', 'ses:SendRawEmail'], resources: ['*'] }));
// Self-continuation across pages (monthly-statements/handler.ts). Granted on the function's own resource policy, like
// reconcile-ledger above: the generated name has no "monthly-statements" in it, so a name pattern never matched.
ms.addPermission('SelfContinue', { principal: ms.role!, action: 'lambda:InvokeFunction' });
// "Email me this statement" from the app
(backend.growthAction.resources.lambda as any).addEnvironment('MONTHLY_STATEMENTS_FN', ms.functionName);
ms.grantInvoke(backend.growthAction.resources.lambda);

// --- AVA on Bedrock ---
backend.supportAiAgent.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['bedrock:InvokeModel', 'bedrock:InvokeModelWithResponseStream'], resources: ['arn:aws:bedrock:*::foundation-model/anthropic.*', `arn:aws:bedrock:*:${stack.account}:inference-profile/*`] }));
backend.adminQuery.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['bedrock:InvokeModel'], resources: ['arn:aws:bedrock:*::foundation-model/anthropic.*', `arn:aws:bedrock:*:${stack.account}:inference-profile/*`] }));

// --- Vendor assistant operational alerts (subscribe an approved operations destination in staging) ---
if (process.env.VENDOR_AI_ENABLED === 'true') {
  const vendorAlerts = new Topic(stack, 'VendorAiAlerts');
  new Alarm(stack,'VendorAiInboxDeadLetterAlarm',{metric:vendorInboxFailures.metricApproximateNumberOfMessagesVisible(),threshold:1,evaluationPeriods:1,treatMissingData:TreatMissingData.NOT_BREACHING}).addAlarmAction(new SnsAction(vendorAlerts));
  new Alarm(stack,'VendorAiInboxDelayAlarm',{metric:vendorAiLambda.metric('IteratorAge',{period:Duration.minutes(5),statistic:'Maximum'}),threshold:60000,evaluationPeriods:2,treatMissingData:TreatMissingData.NOT_BREACHING}).addAlarmAction(new SnsAction(vendorAlerts));
  new CfnOutput(stack, 'VendorAiAlertsTopicArn', {value:vendorAlerts.topicArn});
  new Alarm(stack, 'VendorAiLambdaErrors', {metric:vendorAiLambda.metricErrors({period:Duration.minutes(5),statistic:'Sum'}),threshold:1,evaluationPeriods:1,treatMissingData:TreatMissingData.NOT_BREACHING}).addAlarmAction(new SnsAction(vendorAlerts));
  const errors = new MetricFilter(stack, 'VendorAiOperationalFailureFilter', {logGroup:vendorAiLambda.logGroup,metricNamespace:'Cleer/VendorAI',metricName:'OperationalFailure',filterPattern:FilterPattern.anyTerm('VENDOR_AI_SEND_UNCONFIRMED','VENDOR_AI_REPLY_UNCONFIRMED','VENDOR_AI_JOB_REVIEW_REQUIRED','VENDOR_AI_WEBHOOK_RETRY'),metricValue:'1'});
  new Alarm(stack,'VendorAiOperationalFailureAlarm',{metric:errors.metric({period:Duration.minutes(5),statistic:'Sum'}),threshold:1,evaluationPeriods:1,treatMissingData:TreatMissingData.NOT_BREACHING}).addAlarmAction(new SnsAction(vendorAlerts));
}

// --- Money alerts ---
const alertsTopic = new Topic(stack, 'MoneyAlerts');
new Alarm(stack, 'MoneyStreamFailureAlarm', { metric: moneyStreamFailures.metricApproximateNumberOfMessagesVisible(), threshold: 1, evaluationPeriods: 1, treatMissingData: TreatMissingData.NOT_BREACHING }).addAlarmAction(new SnsAction(alertsTopic));
new CfnOutput(stack, 'MoneyStreamFailuresQueueUrl', { value: moneyStreamFailures.queueUrl });
new CfnOutput(stack, 'MoneyAlertsTopicArn', { value: alertsTopic.topicArn });
const PLAIN_TEXT_ALERTS = new Set(['DELIVERY_FOLLOWUP_BACKLOG', 'RECONCILE_PENDING_BACKLOG', 'HOSTED_CHECKOUT_UNCONFIRMED']);
for (const [message, fn] of [
  ['PAYOUT_BLOCKED', backend.processPayouts], ['PAYOUT_AMBIGUOUS', backend.processPayouts],
  ['REFUND_BLOCKED', backend.processRefund], ['REFUND_AMBIGUOUS', backend.processRefund], ['REFUND_AMBIGUOUS_SPLIT', backend.processPayouts],
  ['DELIVERY_FOLLOWUP_BACKLOG', backend.evaluateDeadlines], ['RECONCILE_PENDING_BACKLOG', backend.reconcileLedger], ['HOSTED_CHECKOUT_UNCONFIRMED', backend.clientWrite], ['HOSTED_CHECKOUT_UNCONFIRMED_PUBLIC', backend.publicLookup], ['RECONCILE_MISMATCH', backend.reconcileLedger], ['RECONCILE_STUCK', backend.reconcileLedger], ['RECONCILE_CHECK_FAILED', backend.reconcileLedger], ['RECONCILE_INCOMPLETE', backend.reconcileLedger],
  ['SUPPORT_AI_FAILED', backend.supportAiAgent], ['REFERRAL_CREDIT_FAILED', backend.logAgreementStatus], ['DISPUTE_DECISION_OVERDUE', backend.evaluateDeadlines], ['DEADLINE_STEP_FAILED', backend.evaluateDeadlines],
  ['IDENTITY_LIVENESS_RISK_WRITE_FAILED', backend.verifyIdentity], ['IDENTITY_POSSIBLE_DUPLICATE', backend.verifyIdentity], ['IDENTITY_PERSON_CLAIM_RACE', backend.verifyIdentity], ['DOJAH_CONFIGURATION_ERROR', backend.verifyIdentity], ['DOJAH_WALLET_LOW', backend.verifyIdentity],
  ['KYB_DOJAH_CONFIGURATION_ERROR', backend.verifyBusiness], ['KYB_DOJAH_WALLET_LOW', backend.verifyBusiness],
  ['FUNDING_REJECTED', backend.flutterwaveWebhook], ['PROXY_FORBIDDEN', backend.flutterwaveProxy],
  // The buyer's bank opened a chargeback: one we tied to a deal (a staff case is open), and one we could not.
  ['CHARGEBACK_OPENED', backend.flutterwaveWebhook], ['CHARGEBACK_UNMATCHED', backend.flutterwaveWebhook],
  // A deal write that failed for a reason other than losing a race (schema mismatch after a deploy, throttling).
  ['WRITE_ERROR', backend.evaluateDeadlines], ['WRITE_ERROR_GROWTH', backend.growthAction], ['WRITE_ERROR_DELIVERY', backend.deliveryAction],
  ['WRITE_ERROR_CLIENT', backend.clientWrite], ['WRITE_ERROR_DISPUTE', backend.disputeAction],
  // A staff action or data reveal whose audit row could not be written (shared/admin-audit.ts): the trail has a gap.
  ['ADMIN_AUDIT_WRITE_FAILED', backend.adminAction], ['ADMIN_AUDIT_WRITE_FAILED_QUERY', backend.adminQuery],
  // A customer's or the system's audit row that could not be written (shared/admin-audit.ts writeAudit): WhatsApp link and
  // unlink, service codes, accept anyway over the limit, and over-limit payout holds. One per function that writes them.
  ['AUDIT_WRITE_FAILED', backend.growthAction], ['AUDIT_WRITE_FAILED_WHATSAPP', backend.whatsappAssistant],
  ['AUDIT_WRITE_FAILED_JOIN', backend.joinAgreement], ['AUDIT_WRITE_FAILED_PAYOUTS', backend.processPayouts],
] as const) {
  const logged = message.replace('_SPLIT', '').replace(/^KYB_/, '').replace(/^WRITE_ERROR_.*/, 'WRITE_ERROR').replace(/_PUBLIC$/, '').replace(/^ADMIN_AUDIT_WRITE_FAILED_.*/, 'ADMIN_AUDIT_WRITE_FAILED')
    .replace(/^AUDIT_WRITE_FAILED_.*/, 'AUDIT_WRITE_FAILED');
  const filter = new MetricFilter(stack, `${message}Filter`, {
    logGroup: (fn.resources.lambda as LambdaFn).logGroup, metricNamespace: 'Cleer/Money', metricName: message,
    // These three are written with console.warn as plain text, not through the JSON logger, so match the word itself.
    filterPattern: PLAIN_TEXT_ALERTS.has(logged) ? FilterPattern.anyTerm(logged) : FilterPattern.stringValue('$.message', '=', logged), metricValue: '1',
  });
  new Alarm(stack, `${message}Alarm`, {
    metric: filter.metric({ statistic: 'Sum', period: Duration.minutes(5) }), threshold: 1, evaluationPeriods: 1,
    comparisonOperator: ComparisonOperator.GREATER_THAN_OR_EQUAL_TO_THRESHOLD, treatMissingData: TreatMissingData.NOT_BREACHING,
  }).addAlarmAction(new SnsAction(alertsTopic));
}

// Password reset requests need no sign-in, and there is no CAPTCHA. Each number gets 3 reset codes per 15 minutes and 12
// a day (shared/otp-send-limits.ts); every request past that is logged as PASSWORD_RESET_REFUSED. A customer who
// can't get a code retries a handful of times at most, so more than 50 refusals in 15 minutes across all numbers is
// someone scripting resets against one victim (about one request every 18 seconds, sustained) or many numbers, or the
// daily ceiling on all codes having been reached. The refusals themselves send nothing and cost nothing.
const resetRefused = new MetricFilter(stack, 'PasswordResetRefusedFilter', {
  logGroup: otpSender.logGroup, metricNamespace: 'Cleer/Security', metricName: 'PASSWORD_RESET_REFUSED',
  filterPattern: FilterPattern.stringValue('$.message', '=', 'PASSWORD_RESET_REFUSED'), metricValue: '1',
});
new Alarm(stack, 'PasswordResetRefusedSpikeAlarm', {
  alarmDescription: 'More than 50 password reset requests refused by the per-number limits in 15 minutes: a reset flood.',
  metric: resetRefused.metric({ statistic: 'Sum', period: Duration.minutes(15) }), threshold: 50, evaluationPeriods: 1,
  comparisonOperator: ComparisonOperator.GREATER_THAN_THRESHOLD, treatMissingData: TreatMissingData.NOT_BREACHING,
}).addAlarmAction(new SnsAction(alertsTopic));

// Termii's live line check (shared/phone-line-check.ts), when switched on, lets a code through whenever it can't answer,
// so a broken check would quietly stop catching virtual numbers. More than 5 failed checks in 15 minutes means Termii's
// service is down, switched off on the account, or answering in a way the code doesn't read.
const lineLookupFailed = new MetricFilter(stack, 'LineLookupFailedFilter', {
  logGroup: otpSender.logGroup, metricNamespace: 'Cleer/Security', metricName: 'LINE_LOOKUP_FAILED',
  filterPattern: FilterPattern.stringValue('$.message', '=', 'LINE_LOOKUP_FAILED'), metricValue: '1',
});
new Alarm(stack, 'LineLookupFailedAlarm', {
  alarmDescription: 'Termii line checks failing: codes are going out without the live check of what the number is.',
  metric: lineLookupFailed.metric({ statistic: 'Sum', period: Duration.minutes(15) }), threshold: 5, evaluationPeriods: 1,
  comparisonOperator: ComparisonOperator.GREATER_THAN_THRESHOLD, treatMissingData: TreatMissingData.NOT_BREACHING,
}).addAlarmAction(new SnsAction(alertsTopic));

// --- Recovery and evidence ---
for (const table of Object.values(cfnResources.amplifyDynamoDbTables)) table.pointInTimeRecoveryEnabled = true;
backend.storage.resources.cfnResources.cfnBucket.versioningConfiguration = { status: 'Enabled' }; // a re-upload can't erase evidence

// --- Public edge: rate limit per IP in front of the API ---
/** Public actions limited per real address at the firewall (see costly-public-actions below). */
const COSTLY_PUBLIC_ACTIONS = ['guestCodeStart', 'guestCodeCheck', 'guestIdCheck', 'linkOtpStart', 'emailSignupStart', 'emailSignupResend',
  'avaSay', 'avaTurn', 'voiceSearch', 'voicePreview', 'scamCheck', 'payCode', 'payCodeReport', 'shopReport', 'referrer', 'verifyLink'];
// Generous because Nigerian mobile networks put many phones behind one address; the code's own limits per number,
// per link and in total (guest-session.ts, link-otp.ts) do the fine-grained work.
const COSTLY_PUBLIC_PER_5_MIN = 100;
const apiAcl = new CfnWebACL(stack, 'ApiRateLimit', {
  scope: 'REGIONAL',
  defaultAction: { allow: {} },
  visibilityConfig: { cloudWatchMetricsEnabled: true, metricName: 'cleer-api', sampledRequestsEnabled: true },
  rules: [{
    name: 'per-ip-rate', priority: 0, action: { block: {} },
    statement: { rateBasedStatement: { limit: 2000, aggregateKeyType: 'IP' } },
    visibilityConfig: { cloudWatchMetricsEnabled: true, metricName: 'cleer-api-rate', sampledRequestsEnabled: true },
  }, {
    // Public actions that text someone, call a paid service or can be used to guess or report: counted per real
    // address here, because the address the functions see can't be relied on (penetration test F1, 22 Dec 2026).
    // JS_DECODE twice undoes \" and \u escapes, even escaped a second time inside a query string.
    name: 'costly-public-actions', priority: 1, action: { block: {} },
    statement: { rateBasedStatement: { limit: COSTLY_PUBLIC_PER_5_MIN, evaluationWindowSec: 300, aggregateKeyType: 'IP', scopeDownStatement: { orStatement: { statements: COSTLY_PUBLIC_ACTIONS.map(name => ({
      byteMatchStatement: { searchString: `"${name}"`, fieldToMatch: { body: { oversizeHandling: 'MATCH' } }, positionalConstraint: 'CONTAINS', textTransformations: [{ priority: 0, type: 'JS_DECODE' }, { priority: 1, type: 'JS_DECODE' }] },
    })) } } } },
    visibilityConfig: { cloudWatchMetricsEnabled: true, metricName: 'cleer-api-costly', sampledRequestsEnabled: true },
  }],
});
new CfnWebACLAssociation(stack, 'ApiRateLimitAssociation', { resourceArn: backend.data.resources.graphqlApi.arn, webAclArn: apiAcl.attrArn });

// CloudFormation rejects templates over 1 MB, and the data stack reached it. Writing every template without
// indentation saves about 30% and changes nothing about what is deployed. (CDK reads this when it writes templates;
// Amplify creates the stacks, so the usual constructor option isn't available here.)
for (const construct of stack.node.root.node.findAll()) {
  if (Stack.isStack(construct)) (construct as unknown as { _suppressTemplateIndentation: boolean })._suppressTemplateIndentation = true;
}
