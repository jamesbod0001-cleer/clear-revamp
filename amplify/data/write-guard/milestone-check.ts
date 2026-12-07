import { runtime, util } from '@aws-appsync/utils';
import { checkMilestoneUpdate } from '../../functions/shared/write-guard-rules';

export function request(ctx: any) {
    if (!ctx.identity?.sub) return runtime.earlyReturn({});
    const agreementId = ctx.stash.guardMilestone?.agreementId;
    if (!agreementId) util.error('NOT_FOUND', 'Unauthorized');
    return { operation: 'GetItem', key: util.dynamodb.toMapValues({ id: agreementId }), consistentRead: true };
}

export function response(ctx: any) {
    if (ctx.identity?.sub && ctx.args.input.status === 'PROCESSING_RELEASE') util.error('REAUTH_REQUIRED', 'Unauthorized');
    if (ctx.error) util.error(ctx.error.message, ctx.error.type);
    const reason = checkMilestoneUpdate(ctx.args.input, ctx.stash.guardMilestone, ctx.result, ctx.identity.sub);
    if (reason) util.error(reason, 'Unauthorized');
    return {};
}
