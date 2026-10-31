import type { Schema } from "../../data/resource";
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/support-ai-agent';
import { Logger } from '@aws-lambda-powertools/logger';
import { describeLimit } from '../shared/limits';
import { listAll } from '../shared/list-all';
import { RULES } from '../shared/rules';
import { runAva } from '../shared/support-llm';
import { knowledgeFallback, retrieveSections } from '../shared/support-knowledge';
import { blockedInputResponse, evaluateUserMessage, redactSensitiveText, sanitizeSourceContext, scrubAssistantReply } from '../shared/support-guardrails';

const logger = new Logger({ serviceName: 'support-ai-agent' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const CLOSED = ['RELEASED', 'CANCELLED', 'REJECTED'];
const SAFE_REPLY = 'Let me connect you with our team.';

/** AVA: answers with the user's own records (read-only), never moves money, and hands over to a person when needed. */
export const handler: Schema["askSupportAgent"]["functionHandler"] = async (event) => {
  const { threadId, message } = event.arguments;
  const userId = (event.identity as any)?.sub as string;

  const { data: thread } = await client.models.SupportThread.get({ id: threadId });
  if (!thread || thread.userId !== userId) throw new Error('NOT_FOUND|Conversation not found.');
  const now = () => new Date().toISOString();
  const say = (text: string) => client.models.SupportMessage.create({ threadId, sender: 'AI', senderName: 'AVA', text, participants: thread.participants, createdAt: now() });

  const check = evaluateUserMessage(message);
  if (check.allowed === false && check.reason === 'empty') throw new Error('EMPTY|Type a message first.');
  const safe = check.allowed ? check.sanitized : message.slice(0, 2000);
  await client.models.SupportMessage.create({ threadId, sender: 'USER', text: safe, participants: thread.participants, createdAt: now() });
  if (thread.status === 'WAITING_HUMAN' || thread.status === 'HUMAN') return { reply: '', handoff: true, actions: [] }; // a person is on it

  if (check.allowed === false) {
    const reply = blockedInputResponse(check.reason as 'injection' | 'exfil');
    await say(reply);
    return { reply, handoff: false, actions: [] };
  }

  const past = await listAll<any>((nextToken) => client.models.SupportMessage.supportMessagesByThread({ threadId }, { sortDirection: 'DESC', limit: 200, nextToken }));
  const dayStart = new Date(Date.now() - 86_400_000).toISOString();
  if (past.filter((m) => m.sender === 'USER' && (m.createdAt ?? '') >= dayStart).length > RULES.support.maxMessagesPerDay) {
    const reply = 'You’ve reached today’s limit for AVA. Tap Talk to a person if you still need help.';
    await say(reply);
    return { reply, handoff: false, actions: [] };
  }

  // The app says where the user is. An agreement only counts if it's theirs.
  const rawContext = event.arguments.context;
  const context = sanitizeSourceContext(typeof rawContext === 'string' ? rawContext : rawContext ? JSON.stringify(rawContext) : null);
  const parsed = context ? JSON.parse(context) : {};
  let focus = '';
  if (parsed.agreementId) {
    const { data: a } = await client.models.Agreement.get({ id: parsed.agreementId });
    if (a && (a.participants ?? []).includes(userId)) focus = `Agreement open on screen: code ${a.shortCode}, status ${a.status}.`;
  }

  const history: { role: 'user' | 'assistant'; content: any }[] = [];
  for (const m of past.slice(0, 20).reverse()) {
    if (m.sender === 'SYSTEM') continue;
    const role = m.sender === 'USER' ? 'user' : 'assistant';
    if (history.length && history[history.length - 1].role === role) history[history.length - 1].content += '\n' + m.text;
    else if (history.length || role === 'user') history.push({ role, content: m.text });
  }
  if (!history.length) history.push({ role: 'user', content: safe });
  const knowledge = retrieveSections(safe).map((s) => `${s.title}: ${s.body}`).join('\n');
  const screen = typeof parsed.screen === 'string' ? `Screen: ${parsed.screen}.` : '';
  const last = history[history.length - 1];
  last.content = `<context>${[screen, focus].filter(Boolean).join(' ')}\nCleer facts:\n${knowledge}</context>\n\n${last.content}`;

  let handoff = false;
  const actions: string[] = [];
  const runTool = async (name: string, input: any): Promise<string> => {
    if (name === 'handoff_to_human') {
      handoff = true;
      await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN', subject: String(input?.reason ?? 'Support request').slice(0, 120), handoffSummary: String(input?.summary ?? '').slice(0, 600) });
      return 'Escalated. Tell the user a team member will join shortly.';
    }
    if (name === 'suggest_screen') {
      actions.push(String(input?.screen));
      return 'A button for that screen will show under your reply.';
    }
    if (name === 'get_my_account') {
      const { data: me } = await client.models.User.get({ id: userId });
      if (!me) return 'Account not found.';
      const limit = describeLimit(me);
      return JSON.stringify({ tier: limit.tier, remainingLimit: limit.remaining, level: me.level ?? null, accountStatus: me.accountStatus ?? 'ACTIVE' });
    }
    const mine = async () => {
      const [sent, received] = await Promise.all([
        listAll<any>((nextToken) => client.models.Agreement.list({ filter: { senderId: { eq: userId } }, limit: 200, nextToken })),
        listAll<any>((nextToken) => client.models.Agreement.list({ filter: { recipientId: { eq: userId } }, limit: 200, nextToken })),
      ]);
      return [...sent, ...received];
    };
    const summary = (a: any) => ({ code: a.shortCode, role: a.senderId === userId ? 'buyer' : 'seller', amount: a.amount, status: a.status, description: a.description });
    if (name === 'list_my_agreements') return redactSensitiveText(JSON.stringify((await mine()).filter((a) => !CLOSED.includes(a.status)).slice(0, 15).map(summary)));
    if (name === 'get_agreement') {
      const a = (await mine()).find((x) => x.shortCode === String(input?.code ?? '').trim().toUpperCase() || x.shortCode === input?.code);
      if (!a) return 'No agreement of yours has that code.';
      return redactSensitiveText(JSON.stringify({ ...summary(a), deliveryMethod: a.deliveryMethod, delivery: a.physicalDeliveryContext?.status, releaseEligibleAt: a.releaseEligibleAt, autoReleasePaused: !!a.autoReleaseBlocked, payoutHold: !!a.payoutHold, cancelRequest: a.cancelRequestStatus, payBy: a.payBy, acceptBy: a.acceptBy }));
    }
    return 'Unknown tool.';
  };

  let reply = '';
  try {
    const result = await runAva(history, runTool);
    if (result.refused) {
      handoff = true;
      await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN', subject: 'AVA couldn’t answer' });
    }
    reply = result.text ? scrubAssistantReply(result.text) : '';
  } catch (error) {
    // People still get an answer from the knowledge base; otherwise a person takes over.
    logger.error('SUPPORT_AI_FAILED', { threadId, error: String((error as Error)?.message ?? error) });
    reply = knowledgeFallback(safe) ?? '';
  }
  if (!reply) {
    handoff = true;
    await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN' });
    reply = SAFE_REPLY;
  }
  await say(reply);
  return { reply, handoff, actions: [...new Set(actions)] };
};
