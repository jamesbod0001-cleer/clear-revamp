import { GetSecretValueCommand, SecretsManagerClient } from '@aws-sdk/client-secrets-manager';
import { fail } from './auth.utils';
import { AVA_LOOKUPS, avaLookup } from './ava-lookups';
import { withinRateLimit } from './rate-limit';
import { AVA_TOOLS } from './support-llm';

/**
 * Talk to Ava: a live voice call between the customer's browser and the Azure AI Foundry voice agent.
 *
 * The browser connects to Azure itself. This server only (1) checks the customer is signed in and within today's
 * allowance, then hands over a short-lived pass, and (2) runs Ava's lookups for that customer when the agent asks for
 * one mid-call. Azure's sign-in details never leave the server; the pass does, and works for about an hour, which is
 * the owner's choice for testing (15 Dec 2026). A relay that keeps the pass on the server is the step before real
 * customers.
 *
 * Off until AZURE_VOICE_AGENT_SECRET_ID names a Secrets Manager secret holding
 * {"tenantId","clientId","clientSecret","endpoint","agent"}.
 */
export const AVA_CALL = {
  // A Nigerian English voice; the agent's own setting in Azure is overridden for each call.
  voice: 'en-NG-EzinneNeural', voiceType: 'azure-standard',
  // The app ends a call after this long. Azure bills by the minute and nothing here is charged to the customer.
  maxSeconds: 180,
  callsPerDay: 5, lookupsPerDay: 60,
  scope: 'https://ai.azure.com/.default',
} as const;

type Env = Record<string, string | undefined>;
type Settings = { tenantId: string; clientId: string; clientSecret: string; endpoint: string; agent: string };
type FetchFn = (url: string, init: { method: string; headers: Record<string, string>; body: string; signal?: AbortSignal }) =>
  Promise<{ ok: boolean; status: number; json(): Promise<any> }>;
export type AvaCallDeps = {
  env?: Env; fetchFn?: FetchFn; limit?: typeof withinRateLimit; now?: () => number;
  readSecret?: (id: string) => Promise<string | undefined>;
  lookup?: typeof avaLookup;
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** The saved settings, or null when any part is missing or not what Azure uses: a wrong host must never get a pass. */
export function callSettings(raw: string | undefined): Settings | null {
  let v: any;
  try { v = JSON.parse(raw ?? ''); } catch { return null; }
  const text = (x: unknown) => (typeof x === 'string' ? x.trim() : '');
  const s = { tenantId: text(v?.tenantId), clientId: text(v?.clientId), clientSecret: text(v?.clientSecret), endpoint: text(v?.endpoint).replace(/\/+$/, ''), agent: text(v?.agent) };
  if (!UUID.test(s.tenantId) || !UUID.test(s.clientId) || s.clientSecret.length < 8) return null;
  if (!/^https:\/\/[a-z0-9-]+\.services\.ai\.azure\.com\/api\/projects\/[A-Za-z0-9_-]+$/.test(s.endpoint)) return null;
  if (!/^[A-Za-z0-9][A-Za-z0-9_-]{0,62}$/.test(s.agent)) return null;
  return s;
}

const readFromSecretsManager = async (id: string) =>
  (await new SecretsManagerClient({ maxAttempts: 1 }).send(new GetSecretValueCommand({ SecretId: id }), { abortSignal: AbortSignal.timeout(2000) })).SecretString;

let saved: { id: string; settings: Settings | null; until: number } | undefined;
let pass: { key: string; token: string; until: number } | undefined;
/** For tests. */
export const forgetAvaCall = () => { saved = undefined; pass = undefined; };

async function settingsFor(d: AvaCallDeps): Promise<Settings | null> {
  const id = ((d.env ?? process.env).AZURE_VOICE_AGENT_SECRET_ID ?? '').trim(), now = (d.now ?? Date.now)();
  if (!id) return null;
  if (saved?.id === id && saved.until > now) return saved.settings;
  let settings: Settings | null = null;
  try { settings = callSettings(await (d.readSecret ?? readFromSecretsManager)(id)); }
  catch (e) { console.warn(JSON.stringify({ msg: 'avaCall', settings: (e as Error).name })); }
  if (!settings) console.warn(JSON.stringify({ msg: 'avaCall', settings: 'missing or not valid' }));
  saved = { id, settings, until: now + 60_000 };
  return settings;
}

/** Azure's pass for the app's own identity. Kept until five minutes before it runs out; never logged. */
async function azurePass(s: Settings, d: AvaCallDeps): Promise<string | null> {
  const now = (d.now ?? Date.now)(), key = `${s.tenantId}|${s.clientId}`;
  if (pass?.key === key && pass.until > now) return pass.token;
  try {
    const res = await (d.fetchFn ?? (fetch as unknown as FetchFn))(`https://login.microsoftonline.com/${s.tenantId}/oauth2/v2.0/token`, {
      method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'client_credentials', client_id: s.clientId, client_secret: s.clientSecret, scope: AVA_CALL.scope }).toString(),
      signal: AbortSignal.timeout(5000),
    });
    const body = res.ok ? await res.json() : null;
    if (!body || typeof body.access_token !== 'string' || body.access_token.length < 100) {
      console.warn(JSON.stringify({ msg: 'avaCall', pass: res.status }));
      return null;
    }
    pass = { key, token: body.access_token, until: now + Math.max(0, (Number(body.expires_in) || 3600) - 300) * 1000 };
    return pass.token;
  } catch (e) {
    console.warn(JSON.stringify({ msg: 'avaCall', pass: (e as Error).name }));
    return null;
  }
}

