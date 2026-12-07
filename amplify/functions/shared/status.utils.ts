import { Logger } from "@aws-lambda-powertools/logger";

export const logger = new Logger({
    logLevel: "INFO",
    serviceName: "status-history-logger",
});

export async function logStatusChange(
    client: any,
    entityId: string,
    entityType: 'AGREEMENT' | 'MILESTONE' | 'DISPUTE' | 'TRANSACTION' | 'PAYOUT' | 'REFUND',
    context: 'CORE_STATUS' | 'DELIVERY_STATUS' | 'LEGACY_SNAPSHOT',
    oldStatus: string | null,
    newStatus: string,
    changedBy: string,
    participants: string[] = [],
    historyId?: string,
) {
    logger.info(`Creating status history for ${entityType} [${context}]`, { entityId, oldStatus, newStatus });

    const history = {
        ...(historyId ? { id: historyId } : {}),
        entityId,
        entityType,
        context,
        oldStatus,
        newStatus,
        changedBy,
        participants: participants.filter(Boolean),
    };
    const { data, errors } = await client.models.StatusHistory.create(history);

    if (errors?.length || !data) {
        if (historyId) {
            const existing = await client.models.StatusHistory.get({ id: historyId });
            if (!existing.errors?.length && existing.data &&
                existing.data.entityId === history.entityId &&
                existing.data.entityType === history.entityType &&
                existing.data.context === history.context &&
                existing.data.oldStatus === history.oldStatus &&
                existing.data.newStatus === history.newStatus &&
                existing.data.changedBy === history.changedBy &&
                JSON.stringify(existing.data.participants ?? []) === JSON.stringify(history.participants)) {
                return existing.data;
            }
        }
        logger.error('AppSync rejected the creation (GraphQL Error)', { errors });
        throw new Error('Failed to create StatusHistory record');
    }

    logger.info('Successfully created StatusHistory record via AppSync', { historyId: data?.id });
    return data;
}
