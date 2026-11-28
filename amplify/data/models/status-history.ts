import { a } from "@aws-amplify/backend"

export const StatusHistory = a.model({
    entityId: a.id().required(),
    entityType: a.string().required(), // 'AGREEMENT' or 'MILESTONE'

    context: a.string().required(), // 'CORE_STATUS' or 'DELIVERY_STATUS'

    oldStatus: a.string(),
    newStatus: a.string().required(),
    changedBy: a.string(),
    // Who may read this row: the participants of the agreement, milestone or dispute it describes.
    participants: a.string().array(),

}).secondaryIndexes((index) => [
    // Simplified index without sort keys
    index("entityId").queryField("listByEntity")
]).authorization(allow => [
    // Rows are written by the status-log functions only. Before this, any signed-in user could read every deal's history.
    allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
    allow.groups(['SUPER_ADMIN']).to(['read']),
]);
