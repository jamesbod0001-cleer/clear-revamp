import assert from 'node:assert/strict';
import test from 'node:test';
import { AVA_CALL, avaCall, callSettings, callTools, forgetAvaCall } from './ava-call';

const good = { tenantId: 'f4a2a818-e89a-440d-ae33-8edd79ff7215', clientId: '11111111-2222-3333-4444-555555555555', clientSecret: 'not-a-real-secret', endpoint: 'https://res-1.services.ai.azure.com/api/projects/proj-1/', agent: 'cleer-voice-assistant' };
const TOKEN = 'x'.repeat(200);
const deps = (over: any = {}) => {
  const calls: any[] = [];
  return { calls, d: { env: { AZURE_VOICE_AGENT_SECRET_ID: 'cleer/testing/azure-voice-agent' }, readSecret: async () => JSON.stringify(good), limit: async () => true,
    fetchFn: async (url: string, init: any) => { calls.push({ url, body: init.body }); return { ok: true, status: 200, json: async () => ({ access_token: TOKEN, expires_in: 3600 }) }; }, ...over } };
};
const code = async (p: Promise<any>) => { try { await p; return 'no error'; } catch (e: any) { return String(e.message).split('|')[0]; } };

test('settings are refused unless every part is there and the address is Azure\'s', () => {
  assert.equal(callSettings(JSON.stringify(good))?.endpoint, 'https://res-1.services.ai.azure.com/api/projects/proj-1');
  assert.equal(callSettings(undefined), null);
  assert.equal(callSettings('not json'), null);
  assert.equal(callSettings(JSON.stringify({ ...good, clientSecret: '' })), null);
  assert.equal(callSettings(JSON.stringify({ ...good, endpoint: 'https://evil.example/api/projects/p' })), null);
  assert.equal(callSettings(JSON.stringify({ ...good, endpoint: 'https://res.services.ai.azure.com.evil.example/api/projects/p' })), null);
  assert.equal(callSettings(JSON.stringify({ ...good, agent: 'a/b?x=1' })), null);
});

test('with no secret named, calls are off and nothing is asked of Azure', async () => {
  forgetAvaCall();
  const { d, calls } = deps({ env: {} });
  assert.deepEqual(await avaCall({}, 'u1', 'call.status', '', d), { on: false });
  assert.equal(await code(avaCall({}, 'u1', 'call.start', '', d)), 'CALL_OFF');
  assert.equal(calls.length, 0);
});

test('starting a call hands back Azure\'s address with a pass, the Nigerian voice, Ava\'s lookups and a time limit', async () => {
  forgetAvaCall();
  const { d, calls } = deps();
  assert.deepEqual(await avaCall({}, 'u1', 'call.status', '', d), { on: true });
  const r = await avaCall({}, 'u1', 'call.start', '', d);
  assert.equal(r.url, `wss://res-1.services.ai.azure.com/api/projects/proj-1/agents/cleer-voice-assistant/endpoint/protocols/voice?api-version=v1&authorization=Bearer%20${TOKEN}`);
  assert.equal(r.maxSeconds, AVA_CALL.maxSeconds);
  assert.deepEqual(r.session.audio.output, { voice: 'en-NG-EzinneNeural', voice_type: 'azure-standard' });
  assert.deepEqual(r.session.tools.map((t: any) => t.name).sort(), ['get_agreement', 'get_my_account', 'handoff_to_human', 'list_my_agreements', 'search_products']);
  assert.ok(calls[0].url.includes(good.tenantId) && calls[0].body.includes('grant_type=client_credentials'));
  assert.ok(!JSON.stringify(r).includes(good.clientSecret), 'the sign-in secret never leaves the server');
  await avaCall({}, 'u2', 'call.start', '', d);
  assert.equal(calls.length, 1, 'the pass is reused until it is close to running out');
});

test('over today\'s allowance, or with Azure refusing, no pass is given', async () => {
  forgetAvaCall();
  assert.equal(await code(avaCall({}, 'u1', 'call.start', '', deps({ limit: async () => false }).d)), 'CALL_LIMIT');
  forgetAvaCall();
  assert.equal(await code(avaCall({}, 'u1', 'call.start', '', deps({ fetchFn: async () => ({ ok: false, status: 401, json: async () => ({}) }) }).d)), 'CALL_UNAVAILABLE');
});

test('a lookup mid-call runs for the caller only, and only Ava\'s read-only lookups', async () => {
  forgetAvaCall();
  const asked: any[] = [];
  const { d } = deps({ lookup: async (_c: any, user: string, name: string, input: any) => { asked.push({ user, name, input }); return { text: '{"items":[],"note":"Say so. The button under your reply opens Find a product, which also shows shops outside Cleer they can ask. Do not add another button."}', action: 'find:wig:Ikeja' }; } });
  const r = await avaCall({}, 'u1', 'call.tool', JSON.stringify({ name: 'search_products', input: { item: 'wig', area: 'Ikeja' } }), d);
  assert.deepEqual(asked, [{ user: 'u1', name: 'search_products', input: { item: 'wig', area: 'Ikeja' } }]);
  assert.equal(r.action, 'find:wig:Ikeja');
  assert.ok(r.output.includes('See results on this screen') && !r.output.includes('under your reply'));
  assert.equal((await avaCall({}, 'u1', 'call.tool', JSON.stringify({ name: 'suggest_screen', input: {} }), d)).output, 'Unknown tool.');
  assert.match((await avaCall({}, 'u1', 'call.tool', JSON.stringify({ name: 'handoff_to_human' }), d)).output, /tap Human/);
  assert.equal(asked.length, 1);
  assert.equal(await code(avaCall({}, 'u1', 'call.tool', 'not json', d)), 'INVALID_PROMPT');
  assert.equal(await code(avaCall({}, 'u1', 'call.pay', '', d)), 'INVALID_AGENT');
});

test('the voice agent is offered each lookup in its own format', () => {
  for (const t of callTools()) assert.deepEqual(Object.keys(t).sort(), ['description', 'name', 'parameters', 'type']);
});
