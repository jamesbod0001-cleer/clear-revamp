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
    // When the owner chose this as their main bank: where sales from their links, shop and pay code are paid.
    // Set only through clientWrite setMainPayoutAccount. The latest choice wins; with none, the newest account.
    mainSince: a.datetime(),

    user: a.belongsTo('User', 'userId'),
    agreements: a.hasMany('Agreement', ['recipientAccountNumber', 'recipientBankCode']),
    payouts: a.hasMany('Payout', ['recipientAccountNumber', 'recipientBankCode']),
}).identifier(['accountNumber', 'bankCode'])
    .authorization(allow => [
        // Only the account owner reads their bank details. Payout functions use IAM.
        // No delete from the app: removal goes through clientWrite removePayoutAccount, which refuses while a deal
        // not yet paid out still pays to the account (a deleted account leaves that payout with nowhere to go).
        allow.ownerDefinedIn('userId').identityClaim('sub').to(['create', 'read']),
    ]);
