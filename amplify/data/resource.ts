import { BusinessExpense } from './models/business-expense';
import { RiskAssessment, RiskLabel, RiskLabelReview } from './models/risk-learning';
import { AvaRequest } from './models/ava';
import { LiveChange } from './models/live-change';
import { publishLiveChange } from '../functions/publish-live-change/resource';
import { type ClientSchema, a, defineData } from '@aws-amplify/backend';
import { flutterwaveWebhook } from '../functions/flutterwave-webhook/resource';
import { User } from "./models/user";
import { Agreement, ServiceKind } from "./models/agreement";
import { PayoutDestination, MainPayout } from "./models/payout-destination";
import { SavedCard } from "./models/saved-card";
import { Transaction } from "./models/transaction";
import { Milestone } from "./models/milestone";
import { StatusHistory } from "./models/status-history";
import { TrustEvent } from "./models/trust-event";
import { Photo } from "./custom-types/photo";
import { previewAgreement } from "../functions/preview-agreement/resource";
import { UserPreview } from "./custom-types/user-preview";
import { AgreementPreview } from "./custom-types/agreement-preview";
import { MilestonePreview } from "./custom-types/milestone-preview";
import { joinAgreement } from "../functions/join-agreement/resource";
import { logAgreementStatus } from "../functions/log-agreement-status/resource";
import { logMilestoneStatus } from "../functions/log-milestone-status/resource";
import { flutterwaveProxy } from "../functions/flutterwave-proxy/resource";
import { Activity, NotificationDelivery } from "./models/activity";
import { generateAgreementActivity } from "../functions/generate-agreement-activity/resource";
import { DeliveryDetails } from "./custom-types/delivery-details";
import { PhysicalDeliveryContext } from "./custom-types/physical-delivery-context";
import { syncMilestoneToAgreement } from "../functions/sync-milestone-to-agreement/resource";
import { processPayouts } from "../functions/process-payouts/resource";
import { processRefund } from "../functions/process-refund/resource";
import { Payout } from "./models/payout";
import { Refund } from "./models/refund";
import { Dispute, DisputeEvidence, DisputeMessage } from "./models/dispute";
import { evaluateDeadlines } from "../functions/evaluate-deadlines/resource";
import { logDisputeStatus } from "../functions/log-dispute-status/resource";
import { logMoneyStatus } from "../functions/log-money-status/resource";
import { backfillMoneyStatus } from "../functions/backfill-money-status/resource";
// v1–v4
import { Rating } from "./models/rating";
import { Referral } from "./models/referral";
import { RetainerReminder, PaymentLink, PhotoMark, BringInvite, ReferralWithdrawal, WalletWaitlist } from "./models/payment-link";
import { SupportThread, SupportMessage } from "./models/support";
import { LinkEvent } from "./models/agreement.link-security";
import { CashbackCredit, Promo, ExitSurvey, ScamReport } from "./models/growth";
import { GrowthBrand, ShareTagDay, ShareTagOrder } from "./models/growth";
import { supportAiAgent } from "../functions/support-ai-agent/resource";
// v5
import { IdentityClaim, IdentityLock, IdentityVerificationLease, IdentityVerification, BusinessVerification, VolumeLedger, AccountLimit, IdentityResult, IdentityPreview, BusinessLookup } from "./models/kyc";
import { HandoverCode, RiderAccess, Shipment, DeliveryEvent, Place, CourierQuote, NonDeliveryDay, ServiceNotice, DoorPay } from "./models/delivery";
import { Storefront, Listing, StorefrontEligibility, RestockWatch, ProductRequest, StorePromo, ListingQuestion, BundleItem, StoreStaff, ListingBoost, ListingFloor } from "./models/storefront";
import { AgreementMessage } from "./models/chat";
import { UserBlock } from "./models/block";
import { StaffMember, StaffAccessGrant, StaffSecurityPolicy, StaffElevation, AdminAuditLog, ApprovalRequest, ExceptionCase, AdminResult, OpsSwitch } from "./models/admin";
import { verifyIdentity } from "../functions/verify-identity/resource";
import { verifyBusiness } from "../functions/verify-business/resource";
import { getAccountLimit } from "../functions/get-account-limit/resource";
import { trackAccountVolume } from "../functions/track-account-volume/resource";
import { deliveryAction } from "../functions/delivery-action/resource";
import { courierWebhook } from "../functions/courier-webhook/resource";
import { riderGateway } from "../functions/rider-gateway/resource";
import { linkPreview } from "../functions/link-preview/resource";
import { disputeAction } from "../functions/dispute-action/resource";
import { scanChatMessage } from "../functions/scan-chat-message/resource";
import { storefrontAction } from "../functions/storefront-action/resource";
import { adminAction } from "../functions/admin-action/resource";
import { adminQuery } from "../functions/admin-query/resource";
import { accountAction } from "../functions/account-action/resource";
import { growthAction } from "../functions/growth-action/resource";
import { vendorAi } from "../functions/vendor-ai/resource";
import { whatsappAssistant } from "../functions/whatsapp-assistant/resource";
import { publicLookup } from "../functions/public-lookup/resource";
import { trustedLink } from "../functions/trusted-link/resource";
import { walletAction } from "../functions/wallet-action/resource";
import { WalletLedgerLine } from "./models/wallet";
import { UserPin } from "./models/pin";
import { clientWrite } from "../functions/client-write/resource";
import { reconcileLedger } from "../functions/reconcile-ledger/resource";
import { bankCheckWebhook } from "../functions/bank-check-webhook/resource";
import { TrustedPerson, BankCheck, DataExportRequest, TrustedLinkView, StatementEmail, FeeRecovery } from "./models/v6";
import { monthlyStatements } from "../functions/monthly-statements/resource";
import { ItemIdentity } from "./models/item-identity";

