import { a } from "@aws-amplify/backend";

// Gap 10 — proposed. One rating per participant per agreement.
// Register in amplify/data/resource.ts and add Agreement.ratings: a.hasMany('Rating', 'agreementId').
export const Rating = a.model({
  agreementId: a.id().required(),
  raterId: a.id().required(),
  rateeId: a.id().required(),
  stars: a.integer().required(), // 1..5, validate in a custom mutation/resolver
  comment: a.string(),
  participants: a.string().array(),
  createdAt: a.datetime(),
  agreement: a.belongsTo('Agreement', 'agreementId'),
}).secondaryIndexes((index) => [
  index("rateeId").sortKeys(["createdAt"]).queryField("ratingsByRatee"),
]).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['create', 'read']),
]);
