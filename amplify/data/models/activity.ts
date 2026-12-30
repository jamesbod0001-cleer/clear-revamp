import {a} from "@aws-amplify/backend"
import { serverOnly } from '../server-only';

/** One claim per activity/channel prevents stream retries from repeating successful sends. */
export const NotificationDelivery = a.model({
    id: a.id().required(), activityId: a.id().required(), channel: a.string().required(),
    status: a.enum(['PENDING', 'SENT', 'FAILED']), createdAt: a.datetime(),
}).identifier(['id']).authorization(serverOnly).disableOperations(['subscriptions']);

export const Activity = a.model({
    userId: a.id().required(),
    type: a.enum(['AGREEMENT', 'PAYMENT', 'DELIVERY', 'DISPUTE']),
    heading: a.string().required(),
    supportingText: a.string().required(),
    formattedAmount: a.string(),
    description: a.string(),
    isRead: a.boolean().default(false),
    entityId: a.string(),
    createdAt: a.datetime(),
}).secondaryIndexes((index) => [
    index("userId")
        .sortKeys(["createdAt"])
        .queryField("listActivitiesByUser")
]).authorization(allow => [
    allow.ownerDefinedIn('userId').to(['read', 'update']).identityClaim('sub'),
]);
