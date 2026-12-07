import { a } from "@aws-amplify/backend"

/**
 * One row per change to a user's Trust Score, shown as "Score History" in the app.
 * Written only by server functions (shared/trust.ts). Read by the owner through growthAction 'trustHistory'.
 */
export const TrustEvent = a.model({
    userId: a.id().required(),
    /** Plain-English reason, e.g. "Completed an agreement with no dispute". Shown as written. */
    heading: a.string().required(),
    /** Points added (positive) or taken off (negative), as the score actually moved after clamping to 0–100. */
    points: a.integer().required(),
    scoreAfter: a.integer().required(),
    entityId: a.string(),
    createdAt: a.datetime(),
}).secondaryIndexes((index) => [
    index("userId").sortKeys(["createdAt"]).queryField("listTrustEventsByUser"),
]).authorization(allow => [
    allow.ownerDefinedIn('userId').to(['read']).identityClaim('sub'),
    allow.groups(['SUPER_ADMIN']).to(['read']),
]);
