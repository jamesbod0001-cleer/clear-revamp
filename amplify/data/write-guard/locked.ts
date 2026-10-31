import { util } from '@aws-appsync/utils';

export function request(_ctx: any) {
    return { payload: null };
}

export function response(ctx: any) {
    if (ctx.identity?.sub) util.error('UPDATE_REQUIRED', 'Unauthorized');
    return {};
}
