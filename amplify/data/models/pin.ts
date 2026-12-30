import { a } from "@aws-amplify/backend";
import { serverOnly } from '../server-only';

/** The user's money PIN: a salted scrypt hash, never the PIN. Written and read only by functions: no customer or staff member can read the row (and the hash is useless without the salt and pepper). */
export const UserPin = a.model({
  id: a.id().required(), // the user's sub
  hash: a.string().required(),
  attempts: a.integer(),
  lockedUntil: a.datetime(),
  updatedAt: a.datetime(),
}).identifier(['id']).authorization(serverOnly).disableOperations(['subscriptions']);
