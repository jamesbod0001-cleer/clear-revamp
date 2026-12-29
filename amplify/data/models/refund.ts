import { a } from "@aws-amplify/backend";

export const Refund = a.model({
    agreementId: a.id().required(),
    transactionId: a.id().required(),

    // Flutterwave Identifiers
    chargeId: a.string().required(),            // The 'chg_...' ID that was refunded
    flutterwaveRefundId: a.string(),            // The 'rfd_...' ID returned by Flutterwave

    // Financial Metrics
    amount: a.float().required(),
    currency: a.string().required().default('NGN'),
    reason: a.string(),
    // v7 — fee handling (see shared/rules.ts FEE_POLICY)
    cancelReason: a.string(),
    paidAmount: a.float(),
    feeKept: a.float(),
    feeRefunded: a.boolean(),
    createdAt: a.datetime(),

    // Lifecycle Status ('PENDING', 'SUCCESSFUL', 'FAILED')
    status: a.enum(['PENDING', 'SUCCESSFUL', 'FAILED']),
    failureReason: a.string(),

    // Audit Metadata
    participants: a.string().array(),
    lastUpdatedBy: a.string(),

    // Relations
    agreement: a.belongsTo('Agreement', 'agreementId'),
    transaction: a.belongsTo('Transaction', 'transactionId'),
}).secondaryIndexes((index) => [
    // The payout run and the refund webhook read a deal's or a charge's refunds without a table scan.
    index("agreementId").queryField("refundsByAgreement"),
    index("chargeId").queryField("refundsByCharge"),
    index("flutterwaveRefundId").queryField("refundsByFlutterwaveRefundId"),
    index("status").sortKeys(["createdAt"]).queryField("refundsByStatus"),
]).authorization(allow => [
    allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]);
