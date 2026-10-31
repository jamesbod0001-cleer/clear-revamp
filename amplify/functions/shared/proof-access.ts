// Who may view a stored proof file: the person who uploaded it, or a party to the agreement it belongs to.

/** The uploader's identity folder, for keys like deliveries/<identityId>/... */
export const ownerFolderOf = (key: string) => (/^(deliveries|disputes)\/([^/]+)\//.exec(key)?.[2] ?? null);

/** The agreement named in the path, for keys like agreements/<id>/... */
export const agreementInPath = (key: string) => (/^agreements\/([^/]+)\//.exec(key)?.[1] ?? null);

export const isProofKey = (key: string) => /^(agreements|deliveries|disputes)\//.test(key) && !key.includes('..');

/** Finds the agreement a key was attached to. Only rows the server wrote count as attachment. */
export async function agreementForKey(client: any, key: string): Promise<string | null> {
    const inPath = agreementInPath(key);
    if (inPath) return inPath;
    const { data: evidence } = await client.models.DisputeEvidence.list({ filter: { key: { eq: key } } });
    if (evidence?.[0]?.agreementId) return evidence[0].agreementId;
    const { data: events } = await client.models.DeliveryEvent.list({ filter: { mediaKeys: { contains: key } } });
    return events?.[0]?.agreementId ?? null;
}
