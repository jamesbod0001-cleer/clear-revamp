import {a} from "@aws-amplify/backend"

export const AgreementPreview = a.customType({
    shortCode: a.string().required(),
    amount: a.float().required(),
    currency: a.string().required(),
    description: a.string().required(),
    category: a.string().required(),
    status: a.string(),
    initiatorRole: a.string(),
    disbursementType: a.string(),
    expectedReleaseDate: a.date(),

    // 2. Use the references! Much cleaner.
    initiator: a.ref('UserPreview'),
    sender: a.ref('UserPreview'),
    recipient: a.ref('UserPreview'),

    recipientBankName: a.string(),
    recipientAccountName: a.string(),
    recipientAccountNumber: a.string(),

    milestones: a.ref('MilestonePreview').array(),

    // Shown before the invited person is verified: enough to recognise the deal, nothing sensitive.
    amountRange: a.string(),
    lockedToMasked: a.string(),
    isInvitee: a.boolean(),
    initiatorTrust: a.integer(),
    initiatorCompleted: a.integer(),
    initiatorRating: a.float(),
    initiatorRatings: a.integer(),
    // The creator has proved their identity (NIN or business): shown on the link so a shop can tell a real buyer.
    initiatorVerified: a.boolean(),
    // The invited seller's own price proposal, while the buyer has not answered; and whether the buyer agreed a new price.
    proposedAmount: a.float(),
    proposedByMe: a.boolean(),
    priceAgreed: a.boolean(),
    fundsSecured: a.boolean(),
    // Shown to the invited person so the price breakdown before paying matches what will be charged.
    feeBearer: a.string(),
    feeWaived: a.boolean(),
    deliveryFee: a.float(),
    // Who arranges delivery (SELF = the seller's own rider), so the seller's price card can say who the delivery money goes to.
    deliveryChoice: a.string(),
    courierAvailable: a.boolean(),
    deliveryParcelKg: a.float(),
    // The buyer gave a delivery address: the seller chooses delivery (sees only this area) before accepting.
    deliveryArea: a.string(),
    deliveryAddressGiven: a.boolean(),
    goodsDestination: a.string(),
    // The IMEI or VIN the seller recorded (shared/item-identity.ts), so the invited buyer sees it before paying.
    itemIdKind: a.string(),
    itemIdValue: a.string(),
    itemIdValue2: a.string(),
});
