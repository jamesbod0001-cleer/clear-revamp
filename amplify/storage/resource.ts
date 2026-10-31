import { defineStorage } from '@aws-amplify/backend';

// Functions get S3 access via IAM in backend.ts (avoids a data↔storage stack cycle).
export const storage = defineStorage({
  name: 'cleerVault',
  access: (allow) => ({
    'public/users/{entity_id}/*': [
      allow.guest.to(['read']),
      allow.authenticated.to(['read']),
      allow.entity('identity').to(['read', 'write', 'delete']),
    ],
    'agreements/*': [
      allow.authenticated.to(['read', 'write']),
      allow.groups(['ADMIN']).to(['read']),
    ],
    // v5 — selfies + ID docs: write-only for the owner, never listable by other users.
    'kyc/{entity_id}/*': [
      allow.entity('identity').to(['write']),
      allow.groups(['ADMIN']).to(['read']),
    ],
    'kyb/{entity_id}/*': [
      allow.entity('identity').to(['read', 'write']),
      allow.groups(['ADMIN']).to(['read']),
    ],
    // Delivery proof (packing photos/video, waybills, handover photos). Functions validate the agreement prefix.
    'deliveries/{entity_id}/*': [
      allow.entity('identity').to(['read', 'write']),
      allow.authenticated.to(['read']),
      allow.groups(['ADMIN']).to(['read']),
    ],
    'disputes/{entity_id}/*': [
      allow.entity('identity').to(['read', 'write']),
      allow.authenticated.to(['read']),
      allow.groups(['ADMIN']).to(['read', 'write']),
    ],
    'storefronts/{entity_id}/*': [
      allow.guest.to(['read']),
      allow.authenticated.to(['read']),
      allow.entity('identity').to(['read', 'write', 'delete']),
    ],
  }),
});
