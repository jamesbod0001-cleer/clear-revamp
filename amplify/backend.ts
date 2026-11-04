import { paymentWebhookGateway } from './functions/payment-webhook-gateway/resource';
import { AwsCustomResource, AwsCustomResourcePolicy, PhysicalResourceId } from 'aws-cdk-lib/custom-resources';
import { Table } from 'aws-cdk-lib/aws-dynamodb';
import { publishLiveChange } from './functions/publish-live-change/resource';
import { cognitoCustomSms } from './functions/cognito-custom-sms/resource';
import { defineBackend } from '@aws-amplify/backend';
import { auth } from './auth/resource';
import { data } from './data/resource';
import { storage } from './storage/resource';
import { flutterwaveWebhook } from './functions/flutterwave-webhook/resource';
import { DynamoEventSource } from 'aws-cdk-lib/aws-lambda-event-sources';
import { StartingPosition, FilterCriteria, FilterRule, FunctionUrlAuthType, HttpMethod, type Function as LambdaFn } from 'aws-cdk-lib/aws-lambda';
import { StreamViewType } from 'aws-cdk-lib/aws-dynamodb';
import { PolicyStatement } from 'aws-cdk-lib/aws-iam';
import { Rule, Schedule, RuleTargetInput } from 'aws-cdk-lib/aws-events';
import { LambdaFunction } from 'aws-cdk-lib/aws-events-targets';
import { Duration } from 'aws-cdk-lib/core';
import { previewAgreement } from './functions/preview-agreement/resource';
import { logAgreementStatus } from './functions/log-agreement-status/resource';
import { logMilestoneStatus } from './functions/log-milestone-status/resource';
import { logDisputeStatus } from './functions/log-dispute-status/resource';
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
import { pinpointAppId, pushEnabled } from './config';
import { CfnWebACL, CfnWebACLAssociation } from 'aws-cdk-lib/aws-wafv2';

const backend = defineBackend({
  auth, data, storage, publishLiveChange, paymentWebhookGateway,
  logAgreementStatus, logMilestoneStatus, logDisputeStatus, flutterwaveWebhook, previewAgreement,
  generateAgreementActivity, dispatchActivityNotification, syncMilestoneToAgreement, processPayouts, processRefund,
  evaluateDeadlines, supportAiAgent,
  verifyIdentity, verifyBusiness, getAccountLimit, trackAccountVolume, deliveryAction, courierWebhook, riderGateway,
  disputeAction, scanChatMessage, storefrontAction, adminAction, adminQuery, accountAction, growthAction, publicLookup,
  monthlyStatements, flutterwaveProxy, trustedLink, bankCheckWebhook, reconcileLedger, clientWrite, walletAction, cognitoCustomSms,
});

// --- Auth overrides (unchanged) ---
const { cfnUserPool } = backend.auth.resources.cfnResources;
cfnUserPool.policies = { passwordPolicy: { minimumLength: 8, requireLowercase: true, requireNumbers: true, requireSymbols: false, requireUppercase: true } };
cfnUserPool.usernameAttributes = [];
cfnUserPool.deviceConfiguration = { challengeRequiredOnNewDevice: false, deviceOnlyRememberedOnUserPrompt: true };
backend.auth.resources.cfnResources.cfnUserPoolClient.explicitAuthFlows = ['ALLOW_USER_SRP_AUTH', 'ALLOW_USER_PASSWORD_AUTH', 'ALLOW_REFRESH_TOKEN_AUTH'];
// Custom code sender: its key comes from the pool, and OTP_DELIVERY=aws sends through SNS and SES.
const otpSender = backend.cognitoCustomSms.resources.lambda as LambdaFn;
const senderKmsKey = otpSender.stack.node.findAll().find(c => c.node.id.endsWith('CustomSenderKey')) as { keyArn: string } | undefined;
if (senderKmsKey) otpSender.addEnvironment('KMS_KEY_ARN', senderKmsKey.keyArn);
if (process.env.OTP_DELIVERY === 'aws') {
  otpSender.addToRolePolicy(new PolicyStatement({ actions: ['ses:SendEmail'], resources: ['*'] }));
  otpSender.addToRolePolicy(new PolicyStatement({ actions: ['sns:Publish'], notResources: ['arn:aws:sns:*:*:*'] }));
}
cfnUserPool.aliasAttributes = ['phone_number', 'email'];

