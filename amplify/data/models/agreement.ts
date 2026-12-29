import { a } from "@aws-amplify/backend"

/** What a service agreement pays for. Absent on ordinary buyer/seller agreements. */
export const ServiceKind = a.enum(['RIDER_DELIVERY', 'DELIVERY_TOPUP', 'DELIVERY_SELLER']);

/** v5 replacement. Adds v2–v4 snippet fields plus delivery + limit-guard fields. */
export const Agreement = a.model({
  // Required fields repeat the model's rule: Amplify needs this once any field (recipientAccountNumber) is more restricted.
  shortCode: a.string().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub'), allow.ownerDefinedIn('recipientId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('senderId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('initiatorId').identityClaim('sub').to(['read'])]),
  amount: a.float().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub'), allow.ownerDefinedIn('recipientId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('senderId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('initiatorId').identityClaim('sub').to(['read'])]),
  currency: a.string().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub'), allow.ownerDefinedIn('recipientId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('senderId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('initiatorId').identityClaim('sub').to(['read'])]),
  disbursementType: a.enum(['ONE_TIME', 'MILESTONES']),
  category: a.string().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub'), allow.ownerDefinedIn('recipientId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('senderId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('initiatorId').identityClaim('sub').to(['read'])]),
  expectedReleaseDate: a.date(),
  description: a.string().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub'), allow.ownerDefinedIn('recipientId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('senderId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('initiatorId').identityClaim('sub').to(['read'])]),
  participants: a.string().array(),
  lastUpdatedBy: a.string(),
  initiatorId: a.id().required().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub'), allow.ownerDefinedIn('recipientId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('senderId').identityClaim('sub').to(['read']), allow.ownerDefinedIn('initiatorId').identityClaim('sub').to(['read'])]),
  initiatorRole: a.enum(['SENDER', 'RECIPIENT']),
  senderId: a.id(),
  recipientId: a.id(),
  // Only the seller being paid can read the full number; buyers see the masked preview. Optional because a field
  // that some readers cannot see must be nullable. Server functions always set it.
  recipientAccountNumber: a.string().authorization((allow) => [allow.ownerDefinedIn('recipientId').identityClaim('sub').to(['read'])]),
  recipientBankCode: a.string(), // optional only because recipientAccountNumber is (relationship keys must match); servers always set it
  status: a.enum(['DRAFT', 'AWAITING_RECIPIENT', 'AWAITING_FUNDING', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'PROCESSING_RELEASE', 'CANCELLED', 'REJECTED', 'RELEASED', 'DISPUTED']),
  statusReason: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]), // v5 — e.g. LIMIT_EXCEEDED, set by track-account-volume
  physicalDeliveryContext: a.ref('PhysicalDeliveryContext'),

  activeMilestoneId: a.id(),
  activeMilestoneStatus: a.string(),
  activeMilestoneName: a.string(),
  activeMilestoneAmount: a.float(),
  activeMilestoneExpectedReleaseDate: a.date(),
  releaseEligibleAt: a.datetime(),
  refundRequestedAt: a.datetime().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  settlementRevision: a.integer().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),

  // v1 — fees + reminders
  feeBearer: a.enum(['SENDER', 'SPLIT', 'RECIPIENT']),
  lastReminderAt: a.datetime(),
  // v3 — link security
  invitedPhone: a.phone(),
  linkLocked: a.boolean().default(true),
  linkSingleUse: a.boolean().default(true),
  linkExpiresAt: a.datetime(),
  linkRevokedAt: a.datetime(),
  linkOpenCount: a.integer().default(0),
  // v4 — promos (retired Dec 2026). feeWaived stays true only on deals paid while a fee-free promo applied;
  // the payment guards take it off any unpaid deal before collecting.
  promoId: a.id(),
  feeWaived: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // Courier fee the buyer pays with the item, from a live quote before payment. `amount` is the whole escrow and
  // includes it; the item price is amount − deliveryFee (shared/rules.ts itemAmountOf). Only Lambdas write these.
  deliveryFee: a.float().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryQuote: a.json().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // QUOTED (held, no courier yet) → BOOKED → SPENT (collected), or RETURNED (sent back to the buyer).
  // What the courier actually cost when booked, if less than the fee held. The difference returns to the buyer.
  deliveryBookedPrice: a.float().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // A small second payment the seller asked the buyer for when courier prices rose (shared/delivery-topup.ts).
  deliveryTopUpAgreementId: a.id().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryTopUpUsed: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  /** The seller's own payment for courier cost above what the buyer paid (shared/delivery-seller-payment.ts). Cleer never books a courier on credit. */
  deliverySellerPaymentId: a.id().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliverySellerPaymentIds: a.string().array().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliverySellerPaymentUsed: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  /** When a courier booking was reserved; one left PENDING too long goes to staff (shared/delivery-booking.ts). */
  deliveryBookingStartedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // Courier charges staff put on the buyer (second attempt, return), and how much has been taken so far.
  deliveryChargesBuyer: a.float().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryChargesTaken: a.float().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryChargeRefs: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // Where a courier collects from, set by the seller so the buyer can be shown a price. Only the seller reads it.
  deliveryPickup: a.json().authorization((allow) => [allow.ownerDefinedIn('recipientId').identityClaim('sub').to(['read'])]),
  // Where the courier delivers: the buyer's full address and phone, ENCRYPTED with a server-only key
  // (shared/courier-quote.ts sealAddress), so a participant reading the field (the seller) gets ciphertext. The seller
  // sees the area (deliveryDropoffArea); the server decrypts to price and book. Only Lambdas write it. (A field rule
  // limited to the buyer or staff makes the schema builder demand field rules on every required Agreement field.)
  deliveryDropoff: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryDropoffArea: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // How the seller will get the item to the buyer, chosen before the buyer pays: COURIER (a price on the deal) or SELF.
  deliveryChoice: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // The most the buyer said they'll pay for delivery (optional). The seller can't choose a dearer courier.
  maxDeliveryFee: a.float().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // How many times the buyer changed their address before paying (each change sends delivery back to the seller).
  addressChanges: a.integer().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // Packed weight and size of what is being sent: { weightKg, dims? }.
  // The seller has confirmed the parcel the buyer's courier price was worked out for.
  deliveryParcelConfirmed: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryParcel: a.json().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryFeeState: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // v5 — delivery
  deliveryMethod: a.enum(['COURIER', 'RIDER', 'BUS', 'MEETUP', 'DIGITAL']),
  activeShipmentId: a.id().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  autoReleaseBlocked: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // v6 — inspection windows + urgency
  isPerishable: a.boolean().default(false),
  inspectionWindowSec: a.integer(),
  inspectionExtendedAt: a.datetime(),
  remindersSent: a.string().array(),
  trustedPersonId: a.id().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  goodsDestination: a.string(),
  serviceLocation: a.string(),
  trustedPersonDraft: a.string(),
  autoReleaseBlockReason: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  /** The delivery (shipment id) staff approved releasing on, after checking the proof. Auto-release honours it for that delivery only. */
  releaseApprovedFor: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  storefrontListingId: a.id(),
  storefrontQuantity: a.integer(),
  bookingStartsAt: a.datetime(),
  bookingLateCancelAccepted: a.boolean().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  bookingNoShowPercent: a.integer().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  bookingReminderStage: a.string().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  storefrontStockReserved: a.boolean().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  storefrontReservedItems: a.string().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]), // JSON [{listingId, quantity}] a bundle took on payment
  storefrontStockRestoredAt: a.datetime().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  storefrontSaleCountedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  paymentLinkId: a.id(),
  /** Where the buyer found the payment link: VIDEO | PICTURE | WEBSITE | STATUS | CODE | QR (server-written). */
  paymentLinkChannel: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  retainerMonth: a.string(),
  // v5 — payouts: held after 3 failures or a name mismatch until finance retries (admin-action payout.retry)
  payoutHold: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  payoutHoldReason: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // A payment that went wrong (too little, too much, another name, reversed): shared/payment-issue.ts. Written by the payment webhook only.
  paymentIssue: a.json().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  collaboratorPayoutPlan: a.string().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  payoutAttemptsBase: a.integer().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // When the seller last asked Cleer to try the same payout account again (growth-action retryPayout).
  sellerPayoutRetryAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  preDisputeStatus: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  releasedAt: a.datetime().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  completionCountedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  splitRefundDone: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryBookingState: a.string().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  activeDisputeId: a.id().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  pendingDispute: a.json().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  serviceKind: a.ref('ServiceKind').authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryParentAgreementId: a.id().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryShipmentId: a.id().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // A rider fee paid from delivery money the buyer already paid on the item deal (shared/held-rider-fee.ts).
  // riderFeeSource is on the fee ('HELD_DELIVERY'); deliveryRiderFeeId is on the item deal once the money is set aside.
  riderFeeSource: a.string().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliveryRiderFeeId: a.id().authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // v7 — acceptance before payment, deadlines, cancellation. Participants can read these fields but only functions can write them.
  acceptBy: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  /** Pay to a bank account: money is paid out only to recipientAccountNumber, in the name the buyer checked. */
  payoutLocked: a.boolean(),
  expectedRecipientName: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  acceptedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  payBy: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  fundedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  deliverBy: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  noDeliveryNotifiedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  cancelRequestedById: a.id().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  cancelRequestedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  cancelRequestReason: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  cancelRespondBy: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  cancelRequestStatus: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]), // PENDING | DECLINED | REVIEW | APPROVED | REVIEW_REJECTED | EXPIRED | WITHDRAWN
  cancelReason: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]), // UNPAID | PAY_EXPIRED | NOT_ACCEPTED | BUYER_BEFORE_ACCEPT | SELLER_DECLINED | MUTUAL | SELLER_CANCEL | SELLER_NO_DELIVERY | DISPUTE_BUYER | PROHIBITED | ADMIN
  cancelledAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  adminFeeToBuyer: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  adminRecoverFee: a.boolean().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // A seller invited to a buyer's offer proposed a different price; the buyer agrees (amount changes) or keeps theirs.
  proposedAmount: a.float().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  proposedById: a.id().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  proposedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  proposalNote: a.string().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  priceAgreedAt: a.datetime().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),
  // A seller's deposit or job in stages: kind, deposit and start day, or each stage's release trigger, measurements and
  // dates (shared/order-terms.ts). Written only by createAgreement after checking it against the stages.
  orderTerms: a.json().authorization((allow) => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]),

  milestones: a.hasMany('Milestone', 'agreementId'),
  disputes: a.hasMany('Dispute', 'agreementId'),
  payouts: a.hasMany('Payout', 'agreementId'),
  refunds: a.hasMany('Refund', 'agreementId'),
  ratings: a.hasMany('Rating', 'agreementId'),
  shipments: a.hasMany('Shipment', 'agreementId'),
  messages: a.hasMany('AgreementMessage', 'agreementId'),
  // Each person reads only their own account record through these. The relation resolver checks the deal's rules,
  // not User's, so without this the other party read your email, phone and payment ids. Names for the other party
  // come from clientWrite agreementContext.
  initiator: a.belongsTo('User', 'initiatorId').authorization(allow => [allow.ownerDefinedIn('initiatorId').identityClaim('sub').to(['read'])]),
  sender: a.belongsTo('User', 'senderId').authorization(allow => [allow.ownerDefinedIn('senderId').identityClaim('sub').to(['read'])]),
  recipient: a.belongsTo('User', 'recipientId').authorization(allow => [allow.ownerDefinedIn('recipientId').identityClaim('sub').to(['read'])]),
  payoutDestination: a.belongsTo('PayoutDestination', ['recipientAccountNumber', 'recipientBankCode']),
  transactions: a.hasMany('Transaction', 'agreementId'),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("shortCode"),
  index("recipientId").sortKeys(["createdAt"]).queryField("agreementsBySellerAndDate"),
  // A buyer's deals, newest first. Without it a buyer's list was found by reading every deal on Cleer and keeping
  // theirs: slow, and more data for the customer, the more deals Cleer has.
  index("senderId").sortKeys(["createdAt"]).queryField("agreementsByBuyerAndDate"),
  // Deals a customer started for others (a data export lists them).
  index("initiatorId").sortKeys(["createdAt"]).queryField("agreementsByInitiatorAndDate"),
  index("status").sortKeys(["bookingStartsAt"]).queryField("bookingsByStatusAndStart"),
  index("status").sortKeys(["createdAt"]).queryField("agreementsByStatus"),
  index("cancelRequestStatus").sortKeys(["createdAt"]).queryField("agreementsByCancelRequestStatus"),
  // Rider-fee sweeps query only service agreements instead of every agreement in a status.
  index("serviceKind").sortKeys(["status"]).queryField("agreementsByServiceKind"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub'),
]);
