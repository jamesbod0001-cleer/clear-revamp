import {a} from "@aws-amplify/backend"

export const PayoutDestination = a.model({
    accountNumber: a.string().required(),
    bankCode: a.string().required(),
    currency: a.string().required(),
    userId: a.id(),
    bankName: a.string().required(),
    accountName: a.string().required(),

    user: a.belongsTo('User', 'userId'),
    agreements: a.hasMany('Agreement', ['recipientAccountNumber', 'recipientBankCode']),
    payouts: a.hasMany('Payout', ['recipientAccountNumber', 'recipientBankCode']),
}).identifier(['accountNumber', 'bankCode'])
    .authorization(allow => [
        // Only the account owner reads their bank details. Payout functions use IAM.
        allow.ownerDefinedIn('userId').identityClaim('sub').to(['create', 'read', 'delete']),
    ]);
