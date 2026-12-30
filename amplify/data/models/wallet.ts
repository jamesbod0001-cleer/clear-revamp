import { a } from "@aws-amplify/backend";
import { serverOnly } from '../server-only';

/** Append-only double-entry ledger. Written only by functions; no client can read or change it directly. */
export const WalletLedgerLine = a.model({
  id: a.id().required(), // postingId:lineNumber, so a posting can only happen once
  postingId: a.string().required(),
  accountId: a.string().required(), // USER:<sub> or a Cleer system account
  direction: a.enum(['DEBIT', 'CREDIT']),
  amountKobo: a.integer().required(),
  memo: a.string(),
  createdAt: a.datetime(),
}).identifier(['id']).authorization(serverOnly).disableOperations(['subscriptions']);
