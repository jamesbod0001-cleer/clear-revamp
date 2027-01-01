// Who may view a stored proof file: the person who uploaded it, or a party to the agreement it belongs to.

/** The uploader's identity folder, for keys like deliveries/<identityId>/... */
export const ownerFolderOf = (key: string) => (/^(deliveries|disputes)\/([^/]+)\//.exec(key)?.[2] ?? null);

/** The agreement named in the path, for keys like agreements/<id>/... */
export const agreementInPath = (key: string) => (/^agreements\/([^/]+)\//.exec(key)?.[1] ?? null);

/**
 * deliveries/<identityId>/<agreementId>/... : a file one party put in their own folder for one deal.
 * Only the folder's owner can write there, so the other party to that deal may open it.
 */
export async function partyUploadForDeal(client: any, key: string, viewerId: string): Promise<boolean> {
    const m = /^(deliveries|disputes)\/([^/]+)\/([^/]+)\/./.exec(key);
    if (!m) return false;
    const { data: a } = await client.models.Agreement.get({ id: m[3] });
    const parties: string[] = (a?.participants ?? []).filter((id: unknown) => typeof id === 'string');
    if (!a || !parties.includes(viewerId)) return false;
    // A deal has two or three parties: read together rather than one after another.
    const people = await Promise.all(parties.map(id => client.models.User.get({ id }).then((r: any) => r.data)));
    return people.some(u => u?.identityId === m[2]);
}

export const isProofKey = (key: string) => /^(agreements|deliveries|disputes)\//.test(key) && !key.includes('..');

/** Finds the agreement a key was attached to. Only rows the server wrote count as attachment. */
export async function agreementForKey(client: any, key: string): Promise<string | null> {
    const inPath = agreementInPath(key);
    if (inPath) return inPath;
    // A filtered list reads one page of the table at a time, so keep going until the row turns up.
    const first = async (model: any, filter: any) => {
        let nextToken: string | null | undefined;
        for (let page = 0; page < 200; page++) {
            const r = await model.list({ filter, limit: 1000, nextToken });
            if (r.data?.[0]?.agreementId) return r.data[0].agreementId as string;
            nextToken = r.nextToken;
            if (!nextToken) break;
        }
        return null;
    };
    return (await first(client.models.DisputeEvidence, { key: { eq: key } }))
        ?? (await first(client.models.DeliveryEvent, { mediaKeys: { contains: key } }));
}
