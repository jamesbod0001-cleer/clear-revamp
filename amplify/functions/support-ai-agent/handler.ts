import type { Schema } from "../../data/resource";
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/support-ai-agent';

const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

/**
 * Ada — Cleer's AI support agent.
 * - Answers with the user's own agreements as context (read-only tools).
 * - Never moves money; for releases/refunds it explains how and links to the screen.
 * - Hands off to a human (status → WAITING_HUMAN) when asked, on fraud/anger, or when unsure.
 * Model: Claude via the Anthropic Messages API. Keep replies short (mobile chat).
 */
const SYSTEM = `You are Ada, the friendly support agent inside Cleer, a Nigerian escrow payments app.
Reply in 1-3 short sentences, plain English, warm, no markdown.
Facts: buyers pay into escrow; sellers see funds but cannot access them until the buyer releases.
2% Flutterwave gateway fee; Cleer service fee is currently free. Physical goods: the buyer has 24h after proof of delivery to report a problem (perishables 2h; in-person handovers release instantly when the buyer gives the handover code, so inspect first); if nothing is reported funds release automatically and can't be reversed. Reminders at 12h, 4h and 1h left. Account limits: ₦10,000 phone-only (legacy), ₦1,000,000 ID verified (NIN or BVN + selfie), ₦20,000,000 registered business. Users abroad sign up with a foreign number, get codes by WhatsApp or email, and verify a Nigerian bank with a ₦50 transfer. Cleer Wallet is coming soon; payouts go to the verified bank.
Disputes: funds stay locked, the other party has 48h to respond, Cleer decides within 72h.
Cancelling: on buyer-created agreements the seller accepts first (72h), then the buyer has 48h to pay; either side can cancel before payment and nothing is charged. After payment, one side asks to cancel and the other has 24h to agree, otherwise Cleer decides; once the item is on its way the buyer must report a problem instead. Agreed cancellations over ₦50,000 are checked by Cleer first. If nothing is sent by the delivery date (or 5 days after payment), the buyer can cancel 48h later for a full refund.
Refunds: back to the method used (transfer/USSD/OPay within 24h, cards 3–7 working days). The 2% payment fee isn't refundable when the buyer cancels by choice or both agree; when the seller is at fault (didn't deliver, lost the dispute, banned item) the buyer gets the fee back too.
Payouts go to the verified payout bank within minutes. Payment methods: card, bank transfer, USSD, OPay.
Referrals: ₦1,000 when a friend completes a ₦10,000+ transaction; the friend gets ₦500 off.
Never promise refunds or move money. Use the tools to look up the user's agreements.
If the user wants a human, is angry, reports fraud, or you cannot resolve it, call handoff_to_human.`;

export const handler: Schema["askSupportAgent"]["functionHandler"] = async (event) => {
  const { threadId, message } = event.arguments;
  const userId = (event.identity as any)?.sub as string;

  const { data: thread } = await client.models.SupportThread.get({ id: threadId });
  if (!thread || thread.userId !== userId) throw new Error('NOT_FOUND|Conversation not found.');
  const now = () => new Date().toISOString();
  await client.models.SupportMessage.create({ threadId, sender: 'USER', text: message.slice(0, 2000), participants: thread.participants, createdAt: now() });
  if (thread.status === 'WAITING_HUMAN' || thread.status === 'HUMAN') return { reply: '', handoff: true }; // a person is handling it
  const { data: past } = await client.models.SupportMessage.supportMessagesByThread({ threadId }, { sortDirection: 'DESC', limit: 21 });
  const history: { role: "user" | "assistant"; content: any }[] = [];
  for (const m of past.reverse()) {
    if (m.sender === 'SYSTEM') continue;
    const role = m.sender === 'USER' ? 'user' : 'assistant';
    if (history.length && history[history.length - 1].role === role) history[history.length - 1].content += '\n' + m.text;
    else history.push({ role, content: m.text });
  }
  if (!history.length || history[0].role !== 'user') history.unshift({ role: 'user', content: message });

  const tools = [
    {
      name: "list_my_agreements",
      description: "List the user's open agreements with status, amount, counterparty and deadlines.",
      input_schema: { type: "object", properties: {} },
    },
    {
      name: "handoff_to_human",
      description: "Escalate this conversation to a human Cleer support agent.",
      input_schema: { type: "object", properties: { reason: { type: "string" } }, required: ["reason"] },
    },
  ];

  let handoff = false;
  let reply = "";
  for (let i = 0; i < 4; i++) {
    const res = await fetch("https://api.anthropic.com/v1/messages", {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-api-key": process.env.ANTHROPIC_API_KEY!,
        "anthropic-version": "2023-06-01",
      },
      body: JSON.stringify({ model: "claude-haiku-4-5", max_tokens: 400, system: SYSTEM, tools, messages: history }),
    });
    const data: any = await res.json();
    history.push({ role: "assistant", content: data.content });
    const toolUses = (data.content || []).filter((c: any) => c.type === "tool_use");
    reply = (data.content || []).filter((c: any) => c.type === "text").map((c: any) => c.text).join(" ").trim() || reply;
    if (!toolUses.length) break;

    const results = [];
    for (const t of toolUses) {
      if (t.name === "handoff_to_human") {
        handoff = true;
        await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN', subject: String(t.input?.reason ?? thread.subject ?? 'Escalated').slice(0, 120) });
        results.push({ type: "tool_result", tool_use_id: t.id, content: "Escalated. Tell the user a team member will join shortly." });
      } else if (t.name === "list_my_agreements") {
        const [s, r] = await Promise.all([
          client.models.Agreement.list({ filter: { senderId: { eq: userId } }, limit: 100 }),
          client.models.Agreement.list({ filter: { recipientId: { eq: userId } }, limit: 100 }),
        ]);
        const open = [...s.data, ...r.data].filter(a => !['RELEASED', 'CANCELLED', 'REJECTED'].includes(a.status ?? '')).slice(0, 15)
          .map(a => ({ code: a.shortCode, role: a.senderId === userId ? 'buyer' : 'seller', amount: a.amount, status: a.status, description: a.description, releaseEligibleAt: a.releaseEligibleAt, autoReleaseBlocked: a.autoReleaseBlocked, delivery: a.deliveryMethod }));
        results.push({ type: "tool_result", tool_use_id: t.id, content: JSON.stringify(open) });
      }
    }
    history.push({ role: "user", content: results as any });
  }

  const finalReply = reply || 'Let me connect you with our team.';
  await client.models.SupportMessage.create({ threadId, sender: 'AI', senderName: 'Ada', text: finalReply, participants: thread.participants, createdAt: now() });
  if (!reply) await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN' });
  return { reply: finalReply, handoff: handoff || !reply };
};
