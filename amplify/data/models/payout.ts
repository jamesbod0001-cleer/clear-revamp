import { a } from "@aws-amplify/backend";

export const Payout = a.model({
    // Required fields repeat the read rules: Amplify needs this once any field (recipientAccountNumber) has its own rule.
    agreementId: a.id().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.ownerDefinedIn('payeeId').identityClaim('sub').to(['read'])]),
    milestoneId: a.id(), // Optional: Null if it's a one-time agreement

    payeeId: a.id(), // Set on each share of a collaborator payout.

    // Both the buyer and the seller can read a payout, but only the person a share is paid to (payeeId) can read the
    // full account number; payout functions and staff tools read it through IAM. Optional because a field that some
    // readers cannot see must be nullable. Server functions always set it.
    recipientAccountNumber: a.string().authorization(allow => [allow.ownerDefinedIn('payeeId').identityClaim('sub').to(['read'])]),
    recipientBankCode: a.string(), // optional only because recipientAccountNumber is (relationship keys must match); servers always set it

    // The Unique Reference generated for Flutterwave Outflow
    reference: a.string().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.ownerDefinedIn('payeeId').identityClaim('sub').to(['read'])]), // e.g. PAY_UUID_TIMESTAMP
    flutterwaveId: a.string(),        // The 'trf_...' ID (updated asynchronously)

    // Financial Matrix
    amount: a.float().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.ownerDefinedIn('payeeId').identityClaim('sub').to(['read'])]),
    currency: a.string().required().default('NGN').authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']), allow.ownerDefinedIn('payeeId').identityClaim('sub').to(['read'])]),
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
