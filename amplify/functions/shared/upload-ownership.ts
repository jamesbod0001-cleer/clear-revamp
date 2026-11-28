import { fail } from './auth.utils';
/** Attachments may only introduce files uploaded in this caller's storage identity folder. */
export async function assertOwnUploads(client: any, userId: string, folder: 'disputes' | 'deliveries' | 'storefronts', keys: unknown) {
  if (keys == null) return;
  if (!Array.isArray(keys) || keys.length > 20) fail('INVALID_MEDIA_KEY');
  if (!keys.length) return;
  const user = await client.models.User.get({ id: userId });
  if (user.errors?.length || !user.data?.identityId) fail('NOT_FOUND');
  const prefix = `${folder}/${user.data.identityId}/`;
  for (const key of keys) {
    if (typeof key !== 'string' || key.length > 1024 || !key.startsWith(prefix) || key.length <= prefix.length || /[\\\x00-\x1f]/.test(key) || key.split('/').some(part => part === '..' || part === '.')) fail('INVALID_MEDIA_KEY', 'Use a file uploaded from your own account.');
  }
}

const badKey = (key: unknown) => typeof key !== 'string' || key.length > 1024 || /[\\\x00-\x1f]/.test(key) || key.split('/').some(part => part === '..' || part === '.');

/**
 * Listing photos and video must be the seller's own shop files, which buyers (even signed out) can open.
 * Older app versions saved listing photos under deliveries/{identity}/listing/, so those still pass.
 */
export async function assertListingMedia(client: any, userId: string, keys: unknown) {
  if (keys == null) return;
  if (!Array.isArray(keys) || keys.length > 12) fail('INVALID_MEDIA_KEY', 'Add up to 12 photos.');
  if (!keys.length) return;
  const user = await client.models.User.get({ id: userId });
  if (user.errors?.length || !user.data?.identityId) fail('NOT_FOUND');
  const own = [`storefronts/${user.data.identityId}/`, `deliveries/${user.data.identityId}/listing/`];
  for (const key of keys) {
    if (badKey(key) || !own.some(prefix => (key as string).startsWith(prefix) && (key as string).length > prefix.length)) {
      fail('INVALID_MEDIA_KEY', 'Use photos uploaded from your own account.');
    }
  }
}
