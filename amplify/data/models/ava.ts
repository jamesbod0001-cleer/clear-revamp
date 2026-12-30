import { a } from '@aws-amplify/backend';
import { serverOnly } from '../server-only';
// Backend-only rate budget; no customer CRUD access. Expired slots are removed by TTL.
export const AvaRequest = a.model({
  userDay: a.string().required(), createdAt: a.datetime(), expiresAt: a.integer(),
}).secondaryIndexes(index => [index('userDay').queryField('avaRequestsByUserDay')])
  .authorization(serverOnly);
