/** Runs every item even when some fail, then reports the failures together: one bad record must not stop the rest. */
export async function eachSafely<T>(items: T[], what: string, run: (item: T) => Promise<unknown>): Promise<void> {
    const failures: unknown[] = [];
    for (const item of items) {
        try { await run(item); } catch (error) { failures.push(error); }
    }
    if (failures.length) throw new AggregateError(failures, `${failures.length} of ${items.length} ${what} failed`);
}
