import { a } from "@aws-amplify/backend";
import { serverOnly } from '../server-only';

/**
 * A phone's IMEI or a car's VIN the seller recorded on a deal, keyed by the deal id. No lookup or blacklist check:
 * it is a record the buyer checks at handover and staff match in a dispute (shared/item-identity.ts).
 * Clients never write it directly: the seller sets it through clientWrite before the deal is paid, the buyer answers
 * "Matches" / "Doesn't match" once it is paid, and both read it through clientWrite. Staff read it.
 */
export const ItemIdentity = a.model({
  id: a.id().required(),          // the deal (Agreement) id
  kind: a.string().required(),    // IMEI | VIN
  value: a.string().required(),
  value2: a.string(),             // a dual-SIM phone's second IMEI
  enteredById: a.id().required(),
  enteredAt: a.datetime().required(),
  buyerCheck: a.string(),         // MATCHES | MISMATCH
  buyerCheckedAt: a.datetime(),
}).identifier(['id']).authorization(serverOnly).disableOperations(['subscriptions']);
