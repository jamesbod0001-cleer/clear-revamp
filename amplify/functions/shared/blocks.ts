/**
 * Report and block (Chat-Scam board): one person blocks another. See models/block.ts for what a block does.
 */
import { fail } from './auth.utils';
import { listAll } from './list-all';

const blockId = (blocker: string, blocked: string) => `${blocker}_${blocked}`;

/** True when either person has blocked the other. */
export async function blockedEitherWay(client: any, a: string | null | undefined, b: string | null | undefined): Promise<boolean> {
  if (!a || !b || a === b) return false;
  const [x, y] = await Promise.all([client.models.UserBlock.get({ id: blockId(a, b) }), client.models.UserBlock.get({ id: blockId(b, a) })]);
  if (x.errors?.length || y.errors?.length) throw new Error('Block lookup failed');
  return !!(x.data || y.data);
}

/** Refuses a new deal between two people when either has blocked the other. The words never say who blocked whom. */
export async function assertNotBlocked(client: any, a: string | null | undefined, b: string | null | undefined) {
  if (await blockedEitherWay(client, a, b)) fail('BLOCKED', 'You can’t start a deal with this person on Cleer.');
}

/** Blocks the other person on one of the caller's deals (or a person id the caller has dealt with). */
export async function blockPerson(client: any, sub: string, p: { agreementId?: unknown; userId?: unknown }) {
  let other = typeof p.userId === 'string' ? p.userId : '';
  const agreementId = typeof p.agreementId === 'string' ? p.agreementId : null;
  if (agreementId) {
    const { data: a } = await client.models.Agreement.get({ id: agreementId });
    if (!a || !(a.participants ?? []).includes(sub)) fail('NOT_FOUND', 'We could not find that deal.');
    const others = (a.participants ?? []).filter((x: string) => x && x !== sub);
    if (!other) other = others[0] ?? '';
    if (!others.includes(other)) fail('NOT_FOUND', 'That person is not on this deal.');
  }
  if (!other || other === sub || other === 'SYSTEM') fail('INVALID', 'Choose who to block.');
  const id = blockId(sub, other);
  const seen = await client.models.UserBlock.get({ id });
  if (seen.data) return { ok: true, blocked: true };
  const { data: u } = await client.models.User.get({ id: other });
  if (!u && !agreementId) fail('NOT_FOUND', 'We could not find that person.');
  const name = u ? [u.firstName, u.lastName].filter(Boolean).join(' ').trim() : null;
  const made = await client.models.UserBlock.create({ id, blockerId: sub, blockedId: other, blockedName: name, agreementId, createdAt: new Date().toISOString() });
  if (made.errors?.length && !(await client.models.UserBlock.get({ id })).data) fail('BLOCK_FAILED', 'We couldn’t block this person. Try again.');
  return { ok: true, blocked: true };
}

export async function unblockPerson(client: any, sub: string, p: { userId?: unknown }) {
  const other = typeof p.userId === 'string' ? p.userId : '';
  if (!other) fail('INVALID', 'Choose who to unblock.');
  await client.models.UserBlock.delete({ id: blockId(sub, other) });
  return { ok: true, blocked: false };
}

export async function myBlocks(client: any, sub: string) {
  const rows = await listAll<any>(nextToken => client.models.UserBlock.blocksByBlocker({ blockerId: sub }, { sortDirection: 'DESC', nextToken }));
  return { blocks: rows.map(r => ({ userId: r.blockedId, name: r.blockedName ?? null, at: r.createdAt ?? null })) };
}

/**
 * Chat: a message between two people where one has blocked the other is removed as it arrives (the app hides it too).
 * Returns true when it was removed.
 */
export async function dropBlockedMessage(client: any, m: { id: string; senderId?: string; participants?: string[] }) {
  if (!m.senderId || m.senderId === 'SYSTEM') return false;
  for (const other of (m.participants ?? []).filter(x => x && x !== m.senderId)) {
    if (await blockedEitherWay(client, m.senderId, other)) {
      await client.models.AgreementMessage.delete({ id: m.id });
      return true;
    }
  }
  return false;
}
