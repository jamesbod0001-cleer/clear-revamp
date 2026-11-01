import { runtime, util } from '@aws-appsync/utils';
import { checkAgreementUpdate } from '../../functions/shared/write-guard-rules';

export function request(ctx: any) {
    if (!ctx.identity?.sub) return runtime.earlyReturn({});
    return { operation: 'GetItem', key: util.dynamodb.toMapValues({ id: ctx.args.input.id }), consistentRead: true };
}

export function response(ctx: any) {
    if (ctx.error) util.error(ctx.error.message, ctx.error.type);
    if (ctx.identity?.sub && ctx.args.input.status === 'PROCESSING_RELEASE' && ctx.result?.status !== 'PROCESSING_RELEASE') util.error('REAUTH_REQUIRED', 'Unauthorized');
    const reason = checkAgreementUpdate(ctx.args.input, ctx.result, ctx.identity.sub);
    if (reason) util.error(reason, 'Unauthorized');
    return {};
}
