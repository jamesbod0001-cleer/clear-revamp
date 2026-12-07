import { a } from "@aws-amplify/backend";

// Referral: created when a new user signs up with a code (post-confirmation trigger).
// Qualifies when the referee's first agreement of ≥ ₦10,000 reaches RELEASED (hook into log-agreement-status).
export const Referral = a.model({
  referrerId: a.id().required(),
  refereeId: a.id(),
  code: a.string().required(),
  status: a.enum(['INVITED', 'JOINED', 'QUALIFIED', 'PAID', 'REJECTED']),
  qualifyingAgreementId: a.id(),
  qualifyingAmount: a.float(),
  rewardAmount: a.float(), // 1000
  refereeDiscount: a.float(), // 500, applied as a fee credit
  participants: a.string().array(),
  createdAt: a.datetime(),
}).secondaryIndexes((index) => [
  index("referrerId").sortKeys(["createdAt"]).queryField("referralsByReferrer"),
  index("code").queryField("referralsByCode"),
]).authorization(allow => [allow.ownersDefinedIn('participants').identityClaim('sub').to(['read'])]).disableOperations(['subscriptions']);
// Add to User: referralCode: a.string(), referredByCode: a.string(), referralBalance: a.float().default(0)
// Payout of earnings reuses process-payouts with a REFERRAL payout type. Fraud rules: same device/BVN/bank = reject.