// --- Public function URLs (webhooks) ---
const publicUrl = (fn: any, methods = [HttpMethod.POST]) => fn.resources.lambda.addFunctionUrl({ authType: FunctionUrlAuthType.NONE, cors: { allowedOrigins: ['*'], allowedMethods: methods, allowedHeaders: ['*'] } });
const flutterwaveUrl = publicUrl(backend.flutterwaveWebhook);
const paymentGatewayUrl = publicUrl(backend.paymentWebhookGateway);
(backend.paymentWebhookGateway.resources.lambda as LambdaFn).addEnvironment('TESTING_WEBHOOK_URL', flutterwaveUrl.url);
const courierUrl = publicUrl(backend.courierWebhook);
const riderUrl = publicUrl(backend.riderGateway, [HttpMethod.GET, HttpMethod.POST]);
(backend.deliveryAction.resources.lambda as any).addEnvironment('RIDER_GATEWAY_URL', riderUrl.url);
const bankCheckUrl = publicUrl(backend.bankCheckWebhook);
backend.addOutput({ custom: { paymentWebhookGatewayUrl: paymentGatewayUrl.url, courierWebhookUrl: courierUrl.url, riderGatewayUrl: riderUrl.url, bankCheckWebhookUrl: bankCheckUrl.url } });

// --- Streams ---
const { cfnResources } = backend.data.resources;
for (const t of ['Agreement', 'Milestone', 'Dispute', 'AgreementMessage']) {
  cfnResources.amplifyDynamoDbTables[t].streamSpecification = { streamViewType: StreamViewType.NEW_AND_OLD_IMAGES };
}
const tables = backend.data.resources.tables;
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
const anyModification = FilterCriteria.filter({ eventName: FilterRule.or('INSERT', 'MODIFY') });
const onStream = (fn: any, table: any, filters = [anyModification]) =>
  fn.resources.lambda.addEventSource(new DynamoEventSource(table === tables['Activity'] ? activityStreamTable : table, { startingPosition: StartingPosition.LATEST, filters, bisectBatchOnError: true, retryAttempts: 5 }));

// Publish scoped invalidations from committed table changes, including conditional/IAM writes.
const liveKinds = ['StatusHistory', 'Agreement', 'Milestone', 'Shipment', 'DeliveryEvent', 'Dispute', 'DisputeEvidence', 'DisputeMessage', 'AgreementMessage', 'Transaction', 'Payout', 'Refund', 'Activity', 'IdentityVerification', 'BusinessVerification', 'User', 'FeeRecovery', 'ExceptionCase', 'StaffMember', 'ApprovalRequest', 'StaffAccessGrant', 'StaffSecurityPolicy', 'SupportThread', 'SupportMessage', 'Referral', 'ReferralWithdrawal', 'CashbackCredit'];
const syncTables: Record<string, string> = {};
for (const kind of liveKinds) {
  cfnResources.amplifyDynamoDbTables[kind].streamSpecification = { streamViewType: kind === 'Activity' ? StreamViewType.NEW_IMAGE : StreamViewType.NEW_AND_OLD_IMAGES };
  syncTables[tables[kind].tableName] = kind;
  onStream(backend.publishLiveChange, tables[kind], [FilterCriteria.filter({ eventName: kind === 'Activity' ? FilterRule.or('INSERT', 'MODIFY') : FilterRule.or('INSERT', 'MODIFY', 'REMOVE') })]);
}
(backend.publishLiveChange.resources.lambda as LambdaFn).addEnvironment('SYNC_TABLE_KINDS', JSON.stringify(syncTables));
cfnResources.amplifyDynamoDbTables['LiveChange'].timeToLiveAttribute = { attributeName: 'expiresAt', enabled: true };

onStream(backend.logAgreementStatus, tables['Agreement']);
onStream(backend.generateAgreementActivity, tables['Agreement']);
onStream(backend.processRefund, tables['Agreement']);
onStream(backend.trackAccountVolume, tables['Agreement']);
onStream(backend.logMilestoneStatus, tables['Milestone']);
onStream(backend.syncMilestoneToAgreement, tables['Milestone']);
onStream(backend.logDisputeStatus, tables['Dispute']);
onStream(backend.scanChatMessage, tables['AgreementMessage'], [FilterCriteria.filter({ eventName: ['INSERT'] })]);

