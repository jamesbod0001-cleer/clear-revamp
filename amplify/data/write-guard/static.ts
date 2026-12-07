import { util } from '@aws-appsync/utils';
import { checkStatic } from '../../functions/shared/write-guard-rules';

export function request(_ctx: any) {
    return { payload: null };
}

export function response(ctx: any) {
    const sub = ctx.identity?.sub;
    if (sub) {
        if (ctx.info.fieldName === 'createUser') util.error('USE_PROFILE_GATEWAY', 'Unauthorized');
        const reason = checkStatic(ctx.info.fieldName, ctx.args, sub);
        if (reason) util.error(reason, 'Unauthorized');
    }
    return {};
}
