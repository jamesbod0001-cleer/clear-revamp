import { defineStorage } from '@aws-amplify/backend';

// Functions get S3 access via IAM in backend.ts (avoids a data↔storage stack cycle). Staff read files through adminQuery.
// LOCK_CLIENT_ACCESS: once installed apps have updated, proof files are only readable through server-issued links.
// LOCK_PROOF_FILES closes only the file reads (no effect on card entry), for sites where every client already uses the links.
const locked = process.env.LOCK_CLIENT_ACCESS === 'true' || process.env.LOCK_PROOF_FILES === 'true';

export const storage = defineStorage({
  name: 'cleerVault',
  access: (allow) => ({
    'public/users/{entity_id}/*': [
      allow.authenticated.to(['read']),
      allow.entity('identity').to(['read', 'write', 'delete']),
    ],
    // Older app versions uploaded deal photos here, where any customer could write. Current versions use the
    // uploader's own deliveries/ and disputes/ folders, so a locked site gives the app no access to this folder.
    // Files already here still open through server links.
    ...(locked ? {} : { 'agreements/*': [allow.authenticated.to(['read', 'write'])] }),
    // v5 — selfies + ID docs: write-only for the owner, never listable by other users.
    'kyc/{entity_id}/*': [
      allow.entity('identity').to(['write']),
    ],
    'kyb/{entity_id}/*': [
      allow.entity('identity').to(['read', 'write']),
    ],
    // Delivery proof (packing photos/video, waybills, handover photos). Functions validate the agreement prefix.
    'deliveries/{entity_id}/*': locked ? [allow.entity('identity').to(['read', 'write'])] : [
      allow.entity('identity').to(['read', 'write']),
      allow.authenticated.to(['read']),
    ],
    'disputes/{entity_id}/*': locked ? [allow.entity('identity').to(['read', 'write'])] : [
      allow.entity('identity').to(['read', 'write']),
      allow.authenticated.to(['read']),
    ],
    'storefronts/{entity_id}/*': [
      allow.guest.to(['read']),
      allow.authenticated.to(['read']),
      allow.entity('identity').to(['read', 'write', 'delete']),
    ],
  }),
});
