/**
 * A provider that never answers. `fastTimeouts` swaps AbortSignal.timeout for one that fires at once, recording the
 * wait each call asked for, so a test proves a hung call is cut off without waiting the real seconds.
 */
export function fastTimeouts(t: { mock: { method: (o: any, k: string, f: any) => unknown } }) {
  const asked: number[] = [];
  t.mock.method(AbortSignal, 'timeout', (ms: number) => {
    asked.push(ms);
    const c = new AbortController();
    setTimeout(() => c.abort(new DOMException('The operation was aborted due to timeout', 'TimeoutError')), 5);
    return c.signal;
  });
  return asked;
}

/** Never resolves: rejects only when the request's signal aborts (and hangs for ever when there is no signal). */
export const hang = (init?: RequestInit) => new Promise<Response>((_, reject) => {
  init?.signal?.addEventListener('abort', () => reject(init.signal!.reason));
});
