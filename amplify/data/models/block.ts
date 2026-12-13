import { a } from "@aws-amplify/backend";

/**
 * Report and block: a person one user has blocked. Written only by account-action; the blocker can read their own list.
 * While either has blocked the other: no new deal between them (shop, payment link or deal link), and chat messages
 * between them are removed as they arrive. Deals already paid carry on: the money rules don't change, and Cleer
 * support can still talk to both.
 */
export const UserBlock = a.model({
  id: a.id().required(),            // `${blockerId}_${blockedId}`
  blockerId: a.id().required(),
  blockedId: a.id().required(),
  blockedName: a.string(),
  agreementId: a.id(),              // the deal it was done from, if any
  createdAt: a.datetime(),
}).identifier(['id'])
  .secondaryIndexes(i => [i('blockerId').sortKeys(['createdAt']).queryField('blocksByBlocker')])
  .authorization(allow => [allow.ownerDefinedIn('blockerId').identityClaim('sub').to(['read'])])
  .disableOperations(['subscriptions']);