// track-account-volume writes User + VolumeLedger atomically (DynamoDB transaction)
for (const fn of [backend.trackAccountVolume, backend.clientWrite, backend.flutterwaveProxy]) {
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

// --- Activity notifications ---
const pinpointId = pinpointAppId();
const { region, account } = Stack.of(backend.data.resources.graphqlApi);
cfnResources.amplifyDynamoDbTables['Activity'].streamSpecification = { streamViewType: StreamViewType.NEW_IMAGE };
tables['User'].grantReadData(backend.dispatchActivityNotification.resources.lambda);
(backend.dispatchActivityNotification.resources.lambda as any).addEnvironment('USER_TABLE_NAME', tables['User'].tableName);
tables['NotificationDelivery'].grantReadWriteData(backend.dispatchActivityNotification.resources.lambda);
(backend.dispatchActivityNotification.resources.lambda as any).addEnvironment('DELIVERY_TABLE_NAME', tables['NotificationDelivery'].tableName);
if (process.env.NOTIFICATION_FROM_EMAIL) backend.dispatchActivityNotification.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['ses:SendEmail'], resources: ['*'] }));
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
s3Read(backend.verifyIdentity, ['kyc/']);
s3Read(backend.verifyBusiness, ['kyb/']);
s3Read(backend.deliveryAction, ['deliveries/'], true);
s3Read(backend.disputeAction, ['disputes/', 'deliveries/']);
s3Read(backend.adminAction, ['disputes/', 'deliveries/', 'kyc/', 'kyb/', 'exports/'], true);
s3Read(backend.adminQuery, ['disputes/', 'deliveries/', 'kyc/', 'kyb/', 'agreements/']);
s3Read(backend.trustedLink, ['trusted/'], true);
s3Read(backend.clientWrite, ['agreements/', 'deliveries/', 'disputes/']);

// --- Cognito admin APIs for admin-action ---
const pool = backend.auth.resources.userPool;
(backend.clientWrite.resources.lambda as any).addEnvironment('USER_POOL_ID', pool.userPoolId);
(backend.clientWrite.resources.lambda as any).addEnvironment('USER_POOL_CLIENT_ID', backend.auth.resources.userPoolClient.userPoolClientId);
backend.clientWrite.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['cognito-idp:ListUsers'], resources: [pool.userPoolArn] }));
(backend.adminAction.resources.lambda as any).addEnvironment('USER_POOL_ID', pool.userPoolId);
(backend.adminAction.resources.lambda as any).addEnvironment('USER_POOL_CLIENT_ID', backend.auth.resources.userPoolClient.userPoolClientId);
backend.adminAction.resources.lambda.addToRolePolicy(new PolicyStatement({
  actions: ['cognito-idp:ListUsers', 'cognito-idp:AdminCreateUser', 'cognito-idp:AdminAddUserToGroup', 'cognito-idp:AdminRemoveUserFromGroup', 'cognito-idp:AdminUserGlobalSignOut', 'cognito-idp:AdminDisableUser', 'cognito-idp:AdminEnableUser', 'cognito-idp:AdminGetUser'],
  resources: [pool.userPoolArn],
}));

(backend.accountAction.resources.lambda as any).addEnvironment('USER_POOL_ID', pool.userPoolId);
backend.accountAction.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['cognito-idp:ListUsers', 'cognito-idp:AdminUserGlobalSignOut', 'cognito-idp:AdminDisableUser'], resources: [pool.userPoolArn] }));

// --- Schedules ---
const stack = backend.createStack('CustomInfrastructureStack');
new Rule(stack, 'ProcessPayoutsSweeperSchedule', { schedule: Schedule.rate(Duration.minutes(5)) }).addTarget(new LambdaFunction(backend.processPayouts.resources.lambda));
new Rule(stack, 'EvaluateDeadlinesSchedule', { schedule: Schedule.expression('cron(0 8 * * ? *)') }).addTarget(new LambdaFunction(backend.evaluateDeadlines.resources.lambda));
// v6: every 5 minutes — 2h perishable windows and the 15m reminder need fine-grained checks. evaluate-deadlines checks event.mode to skip the daily nudges.
new Rule(stack, 'AutoReleaseHourly', { schedule: Schedule.rate(Duration.minutes(5)) }).addTarget(new LambdaFunction(backend.evaluateDeadlines.resources.lambda, { event: RuleTargetInput.fromObject({ mode: 'autoRelease' }) }));

new Rule(stack, 'ReconcileLedgerDaily', { schedule: Schedule.expression('cron(0 5 * * ? *)') }).addTarget(new LambdaFunction(backend.reconcileLedger.resources.lambda));

// v6 F7 · monthly statement email — 07:00 Lagos (06:00 UTC) on the 1st of every month.
const ms = backend.monthlyStatements.resources.lambda;
new Rule(stack, 'MonthlyStatementsSchedule', { schedule: Schedule.expression('cron(0 6 1 * ? *)') })
  .addTarget(new LambdaFunction(ms, { event: RuleTargetInput.fromObject({ mode: 'run' }), retryAttempts: 2 }));
