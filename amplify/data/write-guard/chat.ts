import { runtime, util } from '@aws-appsync/utils';
import { canSendChat } from '../../functions/shared/chat-policy';
export function request(ctx: any) {
  if (!ctx.identity?.sub) return runtime.earlyReturn({});
  return { operation: 'GetItem', key: util.dynamodb.toMapValues({ id: ctx.args.input.agreementId }), consistentRead: true };
}
export function response(ctx: any) {
  if (ctx.error) util.error(ctx.error.message, ctx.error.type);
  if (!ctx.identity?.sub) return {};
  const a = ctx.result, input = ctx.args.input, sub = ctx.identity.sub;
  if (!a || !(a.participants || []).includes(sub) || input.senderId !== sub) util.error('NOT_FOUND', 'Unauthorized');
  if (!canSendChat(a)) util.error('CHAT_LOCKED|Chat opens after both parties accept the agreement.', 'Unauthorized');
  if (!['TEXT', 'PHOTO'].includes(input.kind) || input.flagged || input.flagReason) util.error('INVALID_MESSAGE', 'Unauthorized');
  const participants = input.participants || [];
  if (participants.length !== a.participants.length || participants.some((id: string) => !a.participants.includes(id)) || a.participants.some((id: string) => !participants.includes(id))) util.error('INVALID_PARTICIPANTS', 'Unauthorized');
  return {};
}
