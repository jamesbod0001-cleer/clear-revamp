/**
 * Runs `fn` over `items` with at most `limit` calls in flight, keeping the order of the results. For reads that don't
 * depend on each other (a page of deals, the people on them): one after another each costs a full round trip, all at
 * once can trip the data API's throttling. The first error rejects, as a loop would.
 */
export async function mapLimit<T, R>(items: readonly T[], limit: number, fn: (item: T, index: number) => Promise<R>): Promise<R[]> {
  const out = new Array<R>(items.length);
  let next = 0;
  const worker = async () => {
    while (next < items.length) {
      const i = next++;
      out[i] = await fn(items[i], i);
    }
  };
  await Promise.all(Array.from({ length: Math.max(1, Math.min(limit, items.length)) }, worker));
  return out;
}