ms.addToRolePolicy(new PolicyStatement({ actions: ['ses:SendEmail', 'ses:SendRawEmail'], resources: ['*'] }));
ms.addToRolePolicy(new PolicyStatement({ actions: ['lambda:InvokeFunction'], resources: [`arn:aws:lambda:${stack.region}:${stack.account}:function:*monthly-statements*`] })); // self-continuation across pages
// "Email me this statement" from the app
(backend.growthAction.resources.lambda as any).addEnvironment('MONTHLY_STATEMENTS_FN', ms.functionName);
ms.grantInvoke(backend.growthAction.resources.lambda);

// --- AVA on Bedrock ---
backend.supportAiAgent.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['bedrock:InvokeModel', 'bedrock:InvokeModelWithResponseStream'], resources: ['arn:aws:bedrock:*::foundation-model/anthropic.*', `arn:aws:bedrock:*:${stack.account}:inference-profile/*`] }));
backend.adminQuery.resources.lambda.addToRolePolicy(new PolicyStatement({ actions: ['bedrock:InvokeModel'], resources: ['arn:aws:bedrock:*::foundation-model/anthropic.*', `arn:aws:bedrock:*:${stack.account}:inference-profile/*`] }));

// --- Money alerts ---
const alertsTopic = new Topic(stack, 'MoneyAlerts');
new CfnOutput(stack, 'MoneyAlertsTopicArn', { value: alertsTopic.topicArn });
for (const [message, fn] of [
  ['PAYOUT_BLOCKED', backend.processPayouts], ['PAYOUT_AMBIGUOUS', backend.processPayouts],
  ['REFUND_BLOCKED', backend.processRefund], ['REFUND_AMBIGUOUS', backend.processRefund], ['REFUND_AMBIGUOUS_SPLIT', backend.processPayouts],
  ['RECONCILE_MISMATCH', backend.reconcileLedger], ['RECONCILE_STUCK', backend.reconcileLedger], ['RECONCILE_CHECK_FAILED', backend.reconcileLedger],
  ['SUPPORT_AI_FAILED', backend.supportAiAgent], ['REFERRAL_CREDIT_FAILED', backend.logAgreementStatus], ['DISPUTE_DECISION_OVERDUE', backend.evaluateDeadlines],
  ['FUNDING_REJECTED', backend.flutterwaveWebhook], ['PROXY_FORBIDDEN', backend.flutterwaveProxy],
] as const) {
  const filter = new MetricFilter(stack, `${message}Filter`, {
    logGroup: (fn.resources.lambda as LambdaFn).logGroup, metricNamespace: 'Cleer/Money', metricName: message,
    filterPattern: FilterPattern.stringValue('$.message', '=', message.replace('_SPLIT', '')), metricValue: '1',
  });
  new Alarm(stack, `${message}Alarm`, {
    metric: filter.metric({ statistic: 'Sum', period: Duration.minutes(5) }), threshold: 1, evaluationPeriods: 1,
    comparisonOperator: ComparisonOperator.GREATER_THAN_OR_EQUAL_TO_THRESHOLD, treatMissingData: TreatMissingData.NOT_BREACHING,
  }).addAlarmAction(new SnsAction(alertsTopic));
}

// --- Recovery and evidence ---
for (const table of Object.values(cfnResources.amplifyDynamoDbTables)) table.pointInTimeRecoveryEnabled = true;
backend.storage.resources.cfnResources.cfnBucket.versioningConfiguration = { status: 'Enabled' }; // a re-upload can't erase evidence

// --- Public edge: rate limit per IP in front of the API ---
const apiAcl = new CfnWebACL(stack, 'ApiRateLimit', {
  scope: 'REGIONAL',
  defaultAction: { allow: {} },
  visibilityConfig: { cloudWatchMetricsEnabled: true, metricName: 'cleer-api', sampledRequestsEnabled: true },
  rules: [{
    name: 'per-ip-rate', priority: 0, action: { block: {} },
    statement: { rateBasedStatement: { limit: 2000, aggregateKeyType: 'IP' } },
    visibilityConfig: { cloudWatchMetricsEnabled: true, metricName: 'cleer-api-rate', sampledRequestsEnabled: true },
  }],
});
new CfnWebACLAssociation(stack, 'ApiRateLimitAssociation', { resourceArn: backend.data.resources.graphqlApi.arn, webAclArn: apiAcl.attrArn });
