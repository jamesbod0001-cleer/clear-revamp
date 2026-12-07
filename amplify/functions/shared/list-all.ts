// Filtered list() calls return one scan page at a time, so a single call can miss matching rows.
export async function listAll<T>(
    fetchPage: (nextToken?: string | null) => Promise<{ data?: T[] | null; errors?: unknown; nextToken?: string | null }>
): Promise<T[]> {
    const items: T[] = [];
    let nextToken: string | null | undefined = undefined;
    do {
        const page: { data?: T[] | null; errors?: unknown; nextToken?: string | null } = await fetchPage(nextToken);
        if (page.errors) throw new Error(`List failed: ${JSON.stringify(page.errors)}`);
        items.push(...(page.data ?? []));
        nextToken = page.nextToken;
    } while (nextToken);
    return items;
}
