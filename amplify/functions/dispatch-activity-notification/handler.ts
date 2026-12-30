import { activityPushRoute } from '../shared/agreement-activity';
import { brandedSubject, cleerFromAddress, cleerNotificationBody } from '../shared/message-branding';
import { DynamoDBStreamHandler } from 'aws-lambda';
import { DynamoDBClient, GetItemCommand, PutItemCommand, UpdateItemCommand } from '@aws-sdk/client-dynamodb';
import { PinpointClient, SendMessagesCommand } from '@aws-sdk/client-pinpoint';
import { SESv2Client, SendEmailCommand } from '@aws-sdk/client-sesv2';
import { dispatchNotifications } from '../shared/notification-dispatch';
import { guestText, guestTrackKey, guestTrackLink } from '../shared/guest-texts';
import { notificationAvailability, pushContent, pushDetailsHidden } from '../shared/notification-preferences';
import { getMessaging } from '../shared/providers/messaging-provider';
import { sendTermiiWhatsAppImage, sendTermiiWhatsAppInteractive, sendTermiiWhatsAppTemplate, sendTermiiWhatsAppTemplateMedia } from '../shared/termii-whatsapp';
import type { AlertContext } from '../shared/wa-bot/seller-cards';
import { sendWhatsAppAlert } from '../shared/wa-bot/alert-send';
import { cardBase } from '../shared/public-web-base';
import { cardKey } from '../shared/wa-card';
import { WaStore } from '../shared/wa-bot/store';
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
            const { userId, heading, supportingText, type, id } = activity;

            const route = activityPushRoute(activity);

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
            // A buyer who paid without an account has no app: every update on their deal goes by text to the number
            // on the deal, with their own tracking link (shared/guest-texts.ts). Claimed once, like any notice.
            if (String(userId).startsWith('guest-')) {
                await textGuest(activity, userId);
                continue;
            }
            const deviceToken = user.deviceToken;

            // 2. Determine Platform (Apple APNs tokens are always 64-character hex strings)
            const isAppleToken = /^[0-9a-fA-F]{64}$/.test(deviceToken);
            const channelType = isAppleToken ? 'APNS' : 'GCM';

            let linkedNumber: string | null | undefined;
            // STOP on WhatsApp (wa-bot/store.ts setQuiet) turns off everything there except notices about a deal.
            const aboutADeal = ['DELIVERY', 'AGREEMENT', 'PAYMENT', 'DISPUTE'].includes(String(type));
            const whatsappNumber = async () => {
                if (linkedNumber !== undefined) return linkedNumber;
                const store = process.env.AI_BUDGET_TABLE ? new WaStore() : null;
                // Only while the link still holds: idle for too long, a changed phone or a closed account sends nothing.
                const number = store ? await store.linkedNumber(userId, user) : null;
                return (linkedNumber = number && !aboutADeal && await store!.quiet(number) ? null : number);
            };
            await dispatchNotifications(activity, user, {
                available: notificationAvailability(),
                whatsappNumber,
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
                    if (channel === 'whatsapp') {
                        // Deal updates come on their card (shared/wa-bot/alert-send.ts): in the open chat with numbered
                        // replies, else through the approved update template.
                        const to = (await whatsappNumber())!;
                        const store = new WaStore();
                        await sendWhatsAppAlert(to, String(user.firstName ?? ''), { ...activity, userId, heading, supportingText }, {
                            session: n => store.session(n), saveSession: (n, s) => store.saveSession(n, s),
                            context: () => alertContext(activity, userId),
                            image: (n, url, caption) => sendTermiiWhatsAppImage(n, url, caption),
                            interactive: (n, m) => sendTermiiWhatsAppInteractive(n, m),
                            template: (n, tpl, data) => sendTermiiWhatsAppTemplate(n, tpl, data),
                            templateMedia: (n, tpl, data, url) => sendTermiiWhatsAppTemplateMedia(n, tpl, data, url),
                            cardBase: cardBase(), cardKey: cardKey(),
                            updateTemplate: process.env.WA_TPL_UPDATE!, updateCardTemplate: process.env.WA_TPL_UPDATE_CARD || '',
                        });
                        return;
                    }
            // Someone who hides notification details gets a push that only says there is an update.
            const push = pushContent(activity, pushDetailsHidden(user.notificationPreferences));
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
                            Title: push.title,
                            Body: push.body,
                            Data: {
                                route,
                                activityType: type,
                                activityId: id,
                                formattedAmount: push.formattedAmount,
                                description: push.description
                            },
                        },
                        // Configuration for Apple iOS devices
                        APNSMessage: {
                            Action: 'OPEN_APP',
                            Title: push.title,
                            Body: push.body,
                            Data: {
                                route,
                                activityType: type,
                                activityId: id,
                                formattedAmount: push.formattedAmount,
                                description: push.description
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

/**
 * The deal and the other side's name for a WhatsApp alert, read straight from the tables. Any failure just gives a
 * plainer alert: an alert is never held up or lost because these couldn't be read.
 */
async function alertContext(activity: any, userId: string): Promise<AlertContext> {
    const table = process.env.AGREEMENT_TABLE_NAME;
    if (!table || typeof activity.entityId !== 'string' || !activity.entityId) return {};
    try {
        const got = await ddbClient.send(new GetItemCommand({ TableName: table, Key: { id: { S: activity.entityId } },
            ProjectionExpression: '#f0, #f1, #f2, #f3, #f4, #f5, #f6, #f7, #f8, #f9', ExpressionAttributeNames: { '#f0': 'shortCode', '#f1': 'description', '#f2': 'amount', '#f3': 'senderId', '#f4': 'recipientId', '#f5': 'recipientAccountNumber', '#f6': 'recipientBankCode', '#f7': 'inspectionWindowSec', '#f8': 'category', '#f9': 'statusReason' } }));
        const deal = got.Item ? unmarshall(got.Item) : null;
        if (!deal || (deal.senderId !== userId && deal.recipientId !== userId)) return {};
        // The account number is only ever shown, as its last four digits, to the seller it belongs to.
        if (deal.recipientId !== userId) { delete deal.recipientAccountNumber; delete deal.recipientBankCode; }
        const otherId = deal.senderId === userId ? deal.recipientId : deal.senderId;
        let otherName = '';
        if (otherId) {
            const other = await ddbClient.send(new GetItemCommand({ TableName: process.env.USER_TABLE_NAME, Key: { id: { S: otherId } },
                ProjectionExpression: '#a, #b', ExpressionAttributeNames: { '#a': 'firstName', '#b': 'lastName' } }));
            const o = other.Item ? unmarshall(other.Item) : {};
            otherName = [o.firstName, o.lastName].filter((x: unknown) => typeof x === 'string' && x.trim()).join(' ');
        }
        return { deal, otherName };
    } catch (e) {
        logger.warn('WhatsApp alert details unavailable', { activityId: activity.id, error: String(e) });
        return {};
    }
}

/** One text to a guest buyer for this update, to the number on the deal. Nothing is sent if the deal isn't theirs. */
async function textGuest(activity: any, userId: string) {
    const table = process.env.AGREEMENT_TABLE_NAME, secret = process.env.HANDOVER_CODE_KEY;
    if (!table || !secret || typeof activity.entityId !== 'string' || !activity.entityId) return;
    const got = await ddbClient.send(new GetItemCommand({ TableName: table, Key: { id: { S: activity.entityId } },
        ProjectionExpression: '#a, #b, #c, #d', ExpressionAttributeNames: { '#a': 'id', '#b': 'shortCode', '#c': 'invitedPhone', '#d': 'senderId' } }));
    const deal = got.Item ? unmarshall(got.Item) : null;
    if (!deal || deal.senderId !== userId || !deal.invitedPhone || !deal.shortCode) return;
    const deliveryId = `${activity.id}:sms`;
    try {
        await ddbClient.send(new PutItemCommand({ TableName: process.env.DELIVERY_TABLE_NAME,
            Item: { id: { S: deliveryId }, activityId: { S: activity.id }, channel: { S: 'sms' }, status: { S: 'PENDING' }, createdAt: { S: new Date().toISOString() } },
            ConditionExpression: 'attribute_not_exists(id)' }));
    } catch (e: any) { if (e.name === 'ConditionalCheckFailedException') return; throw e; }
    const link = guestTrackLink(process.env.PUBLIC_WEB_BASE || 'https://cleerpayments.com', deal.shortCode, guestTrackKey(secret, deal.id, deal.invitedPhone));
    await getMessaging().sendSms(deal.invitedPhone, guestText(activity.heading, link));
    await ddbClient.send(new UpdateItemCommand({ TableName: process.env.DELIVERY_TABLE_NAME, Key: { id: { S: deliveryId } },
        UpdateExpression: 'SET #status = :sent', ExpressionAttributeNames: { '#status': 'status' }, ExpressionAttributeValues: { ':sent': { S: 'SENT' } } }));
}
