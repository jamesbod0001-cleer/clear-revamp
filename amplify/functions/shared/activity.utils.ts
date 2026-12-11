import { Logger } from "@aws-lambda-powertools/logger";
import { namedActivityText } from "./activity-names";

export const logger = new Logger({
    logLevel: "INFO",
    serviceName: "activity-logger",
});

export async function createActivityRecord(
    client: any,
    userId: string,
    type: 'AGREEMENT' | 'PAYMENT' | 'DELIVERY' | 'DISPUTE',
    heading: string,
    supportingText: string,
    entityId?: string,
    formattedAmount?: string,
    description?: string,
    activityId?: string,
) {
    logger.info(`Creating ${type} Activity for user ${userId}`, { heading, entityId });

    // "The buyer" / "The seller" / "The other side" become the other person's first name.
    supportingText = await namedActivityText(client, userId, entityId, supportingText);

    const now = new Date().toISOString();
    const { data, errors } = await client.models.Activity.create({
        ...(activityId ? { id: activityId } : {}),
        userId,
        type,
        heading,
        supportingText,
        entityId,
        formattedAmount,
        description,
        isRead: false,
        createdAt: now,
    });

    if (errors?.length) {
        if (activityId && errors.every((error: { errorType?: string }) =>
            error.errorType === 'DynamoDB:ConditionalCheckFailedException')) return null;
        logger.error('AppSync rejected the creation (GraphQL Error)', { errors });
        throw new Error(`Failed to create Activity record: ${errors[0]?.message}`);
    }

    logger.info('Successfully created Activity record', { activityId: data?.id });
    return data;
}