const schema = a.schema({
  LiveChange, AvaRequest, RiskAssessment, RiskLabel, RiskLabelReview,
  User, Agreement, ServiceKind, PayoutDestination, MainPayout, SavedCard, Milestone, Transaction, Photo, StatusHistory, TrustEvent, Activity, NotificationDelivery,
  Payout, Refund, Dispute, DisputeEvidence, DisputeMessage,
  UserPreview, AgreementPreview, MilestonePreview, DeliveryDetails, PhysicalDeliveryContext,
  Rating, Referral, PaymentLink, PhotoMark, BringInvite, RetainerReminder, ReferralWithdrawal, WalletWaitlist, SupportThread, SupportMessage, LinkEvent, Promo, ExitSurvey, ScamReport,
  IdentityClaim, IdentityLock, IdentityVerificationLease, IdentityVerification, BusinessVerification, VolumeLedger, AccountLimit, IdentityResult, IdentityPreview, BusinessLookup,
  HandoverCode, RiderAccess, Shipment, DeliveryEvent, Place, CourierQuote, NonDeliveryDay, ServiceNotice, DoorPay,
  Storefront, Listing, StorefrontEligibility, RestockWatch, ProductRequest, StorePromo, ListingQuestion, BundleItem, StoreStaff, ListingBoost, ListingFloor, BusinessExpense,
  AgreementMessage,
  GrowthBrand, ShareTagDay, ShareTagOrder,
  StaffMember, StaffAccessGrant, StaffSecurityPolicy, StaffElevation, AdminAuditLog, ApprovalRequest, ExceptionCase, AdminResult, OpsSwitch,
  UserBlock,
  TrustedPerson, BankCheck, DataExportRequest, StatementEmail, FeeRecovery, TrustedLinkView, // v6
  ItemIdentity,

  trustedLinkAction: a.mutation()
    .arguments({ token: a.string().required(), action: a.string().required(), payload: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.publicApiKey()])
    .handler(a.handler.function(trustedLink)),

  // The secure PIN page (/w/pin/:token) for WhatsApp customers: a one-time link sent to their connected number. The
  // PIN goes to the app's own releaseFunds, run as that customer (shared/wa-bot/pin-page.ts).
  whatsAppPinAction: a.mutation()
    .arguments({ token: a.string().required(), action: a.string().required(), payload: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.publicApiKey()])
    .handler(a.handler.function(whatsappAssistant)),

  vendorAiAction: a.mutation().arguments({ action: a.string().required(), payload: a.json() })
    .returns(a.json()).authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(vendorAi)),
  getServerTime: a.query().returns(a.datetime())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.custom({ entry: './resolvers/get-server-time.js' })),
  getAgreementPreview: a.query().arguments({ shortCode: a.string().required(), unlockCode: a.string() })
    .returns(a.ref('AgreementPreview'))
    .authorization(allow => [allow.publicApiKey(), allow.authenticated()])
    .handler(a.handler.function(previewAgreement)),
  joinAgreement: a.mutation().arguments({ shortCode: a.string().required(), options: a.json() })
    .returns(a.string())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(joinAgreement)),
  flutterwaveProxy: a.mutation()
    .arguments({ method: a.string().required(), endpoint: a.string().required(), payload: a.string(), headers: a.string() })
    .returns(a.string())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(flutterwaveProxy)),
  askAvaAgent: a.mutation().arguments({ agent: a.string().required(), prompt: a.string().required() })
    .returns(a.json()).authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(supportAiAgent)),
  askSupportAgent: a.mutation().arguments({ threadId: a.id().required(), message: a.string().required(), context: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(supportAiAgent)),

  // ---- v5: identity + limits ----
  verifyIdentity: a.mutation().arguments({ nin: a.string().required(), selfieKey: a.string().required(), idType: a.string(), purpose: a.string() })
    .returns(a.ref('IdentityResult'))
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(verifyIdentity)),
  // "Is this you?" before the selfie: the record masked (initials, age band, state, last 3 digits). 3 a day.
  previewIdentity: a.mutation().arguments({ nin: a.string().required(), idType: a.string() })
    .returns(a.ref('IdentityPreview'))
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(verifyIdentity)),
  lookupBusiness: a.query().arguments({ type: a.string().required(), number: a.string().required() })
    .returns(a.ref('BusinessLookup'))
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(verifyBusiness)),
  lookupDojahSandboxBank: a.query().arguments({ accountNumber: a.string().required(), bankCode: a.string().required() })
    .returns(a.customType({ found: a.boolean().required(), accountName: a.string(), matchesVerifiedName: a.boolean().required() }))
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(verifyBusiness)),
  submitBusinessVerification: a.mutation()
    .arguments({ type: a.string().required(), number: a.string().required(), role: a.string().required(), businessName: a.string(), documentKeys: a.string().array().required(), tin: a.string() })
    .returns(a.ref('BusinessVerification'))
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(verifyBusiness)),
  getAccountLimit: a.query().arguments({ amount: a.float() })
    .returns(a.ref('AccountLimit'))
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(getAccountLimit)),

  // ---- v5: delivery ----
  deliveryAction: a.mutation()
    .arguments({ agreementId: a.id().required(), action: a.string().required(), payload: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(deliveryAction)),

  // ---- v5: disputes ----
  disputeAction: a.mutation()
    .arguments({ disputeId: a.id().required(), action: a.string().required(), payload: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(disputeAction)),

  // ---- v5: storefront ----
  getStorefrontEligibility: a.query()
    .returns(a.ref('StorefrontEligibility'))
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(storefrontAction)),
  storefrontAction: a.mutation().arguments({ action: a.string().required(), payload: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(storefrontAction)),

  // ---- v2–v4 completions ----
  WalletLedgerLine, UserPin, CashbackCredit,
  walletAction: a.mutation().arguments({ action: a.string().required(), payload: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(walletAction)),
  clientWrite: a.mutation().arguments({ action: a.string().required(), input: a.json().required() })
    .returns(a.json())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(clientWrite)),
  growthAction: a.mutation().arguments({ action: a.string().required(), payload: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(growthAction)),
  emailSignup: a.mutation().arguments({ action: a.string().required(), input: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.publicApiKey()])
    .handler(a.handler.function(publicLookup)),
  publicLookup: a.query().arguments({ kind: a.string().required(), params: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.publicApiKey(), allow.authenticated()])
    .handler(a.handler.function(publicLookup)),

  // ---- v5: self-service account (exit survey) ----
  accountAction: a.mutation().arguments({ action: a.string().required(), payload: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.authenticated()])
    .handler(a.handler.function(accountAction)),

  // ---- v5: admin (server re-checks role permissions on every call) ----
  adminAction: a.mutation().arguments({ action: a.string().required(), payload: a.json(), reason: a.string() })
    .returns(a.ref('AdminResult'))
    .authorization(allow => [allow.groups(['ADMIN'])])
    .handler(a.handler.function(adminAction)),
  adminQuery: a.query().arguments({ view: a.string().required(), params: a.json() })
    .returns(a.json())
    .authorization(allow => [allow.groups(['ADMIN'])])
    .handler(a.handler.function(adminQuery)),
}).authorization(allow => [
  allow.resource(publishLiveChange), allow.resource(logAgreementStatus), allow.resource(logMilestoneStatus), allow.resource(logDisputeStatus), allow.resource(logMoneyStatus), allow.resource(backfillMoneyStatus),
  allow.resource(flutterwaveWebhook), allow.resource(flutterwaveProxy), allow.resource(previewAgreement), allow.resource(joinAgreement),
  allow.resource(generateAgreementActivity), allow.resource(syncMilestoneToAgreement), allow.resource(processPayouts),
  allow.resource(monthlyStatements), // v6 F7
  allow.resource(processRefund), allow.resource(evaluateDeadlines), allow.resource(supportAiAgent),
  allow.resource(walletAction), allow.resource(clientWrite), allow.resource(reconcileLedger), allow.resource(trustedLink), allow.resource(bankCheckWebhook),
  allow.resource(verifyIdentity), allow.resource(verifyBusiness), allow.resource(getAccountLimit), allow.resource(trackAccountVolume),
  allow.resource(deliveryAction), allow.resource(courierWebhook), allow.resource(riderGateway), allow.resource(linkPreview), allow.resource(disputeAction),
  allow.resource(scanChatMessage), allow.resource(storefrontAction), allow.resource(adminAction), allow.resource(adminQuery), allow.resource(accountAction), allow.resource(growthAction), allow.resource(whatsappAssistant), allow.resource(publicLookup), allow.resource(vendorAi).to(["query"]),
]);

export type Schema = ClientSchema<typeof schema>;

export const data = defineData({
  schema,
  authorizationModes: {
    defaultAuthorizationMode: 'userPool',
    apiKeyAuthorizationMode: { expiresInDays: 90 },
  },
});
