import {a} from "@aws-amplify/backend"

export const Transaction = a.model({
    agreementId: a.id().required(),

    paymentMethodType: a.enum(['CARD', 'USSD', 'BANK_TRANSFER', 'OPAY']),

    // The link to Flutterwave
    reference: a.string().required(), // Your unique ref: AGR_123_TIMESTAMP
    flutterwaveId: a.string().required(),
    // Bank transfers keep their virtual account ('van_...') here once flutterwaveId becomes the charge ID, so status polls still resolve.
    virtualAccountId: a.string(),
    // Note: During initial payment setup for 'BANK_TRANSFER', flutterwaveId is set to the Virtual Account ID ('van_...').
    // When the payment succeeds, flutterwaveId is updated to the actual Flutterwave Charge ID ('chg_...')
    // required for refunds, receipts, and dispute resolution.

    // The Money
    amount: a.float().required(),         // agreement.amount + cleerFee
    cleerFee: a.float().default(0.0),     // Cleer platform fee
    gatewayFee: a.float().default(0.0),   // The payment fee set when the payment started; refunds keep it back

    currency: a.string().required().default('NGN'),

    // The Status
    status: a.enum(['PENDING', 'SUCCESSFUL', 'FAILED', 'CANCELLED']),

    // Payment Context
    flutterwavePaymentMethodId: a.string(),
    // flutterwavePaymentMethodId will also be null when the paymentMethodType is 'BANK_TRANSFER'

    // Declared explicitly: with owner access limited to read, Amplify otherwise drops `owner` from CreateTransactionInput,
    // and every backend create (bank transfer, USSD, card) then fails. Only backend functions write it; owners can only read.
    owner: a.string(),
    lastUpdatedBy: a.string(),

    createdAt: a.datetime(),
    agreement: a.belongsTo('Agreement', 'agreementId'),
    refunds: a.hasMany('Refund', 'transactionId'),
}).secondaryIndexes((index) => [
    index("flutterwaveId").queryField("transactionsByFlutterwaveId"),
    index("status").sortKeys(["createdAt"]).queryField("transactionsByStatusAndDate"),
    index("agreementId").queryField("transactionsByAgreement"),
    // The payment webhook finds a payment by its reference without reading the whole table (15-second limit).
    index("reference").queryField("transactionsByReference"),
    // A customer's statement reads their own payments for the month; the card/USSD proxy checks a virtual account.
    index("owner").sortKeys(["createdAt"]).queryField("transactionsByOwnerAndDate"),
    index("virtualAccountId").queryField("transactionsByVirtualAccount"),
]).authorization(allow => [
    allow.owner().identityClaim('sub').to(['read']),
]);
