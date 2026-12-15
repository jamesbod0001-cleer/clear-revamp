import { chooseAiModel } from '../shared/ai-cost-controls';
import { redactAdmin } from '../shared/admin-redaction';
import { caller, fail } from '../shared/auth.utils';
import { claimAvaRequest } from '../shared/ava-usage';
import { validateAvaPrompt, runAvaAgent } from '../shared/ava-agents';
import type { Schema } from "../../data/resource";
import { Amplify } from 'aws-amplify';
import { generateClient } from 'aws-amplify/data';
import { getAmplifyDataClientConfig } from '@aws-amplify/backend/function/runtime';
import { env } from '$amplify/env/support-ai-agent';
import { Logger } from '@aws-lambda-powertools/logger';
import { describeLimit } from '../shared/limits';
import { RULES } from '../shared/rules';
import { runAva } from '../shared/support-llm';
import { handoverContext, statusAfterAva, supportResponder } from '../shared/support-routing';
import { knowledgeFallback, retrieveSections } from '../shared/support-knowledge';
import { blockedInputResponse, evaluateUserMessage, redactSensitiveText, sanitizeSourceContext, scrubAssistantReply, GUARDRAIL_OUTPUT_BLOCKED } from '../shared/support-guardrails';
import { dealsFor } from '../shared/wa-bot/deals';
import { avaProductSearch } from '../shared/ava-product-search';

const logger = new Logger({ serviceName: 'support-ai-agent' });
const { resourceConfig, libraryOptions } = await getAmplifyDataClientConfig(env);
Amplify.configure(resourceConfig, libraryOptions);
const client = generateClient<Schema>();

const CLOSED = ['RELEASED', 'CANCELLED', 'REJECTED'];
const SAFE_REPLY = 'Let me connect you with our team. They’ll reply in this chat.';
const UNAVAILABLE_REPLY = 'Ava is unavailable right now. I’ve passed your message to our team, who will reply here. You can also try again in a moment.';

