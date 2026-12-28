import { util } from '@aws-appsync/utils';
import { checkStatic } from '../../functions/shared/write-guard-rules';

export function request(_ctx: any) {
    return { payload: null };
}

export function response(ctx: any) {
    const sub = ctx.identity?.sub;
    if (sub) {
        if (ctx.info.fieldName === 'createUser') util.error('USE_PROFILE_GATEWAY', 'Unauthorized');
        // The app creates deals through clientWrite createAgreement, which also checks the account limit and that stages
        // add up to the total. A direct create skipped those, so it is closed to the app. Server functions skip this guard.
        if (ctx.info.fieldName === 'createAgreement') util.error('USE_CREATE_AGREEMENT_ACTION', 'Unauthorized');
        const reason = checkStatic(ctx.info.fieldName, ctx.args, sub);
        if (reason) util.error(reason, 'Unauthorized');
    }
    return {};
}
