import { hashHandoverCode, handoverCodeMatches } from './proof-chain';

export const MAX_CODE_ATTEMPTS = 5;

export async function setHandoverCode(client: any, shipmentId: string, code: string, key: string) {
    const hash = hashHandoverCode(code, key);
    const { data: existing } = await client.models.HandoverCode.get({ id: shipmentId });
    const write = existing ? client.models.HandoverCode.update : client.models.HandoverCode.create;
    const { errors } = await write({ id: shipmentId, hash, attempts: 0 });
    if (errors?.length) throw new Error('Could not store handover code');
}

export type CodeCheck = 'OK' | 'WRONG' | 'LOCKED';

/** Counts wrong tries against the shipment. Older shipments keep their hash on the shipment row. */
export async function checkHandoverCode(client: any, shipment: { id: string; handoverCodeHash?: string | null }, input: string, key: string): Promise<CodeCheck> {
    const { data: row } = await client.models.HandoverCode.get({ id: shipment.id });
    const attempts = row?.attempts ?? 0;
    if (attempts >= MAX_CODE_ATTEMPTS) return 'LOCKED';
    if (handoverCodeMatches(input, row?.hash ?? shipment.handoverCodeHash, key)) return 'OK';
    if (row) await client.models.HandoverCode.update({ id: shipment.id, attempts: attempts + 1 });
    return 'WRONG';
}