/** AVA: answers with the user's own records (read-only), never moves money, and hands over to a person when needed. */
export const handler = async (event: any) => {
  const { sub: authenticatedUser } = caller(event);
  // Amplify passes the operation as event.fieldName. Reading event.info.fieldName (always empty) sent every
  // draft request down the chat path, which failed with "Use up to 2,000 characters".
  if ((event.fieldName ?? event.info?.fieldName) === 'askAvaAgent') {
    const request = validateAvaPrompt(event.arguments.agent, event.arguments.prompt);
    await claimAvaRequest(client, `customer:${authenticatedUser}`);
    return runAvaAgent(request.agent, request.prompt, { policy: { paymentGatewayFeeRate_chargedByProviderNotCleer: RULES.fees.gatewayRate, cleerServiceFeeRate: RULES.fees.cleerServiceRate, standardInspectionHours: RULES.inspection.standardMs / 3600000, milestoneDealsOnly_releaseIfBuyerSilentHours: RULES.inspection.milestoneSilenceMs / 3600000, note: 'One-time deals release when the buyer confirms or when the inspection window after proof of delivery ends with no problem reported. The buyer-silence rule applies only to milestone deals. The app determines applicable inspection and release rules; a draft cannot override them.' } });
  }
  const { threadId, message } = event.arguments;
  if (typeof message !== 'string' || message.length > 2000) fail('INVALID_PROMPT', 'Use up to 2,000 characters.');
  const userId = authenticatedUser;

  const { data: thread } = await client.models.SupportThread.get({ id: threadId });
  if (!thread || thread.userId !== userId || thread.channel === 'WHATSAPP') throw new Error('NOT_FOUND|Conversation not found.');
  const now = () => new Date().toISOString();
  const say = async (text: string) => {
    const saved = await client.models.SupportMessage.create({ threadId, sender: 'AI', senderName: 'Ava', text, participants: thread.participants, createdAt: now() });
    if (saved.errors?.length || !saved.data) fail('AI_UNAVAILABLE', 'The reply could not be saved. Please try again.');
    return saved;
  };

  const check = evaluateUserMessage(message);
  if (check.allowed === false && check.reason === 'empty') throw new Error('EMPTY|Type a message first.');
  const safe = redactAdmin(redactSensitiveText(check.allowed ? check.sanitized : message.slice(0, 2000)), false, 'text');
  const userMessage = await client.models.SupportMessage.create({ threadId, sender: 'USER', text: safe, participants: thread.participants, createdAt: now() });
  if (userMessage.errors?.length || !userMessage.data) fail('SEND_FAILED', 'Your message could not be sent. Please try again.');
  // Writing in a chat that was archived while idle makes it the current chat again, so the reply is not stranded.
  if (thread.archivedAt) await client.models.SupportThread.update({ id: threadId, archivedAt: null });
  // A person who is actively replying owns the chat. Otherwise Ava answers, even if a handover was requested.
  if (supportResponder(thread as any) === 'STAFF') return { reply: '', handoff: true, humanActive: true, actions: [] };
  const queued = thread.status === 'WAITING_HUMAN' || thread.status === 'HUMAN';
  // Ava's daily budget is spent only when Ava actually answers. Over budget, the message still reaches staff.
  try { await claimAvaRequest(client, `customer:${userId}`); }
  catch (e) {
    await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN' });
    const reply = String((e as Error)?.message ?? '').startsWith('AI_LIMIT')
      ? 'You’ve reached today’s limit for Ava. Your message has been passed to our team, who will reply here.'
      : UNAVAILABLE_REPLY;
    const out = await say(reply);
    return { reply, messageId: out.data?.id, handoff: true, actions: [] };
  }

  if (check.allowed === false) {
    const reply = blockedInputResponse(check.reason as 'injection' | 'exfil');
    const saved = await say(reply);
    return { reply, messageId: saved.data?.id, handoff: false, actions: [] };
  }

  const historyResult = await client.models.SupportMessage.supportMessagesByThread({ threadId }, { sortDirection: 'DESC', limit: 20 });
  if (historyResult.errors?.length) fail('AI_UNAVAILABLE');
  const past = historyResult.data;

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
    if (history.length && history[history.length - 1].role === role) history[history.length - 1].content += '\n' + redactAdmin(redactSensitiveText(m.text), false, 'text').slice(0, 2000);
    else if (history.length || role === 'user') history.push({ role, content: redactAdmin(redactSensitiveText(m.text), false, 'text').slice(0, 2000) });
  }
  if (!history.length) history.push({ role: 'user', content: safe });
  const knowledge = retrieveSections(safe).map((s) => `${s.title}: ${s.body}`).join('\n');
  const screen = typeof parsed.screen === 'string' ? `Screen: ${parsed.screen}.` : '';
  const last = history[history.length - 1];
  last.content = `<context>${[screen, focus, handoverContext(thread.status)].filter(Boolean).join(' ')}\nCleer facts:\n${knowledge}</context>\n\n${last.content}`;

  let handoff = false, releaseConfirmed = false;
  const actions: string[] = [];
  const runTool = async (name: string, input: any): Promise<string> => {
    if (name === 'handoff_to_human') {
      handoff = true;
      if (queued) return 'A team member has already been asked to join. Keep helping and tell the user they will also reply here.';
      await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN', subject: String(input?.reason ?? 'Support request').slice(0, 120), handoffSummary: String(input?.summary ?? '').slice(0, 600) });
      return 'Escalated. Tell the user a team member will reply in this chat, and keep helping meanwhile.';
    }
    if (name === 'suggest_screen') {
      const allowed = ['agreements', 'verify_identity', 'payout_accounts', 'referrals', 'levels', 'statements', 'verify_link', 'policies'];
      if (!allowed.includes(String(input?.screen))) return 'That screen is not available.';
      actions.push(String(input.screen));
      return 'A button for that screen will show under your reply.';
    }
    if (name === 'search_products') {
      const found = await avaProductSearch(client, userId, input);
      if (found.action) actions.push(found.action);
      return found.text;
    }
    if (name === 'get_my_account') {
      const { data: me } = await client.models.User.get({ id: userId });
      if (!me) return 'Account not found.';
      const limit = describeLimit(me);
      return JSON.stringify({ tier: limit.tier, remainingLimit: limit.remaining, level: me.level ?? null, accountStatus: me.accountStatus ?? 'ACTIVE' });
    }
    const summary = (a: any) => ({ code: a.shortCode, role: a.senderId === userId ? 'buyer' : 'seller', amount: a.amount, status: a.status, description: a.description });
    if (name === 'list_my_agreements') {
      let rows: any[];
      try { rows = await dealsFor(client, userId, 1000); }
      catch (error) {
        logger.error('SUPPORT_AI_AGREEMENTS_FAILED', { threadId, error: String((error as Error)?.message ?? error) });
        return 'The agreements could not be loaded right now. Do not say the user has none. Say you could not check and offer to bring in a team member.';
      }
      const open = rows.filter(a => !CLOSED.includes(a.status ?? ''));
      return redactSensitiveText(JSON.stringify({ agreements: open.slice(0, 15).map(summary), partial: open.length > 15 }));
    }
    if (name === 'get_agreement') {
      const code = String(input?.code ?? '').trim();
      if (!/^[A-Za-z0-9-]{1,32}$/.test(code)) return 'No agreement of yours has that code.';
      const found = await client.models.Agreement.listAgreementByShortCode({ shortCode: code }, { limit: 2 });
      if (found.errors?.length) fail('AI_UNAVAILABLE');
      const a = found.data.find(x => (x.senderId === userId || x.recipientId === userId) && (x.participants ?? []).includes(userId));
      if (!a) return 'No agreement of yours has that code.';
      if (a.status === 'RELEASED') releaseConfirmed = true;
      return redactSensitiveText(JSON.stringify({ ...summary(a), deliveryMethod: a.deliveryMethod, delivery: a.physicalDeliveryContext?.status, releaseEligibleAt: a.releaseEligibleAt, autoReleasePaused: !!a.autoReleaseBlocked, payoutHold: !!a.payoutHold, cancelRequest: a.cancelRequestStatus, payBy: a.payBy, acceptBy: a.acceptBy }));
    }
    return 'Unknown tool.';
  };

  let reply = '';
  try {
    const result = await runAva(history, runTool, 4, chooseAiModel('SUPPORT', safe));
    if (result.refused || !result.text) logger.warn('SUPPORT_AI_NO_TEXT', { threadId, refused: result.refused });
    if (result.refused) {
      handoff = true;
      await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN', subject: 'Ava couldn’t answer' });
    }
    reply = result.text ? scrubAssistantReply(result.text, { releaseConfirmed }) : '';
    // A reply the safety filter rejected is never shown; a person answers instead.
    if (reply === GUARDRAIL_OUTPUT_BLOCKED) {
      logger.warn('SUPPORT_AI_REPLY_BLOCKED', { threadId });
      handoff = true;
      if (!queued) await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN', subject: 'Ava couldn’t answer' });
      reply = SAFE_REPLY;
    }
  } catch (error) {
    // People still get an answer from the knowledge base; otherwise staff are asked to help. Because waiting
    // threads still go to Ava, the next message retries the model: a provider outage never locks the chat.
    logger.error('SUPPORT_AI_FAILED', { threadId, error: String((error as Error)?.message ?? error) });
    reply = knowledgeFallback(safe) ?? '';
    if (!reply) reply = UNAVAILABLE_REPLY;
    if (reply === UNAVAILABLE_REPLY) { handoff = true; await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN' }); }
  }
  if (!reply) {
    handoff = true;
    await client.models.SupportThread.update({ id: threadId, status: 'WAITING_HUMAN' });
    reply = SAFE_REPLY;
  }
  // Keep a requested handover queued for staff after Ava answers; reopen a resolved chat with Ava.
  const after = statusAfterAva(thread.status);
  if (!handoff && thread.status !== after) await client.models.SupportThread.update({ id: threadId, status: after });
  reply = redactAdmin(redactSensitiveText(reply), false, 'text');
  const saved = await say(reply);
  return { reply, messageId: saved.data?.id, handoff, actions: [...new Set(actions)] };
};
