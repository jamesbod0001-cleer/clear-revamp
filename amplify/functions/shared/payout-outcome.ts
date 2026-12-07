// True only when the provider clearly refused, so a new attempt can't double-send.
// 5xx, 408, 409 and unreadable bodies may mean the money moved: those are left for a person.
const REFUSED_STATUSES = [400, 401, 403, 404, 422, 429];

export function isDefiniteFailure(httpStatus: number, body: { status?: string } | null): boolean {
    if (REFUSED_STATUSES.includes(httpStatus)) return true;
    return httpStatus >= 200 && httpStatus < 300 && body?.status === 'failed';
}
