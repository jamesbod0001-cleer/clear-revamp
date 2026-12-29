import {a} from "@aws-amplify/backend"

export const PayoutDestination = a.model({
    accountNumber: a.string().required(),
    bankCode: a.string().required(),
    currency: a.string().required(),
    userId: a.id(),
    bankName: a.string().required(),
    accountName: a.string().required(),
    // Set by the payout sweep and by staff only (the write guard refuses them from the app).
    bankResolvedName: a.string(),   // the name the bank returned at the last payout check
    nameAcceptedName: a.string(),   // a bank name staff accepted as this customer's own
    nameAcceptedBy: a.string(),
    nameAcceptedAt: a.datetime(),

    user: a.belongsTo('User', 'userId'),
    agreements: a.hasMany('Agreement', ['recipientAccountNumber', 'recipientBankCode']),
    payouts: a.hasMany('Payout', ['recipientAccountNumber', 'recipientBankCode']),
}).identifier(['accountNumber', 'bankCode'])
    .secondaryIndexes((index) => [index("userId").queryField("payoutDestinationsByUser")])
    .authorization(allow => [
        // Only the account owner reads their bank details. Payout functions use IAM.
        // No delete from the app: removal goes through clientWrite removePayoutAccount, which refuses while a deal
        // not yet paid out still pays to the account (a deleted account leaves that payout with nowhere to go).
        allow.ownerDefinedIn('userId').identityClaim('sub').to(['create', 'read']),
    ]);

/**
 * A seller's choice of main bank: which saved account sales from their links, shop and pay code are paid into.
 * One row per seller, keyed by their user id. Written only through clientWrite setMainPayoutAccount. A record of
 * its own, with no links to other records, so the choice adds nothing to the deal and payout types.
 */
export const MainPayout = a.model({
    userId: a.id().required(),
    accountNumber: a.string().required(),
    bankCode: a.string().required(),
    chosenAt: a.datetime(),
}).authorization(allow => [allow.ownerDefinedIn('userId').identityClaim('sub').to(['read'])]).disableOperations(['subscriptions']);

