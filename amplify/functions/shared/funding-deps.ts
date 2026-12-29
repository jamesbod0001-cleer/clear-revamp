import { listAll } from './list-all';
import { verifyCharge, listChargesByVirtualAccount } from './flutterwave.client';
import type { FundingDeps } from './funding-check';
import { fetchV3Charge, isV3Id } from './flutterwave-v3';

/** Wires the funding check to the data client and Flutterwave. Provider errors propagate, so callers fail closed. */
export function createFundingDeps(client: any, accessToken: string, businessEnv: string): FundingDeps {
    return {
        listSuccessfulTransactions: (agreementId) => listAll((nextToken) => client.models.Transaction.transactionsByAgreement(
            { agreementId },
            { filter: { status: { eq: 'SUCCESSFUL' } }, nextToken },
        )),
        listTransactionsByChargeId: (chargeId) => listAll((nextToken) => client.models.Transaction.transactionsByFlutterwaveId(
            { flutterwaveId: chargeId },
            { nextToken },
        )),
        fetchCharge: async (chargeId) => {
            if (isV3Id(chargeId)) return fetchV3Charge(chargeId);
            try {
                return (await verifyCharge(chargeId, accessToken, businessEnv))?.data ?? null;
            } catch (error) {
                // "No such charge" is an answer, and a forged id must be flagged. Outages still throw, so callers retry.
                if (/status 404/.test(String((error as Error).message))) return null;
                throw error;
            }
        },
        listVirtualAccountCharges: (virtualAccountId) => listChargesByVirtualAccount(virtualAccountId, accessToken, businessEnv),
    };
}

export function listPayouts(client: any, agreementId: string): Promise<any[]> {
    return listAll((nextToken) => client.models.Payout.payoutsByAgreement({ agreementId: agreementId }, { nextToken }));
}
