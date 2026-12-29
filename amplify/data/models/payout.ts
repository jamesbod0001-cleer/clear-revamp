import { a } from "@aws-amplify/backend";

export const Payout = a.model({
    agreementId: a.id().required(),
    milestoneId: a.id(), // Optional: Null if it's a one-time agreement

    payeeId: a.id(), // Set on each share of a collaborator payout.

    recipientAccountNumber: a.string().required(),
    recipientBankCode: a.string().required(),

    // The Unique Reference generated for Flutterwave Outflow
    reference: a.string().required(), // e.g. PAY_UUID_TIMESTAMP
    flutterwaveId: a.string(),        // The 'trf_...' ID (updated asynchronously)

    // Financial Matrix
    amount: a.float().required(),
    currency: a.string().required().default('NGN'),
    fee: a.float(), // Track what Flutterwave charges you for the payout execution

    // Lifecycle Status
    status: a.enum(['PENDING', 'SUCCESSFUL', 'FAILED']),
    settledAt: a.datetime(),
    createdAt: a.datetime(), // declared so it can sort an index; still filled in on create

    // Additional Audit Metadata
    failureReason: a.string(),
    narration: a.string(),

    // Shared context authorization array from parent agreement
    participants: a.string().array(),
    lastUpdatedBy: a.string(),

    // Relations
    agreement: a.belongsTo('Agreement', 'agreementId'),
    milestone: a.belongsTo('Milestone', 'milestoneId'),
    payoutDestination: a.belongsTo('PayoutDestination', ['recipientAccountNumber', 'recipientBankCode']),
}).secondaryIndexes((index) => [
    // The payout run and the transfer webhook read a deal's payouts, or one by reference, without a table scan.
    index("agreementId").queryField("payoutsByAgreement"),
    index("reference").queryField("payoutsByReference"),
    // Statements, books and the service desk read a period's paid payouts by date, never the whole table
    // (participants is a list, which DynamoDB cannot index per person). Rows with no settledAt are left out of the second.
    index("status").sortKeys(["createdAt"]).queryField("payoutsByStatus"),
    index("status").sortKeys(["settledAt"]).queryField("payoutsByStatusAndSettledAt"),
]).authorization(allow => [
    // Allow both the sender and recipient to track the history of the payout
    allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
]);
