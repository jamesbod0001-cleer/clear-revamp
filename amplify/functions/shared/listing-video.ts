import { S3Client, HeadObjectCommand } from '@aws-sdk/client-s3';
import { assertOwnUploads } from './upload-ownership';

const fail = (code: string, msg?: string): never => { const e = new Error(msg ? `${code}|${msg}` : code); e.name = code; throw e; };
export const VIDEO_MAX_BYTES = 30 * 1024 * 1024;

type Head = (key: string) => Promise<{ size?: number; type?: string } | null>;
const s3 = new S3Client({});
const headObject: Head = async key => {
  try {
    const r = await s3.send(new HeadObjectCommand({ Bucket: process.env.VAULT_BUCKET, Key: key }));
    return { size: r.ContentLength, type: r.ContentType };
  } catch {
    return null;
  }
};

/** A listing video: the seller's own upload in their shop folder, a video file, at most 30 MB. null clears it. */
export async function checkListingVideo(client: any, sub: string, key: unknown, head: Head = headObject): Promise<string | null> {
  if (key == null || key === '') return null;
  await assertOwnUploads(client, sub, 'storefronts', [key]);
  const meta = await head(key as string);
  if (!meta) fail('VIDEO_NOT_FOUND', 'The video didn’t finish uploading. Try again.');
  // Browsers sometimes upload without a type (stored as binary); then the file name must be a video's.
  const type = String(meta!.type ?? '');
  const generic = !type || type === 'binary/octet-stream' || type === 'application/octet-stream';
  if (!type.startsWith('video/') && !(generic && /\.(mp4|mov|webm|m4v)$/i.test(key as string))) fail('INVALID_VIDEO', 'Choose a video file.');
  if (!Number.isFinite(meta!.size) || meta!.size! > VIDEO_MAX_BYTES) fail('VIDEO_TOO_LARGE', 'Keep the video under 30 MB, about a minute.');
  return key as string;
}
