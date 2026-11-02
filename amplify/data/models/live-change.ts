import { a } from '@aws-amplify/backend';

// Invalidation metadata only. Clients must re-read records through their normal permissions.
export const LiveChange = a.model({
  kind: a.string().required(), entityId: a.string().required(), agreementId: a.id(),
  participants: a.string().array(), expiresAt: a.integer().required(), createdAt: a.datetime(),
}).authorization(allow => [
  allow.ownersDefinedIn('participants').identityClaim('sub').to(['read']),
  allow.groups(['ADMIN']).to(['read']),
]);
