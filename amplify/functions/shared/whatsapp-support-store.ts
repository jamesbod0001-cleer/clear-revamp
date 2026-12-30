import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, GetCommand, PutCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { sendWhatsAppReply, whatsappSender } from './whatsapp-provider';
import type { WhatsAppImage, WhatsAppInteractive } from './termii-whatsapp';
import { waHash, waThreadId, waReplyId, requireWhatsAppReply, whatsappDeliveryRank, WHATSAPP_SEND_FUNDS_ACTOR, type WhatsAppInbound, type WhatsAppStatus } from './whatsapp-support';

type Row = Record<string, any>;
type Db = { send(command: any): Promise<any> };
const conflict = (e: any) => e?.name === 'ConditionalCheckFailedException' || e?.name === 'TransactionCanceledException';
const condition = (old: Row | undefined) => old ? { ConditionExpression: 'channelRevision = :r', ExpressionAttributeValues: { ':r': old.channelRevision } } : { ConditionExpression: 'attribute_not_exists(id)' };

/** Transactions keep message deduplication and queue state together; no financial account linking. */
export class WhatsAppSupportStore {
  constructor(private db: Db = DynamoDBDocumentClient.from(new DynamoDBClient({}), { marshallOptions: { removeUndefinedValues: true } }),
    private source: Record<string, string | undefined> = process.env,
    private deliver: (to: string, text: string, callback: string, source: Record<string, string | undefined>, interactive?: WhatsAppInteractive | WhatsAppImage) => Promise<{ messageId: string }> = sendWhatsAppReply, private clock = () => Date.now()) {}
  private table(kind: 'THREAD' | 'MESSAGE') {
    const name = this.source[`WHATSAPP_${kind}_TABLE`];
    if (!name) throw new Error('WHATSAPP_STORAGE_NOT_READY');
    return name;
  }
  private async get(kind: 'THREAD' | 'MESSAGE', id: string): Promise<Row | undefined> {
    return (await this.db.send(new GetCommand({ TableName: this.table(kind), Key: { id }, ConsistentRead: true }))).Item;
  }
  private put(kind: 'THREAD' | 'MESSAGE', row: Row, old?: Row) {
    return { Put: { TableName: this.table(kind), Item: row, ...condition(old) } };
  }
  /** Stores a customer's message once. `duplicate`: it was already stored (at `storedAt`), so nothing changed. */
  async inbound(m: WhatsAppInbound): Promise<{ duplicate: boolean; storedAt?: string }> {
    const id = `wain_${waHash(`${m.phoneId}:${m.id}`)}`, threadId = waThreadId(m.accountId, m.phoneId, m.address);
    for (let attempt = 0; attempt < 5; attempt++) {
      const stored = await this.get('MESSAGE', id);
      if (stored) return { duplicate: true, storedAt: String(stored.updatedAt ?? stored.createdAt ?? '') }; // Retries never reopen resolved threads.
      const old = await this.get('THREAD', threadId), now = new Date(this.clock()).toISOString();
      const fresh = !old || m.at >= old.lastInboundAt;
      const thread = { ...old, id: threadId, __typename: 'SupportThread', userId: old?.userId ?? 'external-whatsapp',
        channel: 'WHATSAPP', channelAddress: m.address, channelAccountId: m.accountId, channelPhoneNumberId: m.phoneId,
        channelRevision: (old?.channelRevision ?? 0) + 1, participants: [],
        subject: `WhatsApp · ${m.name}`, status: fresh && old?.status === 'RESOLVED' ? 'WAITING_HUMAN' : old?.status ?? 'WAITING_HUMAN',
        lastInboundAt: fresh ? m.at : old.lastInboundAt, createdAt: old?.createdAt ?? now, updatedAt: now,
        // A reopened conversation starts fresh: an old handoff to staff no longer keeps the assistant quiet.
        assistantHandoffAt: fresh && old?.status === 'RESOLVED' ? undefined : old?.assistantHandoffAt };
      const message = { id, __typename: 'SupportMessage', threadId, channel: 'WHATSAPP', channelAddress: m.address,
        channelPhoneNumberId: m.phoneId, channelRevision: 1, sender: 'USER', senderName: m.name, text: m.text,
        providerMessageId: m.id, participants: [], createdAt: m.at, updatedAt: now };
      try {
        await this.db.send(new TransactWriteCommand({ TransactItems: [this.put('MESSAGE', message), this.put('THREAD', thread, old)] })); return { duplicate: false };
      } catch (e) { if (!conflict(e)) throw e; }
    }
    throw new Error('WHATSAPP_INBOUND_RETRY');
  }
  async delivery(s: WhatsAppStatus) {
    for (let attempt = 0; attempt < 5; attempt++) {
      const old = await this.get('MESSAGE', s.id);
      if (!old || old.channel !== 'WHATSAPP' || old.sender !== 'ADMIN' || old.channelAddress !== s.address ||
          old.channelPhoneNumberId !== s.phoneId || (old.providerMessageId && old.providerMessageId !== s.providerId)) return;
      const rank = whatsappDeliveryRank[s.status];
      if ((old.deliveryRank ?? 0) >= rank) return; // Out-of-order receipts cannot regress READ/DELIVERED.
      const row = { ...old, providerMessageId: s.providerId, deliveryStatus: s.status, deliveryRank: rank,
        deliveryAt: s.at, channelRevision: old.channelRevision + 1, updatedAt: new Date(this.clock()).toISOString() };
      try { await this.db.send(new PutCommand({ TableName: this.table('MESSAGE'), Item: row, ...condition(old) })); return; }
      catch (e) { if (!conflict(e)) throw e; }
    }
    throw new Error('WHATSAPP_STATUS_RETRY');
  }
  async reply(input: { threadId: string; requestId: string; text: string; actor: string; name: string; resolve: boolean; interactive?: WhatsAppInteractive | WhatsAppImage }) {
    if (!/^wa_[a-f0-9]{64}$/.test(input.threadId) || !/^[a-f0-9]{32}$/.test(input.requestId) ||
        !input.text.trim() || input.text.length > 4096) throw new Error('Invalid WhatsApp reply.');
    const id = waReplyId(input.threadId, input.requestId);
    const existing = await this.get('MESSAGE', id);
    if (existing) return this.previous(existing, input);
    const original = await this.get('THREAD', input.threadId);
    requireWhatsAppReply(original, this.clock(), this.source);
    if (whatsappSender(this.source) !== original!.channelPhoneNumberId) throw new Error('WhatsApp sender mismatch.');
    const now = new Date(this.clock()).toISOString();
    const row: Row = { id, __typename: 'SupportMessage', threadId: input.threadId, sender: 'ADMIN', senderName: input.name,
      text: input.text, participants: [], channel: 'WHATSAPP', channelAddress: original!.channelAddress,
      channelPhoneNumberId: original!.channelPhoneNumberId, channelRevision: 1, requestActor: input.actor,
      deliveryStatus: 'PENDING', deliveryRank: 0, createdAt: now, updatedAt: now };
    try {
      await this.db.send(new TransactWriteCommand({ TransactItems: [this.put('MESSAGE', row), {
        ConditionCheck: { TableName: this.table('THREAD'), Key: { id: input.threadId }, ...condition(original) },
      }] }));
    } catch (e) {
      const previous = await this.get('MESSAGE', id);
      if (previous) return this.previous(previous, input);
      throw new Error('Conversation changed before sending. Refresh and try again.');
    }
    let accepted: { messageId: string };
    // A team member's message reads as theirs in the chat ("Ngozi · Cleer team"); the first one from them also says
    // they joined and how to get back to the menu. Only what is delivered changes: the inbox keeps the words they typed.
    const automated = input.actor === WHATSAPP_SEND_FUNDS_ACTOR || input.actor.startsWith('system:');
    const delivered = automated || input.interactive ? input.text : staffChatText(input.text, input.name, original!.assignedAdminId !== input.actor);
    try { accepted = await this.deliver(original!.channelAddress, delivered, id, this.source, input.interactive); }
    catch {
      await this.markUnknown(id);
      throw new Error('WhatsApp acceptance is unconfirmed. Check delivery status before sending another message; this request will not be sent twice.');
    }
    // No second provider call if persistence fails: retries read the durable attempt above.
    for (let attempt = 0; attempt < 5; attempt++) {
      const message = (await this.get('MESSAGE', id))!, thread = (await this.get('THREAD', input.threadId))!;
      if (message.providerMessageId && message.providerMessageId !== accepted.messageId) throw new Error('WHATSAPP_MESSAGE_ID_MISMATCH');
      const next = { ...message, providerMessageId: accepted.messageId, channelRevision: message.channelRevision + 1,
        deliveryStatus: message.deliveryRank > 1 ? message.deliveryStatus : 'ACCEPTED', deliveryRank: Math.max(message.deliveryRank ?? 0, 1), updatedAt: now };
      // System senders (Send Funds, the WhatsApp assistant) never take a conversation over from staff.
      const updated = { ...thread, ...(automated ? {} : {
        status: input.resolve && thread.channelRevision === original!.channelRevision ? 'RESOLVED' : 'HUMAN',
        assignedAdminId: input.actor, assignedAdminName: input.name,
        // When a team member last wrote, so a chat they stopped answering doesn't keep the assistant quiet for ever.
        staffRepliedAt: now,
      }), channelRevision: thread.channelRevision + 1, updatedAt: now };
      try {
        await this.db.send(new TransactWriteCommand({ TransactItems: [this.put('MESSAGE', next, message), this.put('THREAD', updated, thread)] }));
        return { message: 'WhatsApp reply accepted; delivery updates will appear in the conversation.', target: ['SupportThread', input.threadId] as [string, string] };
      } catch (e) { if (!conflict(e)) throw e; }
    }
    throw new Error('WhatsApp accepted the reply but inbox confirmation is pending. Refresh before sending again.');
  }
  private previous(row: Row, input: { actor: string; text: string; threadId: string }) {
    if (row.requestActor !== input.actor || row.text !== input.text || row.threadId !== input.threadId) throw new Error('Reply request does not match its original message.');
    if ((row.deliveryRank ?? 0) < 1) throw new Error('This reply is pending or unconfirmed. It will not be sent again. Check delivery status.');
    if (row.deliveryStatus === 'FAILED') throw new Error('WhatsApp reported delivery failure. Review the failed message before composing a new reply.');
    return { message: 'This WhatsApp reply was already accepted.', target: ['SupportThread', input.threadId] as [string, string] };
  }
  private async markUnknown(id: string) {
    const old = await this.get('MESSAGE', id);
    if (!old || old.deliveryRank > 0) return;
    try { await this.db.send(new PutCommand({ TableName: this.table('MESSAGE'), Item: { ...old, deliveryStatus: 'UNKNOWN',
      channelRevision: old.channelRevision + 1 }, ...condition(old) })); } catch (e) { if (!conflict(e)) throw e; }
  }
  async thread(threadId: string) { return this.get('THREAD', threadId); }
  /** The assistant marks a thread it is handling (AI) or hands it to staff (WAITING_HUMAN), and records the linked account. */
  async setAssistantState(threadId: string, status: 'AI' | 'WAITING_HUMAN', userId?: string, force = false) {
    for (let attempt = 0; attempt < 5; attempt++) {
      const old = await this.get('THREAD', threadId);
      if (!old || old.channel !== 'WHATSAPP') return;
      if (status === 'AI' && !force && (old.status === 'HUMAN' || old.status === 'WAITING_HUMAN' && old.assistantHandoffAt)) return;
      // The linked account is noted for staff only; participants stay empty so the thread never shows in the app.
      const linked = userId ? { userId } : {};
      try {
        await this.db.send(new PutCommand({ TableName: this.table('THREAD'), Item: { ...old, ...linked, status,
          assistantHandoffAt: status === 'WAITING_HUMAN' ? new Date(this.clock()).toISOString() : undefined,
          channelRevision: old.channelRevision + 1, updatedAt: new Date(this.clock()).toISOString() }, ...condition(old) })); return;
      } catch (e) { if (!conflict(e)) throw e; }
    }
  }
  async resolve(threadId: string, actor: string, name: string) {
    for (let attempt = 0; attempt < 5; attempt++) {
      const old = await this.get('THREAD', threadId);
      if (!old || old.channel !== 'WHATSAPP') throw new Error('Conversation not found.');
      try {
        await this.db.send(new PutCommand({ TableName: this.table('THREAD'), Item: { ...old, status: 'RESOLVED',
          assignedAdminId: actor, assignedAdminName: name, channelRevision: old.channelRevision + 1,
          updatedAt: new Date(this.clock()).toISOString() }, ...condition(old) })); return;
      } catch (e) { if (!conflict(e)) throw e; }
    }
    throw new Error('Conversation changed. Refresh before resolving it.');
  }
}

/**
 * How a team member's reply reads in WhatsApp (WA-Chat-Problem): their first name and "Cleer team" on top, and on the
 * first message from them in this chat, a line saying they joined and the MENU hint. Falls back to the plain text when
 * the name is unusable or the result would be too long for WhatsApp.
 */
export function staffChatText(text: string, name: string, joined: boolean) {
  const first = String(name ?? '').trim().split(/\s+/)[0]?.replace(/[^\p{L}'-]/gu, '').slice(0, 30) ?? '';
  if (!first) return text;
  const out = [joined ? `_${first} from the Cleer team joined_\n` : '', `*${first} · Cleer team*`, text,
    joined ? '\n_Type MENU to go back to the Cleer menu_' : ''].filter(Boolean).join('\n');
  return out.length <= 4096 ? out : text;
}
