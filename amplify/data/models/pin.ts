import { a } from "@aws-amplify/backend";

/** The user's money PIN: a salted scrypt hash, never the PIN. Written only by functions; only SUPER_ADMIN can read the row (and the hash is useless without the salt and pepper). */
export const UserPin = a.model({
  id: a.id().required(), // the user's sub
  hash: a.string().required(),
  attempts: a.integer(),
  lockedUntil: a.datetime(),
  updatedAt: a.datetime(),
}).identifier(['id']).authorization(allow => [allow.groups(['SUPER_ADMIN']).to(['read'])]).disableOperations(['subscriptions']);
