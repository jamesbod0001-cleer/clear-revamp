import { a } from "@aws-amplify/backend"

export const StatusHistory = a.model({
    entityId: a.id().required(),
    entityType: a.string().required(), // Entity whose status changed.

    context: a.string().required(), // Core, delivery, or explicitly labeled legacy snapshot.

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
