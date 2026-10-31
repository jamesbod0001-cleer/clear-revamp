import { listAll } from './list-all';
import { verifyCharge, listChargesByVirtualAccount } from './flutterwave.client';
import type { FundingDeps } from './funding-check';

/** Wires the funding check to the data client and Flutterwave. Provider errors propagate, so callers fail closed. */
export function createFundingDeps(client: any, accessToken: string, businessEnv: string): FundingDeps {
    return {
        listSuccessfulTransactions: (agreementId) => listAll((nextToken) => client.models.Transaction.list({
            filter: { agreementId: { eq: agreementId }, status: { eq: 'SUCCESSFUL' } },
            nextToken,
        })),
        listTransactionsByChargeId: (chargeId) => listAll((nextToken) => client.models.Transaction.transactionsByFlutterwaveId(
            { flutterwaveId: chargeId },
            { nextToken },
        )),
        fetchCharge: async (chargeId) => (await verifyCharge(chargeId, accessToken, businessEnv))?.data ?? null,
        listVirtualAccountCharges: (virtualAccountId) => listChargesByVirtualAccount(virtualAccountId, accessToken, businessEnv),
    };
}

export function listPayouts(client: any, agreementId: string): Promise<any[]> {
    return listAll((nextToken) => client.models.Payout.list({ filter: { agreementId: { eq: agreementId } }, nextToken }));
}
