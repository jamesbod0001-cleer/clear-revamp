import { retainerAlertTarget } from '../shared/retainer-reminders';
import { restockStorefrontHandle } from '../shared/restock-watch';
import { brandedSubject, cleerFromAddress, cleerNotificationBody } from '../shared/message-branding';
import { DynamoDBStreamHandler } from 'aws-lambda';
import { DynamoDBClient, GetItemCommand, PutItemCommand, UpdateItemCommand } from '@aws-sdk/client-dynamodb';
import { PinpointClient, SendMessagesCommand } from '@aws-sdk/client-pinpoint';
import { SESv2Client, SendEmailCommand } from '@aws-sdk/client-sesv2';
import { dispatchNotifications } from '../shared/notification-dispatch';
import { notificationAvailability } from '../shared/notification-preferences';
import { getMessaging } from '../shared/providers/messaging-provider';
import { unmarshall } from '@aws-sdk/util-dynamodb';
import { Logger } from "@aws-lambda-powertools/logger";

const logger = new Logger({ serviceName: "dispatch-activity-notification" });

const ddbClient = new DynamoDBClient({});
const pinpointClient = new PinpointClient({ region: process.env.PINPOINT_REGION });

export const handler: DynamoDBStreamHandler = async (event) => {
    const batchItemFailures: { itemIdentifier: string }[] = [];

    for (const record of event.Records) {
        if (record.eventName !== 'INSERT') continue;

        try {
            const activity = unmarshall(record.dynamodb?.NewImage as any);
            const { userId, heading, supportingText, entityId, type, id } = activity;

            const shop = restockStorefrontHandle(entityId);
            const retainer = retainerAlertTarget(entityId);
            const route = shop ? `/s/${shop}` : retainer ? `/p/${retainer.handle}/${retainer.slug}` : `/agreements/details/${entityId}`;

            if (!userId) {
                logger.warn('Activity record missing userId', { activityId: id });
                continue;
            }

            // 1. Look up User to get deviceToken
            const userResponse = await ddbClient.send(new GetItemCommand({
                TableName: process.env.USER_TABLE_NAME,
                Key: {
                    id: { S: userId }
                }
            }));

            if (!userResponse.Item) {
                logger.warn('User not found', { userId });
                continue;
            }

            const user = unmarshall(userResponse.Item);
            const deviceToken = user.deviceToken;

            // 2. Determine Platform (Apple APNs tokens are always 64-character hex strings)
            const isAppleToken = /^[0-9a-fA-F]{64}$/.test(deviceToken);
            const channelType = isAppleToken ? 'APNS' : 'GCM';

            await dispatchNotifications(activity, user, {
                available: notificationAvailability(),
                claim: async (deliveryId, channel) => {
                    try {
                        await ddbClient.send(new PutItemCommand({ TableName: process.env.DELIVERY_TABLE_NAME,
                            Item: { id: { S: deliveryId }, activityId: { S: id }, channel: { S: channel }, status: { S: 'PENDING' }, createdAt: { S: new Date().toISOString() } },
                            ConditionExpression: 'attribute_not_exists(id)' }));
                        return true;
                    } catch (e: any) { if (e.name === 'ConditionalCheckFailedException') return false; throw e; }
                },
                sent: async (deliveryId) => { await ddbClient.send(new UpdateItemCommand({ TableName: process.env.DELIVERY_TABLE_NAME, Key: { id: { S: deliveryId } },
                    UpdateExpression: 'SET #status = :sent', ExpressionAttributeNames: { '#status': 'status' }, ExpressionAttributeValues: { ':sent': { S: 'SENT' } } })); },
                send: async (channel) => {
                    if (channel === 'email') {
                        await new SESv2Client({}).send(new SendEmailCommand({ FromEmailAddress: cleerFromAddress(process.env.NOTIFICATION_FROM_EMAIL!), Destination: { ToAddresses: [user.email] },
                            Content: { Simple: { Subject: { Data: brandedSubject, Charset: 'UTF-8' }, Body: { Text: { Data: cleerNotificationBody(heading, supportingText), Charset: 'UTF-8' } } } } }));
                        return;
                    }
                    if (channel === 'sms') { await getMessaging().sendSms(user.phoneNumber, `Cleer: ${heading}. Open the app for details.`); return; }
            // 3. Dispatch Push Notification via Pinpoint
            const pinpointResponse = await pinpointClient.send(new SendMessagesCommand({
                ApplicationId: process.env.PINPOINT_APP_ID,
                MessageRequest: {
                    Addresses: {
                        [deviceToken]: {
                            ChannelType: channelType
                        }
                    },
                    MessageConfiguration: {
                        // Configuration for Android devices
                        GCMMessage: {
                            Action: 'OPEN_APP',
                            Title: 'Cleer',
                            Body: `${heading}: ${supportingText}`,
                            Data: {
                                route,
                                activityType: type,
                                activityId: id,
                                formattedAmount: activity.formattedAmount || "",
                                description: activity.description || ""
                            },
                        },
                        // Configuration for Apple iOS devices
                        APNSMessage: {
                            Action: 'OPEN_APP',
                            Title: 'Cleer',
                            Body: `${heading}: ${supportingText}`,
                            Data: {
                                route,
                                activityType: type,
                                activityId: id,
                                formattedAmount: activity.formattedAmount || "",
                                description: activity.description || ""
                            },
                        }
                    }
                }
            }));

            const result = pinpointResponse.MessageResponse?.Result?.[deviceToken];
            if (result?.DeliveryStatus !== 'SUCCESSFUL') {
                throw new Error(`Push delivery failed: ${result?.DeliveryStatus ?? 'UNKNOWN'}`);
            } else {
                logger.info('Push notification dispatched successfully', {
                    userId,
                    activityId: id,
                    platform: channelType
                });
            }
                },
            });


        } catch (error) {
            logger.error('Error processing Activity stream record', {
                error,
                recordId: record.eventID
            });
            if (record.dynamodb?.SequenceNumber) {
                batchItemFailures.push({ itemIdentifier: record.dynamodb.SequenceNumber });
            }
        }
    }

    return { batchItemFailures };
};