const HANDOFF = { type: 'function', name: 'handoff_to_human', description: 'The caller wants a person, is upset, reports fraud, or you cannot resolve it.', parameters: { type: 'object', properties: {} } };
/** Ava's lookups in the shape the voice agent takes. The same list as her chat tools, minus the on-screen button. */
export const callTools = () => [
  ...AVA_TOOLS.filter(t => (AVA_LOOKUPS as readonly string[]).includes(t.name)).map(t => ({ type: 'function', name: t.name, description: t.description, parameters: t.input_schema })),
  HANDOFF,
];

const off = () => fail('CALL_OFF', 'Talking to Ava is not switched on yet. You can type to her instead.');

/** `call.status`, `call.start` and `call.tool` (prompt: JSON {name, input}), for the signed-in customer only. */
export async function avaCall(client: any, userId: string, action: string, prompt: unknown, d: AvaCallDeps = {}): Promise<any> {
  const settings = await settingsFor(d), limit = d.limit ?? withinRateLimit;
  if (action === 'call.status') return { on: !!settings };
  if (!settings) return off();
  if (action === 'call.start') {
    if (!(await limit('avaCall', userId, AVA_CALL.callsPerDay, 86400))) fail('CALL_LIMIT', 'You’ve reached today’s limit for talking to Ava. You can still type to her.');
    const token = await azurePass(settings, d);
    if (!token) fail('CALL_UNAVAILABLE', 'Ava can’t take a call right now. You can type to her instead.');
    const url = `${settings.endpoint.replace(/^https:/, 'wss:')}/agents/${encodeURIComponent(settings.agent)}/endpoint/protocols/voice?api-version=v1&authorization=${encodeURIComponent(`Bearer ${token}`)}`;
    return {
      url, maxSeconds: AVA_CALL.maxSeconds,
      session: { type: 'realtime', audio: { output: { voice: AVA_CALL.voice, voice_type: AVA_CALL.voiceType } }, tools: callTools(), tool_choice: 'auto' },
    };
  }
  if (action === 'call.tool') {
    let asked: any;
    try { asked = JSON.parse(typeof prompt === 'string' && prompt.length <= 2000 ? prompt : ''); } catch { fail('INVALID_PROMPT'); }
    const name = String(asked?.name ?? '');
    if (name === 'handoff_to_human') return { output: 'You cannot bring a person into this call. Tell them to end the call, type their message to Ava in the chat and tap Human at the top: a team member replies there.' };
    if (!(AVA_LOOKUPS as readonly string[]).includes(name)) return { output: 'Unknown tool.' };
    if (!(await limit('avaCallLookup', userId, AVA_CALL.lookupsPerDay, 86400))) return { output: 'Too many lookups for today. Say you cannot check right now and that they can type to Ava in the chat.' };
    let found;
    try { found = await (d.lookup ?? avaLookup)(client, userId, name, asked?.input ?? {}); }
    catch { return { output: 'This lookup failed. Say you could not check.' }; }
    if (!found) return { output: 'Unknown tool.' };
    // On a call there is no button under a reply; the app shows one on the call screen instead.
    const output = found.text.replace(/The button under your reply opens[^.]*\./g, 'They can tap See results on this screen to open them.').replace(/ Do not add another button\./g, '').slice(0, 6000);
    return { output, ...(found.action ? { action: found.action } : {}) };
  }
  return fail('INVALID_AGENT');
}
